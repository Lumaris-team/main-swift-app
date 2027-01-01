import SwiftUI

// MARK: - Préférences IA — mirrors account-pages/settings/ai-prefs.js
// Chaque contexte (lesson / revision / exercise / assistant / luma) stocke un plan
// ordonné de providers dans workspace_prefs « ai.<contexte> » :
//   { providers: [{provider, model, use_search, halt_on_error, enabled}] }
// Les catalogues de modèles viennent de /api/settings/ai-models?provider=…
// (catalogue live du compte — aucune liste codée en dur).

// MARK: Modèles

/// Un modèle du catalogue live. Les autres champs renvoyés sont ignorés.
struct AIModelOption: Decodable, Identifiable, Hashable {
    let id: String
    let label: String?
    let cost: String?
    let limitSummary: String?

    /// Libellé affiché : « Nom · coût ».
    var title: String {
        let name = (label?.isEmpty == false ? label : nil) ?? id
        guard let cost, !cost.isEmpty else { return name }
        return "\(name) · \(cost)"
    }
}

/// Réponse de /api/settings/ai-models : `models` peut être absent en cas d'erreur.
struct AIModelCatalog: Decodable {
    let models: [AIModelOption]?
}

struct AIProviderOption: Decodable, Identifiable {
    let providerID: String
    let name: String
    let enabled: Bool
    var id: String { providerID }
    enum CodingKeys: String, CodingKey {
        case providerID = "provider_id"
        case name, enabled
    }
}

struct AIProviderDirectory: Decodable {
    let providers: [AIProviderOption]?
}

/// Une entrée du plan d'un contexte. `id` est local à l'app (non sérialisé).
struct AIPlanEntry: Codable, Identifiable {
    var id = UUID()
    var provider: String
    var model: String
    var useSearch = false
    var haltOnError = false
    var enabled = true

    enum CodingKeys: String, CodingKey {
        case provider, model, enabled
        case useSearch = "use_search"
        case haltOnError = "halt_on_error"
    }
}

extension AIPlanEntry {
    /// Décodage tolérant : les drapeaux absents prennent leur valeur par défaut.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decode(String.self, forKey: .provider)
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        useSearch = try c.decodeIfPresent(Bool.self, forKey: .useSearch) ?? false
        haltOnError = try c.decodeIfPresent(Bool.self, forKey: .haltOnError) ?? false
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

/// Valeur stockée dans workspace_prefs « ai.<contexte> ».
struct AIPrefsPlan: Codable {
    var providers: [AIPlanEntry]
}

struct AIPrefsContext: Identifiable {
    let key: String
    let label: String
    let hint: String
    var id: String { key }
}

// MARK: Modèle d'état

@MainActor
@Observable
final class AIPrefsModel {
    static let maxPlanEntries = 24
    static let contexts: [AIPrefsContext] = [
        AIPrefsContext(key: "lesson", label: "Création de leçon",
                       hint: "Plans de cours, sections, édition, définitions"),
        AIPrefsContext(key: "revision", label: "Révision",
                       hint: "Flashcards, sessions learn, synthèses"),
        AIPrefsContext(key: "exercise", label: "Exercices & tests",
                       hint: "Activités, examens blancs, sessions exercice"),
        AIPrefsContext(key: "assistant", label: "Assistant",
                       hint: "Questions/réponses, assistant de chapitre"),
        AIPrefsContext(key: "luma", label: "Luma · assistant vocal",
                       hint: "Ordre des modèles et recherche IA pour la conversation vocale"),
        AIPrefsContext(key: "luma_guard", label: "Luma · vérification des actions",
                       hint: "Modèle indépendant qui contrôle les modifications avant confirmation"),
    ]

    static let defaultOrder = ["gemini", "groq", "workers"]
    static let fallbackProviderOrder = defaultOrder + ["openrouter", "openai", "anthropic"]
    static let providerLabels = ["gemini": "Gemini", "groq": "Groq", "workers": "Workers AI",
                                 "openrouter": "OpenRouter", "openai": "OpenAI · GPT", "anthropic": "Anthropic · Claude",
                                 "hackclub": "Hack Club AI"]

    private let api: APIClient

    /// Contexte affiché ; changer de contexte efface les messages.
    var contextKey = "lesson" {
        didSet { notice = nil; saveError = nil }
    }
    /// Plan enregistré ou modifié par contexte. Absent = défauts live.
    private(set) var plans: [String: [AIPlanEntry]] = [:]
    /// Contextes ayant un plan enregistré côté serveur.
    private(set) var savedKeys: Set<String> = []
    /// provider → modèles du catalogue live.
    private(set) var catalogs: [String: [AIModelOption]] = [:]
    private(set) var providerOrder: [String] = AIPrefsModel.fallbackProviderOrder
    private var providerNames: [String: String] = AIPrefsModel.providerLabels
    private(set) var isLoading = true
    private(set) var isSaving = false
    var loadError: String?
    var saveError: String?
    var notice: String?
    /// Incrémenté à chaque sauvegarde réussie (retour haptique).
    private(set) var savedTick = 0

    init(api: APIClient) {
        self.api = api
    }

    var currentContext: AIPrefsContext {
        Self.contexts.first { $0.key == contextKey } ?? Self.contexts[0]
    }

    var currentPlan: [AIPlanEntry] { plan(for: contextKey) }

    var isCustomized: Bool { savedKeys.contains(contextKey) }

    /// Providers encore absents du plan et disposant d'un catalogue.
    var addableProviders: [String] {
        guard currentPlan.count < Self.maxPlanEntries else { return [] }
        return providerOrder.filter { provider in
            let used = Set(currentPlan.filter { $0.provider == provider }.map(\.model))
            return (catalogs[provider] ?? []).contains { !used.contains($0.id) }
        }
    }

    func providerLabel(_ provider: String) -> String {
        providerNames[provider] ?? Self.providerLabels[provider] ?? provider
    }

    func models(for provider: String) -> [AIModelOption] {
        catalogs[provider] ?? []
    }

    func plan(for key: String) -> [AIPlanEntry] {
        plans[key] ?? []
    }

    /// Les nouveaux fournisseurs nécessitent un ajout explicite.
    private func defaultPlan(for context: String? = nil) -> [AIPlanEntry] {
        let order = (context ?? contextKey) == "luma_guard" ? ["workers"] : Self.defaultOrder
        return order.compactMap { p in
            let first = (context ?? contextKey) == "luma_guard"
                ? (catalogs[p]?.first { $0.id == "@cf/meta/llama-3.3-70b-instruct-fp8-fast" } ?? catalogs[p]?.first)
                : catalogs[p]?.first
            guard let first else { return nil }
            return AIPlanEntry(provider: p, model: first.id, useSearch: p == "gemini")
        }
    }

    // MARK: Édition (par id, donc sûre même si la liste change)

    func setValue<T>(_ path: WritableKeyPath<AIPlanEntry, T>, _ value: T, for id: UUID) {
        edit { plan in
            guard let i = plan.firstIndex(where: { $0.id == id }) else { return }
            plan[i][keyPath: path] = value
        }
    }

    func move(_ id: UUID, by offset: Int) {
        edit { plan in
            guard let i = plan.firstIndex(where: { $0.id == id }) else { return }
            let j = i + offset
            guard plan.indices.contains(j) else { return }
            plan.swapAt(i, j)
        }
    }

    func remove(_ id: UUID) {
        edit { plan in
            plan.removeAll { $0.id == id }
        }
    }

    func addProvider(_ provider: String) {
        edit { plan in
            guard plan.count < Self.maxPlanEntries else { return }
            let used = Set(plan.filter { $0.provider == provider }.map(\.model))
            guard let model = catalogs[provider]?.first(where: { !used.contains($0.id) }) else { return }
            plan.append(AIPlanEntry(provider: provider,
                                    model: model.id))
        }
    }

    func duplicate(_ id: UUID) {
        edit { plan in
            guard plan.count < Self.maxPlanEntries else { return }
            guard let entry = plan.first(where: { $0.id == id }) else { return }
            let used = Set(plan.filter { $0.provider == entry.provider }.map(\.model))
            guard let model = catalogs[entry.provider]?.first(where: { !used.contains($0.id) }) else { return }
            let copy = AIPlanEntry(provider: entry.provider, model: model.id,
                                   useSearch: entry.useSearch, haltOnError: entry.haltOnError,
                                   enabled: entry.enabled)
            guard let index = plan.firstIndex(where: { $0.id == id }) else { return }
            plan.insert(copy, at: index + 1)
        }
    }

    private func edit(_ mutate: (inout [AIPlanEntry]) -> Void) {
        var plan = plan(for: contextKey)
        mutate(&plan)
        plans[contextKey] = plan
        notice = nil
        saveError = nil
    }

    // MARK: Chargement / sauvegarde

    func load() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            async let prefs = api.workspacePrefs()
            await loadCatalogs()
            let stored = try await prefs
            for ctx in Self.contexts {
                let value = J.dict(stored["ai.\(ctx.key)"])?["value"]
                if let entries = Self.decodePlan(value), !entries.isEmpty {
                    plans[ctx.key] = entries
                    savedKeys.insert(ctx.key)
                } else {
                    // Conserver les UUID entre le rendu du sélecteur et sa première édition.
                    plans[ctx.key] = defaultPlan(for: ctx.key)
                    savedKeys.remove(ctx.key)
                }
            }
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Les catalogues sont chargés en parallèle ; un provider en panne
    /// n'empêche pas les autres.
    private func loadCatalogs() async {
        let api = self.api
        if let directory = try? await api.aiProviderDirectory(), !directory.isEmpty {
            providerOrder = directory.filter(\.enabled).map(\.providerID)
            providerNames = Dictionary(uniqueKeysWithValues: directory.map { ($0.providerID, $0.name) })
        }
        await withTaskGroup(of: (String, [AIModelOption]).self) { group in
            for p in providerOrder {
                group.addTask {
                    let models = (try? await api.aiModelCatalog(provider: p)) ?? []
                    return (p, models)
                }
            }
            for await (provider, models) in group {
                catalogs[provider] = models
            }
        }
    }

    func save() async {
        let key = contextKey
        let entries = plan(for: key)
        if entries.count > Self.maxPlanEntries {
            saveError = "La limite est de \(Self.maxPlanEntries) modèles par priorité"
            return
        }
        var selectedModels = Set<String>()
        if let duplicate = entries.first(where: { !selectedModels.insert("\($0.provider):\($0.model)").inserted }) {
            saveError = "Choisissez un modèle différent pour chaque ligne \(providerLabel(duplicate.provider))"
            return
        }
        // Refuse un modèle vide ou absent du catalogue live : il ne répondrait pas.
        if let bad = entries.first(where: { !isAvailable($0) }) {
            saveError = "Modèle indisponible pour \(providerLabel(bad.provider)) — choisissez-en un autre"
            return
        }
        isSaving = true
        defer { isSaving = false }
        saveError = nil
        notice = nil
        do {
            let data = try JSONEncoder().encode(AIPrefsPlan(providers: entries))
            let value = try JSONSerialization.jsonObject(with: data)
            try await api.workspacePrefPut(setting: "ai.\(key)", value: value)
            savedKeys.insert(key)
            notice = "Enregistré"
            savedTick += 1
        } catch {
            saveError = error.localizedDescription
        }
    }

    func reset() async {
        let key = contextKey
        isSaving = true
        defer { isSaving = false }
        saveError = nil
        notice = nil
        do {
            try await api.workspacePrefDelete(setting: "ai.\(key)")
            plans[key] = defaultPlan()
            savedKeys.remove(key)
            notice = "Réinitialisé aux défauts"
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func isAvailable(_ entry: AIPlanEntry) -> Bool {
        guard !entry.model.isEmpty else { return false }
        guard providerOrder.contains(entry.provider) else { return false }
        guard let cat = catalogs[entry.provider], !cat.isEmpty else { return true }
        return cat.contains { $0.id == entry.model }
    }

    private static func decodePlan(_ value: Any?) -> [AIPlanEntry]? {
        guard let dict = J.dict(value), JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return (try? JSONDecoder().decode(AIPrefsPlan.self, from: data))?.providers
    }
}

// MARK: - Vue

struct AIPrefsSheet: View {
    @ObservedObject var store: WorkspaceStore
    @State private var model: AIPrefsModel
    @Environment(\.dismiss) private var dismiss

    init(store: WorkspaceStore) {
        _store = ObservedObject(wrappedValue: store)
        _model = State(initialValue: AIPrefsModel(api: store.api))
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoading {
                    ProgressView("Chargement des préférences…")
                } else if let message = model.loadError {
                    ContentUnavailableView {
                        Label("Préférences indisponibles", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Réessayer") { Task { await model.load() } }
                            .buttonStyle(.bordered)
                    }
                } else {
                    planEditor
                }
            }
            .navigationTitle("Priorités IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .task { await model.load() }
        }
        .frostedSheet()
    }

    private var planEditor: some View {
        let plan = model.currentPlan
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Contexte", selection: Bindable(model).contextKey) {
                    ForEach(AIPrefsModel.contexts) { ctx in
                        Text(ctx.label).tag(ctx.key)
                    }
                }
                .pickerStyle(.segmented)

                Text(model.currentContext.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(Array(plan.enumerated()), id: \.element.id) { index, entry in
                    planRow(entry, position: index + 1, isFirst: index == 0, isLast: index == plan.count - 1)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
                .animation(.snappy, value: plan.map(\.id))

                if !model.addableProviders.isEmpty {
                    Menu("Ajouter un fournisseur", systemImage: "plus.circle") {
                        ForEach(model.addableProviders, id: \.self) { p in
                            Button(model.providerLabel(p)) {
                                withAnimation(.snappy) { model.addProvider(p) }
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }

                if let notice = model.notice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                if let error = model.saveError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(AppTheme.uiDanger)
                        .transition(.opacity)
                }

                HStack(spacing: 12) {
                    Button {
                        Task { await model.save() }
                    } label: {
                        Label(model.isSaving ? "Enregistrement…" : "Enregistrer", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(store.theme.accent)
                    .disabled(model.isSaving)
                    .sensoryFeedback(.success, trigger: model.savedTick)

                    Button("Réinitialiser") { Task { await model.reset() } }
                        .buttonStyle(.bordered)
                        .disabled(model.isSaving || !model.isCustomized)
                }
                .controlSize(.large)
            }
            .padding()
            .animation(.snappy, value: model.notice)
            .animation(.snappy, value: model.saveError)
        }
        .scrollContentBackground(.hidden)
        .background(store.theme.backgroundView())
    }

    private func planRow(_ entry: AIPlanEntry, position: Int, isFirst: Bool, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(position). \(model.providerLabel(entry.provider))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Monter", systemImage: "chevron.up") {
                    withAnimation(.snappy) { model.move(entry.id, by: -1) }
                }
                .disabled(isFirst)
                Button("Descendre", systemImage: "chevron.down") {
                    withAnimation(.snappy) { model.move(entry.id, by: 1) }
                }
                .disabled(isLast)
                if model.models(for: entry.provider).contains(where: { option in
                    option.id != entry.model && !model.currentPlan.contains(where: {
                        $0.id != entry.id && $0.provider == entry.provider && $0.model == option.id
                    })
                }) {
                    Button("Dupliquer", systemImage: "plus.square.on.square") {
                        withAnimation(.snappy) { model.duplicate(entry.id) }
                    }
                }
                Button("Retirer", systemImage: "xmark.circle.fill", role: .destructive) {
                    withAnimation(.snappy) { model.remove(entry.id) }
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)

            modelPicker(entry)
            if let option = model.models(for: entry.provider).first(where: { $0.id == entry.model }) {
                AIQuotaLabel(api: store.api, provider: entry.provider, option: option)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 8) {
                Toggle("AI Search", systemImage: "globe", isOn: flag(entry, \.useSearch))
                Toggle("Bloquer si échec", systemImage: "exclamationmark.octagon", isOn: flag(entry, \.haltOnError))
                Toggle("Désactivé", systemImage: "pause.circle", isOn: Binding(
                    get: { !entry.enabled },
                    set: { model.setValue(\.enabled, !$0, for: entry.id) }
                ))
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .tint(store.theme.accent)
        }
        .padding(12)
        .liquidGlass()
    }

    @ViewBuilder
    private func modelPicker(_ entry: AIPlanEntry) -> some View {
        let allModels = model.models(for: entry.provider)
        let usedByOtherRows = Set(model.currentPlan.filter {
            $0.id != entry.id && $0.provider == entry.provider
        }.map(\.model))
        let models = allModels.filter { !usedByOtherRows.contains($0.id) }
        if models.isEmpty {
            LabeledContent("Modèle") {
                Text(entry.model.isEmpty ? "Catalogue indisponible" : entry.model)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        } else {
            Picker("Modèle", selection: Binding(
                get: { entry.model },
                set: { model.setValue(\.model, $0, for: entry.id) }
            )) {
                // Modèle courant absent du catalogue live → signalé comme indisponible.
                if !entry.model.isEmpty, !models.contains(where: { $0.id == entry.model }) {
                    Text("\(entry.model) — indisponible").tag(entry.model)
                }
                ForEach(models) { option in
                    Text(option.title).tag(option.id)
                }
            }
            .pickerStyle(.menu)
            .font(.subheadline)
        }
    }

    private func flag(_ entry: AIPlanEntry, _ path: WritableKeyPath<AIPlanEntry, Bool>) -> Binding<Bool> {
        Binding(
            get: { entry[keyPath: path] },
            set: { model.setValue(path, $0, for: entry.id) }
        )
    }
}

// MARK: - Template d'évaluation — mirrors account-pages/settings/exam-template.js
// workspace_prefs « exam_template_basic » = [{title, desc, offset, action, method}]
// (offset = jours vs date d'éval). Sans valeur → les 5 phases par défaut.

struct ExamTemplateSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    private struct Step: Identifiable {
        let id = UUID()
        var title: String
        var desc: String
        var offset: Int
        var action: String
        var method: String
    }

    private static let settingKey = "exam_template_basic"

    private static let defaultItems: [[String: Any]] = [
        ["title": "Identifier le programme et les attentes",
         "desc": "Repérer le programme du contrôle et noter les attentes de la prof : format, durée, points forts.",
         "offset": -7, "action": "ask", "method": ""],
        ["title": "Tester les connaissances et travailler les lacunes",
         "desc": "Faire un test blanc pour identifier les points faibles, puis travailler les lacunes.",
         "offset": -5, "action": "activities", "method": ""],
        ["title": "Approfondir les notions difficiles et exercices",
         "desc": "Reprendre les notions difficiles à fond et enchaîner les exercices ciblés.",
         "offset": -3, "action": "course", "method": ""],
        ["title": "Dernière vérification et revoir les erreurs",
         "desc": "Refaire les exercices ratés et vérifier les définitions et méthodes clés.",
         "offset": -1, "action": "review", "method": ""],
        ["title": "Rappel léger des points essentiels",
         "desc": "Révision courte le jour J — les points essentiels, pas de marathon.",
         "offset": 0, "action": "flashcards", "method": ""],
    ]

    @State private var items: [Step] = []
    @State private var customized = false
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    private var methods: [(id: Int, name: String)] { store.methodOptions() }

    private func moveStep(id: UUID, by offset: Int) {
        guard let source = items.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard items.indices.contains(destination) else { return }
        items.swapAt(source, destination)
    }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("Chargement…")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Ce template est proposé par défaut à la création d'une évaluation, pour toutes les matières. Chaque étape devient une tâche datée — « Jour » est le décalage en jours par rapport à la date de l'évaluation.")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach($items) { $item in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        TextField("Titre de l'étape", text: $item.title)
                                            .textFieldStyle(.roundedBorder)
                                        Stepper(value: $item.offset, in: -60...60) {
                                            Text("J\(item.offset >= 0 ? "+" : "")\(item.offset)")
                                                .font(.caption.monospacedDigit())
                                                .frame(minWidth: 44)
                                        }
                                        .labelsHidden()
                                        Button("↑") { moveStep(id: item.id, by: -1) }
                                            .disabled(items.firstIndex(where: { $0.id == item.id }) == 0)
                                            .accessibilityLabel("Déplacer l’étape vers le haut")
                                        Button("↓") { moveStep(id: item.id, by: 1) }
                                            .disabled(items.firstIndex(where: { $0.id == item.id }) == items.count - 1)
                                            .accessibilityLabel("Déplacer l’étape vers le bas")
                                        Button(role: .destructive) {
                                            items.removeAll { $0.id == item.id }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                        }
                                    }
                                    TextField("Détails pour la tâche (optionnel)", text: $item.desc, axis: .vertical)
                                        .textFieldStyle(.roundedBorder)
                                        .lineLimit(2...4)
                                    HStack {
                                        Picker("Action", selection: $item.action) {
                                            Text("Action —").tag("")
                                            ForEach(examLinkedActions, id: \.value) { a in
                                                Text(a.label).tag(a.value)
                                            }
                                        }
                                        Picker("Méthode", selection: $item.method) {
                                            Text("Méthode —").tag("")
                                            ForEach(methods, id: \.id) { m in
                                                Text(m.name.isEmpty ? "#\(m.id)" : m.name).tag(String(m.id))
                                            }
                                        }
                                    }
                                    .font(.caption)
                                }
                                .padding(12)
                                .liquidGlass()
                            }
                            Button("＋ Ajouter une étape") {
                                items.append(Step(title: "", desc: "", offset: -1, action: "", method: ""))
                            }
                            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
                            if let error { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) }
                            HStack(spacing: 12) {
                                Button {
                                    Task { await save() }
                                } label: {
                                    Text(saving ? "Enregistrement…" : "Enregistrer")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(store.theme.accent)
                                .disabled(saving || items.allSatisfy { $0.title.trimmingCharacters(in: .whitespaces).isEmpty })
                                Button("Réinitialiser") { Task { await reset() } }
                                    .buttonStyle(.bordered)
                                    .disabled(saving || !customized)
                            }
                        }
                        .padding()
                    }
                    .scrollContentBackground(.hidden)
                    .background(store.theme.backgroundView())
                }
            }
            .navigationTitle("Template d'évaluation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task { await load() }
        }
        .frostedSheet()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let prefs = try await store.api.workspacePrefs()
            let value = J.dict(prefs[Self.settingKey])?["value"]
            let saved = J.array(value)
            let source = saved.isEmpty ? Self.defaultItems : saved
            customized = !saved.isEmpty
            items = source.map {
                Step(title: J.str($0, "title"), desc: J.str($0, "desc"),
                     offset: J.int($0, "offset"), action: J.str($0, "action"),
                     method: J.str($0, "method"))
            }
        } catch {
            self.error = error.localizedDescription
            items = Self.defaultItems.map {
                Step(title: J.str($0, "title"), desc: J.str($0, "desc"),
                     offset: J.int($0, "offset"), action: J.str($0, "action"),
                     method: J.str($0, "method"))
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        notice = nil
        let collected = items
            .map {
                Step(title: $0.title.trimmingCharacters(in: .whitespaces),
                     desc: $0.desc.trimmingCharacters(in: .whitespaces),
                     offset: $0.offset, action: $0.action, method: $0.method)
            }
            .filter { !$0.title.isEmpty }
        guard !collected.isEmpty else {
            error = "Au moins une étape avec un titre"
            return
        }
        do {
            try await store.api.workspacePrefPut(
                setting: Self.settingKey,
                value: collected.map {
                    ["title": $0.title, "desc": $0.desc, "offset": $0.offset,
                     "action": $0.action, "method": $0.method] as [String: Any]
                })
            customized = true
            notice = "Enregistré"
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reset() async {
        saving = true
        defer { saving = false }
        do {
            try await store.api.workspacePrefDelete(setting: Self.settingKey)
            customized = false
            notice = "Réinitialisé aux défauts"
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AIQuotaLabel: View {
    let api: APIClient
    let provider: String
    let option: AIModelOption
    @State private var summary = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let limits = option.limitSummary, !limits.isEmpty { Text(limits).bold() }
            Text(summary)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .task(id: provider + ":" + option.id) {
            summary = "Lecture des quotas…"
            let result = try? await api.aiQuota(provider: provider, model: option.id)
            if !Task.isCancelled { summary = result ?? "Quotas indisponibles" }
        }
    }
}
