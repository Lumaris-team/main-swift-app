import SwiftUI
import AVFoundation

@MainActor
private final class MacLumaSpeech: ObservableObject {
    @Published var muted = false
    var requestSpeechAudio: ((String) async throws -> Data)?
    private var player: AVAudioPlayer?
    private var queue: [Clip] = []
    private var currentClip: Clip?
    private var generation = 0
    private var running = false

    /// The audio is requested as soon as the sentence is queued.
    private struct Clip {
        let id = UUID()
        let isAnnouncement: Bool
        let audio: Task<Data, Error>
    }

    func speak(_ text: String, isAnnouncement: Bool = false) {
        guard !muted, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let requestSpeechAudio else { return }
        queue.append(Clip(isAnnouncement: isAnnouncement, audio: Task { try await requestSpeechAudio(text) }))
        guard !running else { return }
        running = true
        let current = generation
        Task { await playQueue(current) }
    }

    private func playQueue(_ current: Int) async {
        while current == generation, !queue.isEmpty {
            let clip = queue.removeFirst()
            currentClip = clip
            do {
                let data = try await clip.audio.value
                guard current == generation else { return }
                // Dropped while its audio was arriving.
                guard currentClip?.id == clip.id else { continue }
                let audio = try AVAudioPlayer(data: data)
                player = audio
                audio.prepareToPlay()
                guard audio.play() else { throw APIClient.APIError.badResponse }
                while current == generation, audio.isPlaying { try await Task.sleep(nanoseconds: 40_000_000) }
            } catch {
                // The reply stays on screen: no other voice replaces this one.
                guard current == generation else { return }
            }
            player = nil
        }
        guard current == generation else { return }
        currentClip = nil
        player = nil
        running = false
    }

    /// The answer is ready: an announcement that is not being heard yet is useless.
    func dropPendingAnnouncements() {
        queue.filter(\.isAnnouncement).forEach { $0.audio.cancel() }
        queue.removeAll(where: \.isAnnouncement)
        if let clip = currentClip, clip.isAnnouncement, player == nil {
            currentClip = nil
            clip.audio.cancel()
        }
    }

    func stop() {
        generation += 1
        queue.forEach { $0.audio.cancel() }
        currentClip?.audio.cancel()
        currentClip = nil
        queue.removeAll()
        player?.stop()
        player = nil
        running = false
    }
}

private struct MacLumaLine: Identifiable {
    let id = UUID()
    let role: String
    let text: String
}

private struct MacLumaPending: Identifiable {
    let id: String
    let summary: String
    let changes: [String: Any]
    let confirmationMode: String
}

/// Native macOS Luma surface. It deliberately uses the same worker contract as
/// iPhone and web, so the write policy and initiative are account preferences,
/// not a platform-specific shortcut.
struct MacLumaView: View {
    @ObservedObject var store: WorkspaceStore
    var parentReadOnly = false
    @State private var lines: [MacLumaLine] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var status = "Prête quand tu veux"
    @State private var error: String?
    @State private var pending: MacLumaPending?
    @State private var writePolicy = "confirm_written"
    @State private var initiative = "balanced"
    @State private var conversationId: String?
    @State private var conversationName = "Luma"
    @State private var conversations: [[String: Any]] = []
    @State private var showConversations = false
    @StateObject private var speech = MacLumaSpeech()
    @State private var parentQuota: LumaParentQuota?

    private let policyLabels = [
        "read_only": "Lecture seule",
        "confirm_written": "Confirmation dans l’interface",
        "confirm_voice": "Confirmation orale",
        "direct": "Enregistrement direct contrôlé",
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Luma", systemImage: "waveform.circle.fill")
                        .font(.title2.weight(.bold)).foregroundStyle(store.theme.accent)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    if !parentReadOnly {
                        Picker("Écritures", selection: $writePolicy) {
                            ForEach(policyLabels.keys.sorted(), id: \.self) { key in Text(policyLabels[key]!).tag(key) }
                        }
                        Picker("Initiative", selection: $initiative) {
                            Text("Guidée").tag("guided")
                            Text("Équilibrée").tag("balanced")
                            Text("Étendue").tag("autonomous")
                        }
                        if let parentQuota { parentQuotaPicker(parentQuota) }
                        Divider()
                        Button("Discussions précédentes") { Task { await refreshConversations(); showConversations = true } }
                        Button("Afficher le dernier message") { showLastMessage() }
                    }
                    Button(speech.muted ? "Rétablir la voix" : "Couper la voix") { toggleMute() }
                    if !parentReadOnly { Button("Effacer la conversation", role: .destructive) { Task { await reset() } } }
                } label: { Label(parentReadOnly ? "Voix" : "Autorisations", systemImage: parentReadOnly ? "waveform" : "pencil.and.outline") }
                .onChange(of: writePolicy) { _, value in if !parentReadOnly { Task { try? await store.api.workspacePrefPut(setting: "luma.write.policy", value: value) } } }
                .onChange(of: initiative) { _, value in if !parentReadOnly { Task { try? await store.api.workspacePrefPut(setting: "luma.initiative", value: value) } } }
            }
            .padding(.horizontal, 22).padding(.vertical, 16)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if lines.isEmpty {
                            Text("Demande à Luma de retrouver une information, d’expliquer les champs d’une tâche ou de préparer une action.")
                                .font(.title3.weight(.medium)).foregroundStyle(.secondary)
                                .frame(maxWidth: 620, alignment: .leading).padding(.vertical, 70)
                        }
                        ForEach(lines) { line in
                            HStack {
                                if line.role == "assistant" { Spacer(minLength: 80) }
                                Text(line.text).textSelection(.enabled)
                                    .padding(.horizontal, 14).padding(.vertical, 11)
                                    .background(line.role == "assistant" ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(store.theme.accent.opacity(0.18)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                if line.role == "user" { Spacer(minLength: 80) }
                            }
                            .id(line.id)
                        }
                        if let pending { pendingCard(pending) }
                        if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    }
                    .frame(maxWidth: 760).padding(.horizontal, 24).padding(.vertical, 12)
                }
                .onChange(of: lines.count) { _, _ in if let id = lines.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } }
            }

            HStack(spacing: 10) {
                TextField("Écris à Luma…", text: $draft, axis: .vertical)
                    .lineLimit(1...4).textFieldStyle(.plain).padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button { Task { await send() } } label: { Image(systemName: busy ? "hourglass" : "arrow.up.circle.fill").font(.title2) }
                    .buttonStyle(.plain).disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .frame(maxWidth: 760).padding(16)
            Text(parentReadOnly ? "Lecture seule · Cette discussion n’est pas enregistrée et s’efface en quittant Luma." : "Lecture complète des espaces de données, écritures contrôlées et confirmation selon le mode choisi.")
                .font(.caption2).foregroundStyle(.tertiary).padding(.bottom, 8)
        }
        .background { store.theme.backgroundView() }
        .task {
            speech.requestSpeechAudio = { text in try await store.api.lumaSpeech(text) }
            await load()
            if !parentReadOnly { parentQuota = try? await store.api.lumaParentQuota() }
            // Saved once on the device: the first sentence then starts at once.
            if !speech.muted { await store.api.preloadLumaPhrases(parent: parentReadOnly) }
        }
        .sheet(isPresented: $showConversations) { conversationSheet }
    }

    private func parentQuotaPicker(_ quota: LumaParentQuota) -> some View {
        let daily: [Int?] = [nil, 0, 5, 10, 20, 50]
        let weekly: [Int?] = [20, 50, 100]
        var options: [LumaParentQuota] = daily.map { LumaParentQuota(limit: $0, period: "day", used: 0) }
        options += weekly.map { LumaParentQuota(limit: $0, period: "week", used: 0) }
        // A value chosen on the website stays visible in the list.
        if !options.contains(where: { quotaKey($0) == quotaKey(quota) }) { options.append(quota) }
        let choices = options
        return Picker("Luma pour les parents", selection: Binding(
            get: { quotaKey(quota) },
            set: { key in
                guard let choice = choices.first(where: { quotaKey($0) == key }) else { return }
                Task {
                    do { try await store.api.lumaParentQuotaPut(choice) }
                    catch { self.error = "Le réglage des parents n’a pas été enregistré. Réessaie." }
                    parentQuota = (try? await store.api.lumaParentQuota()) ?? parentQuota
                }
            }
        )) {
            ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                Text(quotaLabel(choice)).tag(quotaKey(choice))
            }
        }
    }

    private func quotaKey(_ quota: LumaParentQuota) -> String {
        guard let limit = quota.limit else { return "none" }
        return limit == 0 ? "off" : "\(limit).\(quota.period)"
    }

    private func quotaLabel(_ quota: LumaParentQuota) -> String {
        guard let limit = quota.limit else { return "Sans limite" }
        if limit == 0 { return "Désactivée" }
        return "\(limit) question\(limit == 1 ? "" : "s") par \(quota.period == "week" ? "semaine" : "jour")"
    }

    @ViewBuilder private func pendingCard(_ item: MacLumaPending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Vérification terminée", systemImage: "checkmark.shield.fill").font(.caption.weight(.bold)).foregroundStyle(store.theme.accent)
            Text(item.summary).font(.subheadline.weight(.semibold))
            ForEach(item.changes.keys.sorted(), id: \.self) { key in Text("\(key.replacingOccurrences(of: "_", with: " ")) : \(String(describing: item.changes[key] ?? "—"))").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("Annuler") { Task { await confirm(item, yes: false) } }.buttonStyle(.bordered)
                Button("Confirmer") { Task { await confirm(item, yes: true) } }.buttonStyle(.borderedProminent)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func toggleMute() {
        speech.muted.toggle()
        if speech.muted { speech.stop() }
        guard !parentReadOnly else { return }
        let value = speech.muted
        Task { try? await store.api.workspacePrefPut(setting: "luma.voice.muted", value: value) }
    }

    /// Dates ISO avec ou sans millisecondes, ou format SQLite en UTC.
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

    private func load() async {
        if parentReadOnly { writePolicy = "read_only"; status = "Lecture seule · Discussion éphémère"; return }
        if let prefs = try? await store.api.workspacePrefs() {
            if let row = prefs["luma.voice.muted"] as? [String: Any], let value = row["value"] as? Bool { speech.muted = value }
            if let row = prefs["luma.write.policy"] as? [String: Any], let value = row["value"] as? String, policyLabels[value] != nil { writePolicy = value }
            if let row = prefs["luma.initiative"] as? [String: Any], let value = row["value"] as? String, ["guided", "balanced", "autonomous"].contains(value) { initiative = value }
        }
        do {
            conversations = try await store.api.lumaConversations().prefix(10).map { $0 }
            if let latest = conversations.first,
               let date = Self.parseServerDate(latest["lastMessageAt"] as? String ?? ""),
               Date().timeIntervalSince(date) >= 0, Date().timeIntervalSince(date) <= 5 * 60 * 60,
               let id = latest["id"] as? String { await openConversation(id) }
            else if conversations.isEmpty, let history = try? await store.api.lumaHistory() {
                lines = history.compactMap { row in
                    guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
                    return MacLumaLine(role: role, text: text)
                }
            }
        } catch { self.error = error.localizedDescription }
    }

    private var conversationSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Discussions Luma").font(.title2.weight(.bold)); Spacer(); Button("Fermer") { showConversations = false } }
            Button { conversationId = nil; conversationName = "Luma"; lines.removeAll(); showConversations = false } label: { Label("Nouvelle discussion", systemImage: "plus.circle.fill") }
            List {
                ForEach(Array(conversations.prefix(10).enumerated()), id: \.offset) { _, item in
                    Button { Task { await openConversation(item["id"] as? String ?? "") } } label: {
                        VStack(alignment: .leading, spacing: 3) { Text(item["name"] as? String ?? "Luma").fontWeight(.semibold); Text(item["lastMessageAt"] as? String ?? "").font(.caption).foregroundStyle(.secondary) }
                    }.buttonStyle(.plain)
                }
            }
            if conversations.isEmpty { Text("Aucune discussion enregistrée.").foregroundStyle(.secondary) }
        }.padding(24).frame(minWidth: 420, minHeight: 360)
    }

    private func refreshConversations() async { conversations = (try? await store.api.lumaConversations().prefix(10).map { $0 }) ?? [] }

    private func openConversation(_ id: String) async {
        guard !id.isEmpty, let result = try? await store.api.lumaConversation(id) else { return }
        conversationId = result["conversation_id"] as? String ?? id
        conversationName = conversations.first { $0["id"] as? String == id }?["name"] as? String ?? "Luma"
        lines = (result["messages"] as? [[String: Any]] ?? []).compactMap { row in
            guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
            return MacLumaLine(role: role, text: text)
        }
        showConversations = false
    }

    private func showLastMessage() {
        if let message = lines.last(where: { $0.role == "assistant" })?.text {
            status = message; speech.speak(message); return
        }
        Task {
            await refreshConversations()
            guard let id = conversations.first?["id"] as? String else { error = "Aucun message de Luma n’est encore disponible."; return }
            await openConversation(id)
            if let message = lines.last(where: { $0.role == "assistant" })?.text { status = message; speech.speak(message) }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        let recent: [[String: String]] = parentReadOnly ? [] : lines.suffix(8).map { ["role": $0.role, "text": String($0.text.prefix(600))] }
        draft = ""; lines.append(MacLumaLine(role: "user", text: text)); busy = true; status = "Luma réfléchit…"; error = nil
        defer {
            busy = false
            if pending?.confirmationMode == "direct", let item = pending { Task { await confirm(item, yes: true) } }
            else if pending == nil { status = "Prête quand tu veux" }
        }
        // First sentence, spoken while the request is already running.
        let announcement = LumaPhrases.announcement(for: text, parent: parentReadOnly)
        if !announcement.isEmpty { speech.speak(announcement, isAnnouncement: true) }
        let waiting = Task {
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
            guard busy, announcement.isEmpty else { return }
            speech.speak(LumaPhrases.waiting, isAnnouncement: true)
        }
        defer { waiting.cancel(); speech.dropPendingAnnouncements() }
        do {
            let result = try await store.api.lumaTurn(text, writePolicy: parentReadOnly ? "read_only" : writePolicy, initiative: initiative, conversationId: parentReadOnly ? nil : conversationId, conversationName: parentReadOnly ? nil : conversationName, recent: recent)
            if !parentReadOnly {
                conversationId = result["conversation_id"] as? String ?? conversationId
                conversationName = result["conversation_name"] as? String ?? conversationName
            }
            waiting.cancel()
            speech.dropPendingAnnouncements()
            let reply = J.str(result, "text")
            if result["show"] as? Bool != false, !reply.isEmpty { lines.append(MacLumaLine(role: "assistant", text: reply)) }
            if result["show"] as? Bool != false, !reply.isEmpty { speech.speak(reply) }
            if let raw = result["pending"] as? [String: Any], let id = raw["id"] as? String { pending = MacLumaPending(id: id, summary: raw["summary"] as? String ?? "Confirmer l’action", changes: raw["changes"] as? [String: Any] ?? [:], confirmationMode: raw["confirmation_mode"] as? String ?? "confirm_written"); status = pending?.confirmationMode == "direct" ? "Enregistrement…" : "Confirmation requise" }
        } catch { self.error = error.localizedDescription; status = "Luma est prête" }
    }

    private func confirm(_ item: MacLumaPending, yes: Bool) async {
        guard !busy else { return }
        busy = true
        do { _ = try await store.api.lumaConfirm(item.id, confirm: yes); pending = nil; lines.append(MacLumaLine(role: "assistant", text: yes ? "C’est fait." : "D’accord, je n’ai rien changé.")) }
        catch { self.error = error.localizedDescription }
        busy = false; status = "Prête quand tu veux"
    }

    private func reset() async {
        if parentReadOnly { conversationId = nil; conversationName = "Luma"; lines.removeAll(); pending = nil; error = nil; return }
        do { try await store.api.lumaReset(conversationId: conversationId) }
        catch { self.error = error.localizedDescription; return }
        conversationId = nil; conversationName = "Luma"; lines.removeAll(); pending = nil; error = nil
    }
}
