import SwiftUI

// MARK: - Intelligence IA — mirrors account-pages/ai

struct AIView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var categories: [String: Any] = [:]
    @State private var category = "basic"
    @State private var model = ""
    @State private var provider = ""
    @State private var quota = ""
    @State private var messages: [(role: String, text: String)] = []
    @State private var input = ""
    @State private var sending = false
    @State private var conversationId: String?
    @State private var error: String?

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
                                ContentUnavailableView(
                                    "Intelligence IA",
                                    systemImage: "sparkles",
                                    description: Text("Pose une question — le modèle choisi te répond.")
                                )
                                .padding(.top, 60)
                            }
                            ForEach(messages.indices, id: \.self) { i in
                                bubble(messages[i])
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

                // Input bar
                HStack(spacing: 8) {
                    TextField("Message…", text: $input, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlass()
                    Button { Task { await send() } } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title)
                            .foregroundStyle(canSend ? store.theme.accent : Color.secondary)
                    }
                    .disabled(!canSend)
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
                        .background { store.theme.backgroundView() }
            .navigationTitle("Intelligence IA")
            .task { await loadCategories() }
        }
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && effectiveModel() != nil
    }

    private var modelPicker: some View {
        VStack(spacing: 8) {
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
    }

    private struct ChatModel: Identifiable {
        let id, name, brand, provider, nativeId, limits: String
    }

    private var categoryNames: [String] {
        let cats = J.dict(categories["categorizedModels"]) ?? [:]
        return cats.keys.filter { !J.array(cats[$0]).isEmpty }.sorted()
    }

    private var models: [ChatModel] {
        J.array(J.dict(categories["categorizedModels"])?[category]).compactMap { row in
            let id = J.str(row, "id")
            guard !id.isEmpty else { return nil }
            return ChatModel(id: id, name: J.str(row, "name"), brand: J.str(row, "brand"),
                             provider: J.optStr(row, "provider") ?? "workers",
                             nativeId: J.optStr(row, "nativeId") ?? id, limits: J.str(row, "limitSummary"))
        }
    }

    private var selectedModel: ChatModel? {
        let items = models
        return items.first { $0.id == model } ?? items.first { $0.brand == provider } ?? items.first
    }

    private func label(for category: String) -> String {
        ["ai": "IA", "search-web": "Recherche web", "reasoning": "Raisonnement",
         "reasonning": "Raisonnement", "search_web": "Recherche web", "pictures": "Images", "basic": "Standard"][category] ?? category
    }

    private func effectiveModel() -> String? { selectedModel?.id }

    private func loadCategories() async {
        categories = (try? await store.api.aiCategories()) ?? [:]
        category = categoryNames.first ?? "basic"
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending, effectiveModel() != nil else { return }
        input = ""
        sending = true
        error = nil
        messages.append(("user", text))
        do {
            let backendCategory = ["ai": "basic", "search-web": "search_web",
                                   "reasoning": "reasonning", "pictures": "pictures"][category] ?? category
            let reply = try await store.api.aiChat(prompt: text, model: effectiveModel(),
                                                   category: backendCategory,
                                                   conversationId: conversationId)
            if let cid = reply.conversationId { conversationId = cid }
            messages.append(("assistant", reply.text.isEmpty ? "(réponse vide)" : reply.text))
        } catch {
            self.error = error.localizedDescription
            messages.append(("assistant", "⚠️ \(error.localizedDescription)"))
        }
        sending = false
    }

    @ViewBuilder
    private func bubble(_ m: (role: String, text: String)) -> some View {
        HStack {
            if m.role == "user" { Spacer(minLength: 40) }
            Text(m.text)
                .font(.subheadline)
                .textSelection(.enabled)
                .padding(12)
                .background(m.role == "user" ? store.theme.accent : Color(.secondarySystemFill))
                .foregroundStyle(m.role == "user" ? Color.black : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if m.role != "user" { Spacer(minLength: 40) }
        }
        .padding(.horizontal)
    }
}
