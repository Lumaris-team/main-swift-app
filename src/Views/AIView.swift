import SwiftUI

// MARK: - Intelligence IA — mirrors account-pages/ai

struct AIView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var categories: [String: Any] = [:]
    @State private var category = "ai"
    @State private var model = ""
    @State private var messages: [(role: String, text: String)] = []
    @State private var input = ""
    @State private var sending = false
    @State private var conversationId: String?
    @State private var error: String?
    /// Distance de scroll vers le bas — pilote le flou du haut.
    @State private var scrollDistance: CGFloat = 0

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
                            ScrollOffsetProbe()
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
                }
                .trackScrollDistance($scrollDistance)
                .overlay(alignment: .top) { TopScrollFade(opacity: min(1, scrollDistance / 24)) }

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
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
    }

    private var modelPicker: some View {
        VStack(spacing: 8) {
            Picker("Catégorie", selection: $category) {
                ForEach(categoryNames, id: \.self) { Text(label(for: $0)).tag($0) }
            }
            .pickerStyle(.menu)

            if let models = modelsForCategory, !models.isEmpty {
                HStack(spacing: 4) {
                    ForEach(models, id: \.name) { m in
                        Button { model = m.id } label: {
                            Text(m.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(model == m.id || (model.isEmpty && m.id == models.first?.id)
                                                 ? store.theme.accent : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .liquidGlass()
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Data

    private var categoryNames: [String] {
        let cats = J.dict(categories["categorizedModels"]) ?? [:]
        return cats.keys.sorted()
    }

    private var modelsForCategory: [(name: String, id: String)]? {
        let arr = J.array(J.dict(categories["categorizedModels"])?[category])
        let list = arr.compactMap { row -> (String, String)? in
            let name = J.str(row, "name"); let id = J.str(row, "id")
            return name.isEmpty ? nil : (name, id.isEmpty ? name : id)
        }
        return list.isEmpty ? nil : list
    }

    private func label(for category: String) -> String {
        ["ai": "IA", "search-web": "Recherche web", "reasoning": "Raisonnement",
         "pictures": "Images", "basic": "Standard"][category] ?? category
    }

    private func effectiveModel() -> String? {
        if !model.isEmpty { return model }
        return modelsForCategory?.first?.id
    }

    private func loadCategories() async {
        categories = (try? await store.api.aiCategories()) ?? [:]
        if !categoryNames.isEmpty { category = categoryNames[0] }
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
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
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .padding(12)
                .background(m.role == "user" ? store.theme.accent : Color(.secondarySystemFill))
                .foregroundStyle(m.role == "user" ? Color.white : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if m.role != "user" { Spacer(minLength: 40) }
        }
        .padding(.horizontal)
    }
}
