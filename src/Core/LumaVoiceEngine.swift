import AVFoundation
import Combine
import Speech

@MainActor
final class LumaVoiceEngine: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var transcript = ""
    @Published private(set) var inputLevel = 0.0
    @Published private(set) var isVoiceActive = false
    private(set) var silenceExpired = false
    @Published var error: String?
    var onFinalTranscript: ((String) -> Void)?
    var onRecognitionFailure: ((String) -> Void)?
    var onSpeechFinished: (() -> Void)?
    var onVoiceActivity: ((Bool) -> Void)?

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let synthesizer = AVSpeechSynthesizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var listeningGeneration = 0
    private var tapInstalled = false
    private var silenceTask: Task<Void, Never>?
    private var lastMeterUpdate = 0.0
    private var lastVoiceActivity = 0.0
    private var lastSilenceArm = 0.0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func startListening() async {
        guard !isListening, !isSpeaking, !synthesizer.isSpeaking else { return }
        guard let recognizer, recognizer.isAvailable else { error = "La reconnaissance vocale est indisponible."; return }
        let authorized = await requestPermissions()
        guard authorized else { error = "Autorise le micro et la reconnaissance vocale dans Réglages."; return }
        guard !isListening, !isSpeaking, !synthesizer.isSpeaking else { return }
        stopListening(cancel: true)
        listeningGeneration += 1
        let generation = listeningGeneration
        do {
            try await activateAudioSession()
            let input = audioEngine.inputNode
            // Pas de traitement vocal système : il atténue le son des autres
            // apps et passe iOS sur le volume d’appel. Le micro est coupé
            // pendant que Luma parle, l’annulation d’écho est donc inutile.
            let format = input.outputFormat(forBus: 0)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.contextualStrings = ["Lumaris", "Luma", "ÉcoleDirecte", "flashcards", "chapitre", "planning"]
            self.request = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request, weak self] buffer, _ in
                request?.append(buffer)
                guard let channelData = buffer.floatChannelData else { return }
                let samples = channelData[0]
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                var sum = 0.0
                for index in 0..<count {
                    let sample = Double(samples[index])
                    sum += sample * sample
                }
                let level = sqrt(sum / Double(count))
                Task { @MainActor [weak self] in self?.updateInputLevel(level) }
            }
            tapInstalled = true
            audioEngine.prepare()
            try audioEngine.start()
            transcript = ""
            error = nil
            inputLevel = 0
            isVoiceActive = false
            silenceExpired = false
            lastSilenceArm = 0
            isListening = true
            armSilenceTimeout()
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, failure in
                guard let result else {
                    if failure != nil {
                        Task { @MainActor in
                            guard let self else { return }
                            guard self.listeningGeneration == generation else { return }
                            let wasListening = self.isListening
                            guard wasListening else { return }
                            let message = "La reconnaissance vocale s’est interrompue. Réessaie dans un endroit plus calme."
                            self.error = message
                            self.stopListening(cancel: true)
                            self.onRecognitionFailure?(message)
                        }
                    }
                    return
                }
                let text = result.bestTranscription.formattedString
                let isFinal = result.isFinal
                Task { @MainActor in
                    guard let self, self.isListening, self.listeningGeneration == generation else { return }
                    if text != self.transcript {
                        self.transcript = text
                    }
                    // Speech.framework marks the end of a recognized utterance.
                    // Use that endpoint instead of making every speaker wait for
                    // an arbitrary silence timer after their sentence.
                    if isFinal, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.finishListening()
                    }
                }
            }
        } catch {
            self.error = error.localizedDescription
            stopListening(cancel: true)
        }
    }

    func stopListening(cancel: Bool = false) {
        listeningGeneration += 1
        silenceTask?.cancel()
        silenceTask = nil
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled { audioEngine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio()
        if cancel { recognitionTask?.cancel() }
        request = nil
        recognitionTask = nil
        isListening = false
        inputLevel = 0
        if isVoiceActive {
            isVoiceActive = false
            onVoiceActivity?(false)
        }
    }

    /// Ends the current utterance and submits its final transcript immediately.
    /// The silence watchdog calls this only after twenty seconds without speech.
    func finishListening(silenceExpired: Bool = false) {
        guard isListening else { return }
        self.silenceExpired = silenceExpired
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListening(cancel: true)
        guard !text.isEmpty else {
            let message = silenceExpired
                ? "Micro en pause après 20 secondes sans parole."
                : "Je ne t’ai pas entendue. Réessaie quand tu veux."
            error = message
            onRecognitionFailure?(message)
            return
        }
        onFinalTranscript?(text)
    }

    func speak(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { onSpeechFinished?(); return }
        // Le micro doit être libéré avant de passer la session en lecture.
        stopListening(cancel: true)
        ensureSpeechAudioSession()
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

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    /// File série dédiée : setCategory/setActive peuvent bloquer — les sortir
    /// du main thread évite le warning AVAudioSession (l'API async dédiée
    /// n'existe qu'à partir d'iOS 27). L'ordre activate → deactivate est
    /// garanti par la sérialisation FIFO de la queue.
    private let audioSessionQueue = DispatchQueue(label: "lumaris.luma-audio-session")

    /// Session de lecture simple : la voix sort au volume multimédia choisi
    /// par l’utilisateur, même en mode silencieux. Aucun volume n’est lu ni
    /// modifié et le son des autres apps n’est ni coupé ni atténué.
    private func ensureSpeechAudioSession() {
        let session = AVAudioSession.sharedInstance()
        audioSessionQueue.sync {
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true, options: [])
        }
    }

    private func activateAudioSession() async throws {
        let session = AVAudioSession.sharedInstance()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            audioSessionQueue.async {
                do {
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers])
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func deactivateAudioSession() {
        audioSessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func stopAll() {
        stopListening(cancel: true)
        stopSpeaking()
        deactivateAudioSession()
    }

    private func armSilenceTimeout() {
        silenceTask?.cancel()
        silenceTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { return }
            guard !Task.isCancelled, let self, self.isListening else { return }
            if self.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.error = "Micro en pause après 20 secondes sans parole."
            }
            self.finishListening(silenceExpired: true)
        }
    }

    private func updateInputLevel(_ rawLevel: Double) {
        guard isListening else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMeterUpdate >= 0.07 else { return }
        lastMeterUpdate = now
        inputLevel = min(1, max(0, rawLevel * 9))
        let activeThreshold = 0.025
        if rawLevel >= activeThreshold {
            lastVoiceActivity = now
            if isListening, now - lastSilenceArm >= 0.2 {
                lastSilenceArm = now
                armSilenceTimeout()
            }
            if !isVoiceActive {
                isVoiceActive = true
                onVoiceActivity?(true)
            }
        } else if isVoiceActive, now - lastVoiceActivity >= 0.42 {
            isVoiceActive = false
            onVoiceActivity?(false)
        }
    }

    private func requestPermissions() async -> Bool {
        let speechAllowed: Bool
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            speechAllowed = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        } else { speechAllowed = SFSpeechRecognizer.authorizationStatus() == .authorized }
        let microphonePermission = AVAudioApplication.shared.recordPermission
        let microphoneAllowed: Bool
        if microphonePermission == .undetermined {
            microphoneAllowed = await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
            }
        } else { microphoneAllowed = microphonePermission == .granted }
        return speechAllowed && microphoneAllowed
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let stillSpeaking = synthesizer.isSpeaking
        Task { @MainActor [weak self] in
            guard !stillSpeaking, let self else { return }
            self.isSpeaking = false
            self.onSpeechFinished?()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.isSpeaking = false }
    }
}
