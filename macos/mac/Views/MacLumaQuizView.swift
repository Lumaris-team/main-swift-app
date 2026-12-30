import AppKit
import SwiftUI

private struct MacQuizModel: Identifiable {
    let id: String
    let provider: String
    let nativeID: String
    let label: String
    let limitSummary: String
}

private struct MacQuizChapter: Identifiable {
    let id: Int
    let name: String
}

private struct MacCreatedQuiz {
    let title: String
    let code: String
    let fetchKey: String
    let questionCount: Int
    let formats: [String]
    let ttl: Int
}

/// Native Mac flow for generating a quiz from the selected subject or chapter.
/// The public invite contains only the six digit code; the host key stays in
/// the private host URL fragment and is never copied into the player link.
struct MacLumaQuizView: View {
    @ObservedObject var store: WorkspaceStore
    let subjectID: Int
    let subjectName: String
    let fixedChapterID: Int?
    let fixedChapterName: String?

    @Environment(\.dismiss) private var dismiss
    @State private var scope = "subject"
    @State private var count = 10
    @State private var difficulty = 3
    @State private var timePerQuestion = 20
    @State private var formats: Set<String> = ["choice", "multi", "truefalse"]
    @State private var provider = "gemini"
    @State private var models: [MacQuizModel] = []
    @State private var modelID = ""
    @State private var quota = ""
    @State private var loadingModels = false
    @State private var generating = false
    @State private var error: String?
    @State private var created: MacCreatedQuiz?
    @State private var joinInvite: LumaQuizInvite?

    private let formatOptions: [(String, String, String)] = [
        ("choice", "Choix unique", "checkmark.circle"),
        ("multi", "Choix multiples", "checkmark.square"),
        ("truefalse", "Vrai ou faux", "arrow.left.arrow.right.circle"),
        ("written", "Réponse rédigée, corrigée par IA", "text.alignleft"),
    ]
    private let providers: [(String, String)] = [
        ("gemini", "Gemini"), ("groq", "Groq"), ("workers", "Workers AI"),
        ("openrouter", "OpenRouter"), ("openai", "OpenAI · GPT"), ("anthropic", "Anthropic · Claude"),
    ]

    init(store: WorkspaceStore, subjectID: Int, subjectName: String,
         chapterID: Int? = nil, chapterName: String? = nil) {
        _store = ObservedObject(wrappedValue: store)
        self.subjectID = subjectID
        self.subjectName = subjectName
        fixedChapterID = chapterID
        fixedChapterName = chapterName
        _scope = State(initialValue: chapterID.map { "chapter:\($0)" } ?? "subject")
    }

    private var chapters: [MacQuizChapter] {
        store.chaptersOf(subjectID).compactMap { row in
            let id = J.int(row, "lesson_id")
            let name = J.str(row, "lesson_name")
            let hasContent = ["raw_lessons", "body", "raw_recorded_lessons"]
                .contains { !J.str(row, $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard id > 0, !name.isEmpty, hasContent else { return nil }
            return MacQuizChapter(id: id, name: name)
        }
    }

    private var selectedModel: MacQuizModel? { models.first { $0.id == modelID } ?? models.first }

    var body: some View {
        NavigationStack {
            Group {
                if let created {
                    resultView(created)
                } else {
                    setupView
                }
            }
            .navigationTitle(created == nil ? "Créer un LumaQuiz" : "Quiz prêt")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(created == nil ? "Annuler" : "Fermer") { dismiss() }
                }
            }
            .task(id: "\(formats.contains("written"))-\(provider)") { await loadModels() }
            .task(id: selectedModel.map { "\($0.provider):\($0.id)" }) { await loadQuota() }
            .sheet(item: $joinInvite) { LumaQuizInviteView(invite: $0) }
        }
        .frame(minWidth: 620, minHeight: 560)
        .frostedSheet()
    }

    private var setupView: some View {
        Form {
            Section("Contenu") {
                LabeledContent("Matière", value: subjectName)
                if let fixedChapterName {
                    LabeledContent("Chapitre", value: fixedChapterName)
                } else {
                    Picker("Portée", selection: $scope) {
                        Text("Toute la matière").tag("subject")
                        ForEach(chapters) { chapter in
                            Text(chapter.name).tag("chapter:\(chapter.id)")
                        }
                    }
                    if chapters.isEmpty {
                        Text("Aucun chapitre avec du contenu n’est disponible. Le quiz utilisera la matière entière.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Les questions sont générées à partir du cours associé.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Format de la partie") {
                Stepper("\(count) questions", value: $count, in: 3...30)
                Stepper("Difficulté · \(difficulty)/5", value: $difficulty, in: 1...5)
                Stepper("\(timePerQuestion) secondes par question", value: $timePerQuestion, in: 5...120, step: 5)
                ForEach(Array(formatOptions.enumerated()), id: \.offset) { _, option in
                    let (value, label, icon) = option
                    Toggle(isOn: formatBinding(value)) {
                        Label(label, systemImage: icon)
                    }
                }
            }

            if formats.contains("written") {
                Section("Correction des réponses rédigées") {
                    Picker("Fournisseur", selection: $provider) {
                        ForEach(Array(providers.enumerated()), id: \.offset) { _, item in Text(item.1).tag(item.0) }
                    }
                    if loadingModels {
                        ProgressView("Chargement des modèles…")
                    } else if models.isEmpty {
                        ContentUnavailableView("Catalogue indisponible", systemImage: "cpu",
                                               description: Text("Vérifie les clés des fournisseurs dans les réglages IA."))
                            .frame(minHeight: 100)
                    } else {
                        Picker("Modèle", selection: $modelID) {
                            ForEach(models) { model in Text(model.label).tag(model.id) }
                        }
                        if let selectedModel, !selectedModel.limitSummary.isEmpty {
                            Text(selectedModel.limitSummary).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(quota).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).textSelection(.enabled) }
            }

            Section {
                HStack {
                    Spacer()
                    Button {
                        Task { await createQuiz() }
                    } label: {
                        if generating { ProgressView().controlSize(.small).padding(.trailing, 4) }
                        Label(generating ? "Génération en cours…" : "Générer le quiz", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(generating || formats.isEmpty || (formats.contains("written") && selectedModel == nil))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func resultView(_ quiz: MacCreatedQuiz) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.system(size: 42)).foregroundStyle(store.theme.accent)
                .padding(.top, 28)
            VStack(spacing: 5) {
                Text(quiz.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text("\(quiz.questionCount) questions · expire dans \(max(1, quiz.ttl / 3600)) h")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !quiz.formats.isEmpty {
                    Text(quiz.formats.map(formatLabel).joined(separator: " · ")).font(.caption).foregroundStyle(.tertiary)
                }
            }
            Text(quiz.code)
                .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                .tracking(7).padding(.horizontal, 28).padding(.vertical, 16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .textSelection(.enabled)
            Text("Partage le code ou le lien public avec les joueurs. Le lien hôte reste privé.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            HStack(spacing: 10) {
                Button {
                    if let url = hostURL(for: quiz) { NSWorkspace.shared.open(url) }
                } label: { Label("Ouvrir l’affichage hôte", systemImage: "display.2") }
                    .buttonStyle(.borderedProminent)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(joinURL(for: quiz).absoluteString, forType: .string)
                } label: { Label("Copier l’invitation", systemImage: "doc.on.doc") }
                    .buttonStyle(.bordered)
                ShareLink(item: joinURL(for: quiz), subject: Text("Rejoindre LumaQuiz · \(quiz.title)"),
                          message: Text("Rejoins mon LumaQuiz avec le code \(quiz.code).")) {
                    Label("Partager…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                Button {
                    joinInvite = LumaQuizInvite(url: joinURL(for: quiz))
                } label: { Label("Aperçu joueur", systemImage: "person.crop.rectangle") }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func formatBinding(_ value: String) -> Binding<Bool> {
        Binding(get: { formats.contains(value) }, set: { enabled in
            if enabled { formats.insert(value) } else { formats.remove(value) }
        })
    }

    private func formatLabel(_ value: String) -> String {
        formatOptions.first(where: { $0.0 == value })?.1 ?? value
    }

    private func loadModels() async {
        guard formats.contains("written") else { models = []; modelID = ""; return }
        let requestedProvider = provider
        loadingModels = true
        defer { loadingModels = false }
        do {
            let response = J.dict(try await store.api.call("api/settings/ai-models?provider=\(requestedProvider)", method: "GET")) ?? [:]
            guard !Task.isCancelled, provider == requestedProvider else { return }
            let loaded = J.array(response["models"]).compactMap { row -> MacQuizModel? in
                let id = J.optStr(row, "id") ?? ""
                let nativeID = J.optStr(row, "nativeId") ?? id
                guard !id.isEmpty, !nativeID.isEmpty else { return nil }
                return MacQuizModel(id: id, provider: requestedProvider, nativeID: nativeID,
                                    label: J.optStr(row, "label") ?? J.optStr(row, "name") ?? id,
                                    limitSummary: J.optStr(row, "limitSummary") ?? "")
            }
            models = loaded
            if !loaded.contains(where: { $0.id == modelID }) { modelID = loaded.first?.id ?? "" }
        } catch {
            models = []; modelID = ""; quota = "Catalogue indisponible."
        }
    }

    private func loadQuota() async {
        guard formats.contains("written"), let model = selectedModel else { quota = ""; return }
        quota = "Lecture des quotas…"
        let value = (try? await store.api.aiQuota(provider: model.provider, model: model.nativeID)) ?? "Quotas indisponibles"
        guard !Task.isCancelled, selectedModel?.id == model.id else { return }
        quota = value
    }

    private func createQuiz() async {
        guard !formats.isEmpty, !generating else { return }
        generating = true
        error = nil
        defer { generating = false }
        var payload: [String: Any] = [
            "scope": scope.hasPrefix("chapter:") ? "chapter" : "subject",
            "count": count,
            "difficulty": difficulty,
            "time_per_question": timePerQuestion,
            "formats": Array(formats).sorted(),
        ]
        if scope.hasPrefix("chapter:"), let id = Int(scope.dropFirst("chapter:".count)) { payload["chapter_id"] = id }
        else { payload["subject_id"] = subjectID }
        if formats.contains("written") {
            guard let model = selectedModel else { error = "Choisis un modèle de correction disponible."; return }
            payload["grader_provider"] = model.provider
            payload["grader_model"] = model.nativeID
        }
        do {
            let response = J.dict(try await store.api.call("api/quiz/create", method: "POST", body: payload)) ?? [:]
            let code = J.str(response, "code")
            let key = J.str(response, "fetch_key")
            guard code.range(of: #"^\d{6}$"#, options: .regularExpression) != nil, !key.isEmpty else {
                throw APIClient.APIError.badResponse
            }
            created = MacCreatedQuiz(title: J.optStr(response, "title") ?? subjectName,
                                     code: code, fetchKey: key,
                                     questionCount: J.int(response, "questions_count") > 0 ? J.int(response, "questions_count") : count,
                                     formats: (response["formats"] as? [Any] ?? []).compactMap { $0 as? String },
                                     ttl: J.int(response, "ttl_seconds") > 0 ? J.int(response, "ttl_seconds") : 21_600)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func joinURL(for quiz: MacCreatedQuiz) -> URL {
        var components = URLComponents(string: Config.siteBase + "/lumaquiz")!
        components.queryItems = [URLQueryItem(name: "code", value: quiz.code)]
        return components.url!
    }

    private func hostURL(for quiz: MacCreatedQuiz) -> URL? {
        guard let username = store.api.auth.username else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lumaquiz-client-worker.\(Config.encoded(username))-cloudflare-account.workers.dev"
        components.path = "/host"
        components.queryItems = [URLQueryItem(name: "code", value: quiz.code)]
        components.fragment = "key=\(quiz.fetchKey)"
        return components.url
    }
}
