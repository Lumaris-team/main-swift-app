import SwiftUI

// MARK: - LumaQuiz — création d'un quiz en direct
//
// Miroir de account-pages/workspace/lumaquiz.js : POST /api/quiz/create sur
// main-client-worker → questions générées par IA, code 6 chiffres + clé de
// partie. L'hôte ouvre /host du worker lumaquiz-client-worker du compte ;
// les joueurs passent par https://lumaris.fr.eu.org/lumaquiz (pseudo + code).

struct LumaQuizSheet: View {
    @ObservedObject var store: WorkspaceStore
    let subject: [String: Any]
    /// nil → portée au choix (matière ou chapitre) ; sinon verrouillé.
    var chapter: [String: Any]? = nil
    var chapters: [[String: Any]] = []
    @Environment(\.dismiss) private var dismiss

    private struct FormatOpt: Hashable { let key: String; let label: String }
    private static let formatOptions: [FormatOpt] = [
        FormatOpt(key: "choice", label: "Choix unique"),
        FormatOpt(key: "multi", label: "Choix multiples"),
        FormatOpt(key: "truefalse", label: "Vrai / faux"),
        FormatOpt(key: "written", label: "Réponse rédigée (IA)"),
    ]
    private static let graderOptions: [(key: String, label: String)] = [
        ("gemini", "Gemini"),
        ("groq", "Groq"),
        ("workers", "Workers AI"),
    ]

    @State private var scope: String = "subject" // "subject" ou "chapter:<id>"
    @State private var count = 10
    @State private var difficulty = 3
    @State private var timePerQuestion = 20
    @State private var formats: Set<String> = ["choice", "multi", "truefalse", "written"]
    @State private var grader = "gemini"
    @State private var busy = false
    @State private var error: String? = nil
    @State private var quiz: [String: Any]? = nil

    /// Chapitres avec du contenu de cours — seuls proposables en portée.
    private var usableChapters: [[String: Any]] {
        chapters.filter { c in
            !WorkspaceStore.courseDays(of: c).isEmpty
                || !J.str(c, "raw_lessons").trimmingCharacters(in: .whitespaces).isEmpty
                || !J.str(c, "body").trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private var lumaquizBase: String {
        let user = Keychain.read("username") ?? ""
        return "https://lumaquiz-client-worker.\(Config.encoded(user))-cloudflare-account.workers.dev"
    }

    private var resultURLs: (code: String, host: String, join: String, direct: String)? {
        guard let quiz else { return nil }
        let code = J.str(quiz, "code")
        let key = J.str(quiz, "fetch_key")
        return (
            code: code,
            host: "\(lumaquizBase)/host?code=\(code)&key=\(key)",
            join: "\(Config.siteBase)/lumaquiz?code=\(code)",
            direct: "\(lumaquizBase)/?code=\(code)"
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if quiz == nil {
                    formSection
                } else {
                    resultSection
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle("LumaQuiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(quiz == nil ? "Annuler" : "Fermer") { dismiss() }
                }
            }
        }
        .frostedSheet()
        .aiLoading(busy, title: "Création du quiz",
                   status: "Génération des questions par l'IA",
                   detail: "Le quiz expire automatiquement après 6 h.")
    }

    // MARK: - Formulaire

    @ViewBuilder
    private var formSection: some View {
        Section {
            if chapter == nil {
                Picker("Portée", selection: $scope) {
                    Text("Toute la matière").tag("subject")
                    ForEach(Array(usableChapters.enumerated()), id: \.offset) { _, c in
                        Text(J.str(c, "lesson_name")).tag("chapter:\(J.int(c, "lesson_id"))")
                    }
                }
            }
            Stepper("Questions : \(count)", value: $count, in: 3...30)
            Stepper("Difficulté : \(difficulty)/5", value: $difficulty, in: 1...5)
            Stepper("Temps / question : \(timePerQuestion) s", value: $timePerQuestion, in: 5...120)
        } header: {
            Text("Quiz — \(J.str(subject, "subject_name"))")
        }

        Section("Types de questions") {
            ForEach(Self.formatOptions, id: \.key) { opt in
                Toggle(opt.label, isOn: Binding(
                    get: { formats.contains(opt.key) },
                    set: { on in
                        if on { formats.insert(opt.key) } else { formats.remove(opt.key) }
                    }))
            }
        }

        Section {
            Picker("Correcteur IA", selection: $grader) {
                ForEach(Self.graderOptions, id: \.key) { opt in
                    Text(opt.label).tag(opt.key)
                }
            }
            .disabled(!formats.contains("written"))
            .opacity(formats.contains("written") ? 1 : 0.45)
        } header: {
            Text("Réponses rédigées")
        } footer: {
            Text("L'IA génère les questions depuis le contenu du cours. Le quiz n'est enregistré nulle part — il expire après 6 h. Les joueurs rejoignent via lumaris.fr.eu.org/lumaquiz avec ton code à 6 chiffres ; toi tu gardes l'affichage hôte.")
        }

        if let error {
            Section { Text(error).foregroundStyle(AppTheme.uiDanger) }
        }

        Section {
            Button {
                Task { await create() }
            } label: {
                HStack {
                    Spacer()
                    if busy { ProgressView() } else { Text("Générer le quiz").fontWeight(.semibold) }
                    Spacer()
                }
            }
            .disabled(busy || formats.isEmpty)
        }
    }

    // MARK: - Résultat

    @ViewBuilder
    private var resultSection: some View {
        Section {
            VStack(spacing: 10) {
                Text("Quiz « \(J.str(quiz ?? [:], "title")) » prêt — \(J.int(quiz ?? [:], "questions_count")) questions.")
                    .font(.callout).multilineTextAlignment(.center)
                Text(J.str(quiz ?? [:], "code"))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .tracking(6)
                Text("Partage ce code aux joueurs — ils le saisissent sur lumaris.fr.eu.org/lumaquiz.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }

        if let urls = resultURLs {
            Section("Liens") {
                if let url = URL(string: urls.host) {
                    Link(destination: url) {
                        Label("Ouvrir l'affichage hôte", systemImage: "play.rectangle")
                    }
                }
                Button {
                    UIPasteboard.general.string = urls.join
                } label: {
                    Label("Copier le lien joueur", systemImage: "doc.on.doc")
                }
                if let url = URL(string: urls.join) {
                    Link(destination: url) { Label(urls.join, systemImage: "globe") }
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let url = URL(string: urls.direct) {
                    Link(destination: url) { Label("Lien direct (secours)", systemImage: "arrow.up.right.square") }
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }

        Section {
            Text("Valide 6 h — le quiz n'est stocké nulle part.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Création

    private func create() async {
        guard !formats.isEmpty else { error = "Choisis au moins un type de question."; return }
        busy = true
        error = nil
        defer { busy = false }
        var payload: [String: Any] = [
            "count": count,
            "difficulty": difficulty,
            "time_per_question": timePerQuestion,
            "formats": formats.sorted(),
        ]
        if let chapter {
            payload["scope"] = "chapter"
            payload["chapter_id"] = J.int(chapter, "lesson_id")
        } else if scope.hasPrefix("chapter:"),
                  let id = Int(scope.dropFirst(8)) {
            payload["scope"] = "chapter"
            payload["chapter_id"] = id
        } else {
            payload["scope"] = "subject"
            payload["subject_id"] = J.int(subject, "subject_id")
        }
        if formats.contains("written") {
            payload["grader_provider"] = grader
        }
        do {
            let res = try await store.api.quiz("create", payload)
            quiz = res
        } catch {
            self.error = error.localizedDescription
        }
    }
}
