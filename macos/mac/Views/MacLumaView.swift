import SwiftUI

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
    @State private var lines: [MacLumaLine] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var status = "Prête quand tu veux"
    @State private var error: String?
    @State private var pending: MacLumaPending?
    @State private var writePolicy = "confirm_written"
    @State private var initiative = "balanced"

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
                    Picker("Écritures", selection: $writePolicy) {
                        ForEach(policyLabels.keys.sorted(), id: \.self) { key in Text(policyLabels[key]!).tag(key) }
                    }
                    Picker("Initiative", selection: $initiative) {
                        Text("Guidée").tag("guided")
                        Text("Équilibrée").tag("balanced")
                        Text("Étendue").tag("autonomous")
                    }
                    Divider()
                    Button("Effacer la conversation", role: .destructive) { Task { await reset() } }
                } label: { Label("Autorisations", systemImage: "pencil.and.outline") }
                .onChange(of: writePolicy) { _, value in Task { try? await store.api.workspacePrefPut(setting: "luma.write.policy", value: value) } }
                .onChange(of: initiative) { _, value in Task { try? await store.api.workspacePrefPut(setting: "luma.initiative", value: value) } }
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
            Text("Lecture complète des espaces de données, écritures contrôlées et confirmation selon le mode choisi.")
                .font(.caption2).foregroundStyle(.tertiary).padding(.bottom, 8)
        }
        .background { store.theme.backgroundView() }
        .task { await load() }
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

    private func load() async {
        if let prefs = try? await store.api.workspacePrefs() {
            if let row = prefs["luma.write.policy"] as? [String: Any], let value = row["value"] as? String, policyLabels[value] != nil { writePolicy = value }
            if let row = prefs["luma.initiative"] as? [String: Any], let value = row["value"] as? String, ["guided", "balanced", "autonomous"].contains(value) { initiative = value }
        }
        if let history = try? await store.api.lumaHistory() {
            lines = history.compactMap { row in
                guard row["show"] as? Bool != false, let role = row["role"] as? String, let text = row["text"] as? String else { return nil }
                return MacLumaLine(role: role, text: text)
            }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        draft = ""; lines.append(MacLumaLine(role: "user", text: text)); busy = true; status = "Luma réfléchit…"; error = nil
        defer {
            busy = false
            if pending?.confirmationMode == "direct", let item = pending { Task { await confirm(item, yes: true) } }
            else if pending == nil { status = "Prête quand tu veux" }
        }
        do {
            let result = try await store.api.lumaTurn(text, writePolicy: writePolicy, initiative: initiative)
            for event in J.array(result["events"]) { if let message = event["text"] as? String { status = message } }
            let reply = J.str(result, "text")
            if result["show"] as? Bool != false, !reply.isEmpty { lines.append(MacLumaLine(role: "assistant", text: reply)) }
            if let raw = result["pending"] as? [String: Any], let id = raw["id"] as? String { pending = MacLumaPending(id: id, summary: raw["summary"] as? String ?? "Confirmer l’action", changes: raw["changes"] as? [String: Any] ?? [:], confirmationMode: raw["confirmation_mode"] as? String ?? "confirm_written"); status = pending?.confirmationMode == "direct" ? "Enregistrement…" : "Confirmation requise" }
        } catch { error = error.localizedDescription; status = "Luma est prête" }
    }

    private func confirm(_ item: MacLumaPending, yes: Bool) async {
        guard !busy else { return }
        busy = true
        do { _ = try await store.api.lumaConfirm(item.id, confirm: yes); pending = nil; lines.append(MacLumaLine(role: "assistant", text: yes ? "C’est fait." : "D’accord, je n’ai rien changé.")) }
        catch { error = error.localizedDescription }
        busy = false; status = "Prête quand tu veux"
    }

    private func reset() async {
        try? await store.api.lumaReset(); lines.removeAll(); pending = nil; error = nil
    }
}
