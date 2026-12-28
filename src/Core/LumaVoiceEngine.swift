import AVFoundation
import Combine
import Speech

@MainActor
final class LumaVoiceEngine: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var transcript = ""
    @Published var error: String?
    var onFinalTranscript: ((String) -> Void)?
    var onRecognitionFailure: ((String) -> Void)?
    var onSpeechFinished: (() -> Void)?

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let synthesizer = AVSpeechSynthesizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var tapInstalled = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func startListening() async {
        guard !isListening else { return }
        guard let recognizer, recognizer.isAvailable else { error = "La reconnaissance vocale est indisponible."; return }
        let authorized = await requestPermissions()
        guard authorized else { error = "Autorise le micro et la reconnaissance vocale dans Réglages."; return }
        stopListening(cancel: true)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = audioEngine.inputNode
            try? input.setVoiceProcessingEnabled(true)
            let format = input.outputFormat(forBus: 0)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.contextualStrings = ["Lumaris", "Luma", "ÉcoleDirecte", "flashcards", "chapitre", "planning"]
            self.request = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            tapInstalled = true
            audioEngine.prepare()
            try audioEngine.start()
            transcript = ""
            error = nil
            isListening = true
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, failure in
                guard let result else {
                    if let failure {
                        Task { @MainActor in
                            guard let self else { return }
                            let wasListening = self.isListening
                            self.error = "La reconnaissance vocale s’est interrompue. Réessaie dans un endroit plus calme."
                            self.isListening = false
                            if wasListening { self.onRecognitionFailure?(self.error ?? "La reconnaissance vocale s’est interrompue.") }
                        }
                    }
                    return
                }
                let text = result.bestTranscription.formattedString
                Task { @MainActor in
                    self?.transcript = text
                    if result.isFinal {
                        self?.isListening = false
                        self?.onFinalTranscript?(text)
                    }
                }
            }
        } catch {
            self.error = error.localizedDescription
            stopListening(cancel: true)
        }
    }

    func stopListening(cancel: Bool = false) {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled { audioEngine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio()
        if cancel { recognitionTask?.cancel() }
        request = nil
        recognitionTask = nil
        isListening = false
    }

    func speak(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { onSpeechFinished?(); return }
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("fr") }
            .first(where: { $0.gender == .female && $0.quality == .enhanced })
            ?? AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language == "fr-FR" && $0.gender == .female })
            ?? AVSpeechSynthesisVoice(language: "fr-FR")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        utterance.pitchMultiplier = 1.08
        synthesizer.speak(utterance)
        isSpeaking = true
    }

    func stopAll() {
        stopListening(cancel: true)
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestPermissions() async -> Bool {
        let speechAllowed: Bool
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            speechAllowed = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        } else { speechAllowed = SFSpeechRecognizer.authorizationStatus() == .authorized }
        let microphoneAllowed: Bool
        if AVAudioSession.sharedInstance().recordPermission == .undetermined {
            microphoneAllowed = await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
            }
        } else { microphoneAllowed = AVAudioSession.sharedInstance().recordPermission == .granted }
        return speechAllowed && microphoneAllowed
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !synthesizer.isSpeaking {
                isSpeaking = false
                onSpeechFinished?()
            }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in isSpeaking = false }
    }
}
