import AVFoundation
import Combine
import Speech

@MainActor
final class LumaVoiceEngine: NSObject, ObservableObject {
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
    var requestSpeechAudio: ((String) async throws -> Data)?
    private var speechPlayer: AVAudioPlayer?
    private var speechQueue: [SpeechClip] = []
    private var currentClip: SpeechClip?
    private var speechGeneration = 0
    private var speechPlaybackRunning = false
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var listeningGeneration = 0
    private var tapInstalled = false
    private var silenceTask: Task<Void, Never>?
    private var lastMeterUpdate = 0.0
    private var lastVoiceActivity = 0.0
    private var lastSilenceArm = 0.0

    /// A sentence whose audio is requested as soon as it is queued: the answer
    /// is being prepared while the first sentence is still heard.
    private struct SpeechClip {
        let id = UUID()
        let isAnnouncement: Bool
        let audio: Task<Data, Error>
    }

    override init() {
        super.init()
    }

    func startListening() async {
        guard !isListening, !isSpeaking else { return }
        guard let recognizer, recognizer.isAvailable else { error = "La reconnaissance vocale est indisponible."; return }
        let authorized = await requestPermissions()
        guard authorized else { error = "Autorise le micro et la reconnaissance vocale dans Réglages."; return }
        guard !isListening, !isSpeaking else { return }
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

    func speak(_ text: String, isAnnouncement: Bool = false) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let requestSpeechAudio else { onSpeechFinished?(); return }
        speechQueue.append(SpeechClip(isAnnouncement: isAnnouncement, audio: Task { try await requestSpeechAudio(clean) }))
        guard !speechPlaybackRunning else { return }
        speechPlaybackRunning = true
        isSpeaking = true
        let generation = speechGeneration
        Task { await playSpeechQueue(generation: generation) }
    }

    private func playSpeechQueue(generation: Int) async {
        while generation == speechGeneration, !speechQueue.isEmpty {
            let clip = speechQueue.removeFirst()
            currentClip = clip
            do {
                let data = try await clip.audio.value
                guard generation == speechGeneration else { return }
                await ensureSpeechAudioSession()
                guard generation == speechGeneration else { return }
                // Dropped while its audio was arriving.
                guard currentClip?.id == clip.id else { continue }
                let player = try AVAudioPlayer(data: data)
                speechPlayer = player
                player.prepareToPlay()
                guard player.play() else { throw APIClient.APIError.badResponse }
                while generation == speechGeneration, player.isPlaying {
                    try await Task.sleep(nanoseconds: 40_000_000)
                }
            } catch {
                // The reply stays on screen: no other voice replaces this one.
                guard generation == speechGeneration else { return }
            }
            speechPlayer = nil
        }
        guard generation == speechGeneration else { return }
        currentClip = nil
        speechPlayer = nil
        speechPlaybackRunning = false
        isSpeaking = false
        onSpeechFinished?()
    }

    /// The answer is ready: an announcement that is not being heard yet is useless.
    func dropPendingAnnouncements() {
        speechQueue.filter(\.isAnnouncement).forEach { $0.audio.cancel() }
        speechQueue.removeAll(where: \.isAnnouncement)
        if let clip = currentClip, clip.isAnnouncement, speechPlayer == nil {
            currentClip = nil
            clip.audio.cancel()
        }
    }

    func stopSpeaking() {
        speechGeneration += 1
        speechQueue.forEach { $0.audio.cancel() }
        currentClip?.audio.cancel()
        currentClip = nil
        speechQueue.removeAll()
        speechPlayer?.stop()
        speechPlayer = nil
        speechPlaybackRunning = false
        isSpeaking = false
    }

    /*
     * The audio file returned by the shared Luma voice endpoint is played on
     * the user-selected media volume. No output volume is queried or changed.
     */
    private func ensureSpeechAudioSession() async {
        stopListening(cancel: true)
        let session = AVAudioSession.sharedInstance()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            audioSessionQueue.async {
                try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try? session.setActive(true, options: [])
                continuation.resume()
            }
        }
    }

    /// File série dédiée : setCategory/setActive peuvent bloquer — les sortir
    /// du main thread évite le warning AVAudioSession. L'ordre est FIFO.
    private let audioSessionQueue = DispatchQueue(label: "lumaris.luma-audio-session")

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

}
