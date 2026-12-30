import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Intelligence IA — mirrors account-pages/ai

struct AIChatModel: Identifiable {
    let id, name, brand, provider, nativeId, limits: String
}

struct AIView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var categories: [String: Any] = [:]
    @State private var category = "basic"
    @State private var model = ""
    @State private var provider = ""
    @State private var quota = ""
    @State private var messages: [(role: String, text: String, at: Date)] = []
    @State private var input = ""
    @State private var sending = false
    @State private var conversationId: String?
    @State private var conversationName: String?
    @State private var error: String?
    @State private var sendTask: Task<Void, Never>?
    @State private var editingIndex: Int?
    @State private var editText = ""
    @State private var showPreferences = false
    @State private var showHistory = false
    @State private var showUsage = false
    @State private var history: [[String: Any]] = []
    @State private var historyOffset = 0
    @State private var historyHasMore = false
    @State private var historyLoading = false
    @State private var usage: [String: Any] = [:]
    @State private var usageLoading = false
    @AppStorage("ai.chat.style") private var chatStyle = "balanced"
    @AppStorage("ai.chat.detail") private var chatDetail = "balanced"
    @AppStorage("ai.chat.language") private var chatLanguage = "auto"
    @AppStorage("ai.chat.presentation") private var chatPresentation = "structured"
    @AppStorage("ai.chat.customInstructions") private var chatCustomInstructions = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !categories.isEmpty {
                    modelPicker
                        .padding(.horizontal)
                        .padding(.top, 8)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if messages.isEmpty {
                                welcomePanel
                                    .padding(.top, 34)
                            }
                            ForEach(messages.indices, id: \.self) { i in
                                bubble(i, messages[i])
                                    .id(i)
                            }
                            if sending {
                                HStack {
                                    ProgressView()
                                    Text("Réflexion…").font(.footnote).foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal)
                                .id("loading")
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .onChange(of: messages.count) { _, _ in
                        withAnimation { proxy.scrollTo(messages.count - 1, anchor: .bottom) }
                    }
                    .onChange(of: sending) { _, s in
                        if s { withAnimation { proxy.scrollTo("loading", anchor: .bottom) } }
                    }
                    .softTopScrollEdge()
                }

                if let error, !error.isEmpty {
                    Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal, 16)
                }
                // Input bar
                HStack(spacing: 8) {
                    TextField("Message…", text: $input, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlass()
                        .onSubmit { if canSend { sendTask = Task { await send() } } }
                    Button {
                        if sending { stop() } else { sendTask = Task { await send() } }
                    } label: {
                        Image(systemName: sending ? "stop.circle.fill" : "arrow.up.circle.fill")
                            .font(.title)
                            .foregroundStyle(sending ? Color.red : (canSend ? store.theme.accent : Color.secondary))
                    }
                    .disabled(!sending && !canSend)
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
                        .background { store.theme.backgroundView() }
            .navigationTitle(conversationName ?? "Nouvelle conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Nouvelle conversation", systemImage: "square.and.pencil", action: startNewConversation)
                        Button("Historique", systemImage: "clock.arrow.circlepath") { showHistory = true }
                        Button("Utilisation IA", systemImage: "chart.bar.xaxis") { showUsage = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Actions de conversation")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showPreferences = true } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityHint("Règle le style, le détail et la présentation des réponses")
                }
            }
            .sheet(isPresented: $showPreferences) {
                AIChatPreferencesSheet(style: $chatStyle, detail: $chatDetail,
                                       language: $chatLanguage, presentation: $chatPresentation,
                                       customInstructions: $chatCustomInstructions)
            }
            .sheet(isPresented: $showHistory) { historySheet }
            .sheet(isPresented: $showUsage) { usageSheet }
            .task { await loadCategories() }
        }
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && effectiveModel() != nil
    }

    private var modelPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Catégorie", selection: $category) {
                ForEach(categoryNames, id: \.self) { Text(label(for: $0)).tag($0) }
            }
            .pickerStyle(.menu)

            if let selected = selectedModel {
                let brands = models.reduce(into: [String]()) { list, item in
                    if !list.contains(item.brand) { list.append(item.brand) }
                }
                Picker("Fournisseur", selection: Binding(
                    get: { selected.brand }, set: { provider = $0; model = "" }
                )) {
                    ForEach(brands, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Modèle", selection: Binding(get: { selected.id }, set: { model = $0 })) {
                    ForEach(models.filter { $0.brand == selected.brand }) { item in
                        Text(item.name).tag(item.id)
                    }
                }
                .pickerStyle(.menu)
                if !selected.limits.isEmpty { Text(selected.limits).font(.caption.bold()) }
                Text(quota).font(.caption).foregroundStyle(.secondary)
                    .task(id: selected.id + String(sending)) {
                        guard !sending else { return }
                        quota = "Lecture des quotas…"
                        let result = try? await store.api.aiQuota(provider: selected.provider, model: selected.nativeId)
                        if !Task.isCancelled { quota = result ?? "Quotas indisponibles" }
                    }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var welcomePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Lumaris · Assistant IA", systemImage: "sparkles")
                .font(.caption.weight(.semibold)).foregroundStyle(store.theme.accent)
            Text("Qu’est-ce qu’on explore ?")
                .font(.title2.weight(.bold)).tracking(-0.4)
            Text("Pose une question, demande une explication ou prépare une méthode de travail.")
                .font(.subheadline).foregroundStyle(.secondary)
            VStack(spacing: 8) {
                suggestion("Explique-moi une notion pas à pas", icon: "lightbulb")
                suggestion("Aide-moi à réviser avec des exemples", icon: "graduationcap")
            }
            .padding(.top, 3)
        }
        .frame(maxWidth: 620, alignment: .leading)
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func suggestion(_ text: String, icon: String) -> some View {
        Button {
            input = text
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(store.theme.accent)
                Text(text).font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var categoryNames: [String] {
        let cats = J.dict(categories["categorizedModels"]) ?? [:]
        return cats.keys.filter { !J.array(cats[$0]).isEmpty }.sorted()
    }

    private var models: [AIChatModel] {
        J.array(J.dict(categories["categorizedModels"])?[category]).compactMap { row in
            let id = J.str(row, "id")
            guard !id.isEmpty else { return nil }
            return AIChatModel(id: id, name: J.str(row, "name"), brand: J.str(row, "brand"),
                             provider: J.optStr(row, "provider") ?? "workers",
                             nativeId: J.optStr(row, "nativeId") ?? id, limits: J.str(row, "limitSummary"))
        }
    }

    private var selectedModel: AIChatModel? {
        let items = models
        return items.first { $0.id == model } ?? items.first { $0.brand == provider } ?? items.first
    }

    private func label(for category: String) -> String {
        ["ai": "IA", "search-web": "Recherche web", "reasoning": "Raisonnement",
         "reasonning": "Raisonnement", "search_web": "Recherche web", "pictures": "Images", "basic": "Standard"][category] ?? category
    }

    private func effectiveModel() -> String? { selectedModel?.id }

    private var chatPreferences: [String: Any] {
        ["style": chatStyle, "detail": chatDetail, "language": chatLanguage,
         "presentation": chatPresentation, "customInstructions": String(chatCustomInstructions.prefix(1600))]
    }

    private func loadCategories() async {
        categories = (try? await store.api.aiCategories()) ?? [:]
        category = categoryNames.first ?? "basic"
    }

    private func startNewConversation() {
        sendTask?.cancel()
        conversationId = nil
        conversationName = nil
        messages.removeAll()
        error = nil
        input = ""
        editingIndex = nil
    }

    private func loadConversation(_ id: String, title: String) async {
        do {
            let rows = try await store.api.aiConversation(id, offset: 0, limit: 100)
            let loaded = rows.compactMap { row -> (role: String, text: String, at: Date)? in
                let role = J.str(row, "role")
                guard role == "user" || role == "assistant" else { return nil }
                let text = J.optStr(row, "content") ?? J.optStr(row, "text") ?? J.optStr(row, "message") ?? ""
                guard !text.isEmpty else { return nil }
                let rawDate = J.optStr(row, "timestamp") ?? J.optStr(row, "created_at") ?? ""
                let at = ISO8601DateFormatter().date(from: rawDate) ?? Date()
                return (role, text, at)
            }
            conversationId = id
            conversationName = title
            messages = loaded
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func loadHistory(reset: Bool) async {
        guard !historyLoading else { return }
        historyLoading = true
        defer { historyLoading = false }
        if reset { history.removeAll(); historyOffset = 0 }
        do {
            let page = try await store.api.aiConversations(offset: historyOffset, limit: 100)
            history += page
            historyOffset += page.count
            historyHasMore = page.count == 100
        } catch { self.error = error.localizedDescription }
    }

    private func deleteConversation(_ id: String) async {
        do {
            try await store.api.aiConversationDelete(id)
            history.removeAll { J.str($0, "id") == id || J.str($0, "conversationId") == id }
            if conversationId == id { startNewConversation() }
        } catch { self.error = error.localizedDescription }
    }

    private var historySheet: some View {
        NavigationStack {
            List {
                if history.isEmpty && !historyLoading {
                    ContentUnavailableView("Aucune conversation", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Tes échanges apparaîtront ici."))
                }
                ForEach(Array(history.enumerated()), id: \.offset) { entry in
                    let row = entry.element
                    let id = J.str(row, "id").isEmpty ? J.str(row, "conversationId") : J.str(row, "id")
                    let title = J.str(row, "name").isEmpty ? "Conversation sans titre" : J.str(row, "name")
                    HStack(spacing: 8) {
                        Button {
                            showHistory = false
                            Task { await loadConversation(id, title: title) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(conversationDate(row)).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) { Task { await deleteConversation(id) } } label: {
                            Image(systemName: "trash").font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Supprimer \(title)")
                    }
                }
                if historyLoading { HStack { Spacer(); ProgressView(); Spacer() } }
                if historyHasMore {
                    Button("Afficher les conversations précédentes") { Task { await loadHistory(reset: false) } }
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Historique")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé") { showHistory = false } } }
            .task { await loadHistory(reset: true) }
        }
    }

    private var usageSheet: some View {
        NavigationStack {
            List {
                if usageLoading {
                    HStack { Spacer(); ProgressView("Chargement de l’utilisation…"); Spacer() }
                } else {
                    let daily = J.dict(usage["daily"]) ?? [:]
                    let usedModels = J.array(usage["models"]).filter { numericValue($0["consumption"]) > 0 }
                    Section("Aujourd’hui") {
                        LabeledContent("Tokens utilisés", value: formattedCount(daily["used"]))
                        LabeledContent("Modèles sollicités", value: String(usedModels.count))
                    }
                    Section("Consommation par modèle") {
                        if usedModels.isEmpty { Text("Aucun modèle utilisé aujourd’hui.").foregroundStyle(.secondary) }
                        ForEach(Array(usedModels.enumerated()), id: \.offset) { entry in
                            let row = entry.element
                            HStack {
                                Text(J.str(row, "name").isEmpty ? "Modèle IA" : J.str(row, "name"))
                                Spacer()
                                Text("\(formattedCount(row["consumption"])) tokens").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        Text("Les quotas du fournisseur sont affichés dans le choix du modèle. Cette page présente les tokens comptabilisés par la passerelle IA.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Utilisation IA")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé") { showUsage = false } } }
            .task {
                usageLoading = true
                usage = (try? await store.api.aiUsage()) ?? [:]
                usageLoading = false
            }
        }
    }

    private func conversationDate(_ row: [String: Any]) -> String {
        let value = J.optStr(row, "lastPromptDate") ?? J.optStr(row, "updatedAt") ?? J.optStr(row, "createdAt") ?? ""
        guard let date = ISO8601DateFormatter().date(from: value) else { return "Date inconnue" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func numericValue(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) ?? 0 }
        return 0
    }

    private func formattedCount(_ value: Any?) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "fr_FR")
        return formatter.string(from: NSNumber(value: numericValue(value))) ?? "0"
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending, effectiveModel() != nil else { return }
        input = ""
        sending = true
        error = nil
        if conversationName == nil {
            conversationName = String(text.prefix(42)) + (text.count > 42 ? "…" : "")
        }
        messages.append(("user", text, Date()))
        do {
            let backendCategory = ["ai": "basic", "search-web": "search_web",
                                   "reasoning": "reasonning", "pictures": "pictures"][category] ?? category
            let reply = try await store.api.aiChat(prompt: text, model: effectiveModel(),
                                                   category: backendCategory,
                                                   conversationId: conversationId,
                                                   conversationName: conversationName,
                                                   preferences: chatPreferences)
            if let cid = reply.conversationId { conversationId = cid }
            messages.append(("assistant", reply.text.isEmpty ? "(réponse vide)" : reply.text, Date()))
        } catch {
            if Task.isCancelled {
                // Stop demandé : tronque l'échange côté serveur et retire
                // le message optimiste, comme sur le site.
                if let lastUser = messages.lastIndex(where: { $0.role == "user" }) {
                    if let cid = conversationId {
                        _ = try? await store.api.aiTruncateConversation(cid, role: "user", content: messages[lastUser].text)
                    }
                    messages.remove(at: lastUser)
                }
                input = text
                messages.append(("assistant", "Interrompu.", Date()))
            } else {
                self.error = error.localizedDescription
                messages.append(("assistant", "⚠️ \(error.localizedDescription)", Date()))
            }
        }
        sending = false
        sendTask = nil
    }

    private func stop() {
        sendTask?.cancel()
    }

    // MARK: - Édition

    private func startEdit(_ i: Int) {
        guard !sending, messages.indices.contains(i), messages[i].role == "user" else { return }
        editingIndex = i
        editText = messages[i].text
    }

    private func cancelEdit() { editingIndex = nil }

    private func saveEdit(_ i: Int) async {
        let newText = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        editingIndex = nil
        guard !newText.isEmpty, messages.indices.contains(i), messages[i].role == "user" else { return }
        let original = messages[i].text
        guard newText != original else { return }
        if let cid = conversationId {
            _ = try? await store.api.aiTruncateConversation(cid, role: "user", content: original)
        }
        messages.removeSubrange(i...)
        input = newText
        sendTask = Task { await send() }
    }

    @ViewBuilder
    private func bubble(_ i: Int, _ m: (role: String, text: String, at: Date)) -> some View {
        if editingIndex == i {
            editBubble(i)
        } else {
            HStack {
                if m.role == "user" { Spacer(minLength: 40) }
                VStack(alignment: m.role == "user" ? .trailing : .leading, spacing: 5) {
                    Group {
                        if m.role == "assistant" {
                            if let image = generatedAIImage(m.text) {
                                image.resizable().scaledToFit().frame(maxWidth: 620, maxHeight: 520)
                                    .accessibilityLabel("Image générée par l’assistant")
                            } else {
                                AIMessageBody(text: m.text)
                            }
                        } else {
                            Text(m.text).textSelection(.enabled)
                        }
                    }
                    .font(.subheadline)
                    .padding(12)
                    .background {
                        if m.role == "assistant" {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial)
                        } else {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(store.theme.accent)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(m.role == "assistant" ? 0.13 : 0.09), lineWidth: 1))
                    .foregroundStyle(m.role == "user" ? Color.black : Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contextMenu {
                        if m.role == "user" && !sending {
                            Button { startEdit(i) } label: { Label("Modifier et renvoyer", systemImage: "pencil") }
                        }
                        if m.role == "assistant" {
                            Button { AIClipboard.copy(m.text) } label: { Label("Copier la réponse", systemImage: "doc.on.doc") }
                        }
                    }
                    HStack(spacing: 8) {
                        if m.role == "assistant" && !m.text.hasPrefix("data:image/") { AICopyAction(text: m.text, title: "Copier la réponse") }
                        Text(m.at, format: .dateTime.hour().minute())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                }
                if m.role != "user" { Spacer(minLength: 40) }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func editBubble(_ i: Int) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $editText)
                .font(.subheadline)
                .frame(minHeight: 60)
                .padding(8)
                .background(Color(.secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 12) {
                Button("Annuler") { cancelEdit() }
                    .font(.subheadline)
                Button("Envoyer") { Task { await saveEdit(i) } }
                    .font(.subheadline.bold())
                    .disabled(editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal)
    }
}

private struct AIMessageSegment: Identifiable {
    let id: Int
    let kind: String?
    let text: String
}

private func generatedAIImage(_ text: String) -> Image? {
    guard text.hasPrefix("data:image/"), let comma = text.firstIndex(of: ",") else { return nil }
    let payload = String(text[text.index(after: comma)...])
    guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else { return nil }
    #if os(iOS)
    guard let image = UIImage(data: data) else { return nil }
    return Image(uiImage: image)
    #elseif os(macOS)
    guard let image = NSImage(data: data) else { return nil }
    return Image(nsImage: image)
    #else
    return nil
    #endif
}

struct AIMessageBody: View {
    let text: String
    private var segments: [AIMessageSegment] { aiMessageSegments(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(segments) { segment in
                if let kind = segment.kind {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(aiBoxTitle(kind))
                                .font(.caption2.weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            if kind == "copier" || kind == "copy" || kind == "acopier" || kind == "copyable" {
                                AICopyAction(text: segment.text, title: "Copier ce bloc")
                            }
                        }
                        MarkdownText(text: segment.text, accent: .accentColor, font: .callout)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    MarkdownText(text: segment.text, accent: .accentColor, font: .callout)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private func aiMessageSegments(_ source: String) -> [AIMessageSegment] {
    let supported = Set(["copier", "copy", "acopier", "copyable", "note", "important", "attention", "piege", "exemple", "methode", "formule", "synthetise", "question", "definition", "astuce", "rappel"])
    var result: [AIMessageSegment] = []
    var plain: [String] = []
    var activeKind: String?
    var block: [String] = []
    var nextId = 0
    func flushPlain() {
        let value = plain.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { result.append(AIMessageSegment(id: nextId, kind: nil, text: value)); nextId += 1 }
        plain.removeAll(keepingCapacity: true)
    }
    for line in source.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if activeKind == nil, trimmed.hasPrefix(":::"), supported.contains(String(trimmed.dropFirst(3)).lowercased()) {
            flushPlain()
            activeKind = String(trimmed.dropFirst(3)).lowercased()
            block.removeAll(keepingCapacity: true)
        } else if activeKind != nil, trimmed == ":::" {
            let value = block.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { result.append(AIMessageSegment(id: nextId, kind: activeKind, text: value)); nextId += 1 }
            activeKind = nil
            block.removeAll(keepingCapacity: true)
        } else if activeKind != nil {
            block.append(line)
        } else {
            plain.append(line)
        }
    }
    if let activeKind {
        let value = block.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { result.append(AIMessageSegment(id: nextId, kind: activeKind, text: value)); nextId += 1 }
    } else {
        flushPlain()
    }
    return result
}

private func aiBoxTitle(_ kind: String) -> String {
    ["copier": "Bloc à copier", "copy": "Bloc à copier", "acopier": "Bloc à copier", "copyable": "Bloc à copier",
     "note": "À retenir", "important": "Important", "attention": "Attention",
     "piege": "Piège", "exemple": "Exemple", "methode": "Méthode",
     "formule": "Formule", "synthetise": "Synthèse", "question": "Question",
     "definition": "Définition", "astuce": "Astuce", "rappel": "Rappel"][kind] ?? "À retenir"
}

struct AICopyAction: View {
    let text: String
    let title: String
    @State private var copied = false

    var body: some View {
        Button {
            AIClipboard.copy(text)
            copied = true
            Task {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                copied = false
            }
        } label: {
            Label(copied ? "Copié" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.caption)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(copied ? "Copié dans le presse-papiers" : title)
    }
}

private enum AIClipboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

struct AIChatPreferencesSheet: View {
    @Binding var style: String
    @Binding var detail: String
    @Binding var language: String
    @Binding var presentation: String
    @Binding var customInstructions: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Approche") {
                    Picker("Style", selection: $style) {
                        Text("Adaptée à la question").tag("balanced")
                        Text("Pédagogique").tag("tutor")
                        Text("Pas à pas").tag("step_by_step")
                        Text("Synthétique").tag("concise")
                        Text("Rigoureuse").tag("rigorous")
                    }
                    Picker("Niveau de détail", selection: $detail) {
                        Text("Équilibré").tag("balanced")
                        Text("Court").tag("short")
                        Text("Développé").tag("detailed")
                    }
                }
                Section("Présentation") {
                    Picker("Langue", selection: $language) {
                        Text("Suivre mon message").tag("auto")
                        Text("Français").tag("fr")
                        Text("English").tag("en")
                    }
                    Picker("Format", selection: $presentation) {
                        Text("Structuré · format Lumaris").tag("structured")
                        Text("Épuré").tag("simple")
                    }
                }
                Section("Consignes personnelles") {
                    TextEditor(text: $customInstructions)
                        .frame(minHeight: 90)
                    Text("Ces préférences sont ajoutées à chaque nouvelle réponse. Limite de 1 600 caractères.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Préférences IA")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button("Réinitialiser") {
                        style = "balanced"
                        detail = "balanced"
                        language = "auto"
                        presentation = "structured"
                        customInstructions = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }
}
