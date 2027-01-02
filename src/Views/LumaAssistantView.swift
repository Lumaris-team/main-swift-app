import SwiftUI

private struct LumaMessage: Identifiable {
    let id: String
    let role: String
    let text: String
    init(id: String = UUID().uuidString, role: String, text: String) { self.id = id; self.role = role; self.text = text }
}

private struct LumaPending: Identifiable {
    let id: String
    let summary: String
    let changes: [String: Any]
    let before: [String: Any]
    let confirmationMode: String
}

struct LumaAssistantView: View {
    @ObservedObject var store: WorkspaceStore
    var startListeningOnAppear = false
    var parentReadOnly = false
    @StateObject private var voice = LumaVoiceEngine()
    @StateObject private var activity = LumaActivityManager.shared
    @AppStorage("luma.palette", store: UserDefaults(suiteName: WidgetSnapshotStore.suiteName)) private var paletteRaw = LumaPalette.aurora.rawValue
    @AppStorage("luma.voice.muted") private var speechMuted = false
    @State private var messages: [LumaMessage] = []
    @State private var liveReply: String?
    @State private var liveReplyVisible = false
    @State private var draft = ""
    @State private var phase: LumaActivityPhase?
    @State private var voiceMode = true
    @State private var isLoading = false
    @State private var showSettings = false
    @State private var showConversations = false
    @State private var showReset = false
    @State private var pending: LumaPending?
    @State private var pendingDetailsExpanded = false
    @State private var autoStartConsumed = false
    @State private var statusText: String?
    @State private var historyLoaded = false
    @State private var isGalaxyPressed = false
    @State private var error: String?
    @State private var stoppedByUser = false
    @State private var pauseVoiceAfterSilence = false
    @State private var listenOnlyMode = false
    @State private var voiceMicPaused = false
    @State private var writePolicy = "confirm_written"
    @State private var initiative = "balanced"
    @State private var voiceConfirmationPrompted = false
    @State private var autoConfirmDirect = false
    @State private var conversationId: String?
    @State private var conversationName = "Luma"
    @State private var conversations: [[String: Any]] = []
    @State private var lockedTranscript = ""
    @State private var sessionEpoch = 0
    @State private var activeRequestID: UUID?
    @State private var activeRequest: Task<Void, Never>?
    @State private var parentQuota: LumaParentQuota?
    @State private var parentQuotaError: String?
    @State private var parentQuotaSave: Task<Void, Never>?

    private var palette: LumaPalette { LumaPalette(rawValue: paletteRaw) ?? .aurora }

    var body: some View {
        Group {
            if voiceMode { voiceExperience }
            else { chatExperience }
        }
        .navigationTitle("Luma")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !parentReadOnly { ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await refreshConversations(); showConversations = true } } label: { Image(systemName: "clock.arrow.circlepath") }
                    .accessibilityLabel("Discussions précédentes")
            } }
            if !parentReadOnly { ToolbarItem(placement: .topBarTrailing) {
                Button { showLastMessage() } label: { Image(systemName: "text.bubble") }
                    .accessibilityLabel("Afficher le dernier message")
            } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { voiceMode = true } label: { Label("Assistant vocal", systemImage: "waveform") }
                    Button { switchToChat() } label: { Label("Passer en chat", systemImage: "text.bubble") }
                    Button { toggleListenOnly() } label: {
                        Label(listenOnlyMode ? "Désactiver l’écoute seule" : "Activer l’écoute seule",
                              systemImage: listenOnlyMode ? "lock.fill" : "lock.open")
                    }
                    Button { toggleMute() } label: {
                        Label(speechMuted ? "Rétablir la voix" : "Couper la voix",
                              systemImage: speechMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                    if !parentReadOnly {
                        Button { showSettings = true } label: { Label("Réglages de Luma", systemImage: "slider.horizontal.3") }
                        Button { Task { await refreshConversations(); showConversations = true } } label: { Label("Discussions précédentes", systemImage: "clock.arrow.circlepath") }
                        Button { showLastMessage() } label: { Label("Afficher le dernier message", systemImage: "text.bubble") }
                        Button(role: .destructive) { showReset = true } label: { Label("Effacer la conversation", systemImage: "trash") }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Réglages Luma")
            }
        }
        .confirmationDialog("Effacer toute la conversation Luma ?", isPresented: $showReset, titleVisibility: .visible) {
            Button("Effacer la conversation", role: .destructive) { Task { await resetConversation() } }
        } message: { Text("Cette discussion sera supprimée de la Gateway, le seul endroit où elle est gardée.") }
        .sheet(isPresented: $showSettings) { paletteSettings }
        .sheet(isPresented: $showConversations) { conversationSheet }
        .task {
            writePolicy = parentReadOnly ? "read_only" : writePolicy
            voice.onFinalTranscript = { text in
                if voice.silenceExpired {
                    pauseVoiceAfterSilence = true
                    voiceMicPaused = true
                    if listenOnlyMode {
                        lockedTranscript = [lockedTranscript, text].filter { !$0.isEmpty }.joined(separator: " ")
                        statusText = "MIC EN PAUSE · TOUCHE POUR REPRENDRE"
                        phase = nil
                        activity.stop()
                        return
                    }
                }
                if let pending, pending.confirmationMode == "confirm_voice" {
                    let answer = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if answer.hasPrefix("oui") || answer.hasPrefix("ok") || answer.hasPrefix("confirme") || answer.hasPrefix("enregistre") {
                        Task { await confirm(pending, yes: true) }
                    } else if answer.hasPrefix("non") || answer.hasPrefix("annule") || answer.hasPrefix("stop") {
                        Task { await confirm(pending, yes: false) }
                    } else {
                        error = "Dis oui pour enregistrer, ou non pour annuler."
                    }
                    return
                }
                if listenOnlyMode {
                    lockedTranscript = [lockedTranscript, text].filter { !$0.isEmpty }.joined(separator: " ")
                    statusText = lockedTranscript
                    Task { await startListeningForCurrentMode() }
                } else {
                    let combined = [lockedTranscript, text].filter { !$0.isEmpty }.joined(separator: " ")
                    lockedTranscript = ""
                    submit(combined, fromVoice: true)
                }
            }
            voice.onRecognitionFailure = { message in
                if listenOnlyMode && message.hasPrefix("Micro en pause après 20 secondes") {
                    error = nil
                    voiceMicPaused = true
                    statusText = "MIC EN PAUSE · TOUCHE POUR REPRENDRE"
                    phase = nil
                    activity.stop()
                    return
                }
                if listenOnlyMode && message.hasPrefix("Je ne t’ai pas entendue") {
                    Task { await startListeningForCurrentMode() }
                    return
                }
                error = message
                phase = nil
                statusText = nil
                activity.stop()
            }
            voice.onVoiceActivity = { active in
                guard voice.isListening else { return }
                let next: LumaActivityPhase = active ? .hearing : .listening
                phase = next
                activity.update(phase: next)
            }
            voice.onSpeechFinished = {
                // The announcement is over but the answer is still on its way.
                if isLoading && !stoppedByUser { phase = .thinking; return }
                guard voiceMode, !stoppedByUser, !speechMuted, !pauseVoiceAfterSilence else { phase = nil; return }
                if let pending, pending.confirmationMode == "direct" {
                    autoConfirmDirect = false
                    Task { await confirm(pending, yes: true) }
                    return
                }
                if pending?.confirmationMode == "confirm_voice" {
                    if !voiceConfirmationPrompted {
                        voiceConfirmationPrompted = true
                        phase = .thinking
                        voice.speak("Dis oui pour enregistrer, ou non pour annuler.")
                    } else {
                        phase = .listening
                        Task { await startListeningForCurrentMode() }
                    }
                    return
                }
                Task { await startListeningForCurrentMode() }
            }
            if parentReadOnly {
                historyLoaded = true
            } else {
                async let historyTask = loadHistory()
                async let paletteTask = loadPalette()
                await historyTask
                await paletteTask
            }
            // Le widget Luma doit entrer directement en écoute : le démarrage
            // vocal ne dépend pas du temps de réponse de l'historique ou des préférences.
            if startListeningOnAppear && !autoStartConsumed {
                autoStartConsumed = true
                await toggleListening()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lumaStopRequested)) { _ in
            stoppedByUser = true
            sessionEpoch += 1
            activeRequest?.cancel()
            activeRequest = nil
            activeRequestID = nil
            isLoading = false
            voice.stopAll()
            phase = nil
            statusText = nil
            listenOnlyMode = false
            voiceMicPaused = false
            lockedTranscript = ""
        }
        .onDisappear {
            stoppedByUser = true
            sessionEpoch += 1
            activeRequest?.cancel()
            activeRequest = nil
            activeRequestID = nil
            voice.stopAll()
            activity.stop()
            listenOnlyMode = false
            voiceMicPaused = false
            lockedTranscript = ""
        }
        .background { store.theme.backgroundView() }
    }

    private var chatExperience: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 18) {
                        hero
                        if messages.isEmpty {
                            Text("Dis-moi ce que tu veux retrouver ou faire dans Lumaris.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center).padding(.horizontal, 28).padding(.top, 8)
                        }
                        ForEach(messages) { message in messageBubble(message).id(message.id) }
                        if let pending { confirmationCard(pending) }
                        if let error, !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal) }
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 18)
                }
                .onChange(of: messages.count) { _, _ in
                    guard let id = messages.last?.id else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            composer
        }
    }

    private var voiceExperience: some View {
        GeometryReader { geometry in
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                Button { toggleGalaxy() } label: {
                    LumaGalaxy(palette: palette, phase: phase ?? .listening, voiceLevel: voice.inputLevel)
                        .frame(width: min(geometry.size.width - 12, geometry.size.height * 1.28),
                               height: min(geometry.size.height * 0.62, geometry.size.width * 0.94))
                        .scaleEffect(isGalaxyPressed ? 0.976 : 1)
                        .offset(y: isGalaxyPressed ? 2 : 0)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(galaxyAccessibilityLabel)
                .accessibilityValue(listenOnlyMode ? "Écoute seule activée" : voice.isListening ? "Micro ouvert" : voice.isSpeaking ? "Luma parle" : "Micro en pause")
                .accessibilityAddTraits(listenOnlyMode ? .isSelected : [])
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isGalaxyPressed else { return }
                            withAnimation(.easeOut(duration: 0.14)) { isGalaxyPressed = true }
                        }
                        .onEnded { _ in
                            withAnimation(.easeOut(duration: 0.40)) { isGalaxyPressed = false }
                        }
                )

                Text(phaseLabel)
                    .font(.caption.weight(.semibold)).tracking(1.4).textCase(.uppercase)
                    .foregroundStyle(palette.colors[0]).contentTransition(.opacity)
                if liveReplyVisible, let liveReply {
                    Text(liveReply)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .frame(maxWidth: min(geometry.size.width - 30, 560))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                        .shadow(color: palette.colors[0].opacity(0.12), radius: 18, y: 7)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
                if voice.isListening {
                    Text(listenOnlyMode ? "Aucune réponse avant le déverrouillage" : "Luma détecte la fin de ta phrase · pause après 20 s")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                // Les commandes sont repoussées vers le bas : ce spacer absorbe
                // la moitié de l'espace libre, la galaxie reste en haut.
                Spacer(minLength: 18)
                HStack(spacing: 8) {
                    Button { toggleListenOnly() } label: {
                        Label(listenOnlyMode ? "Écoute seule" : "Verrouiller", systemImage: listenOnlyMode ? "lock.fill" : "lock.open")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12).frame(height: 34)
                            .foregroundStyle(listenOnlyMode ? palette.colors[0] : .secondary)
                            .background(listenOnlyMode ? palette.colors[0].opacity(0.16) : AppTheme.uiPanel, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(listenOnlyMode ? "Désactiver l’écoute seule" : "Activer l’écoute seule")
                    .accessibilityAddTraits(listenOnlyMode ? .isSelected : [])
                    Button { toggleMute() } label: {
                        Label(speechMuted ? "Voix coupée" : "Voix", systemImage: speechMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12).frame(height: 34)
                            .foregroundStyle(speechMuted ? .secondary : palette.colors[0])
                            .background(AppTheme.uiPanel, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(speechMuted ? "Rétablir la voix de Luma" : "Couper la voix de Luma")
                }
                if listenOnlyMode && !listenOnlyTranscript.isEmpty {
                    Text(listenOnlyTranscript)
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).lineLimit(2)
                        .padding(.horizontal, 20)
                }
                Button {
                    if voice.isListening { voice.finishListening() }
                    else { Task { await toggleListening() } }
                } label: {
                    Image(systemName: voice.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 62, height: 62)
                        .background(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.26), lineWidth: 1))
                        .shadow(color: palette.colors[0].opacity(0.28), radius: 16, y: 5)
                }
                .buttonStyle(.plain)
                .disabled(isLoading || !historyLoaded)
                .accessibilityLabel(voice.isListening ? "Terminer et envoyer" : "Parler à Luma")
                Spacer(minLength: 0)

                if let pending { voiceConfirmationCard(pending) }
                if let error, !error.isEmpty {
                    Text(error).font(.caption).foregroundStyle(.red).lineLimit(2)
                        .multilineTextAlignment(.center).padding(.horizontal, 12)
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var hero: some View {
        VStack(spacing: 10) {
            Button { toggleGalaxy() } label: {
                LumaGalaxy(palette: palette, phase: phase ?? .listening)
                    .frame(width: 174, height: 136)
                    .scaleEffect(isGalaxyPressed ? 0.976 : 1)
                    .offset(y: isGalaxyPressed ? 2 : 0)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(galaxyAccessibilityLabel)
            .accessibilityValue(listenOnlyMode ? "Écoute seule activée" : voice.isListening ? "Micro ouvert" : voice.isSpeaking ? "Luma parle" : "Micro en pause")
            .accessibilityAddTraits(listenOnlyMode ? .isSelected : [])
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isGalaxyPressed else { return }
                        withAnimation(.easeOut(duration: 0.14)) { isGalaxyPressed = true }
                    }
                    .onEnded { _ in
                        withAnimation(.easeOut(duration: 0.40)) { isGalaxyPressed = false }
                    }
            )
            Text(phaseLabel)
                .font(.caption.weight(.semibold)).tracking(1.4).textCase(.uppercase)
                .foregroundStyle(palette.colors[0])
                .contentTransition(.opacity)
            if voice.isListening && !voice.transcript.isEmpty {
                Text(voice.transcript)
                    .font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(2)
                    .padding(.horizontal, 22)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if let statusText, isLoading {
                Text(statusText)
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(2)
                    .padding(.horizontal, 22)
                    .transition(.opacity)
            }
            Text("Une conversation, tout Lumaris.")
                .font(.title3.weight(.semibold)).foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
    }

    private var phaseLabel: String {
        if !historyLoaded { return "Je prépare notre conversation" }
        if listenOnlyMode { return voice.isVoiceActive ? "Écoute seule · je t’entends" : "Écoute seule · je garde le silence" }
        if voice.isListening { return voice.isVoiceActive ? "Je t’entends" : "Je t’écoute" }
        if isLoading { return "Je réfléchis" }
        if phase == .speaking { return voice.isSpeaking ? "Je te réponds" : "Luma a répondu" }
        if voiceMicPaused { return "Micro en pause · touche la galaxie" }
        return "Prête quand tu veux"
    }

    private var galaxyAccessibilityLabel: String {
        if listenOnlyMode { return "Déverrouiller et envoyer la phrase" }
        if voice.isListening { return voice.transcript.isEmpty ? "Mettre le micro en pause" : "Terminer et envoyer la phrase" }
        if voice.isSpeaking { return "Interrompre Luma et reprendre l’écoute" }
        return voiceMode ? "Reprendre le micro" : "Passer à l’assistant vocal"
    }

    private var listenOnlyTranscript: String {
        let captured = lockedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return captured }
        if captured.isEmpty || captured == current || captured.hasSuffix(current) { return captured.isEmpty ? current : captured }
        return "\(captured) \(current)"
    }

    private func messageBubble(_ message: LumaMessage) -> some View {
        HStack {
            if message.role == "assistant" { Spacer(minLength: 26) }
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            Text(message.text)
                .font(.body).textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background {
                    if message.role == "assistant" { shape.fill(.ultraThinMaterial) }
                    else { shape.fill(palette.colors[0].opacity(0.20)) }
                }
                .overlay(shape.strokeBorder(message.role == "assistant" ? .white.opacity(0.14) : AppTheme.uiLine, lineWidth: 1))
            if message.role != "assistant" { Spacer(minLength: 26) }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { switchToChat() } label: {
                    Image(systemName: voiceMode ? "text.bubble" : "waveform")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 42, height: 42)
                        .background(AppTheme.uiPanel, in: Circle())
                }
                .accessibilityLabel(voiceMode ? "Passer en chat" : "Revenir à la voix")
                if voiceMode {
                    Button { Task { await toggleListening() } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: voice.isListening ? "stop.fill" : "mic.fill")
                                .font(.system(size: 18, weight: .bold))
                            Text(voice.isListening ? "Terminer" : "Parler à Luma")
                                .font(.headline.weight(.semibold))
                            Spacer(minLength: 0)
                            if voice.isListening { Circle().fill(.red).frame(width: 8, height: 8).phaseAnimator([false, true]) { view, active in view.opacity(active ? 1 : 0.35) } }
                        }
                        .foregroundStyle(.white).padding(.horizontal, 16).frame(height: 48)
                        .background(LinearGradient(colors: palette.colors, startPoint: .leading, endPoint: .trailing), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading || !historyLoaded)
                } else {
                    TextField("Écris à Luma…", text: $draft, axis: .vertical)
                        .lineLimit(1...4).padding(.horizontal, 14).padding(.vertical, 11)
                        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Button { submit(draft, fromVoice: false) } label: {
                        Image(systemName: isLoading ? "ellipsis" : "arrow.up")
                            .font(.headline.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(palette.colors[0], in: Circle())
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                }
            }
            if voice.isListening, !voice.transcript.isEmpty {
                Text(voice.transcript).font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 54)
            }
            Text("Luma consulte seulement les données utiles et te demande avant toute modification.")
                .font(.caption2).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private func confirmationCard(_ item: LumaPending) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Vérification terminée", systemImage: "checkmark.shield.fill")
                .font(.caption.weight(.bold)).foregroundStyle(palette.colors[0])
            Text(item.summary).font(.subheadline.weight(.semibold))
            ForEach(item.changes.keys.sorted(), id: \.self) { key in
                let old = item.before[key].map(String.init(describing:)) ?? "—"
                let new = item.changes[key].map(String.init(describing:)) ?? "—"
                Text("\(key.replacingOccurrences(of: "_", with: " "))  \(old)  →  \(new)")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Button("Annuler", role: .cancel) { Task { await confirm(item, yes: false) } }
                    .buttonStyle(.bordered)
                Button("Confirmer", role: .none) { Task { await confirm(item, yes: true) } }
                    .buttonStyle(.borderedProminent).tint(palette.colors[0])
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.colors[0].opacity(0.35), lineWidth: 1))
    }

    private func voiceConfirmationCard(_ item: LumaPending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill").foregroundStyle(palette.colors[0])
                VStack(alignment: .leading, spacing: 2) {
                    Text("À confirmer").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    Text(item.summary).font(.caption.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(pendingDetailsExpanded ? "Masquer" : "Détails") {
                    withAnimation(.easeInOut(duration: 0.18)) { pendingDetailsExpanded.toggle() }
                }
                .font(.caption2.weight(.semibold))
                .buttonStyle(.plain)
            }
            if pendingDetailsExpanded {
                ForEach(item.changes.keys.sorted(), id: \.self) { key in
                    let old = item.before[key].map(String.init(describing:)) ?? "—"
                    let new = item.changes[key].map(String.init(describing:)) ?? "—"
                    Text("\(key.replacingOccurrences(of: "_", with: " "))  \(old) → \(new)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            HStack(spacing: 8) {
                Button("Annuler", role: .cancel) { Task { await confirm(item, yes: false) } }
                    .buttonStyle(.bordered).controlSize(.small)
                Button("Confirmer") { Task { await confirm(item, yes: true) } }
                    .buttonStyle(.borderedProminent).tint(palette.colors[0]).controlSize(.small)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.colors[0].opacity(0.30), lineWidth: 1))
    }

    private var paletteSettings: some View {
        NavigationStack {
            List {
                Section("Ruban de Luma") {
                    ForEach(LumaPalette.allCases) { option in
                        Button {
                            paletteRaw = option.rawValue
                            Task { try? await store.api.workspacePrefPut(setting: "luma.appearance", value: option.rawValue) }
                        } label: {
                            HStack(spacing: 12) {
                                LumaGalaxy(palette: option, phase: .listening, animates: false).frame(width: 42, height: 42)
                                Text(option.title).foregroundStyle(.primary)
                                Spacer()
                                if palette == option { Image(systemName: "checkmark.circle.fill").foregroundStyle(option.colors[0]) }
                            }
                        }.buttonStyle(.plain)
                    }
                }
                Section {
                    Picker("Écritures de Luma", selection: $writePolicy) {
                        Text("Lecture seule").tag("read_only")
                        Text("Confirmation dans l’interface").tag("confirm_written")
                        Text("Confirmation orale").tag("confirm_voice")
                        Text("Enregistrement direct contrôlé").tag("direct")
                    }
                    .onChange(of: writePolicy) { _, value in
                        Task { try? await store.api.workspacePrefPut(setting: "luma.write.policy", value: value) }
                    }
                    Picker("Niveau d’initiative", selection: $initiative) {
                        Text("Guidée").tag("guided")
                        Text("Équilibrée").tag("balanced")
                        Text("Étendue").tag("autonomous")
                    }
                    .onChange(of: initiative) { _, value in
                        Task { try? await store.api.workspacePrefPut(setting: "luma.initiative", value: value) }
                    }
                    Text("Luma peut expliquer les colonnes des tâches, évaluations et événements avant de les remplir. Les suppressions, secrets et données d’authentification restent bloqués.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Le même choix est utilisé sur le site, dans l’app et dans l’Îlot dynamique.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Link("Voix et données personnelles", destination: URL(string: "https://lumaris.fr.eu.org/security#donnees")!)
                }
                parentQuotaSection
            }
            .navigationTitle("Réglages de Luma")
            .navigationBarTitleDisplayMode(.inline)
            .task { await loadParentQuota() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Terminé") { showSettings = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var parentQuotaSection: some View {
        Section {
            if let quota = parentQuota {
                Toggle("Limiter le nombre de questions", isOn: Binding(
                    get: { quota.limit != nil },
                    set: { limited in saveParentQuota { $0.limit = limited ? 10 : nil } }
                ))
                if let limit = quota.limit {
                    let label: String = limit == 0 ? "Luma désactivée" : "\(limit) question\(limit == 1 ? "" : "s")"
                    Stepper(label, value: Binding(
                        get: { limit },
                        set: { value in saveParentQuota { $0.limit = value } }
                    ), in: 0...500)
                    Picker("Période", selection: Binding(
                        get: { quota.period },
                        set: { value in saveParentQuota { $0.period = value } }
                    )) {
                        Text("Par jour").tag("day")
                        Text("Par semaine").tag("week")
                    }
                }
                Text("Déjà posées \(quota.period == "week" ? "cette semaine" : "aujourd’hui") : \(quota.used)")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if parentQuotaError == nil {
                ProgressView()
            }
            if let parentQuotaError { Text(parentQuotaError).font(.footnote).foregroundStyle(.red) }
        } header: { Text("Luma pour les parents") }
    }

    private func loadParentQuota() async {
        do { parentQuota = try await store.api.lumaParentQuota(); parentQuotaError = nil }
        catch { if !APIClient.isCancellation(error) { parentQuotaError = error.localizedDescription } }
    }

    /// The stepper changes quickly: only the last value is sent.
    private func saveParentQuota(_ change: (inout LumaParentQuota) -> Void) {
        guard var quota = parentQuota else { return }
        let periodBefore = quota.period
        change(&quota)
        let periodChanged = quota.period != periodBefore
        parentQuota = quota
        parentQuotaSave?.cancel()
        parentQuotaSave = Task { [quota] in
            do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
            do {
                try await store.api.lumaParentQuotaPut(quota)
                parentQuotaError = nil
                if periodChanged { await loadParentQuota() }
            } catch {
                guard !Task.isCancelled else { return }
                await loadParentQuota()
                parentQuotaError = "Ce réglage n’a pas été enregistré. Réessaie."
            }
        }
    }

    private func conversationTitle(_ id: String) -> String {
        conversations.first { $0["id"] as? String == id }?["name"] as? String ?? "Luma"
    }

    private var conversationSheet: some View {
        NavigationStack {
            List {
                Button {
                    conversationId = nil; conversationName = "Luma"; messages.removeAll(); hideLiveReply(); showConversations = false
                } label: {
                    Label("Nouvelle discussion", systemImage: "plus.circle.fill")
                }
                ForEach(Array(conversations.enumerated()), id: \.offset) { _, item in
                    let id = item["id"] as? String ?? ""
                    Button {
                        Task { await openConversation(id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item["name"] as? String ?? "Luma").font(.body.weight(.semibold))
                            HStack {
                                Text(conversationDate(item["lastMessageAt"] as? String))
                                if let count = item["messageCount"] as? NSNumber { Text("· \(count.intValue) messages") }
                            }.font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                if conversations.isEmpty { Text("Aucune discussion Luma enregistrée.").foregroundStyle(.secondary) }
            }
            .navigationTitle("Discussions Luma")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Terminé") { showConversations = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// Le serveur peut renvoyer des dates ISO avec ou sans millisecondes, ou
    /// le format SQLite `yyyy-MM-dd HH:mm:ss` (UTC).
    private static func parseServerDate(_ value: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: value) { return date }
        let sqlite = DateFormatter()
        sqlite.locale = Locale(identifier: "en_US_POSIX")
        sqlite.timeZone = TimeZone(secondsFromGMT: 0)
        sqlite.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return sqlite.date(from: value)
    }

    private func conversationDate(_ value: String?) -> String {
        guard let value, let date = Self.parseServerDate(value) else { return "Date inconnue" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func refreshConversations() async {
        do { conversations = try await store.api.lumaConversations().prefix(10).map { $0 } }
        catch { self.error = error.localizedDescription }
    }

    private func openConversation(_ id: String) async {
        guard !id.isEmpty else { return }
        do {
            let result = try await store.api.lumaConversation(id)
            conversationId = result["conversation_id"] as? String ?? id
            conversationName = conversationTitle(id)
            messages = (result["messages"] as? [[String: Any]] ?? []).compactMap { row in
                guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
                return LumaMessage(role: role, text: text)
            }
            if let reply = messages.last(where: { $0.role == "assistant" })?.text {
                liveReply = reply; liveReplyVisible = true
            }
            showConversations = false
        } catch { self.error = error.localizedDescription }
    }

    private func showLastMessage() {
        if let reply = messages.last(where: { $0.role == "assistant" })?.text {
            liveReply = reply; withAnimation(.easeOut(duration: 0.2)) { liveReplyVisible = true }
            if voiceMode && !speechMuted { voice.speak(reply) }
            return
        }
        Task {
            await refreshConversations()
            guard let id = conversations.first?["id"] as? String,
                  let result = try? await store.api.lumaConversation(id),
                  let reply = (result["messages"] as? [[String: Any]])?.last(where: { ($0["role"] as? String) == "assistant" })?["text"] as? String else {
                error = "Aucun message de Luma n’est encore disponible."; return
            }
            liveReply = reply; withAnimation(.easeOut(duration: 0.2)) { liveReplyVisible = true }
            if voiceMode && !speechMuted { voice.speak(reply) }
        }
    }

    private func loadHistory() async {
        defer { historyLoaded = true }
        do {
            conversations = try await store.api.lumaConversations().prefix(10).map { $0 }
            let latest = conversations.first
            let recent = (latest?["lastMessageAt"] as? String).flatMap { Self.parseServerDate($0) }
            if let latest, let recent, Date().timeIntervalSince(recent) >= 0, Date().timeIntervalSince(recent) <= 5 * 60 * 60,
               let id = latest["id"] as? String {
                let result = try await store.api.lumaConversation(id)
                conversationId = result["conversation_id"] as? String ?? id
                conversationName = conversationTitle(id)
                messages = (result["messages"] as? [[String: Any]] ?? []).compactMap { row in
                    guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
                    return LumaMessage(id: UUID().uuidString, role: role, text: text)
                }
            } else if latest == nil {
                let rows = try await store.api.lumaHistory()
                messages = rows.compactMap { row in
                    guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
                    return LumaMessage(id: row["id"] as? String ?? UUID().uuidString, role: role, text: text)
                }
            }
            if let reply = messages.last(where: { $0.role == "assistant" })?.text { liveReply = reply; liveReplyVisible = true }
        } catch { self.error = error.localizedDescription }
    }

    private func loadPalette() async {
        if let prefs = try? await store.api.workspacePrefs() {
            if let row = prefs["luma.appearance"] as? [String: Any],
               let value = row["value"] as? String,
               LumaPalette(rawValue: value) != nil {
                paletteRaw = value
            }
            if let row = prefs["luma.voice.muted"] as? [String: Any],
               let value = row["value"] as? Bool {
                speechMuted = value
            }
            if let row = prefs["luma.write.policy"] as? [String: Any], let value = row["value"] as? String,
               ["read_only", "confirm_written", "confirm_voice", "direct"].contains(value) { writePolicy = value }
            if let row = prefs["luma.initiative"] as? [String: Any], let value = row["value"] as? String,
               ["guided", "balanced", "autonomous"].contains(value) { initiative = value }
        }
    }

    private func toggleListening() async {
        if voice.isListening {
            voice.finishListening()
            return
        }
        pauseVoiceAfterSilence = false
        voiceMicPaused = false
        stoppedByUser = false
        sessionEpoch += 1
        voice.stopAll()
        hideLiveReply()
        await voice.startListening()
        if voice.isListening {
            let next: LumaActivityPhase = voice.isVoiceActive ? .hearing : .listening
            phase = next
            activity.begin(phase: next, palette: palette)
        }
        if let error = voice.error { self.error = error }
    }

    private func startListeningForCurrentMode() async {
        guard voiceMode, !stoppedByUser, !isLoading else { return }
        pauseVoiceAfterSilence = false
        voiceMicPaused = false
        hideLiveReply()
        if voice.isSpeaking { voice.stopSpeaking() }
        if !voice.isListening { await voice.startListening() }
        guard voice.isListening else {
            if let error = voice.error { self.error = error }
            return
        }
        let next: LumaActivityPhase = voice.isVoiceActive ? .hearing : .listening
        phase = next
        activity.begin(phase: next, palette: palette)
    }

    private func toggleListenOnly() {
        if !voiceMode { voiceMode = true }
        pauseVoiceAfterSilence = false
        voiceMicPaused = false
        stoppedByUser = false
        if listenOnlyMode {
            let current = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            let buffered = lockedTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = [buffered, current].filter { !$0.isEmpty }.joined(separator: " ")
            listenOnlyMode = false
            lockedTranscript = ""
            statusText = nil
            if !combined.isEmpty {
                voice.stopListening(cancel: true)
                submit(combined, fromVoice: true)
            } else if !voice.isListening {
                Task { await startListeningForCurrentMode() }
            }
            return
        }

        let alreadyListening = voice.isListening
        listenOnlyMode = true
        lockedTranscript = ""
        error = nil
        if voice.isSpeaking { voice.stopSpeaking() }
        if isLoading {
            sessionEpoch += 1
            activeRequest?.cancel()
            activeRequest = nil
            activeRequestID = nil
            isLoading = false
            statusText = nil
        }
        phase = .listening
        if alreadyListening {
            activity.update(phase: voice.isVoiceActive ? .hearing : .listening)
        } else {
            voice.stopAll()
            Task { await startListeningForCurrentMode() }
        }
    }

    /// The lock and the galaxy share the same listening state. The galaxy
    /// pauses/resumes the microphone when unlocked and unlocks/submits the
    /// buffered sentence when listen-only mode is active.
    private func toggleGalaxy() {
        guard historyLoaded, !isLoading else { return }
        if !voiceMode {
            voiceMode = true
            voiceMicPaused = false
            Task { await startListeningForCurrentMode() }
            return
        }
        if listenOnlyMode {
            toggleListenOnly()
            return
        }
        stoppedByUser = false
        pauseVoiceAfterSilence = false
        if voice.isSpeaking {
            voice.stopSpeaking()
            phase = nil
            if pending == nil { Task { await startListeningForCurrentMode() } }
            return
        }
        if voice.isListening {
            if !voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                voice.finishListening()
            } else {
                voice.stopListening(cancel: true)
                voiceMicPaused = true
                phase = nil
                activity.stop()
            }
            return
        }
        voiceMicPaused = false
        Task { await startListeningForCurrentMode() }
    }

    private func toggleMute() {
        speechMuted.toggle()
        let value = speechMuted
        Task { try? await store.api.workspacePrefPut(setting: "luma.voice.muted", value: value) }
        if speechMuted {
            voice.stopSpeaking()
            if voiceMode && !listenOnlyMode && !isLoading && !voice.isListening {
                Task { await startListeningForCurrentMode() }
            }
        }
    }

    private func switchToChat() {
        let heard = listenOnlyMode ? listenOnlyTranscript : ""
        voiceMode.toggle()
        if !voiceMode {
            if !heard.isEmpty { draft = heard }
            listenOnlyMode = false; lockedTranscript = ""
            hideLiveReply()
            voice.stopAll(); activity.stop(); phase = nil
        }
    }

    private func submit(_ raw: String, fromVoice: Bool) {
        guard !isLoading else { return }
        guard !fromVoice || !listenOnlyMode else { return }
        guard !fromVoice || !stoppedByUser else { return }
        if !fromVoice {
            stoppedByUser = false
            sessionEpoch += 1
        }
        activeRequest = Task { await send(raw, fromVoice: fromVoice) }
    }

    private func send(_ raw: String, fromVoice: Bool) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading, !listenOnlyMode else { return }
        let requestEpoch = sessionEpoch
        let requestID = UUID()
        activeRequestID = requestID
        let recent: [[String: String]] = parentReadOnly ? [] : messages.suffix(8).map { ["role": $0.role, "text": String($0.text.prefix(600))] }
        messages.append(LumaMessage(role: "user", text: text))
        if !fromVoice { draft = "" }
        isLoading = true; error = nil; phase = .thinking; statusText = nil
        if fromVoice { activity.update(phase: .thinking) }
        // First sentence, spoken while the request is already running.
        let announcement = LumaPhrases.announcement(for: text, parent: parentReadOnly)
        if voiceMode && !speechMuted && !announcement.isEmpty { voice.speak(announcement, isAnnouncement: true) }
        let waiting = Task {
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
            guard activeRequestID == requestID, isLoading, announcement.isEmpty, voiceMode, !speechMuted else { return }
            voice.speak(LumaPhrases.waiting, isAnnouncement: true)
        }
        defer { waiting.cancel() }
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                activeRequest = nil
                isLoading = false
                if voiceMode && !listenOnlyMode && fromVoice && !stoppedByUser && !pauseVoiceAfterSilence {
                    if pending?.confirmationMode == "direct" {
                        if speechMuted { autoConfirmDirect = false; if let item = pending { Task { await confirm(item, yes: true) } } }
                    } else if pending?.confirmationMode == "confirm_voice" {
                        if speechMuted { voiceConfirmationPrompted = true; Task { await startListeningForCurrentMode() } }
                    } else if speechMuted || !voice.isSpeaking {
                        Task { await startListeningForCurrentMode() }
                    }
                }
                if autoConfirmDirect && !fromVoice, let item = pending {
                    autoConfirmDirect = false
                    Task { await confirm(item, yes: true) }
                }
            }
        }
        do {
            let result = try await store.api.lumaTurn(text, writePolicy: writePolicy, initiative: initiative, conversationId: conversationId, conversationName: conversationName, recent: recent)
            guard requestEpoch == sessionEpoch, !stoppedByUser else { return }
            waiting.cancel()
            voice.dropPendingAnnouncements()
            conversationId = result["conversation_id"] as? String ?? conversationId
            conversationName = result["conversation_name"] as? String ?? conversationName
            let reply = result["text"] as? String ?? "Je n’ai pas pu répondre pour le moment."
            statusText = nil
            let showReply = result["show"] as? Bool != false
            if showReply {
                messages.append(LumaMessage(role: "assistant", text: reply))
                if voiceMode {
                    liveReply = reply
                    withAnimation(.easeOut(duration: 0.2)) { liveReplyVisible = true }
                }
            } else {
                hideLiveReply()
            }
            if let raw = result["pending"] as? [String: Any], let id = raw["id"] as? String {
                pending = LumaPending(id: id, summary: raw["summary"] as? String ?? "Confirmer la modification",
                                      changes: raw["changes"] as? [String: Any] ?? [:], before: raw["before"] as? [String: Any] ?? [:],
                                      confirmationMode: raw["confirmation_mode"] as? String ?? "confirm_written")
                pendingDetailsExpanded = false
                voiceConfirmationPrompted = false
                autoConfirmDirect = pending?.confirmationMode == "direct"
            }
            phase = .speaking
            if voiceMode {
                activity.update(phase: .speaking)
                if !speechMuted { voice.speak(reply) }
            }
        } catch {
            guard requestEpoch == sessionEpoch, !stoppedByUser else { return }
            voice.dropPendingAnnouncements()
            self.error = error.localizedDescription
            phase = nil; statusText = nil
            activity.stop()
        }
    }

    private func confirm(_ item: LumaPending, yes: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        if voiceMode { voice.stopListening(cancel: true); phase = .thinking }
        defer {
            isLoading = false
            if voiceMode && !stoppedByUser && (listenOnlyMode || speechMuted || !voice.isSpeaking) {
                Task { await startListeningForCurrentMode() }
            }
        }
        do {
            let result = try await store.api.lumaConfirm(item.id, confirm: yes)
            let line = yes && result["confirmed"] as? Bool == true ? "C’est fait." : "D’accord, je n’ai rien changé."
            if result["show"] as? Bool != false {
                messages.append(LumaMessage(role: "assistant", text: line))
                if voiceMode { liveReply = line; withAnimation(.easeOut(duration: 0.2)) { liveReplyVisible = true } }
            } else { hideLiveReply() }
            if voiceMode && !listenOnlyMode && !speechMuted { voice.speak(line) }
            pending = nil; pendingDetailsExpanded = false; voiceConfirmationPrompted = false; autoConfirmDirect = false
        } catch { self.error = error.localizedDescription }
    }

    private func resetConversation() async {
        voice.stopAll(); activity.stop(); pending = nil; hideLiveReply()
        do { try await store.api.lumaReset(conversationId: conversationId); conversationId = nil; conversationName = "Luma"; messages.removeAll(); conversations.removeAll(); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func hideLiveReply() {
        guard liveReplyVisible else { return }
        withAnimation(.easeOut(duration: 0.34)) { liveReplyVisible = false }
    }
}
