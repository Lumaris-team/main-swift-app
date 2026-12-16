import SwiftUI

// MARK: - Préférences IA — mirrors account-pages/settings/ai-prefs.js
// Chaque contexte (lesson / revision / exercise / assistant) stocke un plan
// ordonné de providers dans workspace_prefs « ai.<contexte> » :
//   { providers: [{provider, model, use_search, halt_on_error, enabled}] }
// Les catalogues de modèles viennent de /api/settings/ai-models?provider=…

struct AIPrefsSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    private struct PlanEntry: Identifiable {
        let id = UUID()
        var provider: String
        var model: String
        var useSearch = false
        var haltOnError = false
        var enabled = true

        var dict: [String: Any] {
            ["provider": provider, "model": model,
             "use_search": useSearch, "halt_on_error": haltOnError,
             "enabled": enabled]
        }
        init(dict d: [String: Any]) {
            provider = J.str(d, "provider")
            model = J.str(d, "model")
            useSearch = J.bool(d, "use_search")
            haltOnError = J.bool(d, "halt_on_error")
            enabled = d["enabled"] as? Bool ?? true
        }
    }

    private struct AIContext: Identifiable {
        let key: String
        let label: String
        let hint: String
        var id: String { key }
    }

    private static let contexts: [AIContext] = [
        AIContext(key: "lesson", label: "Création de leçon",
                  hint: "Plans de cours, sections, édition, définitions"),
        AIContext(key: "revision", label: "Révision",
                  hint: "Flashcards, sessions learn, synthèses"),
        AIContext(key: "exercise", label: "Exercices & tests",
                  hint: "Activités, examens blancs, sessions exercice"),
        AIContext(key: "assistant", label: "Assistant",
                  hint: "Questions/réponses, assistant de chapitre"),
    ]

    private static let providerOrder = ["gemini", "groq", "workers"]
    private static let providerLabels = ["gemini": "Gemini", "groq": "Groq", "workers": "Workers AI"]

    /// Défauts du site — utilisés tant qu'aucun plan n'est enregistré.
    private static let defaultPlans: [String: [[String: Any]]] = [
        "lesson": [
            ["provider": "gemini", "model": "gemini-2.5-flash", "use_search": true, "halt_on_error": false, "enabled": true],
            ["provider": "groq", "model": "llama-3.3-70b-versatile", "use_search": false, "halt_on_error": false, "enabled": true],
            ["provider": "workers", "model": "@cf/meta/llama-3.3-70b-instruct-fp8-fastest", "use_search": false, "halt_on_error": false, "enabled": true],
        ],
        "revision": [
            ["provider": "groq", "model": "llama-3.1-8b-instant", "use_search": false, "halt_on_error": false, "enabled": true],
            ["provider": "gemini", "model": "gemini-2.5-flash-lite", "use_search": true, "halt_on_error": false, "enabled": true],
            ["provider": "workers", "model": "@cf/meta/llama-3.2-3b-instruct", "use_search": false, "halt_on_error": false, "enabled": true],
        ],
        "exercise": [
            ["provider": "gemini", "model": "gemini-2.5-flash", "use_search": true, "halt_on_error": false, "enabled": true],
            ["provider": "workers", "model": "@cf/qwen/qwen2.5-coder-32b-instruct", "use_search": false, "halt_on_error": false, "enabled": true],
            ["provider": "groq", "model": "openai/gpt-oss-120b", "use_search": false, "halt_on_error": false, "enabled": true],
        ],
        "assistant": [
            ["provider": "gemini", "model": "gemini-2.5-flash-lite", "use_search": true, "halt_on_error": false, "enabled": true],
            ["provider": "groq", "model": "llama-3.3-70b-versatile", "use_search": false, "halt_on_error": false, "enabled": true],
            ["provider": "workers", "model": "@cf/meta/llama-3.3-70b-instruct-fp8-fastest", "use_search": false, "halt_on_error": false, "enabled": true],
        ],
    ]

    @State private var contextKey = "lesson"
    /// Plan de travail par contexte — null = défauts non personnalisés.
    @State private var plans: [String: [PlanEntry]] = [:]
    @State private var savedKeys: Set<String> = []
    /// provider → [{id,label,cost,description,quality}]
    @State private var catalogs: [String: [[String: Any]]] = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var saving = false
    @State private var notice: String?

    private var currentContext: AIContext {
        Self.contexts.first { $0.key == contextKey } ?? Self.contexts[0]
    }

    private var planBinding: Binding<[PlanEntry]> {
        Binding(
            get: { plans[contextKey] ?? Self.defaultPlans[contextKey, default: []].map { PlanEntry(dict: $0) } },
            set: { plans[contextKey] = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("Chargement des préférences…")
                } else if let error {
                    ContentUnavailableView("Erreur", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                } else {
                    planEditor
                }
            }
            .navigationTitle("Priorités IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task { await load() }
        }
        .frostedSheet()
    }

    private var planEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Contexte", selection: $contextKey) {
                    ForEach(Self.contexts) { c in Text(c.label).tag(c.key) }
                }
                .pickerStyle(.segmented)

                Text(currentContext.hint).font(.caption).foregroundStyle(.secondary)

                ForEach(Array(planBinding.wrappedValue.enumerated()), id: \.element.id) { index, entry in
                    planRow(entry, index: index)
                }

                // Providers absents du plan → boutons d'ajout.
                let present = Set(planBinding.wrappedValue.map(\.provider))
                let missing = Self.providerOrder.filter { !present.contains($0) }
                if !missing.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(missing, id: \.self) { p in
                            Button("+ \(Self.providerLabels[p] ?? p)") {
                                var plan = planBinding.wrappedValue
                                let cat = catalogs[p] ?? []
                                let firstModel = (cat.first?["id"] as? String)
                                    ?? Self.defaultPlans[contextKey]?.first(where: { ($0["provider"] as? String) == p })?["model"] as? String
                                    ?? ""
                                plan.append(PlanEntry(dict: [
                                    "provider": p, "model": firstModel,
                                    "use_search": false, "halt_on_error": false, "enabled": true,
                                ]))
                                plans[contextKey] = plan
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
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
                    .disabled(saving)
                    Button("Réinitialiser") { Task { await reset() } }
                        .buttonStyle(.bordered)
                        .disabled(saving || !savedKeys.contains(contextKey))
                }
            }
            .padding()
        }
        .scrollContentBackground(.hidden)
        .background(store.theme.backgroundView())
    }

    private func planRow(_ entry: PlanEntry, index: Int) -> some View {
        let plan = planBinding.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(index + 1). \(Self.providerLabels[entry.provider] ?? entry.provider)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button { move(index, -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0)
                Button { move(index, 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(index == plan.count - 1)
                Button(role: .destructive) { removeAt(index) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
            modelPicker(entry, index: index)
            HStack(spacing: 14) {
                Toggle("AI Search", isOn: flagBinding(index, \.useSearch))
                Toggle("Bloquer si échec", isOn: flagBinding(index, \.haltOnError))
                Toggle("Désactivé", isOn: Binding(
                    get: { !entry.enabled },
                    set: { setFlag(index, \.enabled, !$0) }
                ))
            }
            .font(.caption)
        }
        .padding(12)
        .liquidGlass()
    }

    private func modelPicker(_ entry: PlanEntry, index: Int) -> some View {
        let models = catalogs[entry.provider] ?? []
        return Picker("Modèle", selection: Binding(
            get: { entry.model },
            set: { setFlag(index, \.model, $0) }
        )) {
            // Modèle courant absent du catalogue → on le garde visible.
            if !entry.model.isEmpty && !models.contains(where: { ($0["id"] as? String) == entry.model }) {
                Text(entry.model).tag(entry.model)
            }
            ForEach(Array(models.enumerated()), id: \.offset) { _, m in
                let label = J.str(m, "label")
                let cost = J.str(m, "cost")
                Text(cost.isEmpty ? (label.isEmpty ? J.str(m, "id") : label) : "\(label.isEmpty ? J.str(m, "id") : label) · \(cost)")
                    .tag(J.str(m, "id"))
            }
        }
        .pickerStyle(.menu)
    }

    private func flagBinding(_ index: Int, _ key: WritableKeyPath<PlanEntry, Bool>) -> Binding<Bool> {
        Binding(
            get: { planBinding.wrappedValue[index][keyPath: key] },
            set: { setFlag(index, key, $0) }
        )
    }

    private func setFlag<T>(_ index: Int, _ key: WritableKeyPath<PlanEntry, T>, _ value: T) {
        var plan = planBinding.wrappedValue
        guard plan.indices.contains(index) else { return }
        plan[index][keyPath: key] = value
        plans[contextKey] = plan
    }

    private func move(_ index: Int, _ dir: Int) {
        var plan = planBinding.wrappedValue
        let j = index + dir
        guard plan.indices.contains(index), plan.indices.contains(j) else { return }
        plan.swapAt(index, j)
        plans[contextKey] = plan
    }

    private func removeAt(_ index: Int) {
        var plan = planBinding.wrappedValue
        guard plan.indices.contains(index) else { return }
        plan.remove(at: index)
        plans[contextKey] = plan
    }

    // MARK: - Chargement / sauvegarde

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            async let prefsTask = store.api.workspacePrefs()
            async let catTasks = loadCatalogs()
            let prefs = try await prefsTask
            _ = await catTasks
            for ctx in Self.contexts {
                let entry = prefs["ai.\(ctx.key)"]
                let value = J.dict(entry)?["value"]
                let providers = J.array(J.dict(value)?["providers"])
                if !providers.isEmpty {
                    plans[ctx.key] = providers.map { PlanEntry(dict: $0) }
                    savedKeys.insert(ctx.key)
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadCatalogs() async {
        for p in Self.providerOrder {
            if let cat = try? await store.api.aiModels(provider: p),
               let models = cat["models"] as? [[String: Any]] {
                catalogs[p] = models
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        notice = nil
        do {
            let plan = planBinding.wrappedValue
            try await store.api.workspacePrefPut(
                setting: "ai.\(contextKey)",
                value: ["providers": plan.map(\.dict)])
            savedKeys.insert(contextKey)
            notice = "Enregistré"
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reset() async {
        saving = true
        defer { saving = false }
        do {
            try await store.api.workspacePrefDelete(setting: "ai.\(contextKey)")
            plans[contextKey] = nil
            savedKeys.remove(contextKey)
            notice = "Réinitialisé aux défauts"
        } catch {
            self.error = error.localizedDescription
        }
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

    private static let actions: [(value: String, label: String)] = [
        ("import", "Importer une leçon"),
        ("course", "Générer le cours"),
        ("flashcards", "Flashcards"),
        ("activities", "Activités / tests"),
        ("review", "Révision"),
        ("examplan", "Planifier le contrôle"),
        ("ask", "Poser une question IA"),
        ("edit", "Modifier le cours"),
        ("eval", "Évaluation"),
    ]

    @State private var items: [Step] = []
    @State private var customized = false
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?

    private var methods: [(id: Int, name: String)] { store.methodOptions() }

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
                                            ForEach(Self.actions, id: \.value) { a in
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
