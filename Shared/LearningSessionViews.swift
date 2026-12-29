import Combine
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
struct ChapterLearningSection: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]

    @State private var activeSessions: [[String: Any]] = []
    @State private var history: [[String: Any]] = []
    @State private var pointsTotal = 0
    @State private var sessionCount = 0
    @State private var loading = false
    @State private var error: String?
    @State private var pendingSession: [String: Any]?
    @State private var pendingActivity = ""
    @State private var runnerSession: [String: Any]?
    @State private var showResumeChoice = false
    @State private var showRunner = false
    @State private var showExerciseSetup = false
    @State private var showExamSetup = false

    var body: some View {
        Section("Apprentissage") {
            HStack {
                Label("\(pointsTotal) points", systemImage: "sparkles")
                    .foregroundStyle(store.theme.accent)
                Spacer()
                Text("\(sessionCount) séances enregistrées")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    showExerciseSetup = true
                } label: {
                    Label("Exercices", systemImage: "pencil.and.list.clipboard")
                }
                .disabled(loading)

                Button {
                    start("review")
                } label: {
                    Label("Réviser", systemImage: "rectangle.stack")
                }
                .disabled(loading)

                Button {
                    showExamSetup = true
                } label: {
                    Label("Examen blanc", systemImage: "checkmark.seal")
                }
                .disabled(loading)
            }

            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            if !activeSessions.isEmpty {
                ForEach(Array(activeSessions.enumerated()), id: \.offset) { _, session in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(activityLabel(session)).font(.subheadline.weight(.medium))
                            Text(J.str(session, "status") == "awaiting_save" ? "Bilan à enregistrer" : "Séance à reprendre")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(J.str(session, "status") == "awaiting_save" ? "Bilan" : "Reprendre") {
                            resume(session)
                        }
                        .buttonStyle(.bordered)
                        Button(role: .destructive) {
                            discard(session)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Supprimer cette séance")
                    }
                }
            }

            if !history.isEmpty {
                ForEach(Array(history.prefix(8).enumerated()), id: \.offset) { _, session in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(activityLabel(session)).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(Int((session["score"] as? NSNumber)?.doubleValue ?? 0))% · \(J.int(session, "points")) pts")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(store.theme.accent)
                        }
                        if !J.str(session, "summary").isEmpty {
                            Text(J.str(session, "summary"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                }
            } else if !loading {
                Text("Aucune séance enregistrée pour ce chapitre.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { await refresh() }
        .confirmationDialog(
            "Une séance existe déjà",
            isPresented: $showResumeChoice,
            titleVisibility: .visible
        ) {
            Button("Reprendre") { resumePending() }
            Button("Supprimer et recommencer", role: .destructive) {
                discardPendingAndRestart()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Reprenez la progression sauvegardée ou supprimez-la pour recommencer.")
        }
        .sheet(isPresented: $showRunner, onDismiss: { Task { await refresh() } }) {
            if let runnerSession {
                LearningSessionRunnerView(store: store, session: runnerSession) {
                    Task {
                        await store.loadAll()
                        await refresh()
                    }
                }
            }
        }
        .sheet(isPresented: $showExerciseSetup) {
            ExerciseSetupSheet(focusChapters: focusChapterOptions) { count, maxMinutes, difficulty, focusId, keyboardInput in
                var options: [String: Any] = ["count": count, "difficulty": difficulty, "keyboard_input": keyboardInput]
                if let maxMinutes { options["max_minutes"] = maxMinutes }
                if focusId > 0 { options["focus_lesson_id"] = focusId }
                start("exercise", options: options)
            }
        }
        .sheet(isPresented: $showExamSetup) {
            ExamSetupSheet { keyboardInput in
                start("test", options: ["keyboard_input": keyboardInput])
            }
        }
    }

    /// Chapitres liables aux exercices (focus_lesson_id) — tous les chapitres.
    private var focusChapterOptions: [(id: Int, label: String)] {
        let subjectNames = Dictionary(
            store.subjects.map { (J.int($0, "subject_id"), J.str($0, "subject_name")) },
            uniquingKeysWith: { first, _ in first }
        )
        return store.chapters.compactMap { c in
            let id = J.int(c, "lesson_id")
            guard id > 0 else { return nil }
            let name = J.str(c, "lesson_name")
            let subj = subjectNames[J.int(c, "subject_id")] ?? ""
            return (id, subj.isEmpty ? name : "\(name) — \(subj)")
        }
    }

    private func activityLabel(_ session: [String: Any]) -> String {
        switch J.str(session, "activity_type") {
        case "exercise": return "Exercices · \(J.str(session, "chapter_name"))"
        case "review": return "Révision · \(J.str(session, "chapter_name"))"
        case "test": return "Examen blanc · \(J.str(session, "chapter_name"))"
        default: return "Apprentissage guidé · \(J.str(session, "method"))"
        }
    }

    private func refresh() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await store.api.learning("sessions", ["lesson_id": J.int(chapter, "lesson_id")])
            activeSessions = J.array(result["sessions"])
            history = J.array(result["history"])
            pointsTotal = J.int(result, "points_total")
            sessionCount = J.int(result, "session_count")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func start(_ activity: String, options: [String: Any] = [:]) {
        loading = true
        error = nil
        Task {
            defer { loading = false }
            do {
                var payload: [String: Any] = [
                    "lesson_id": J.int(chapter, "lesson_id"),
                    "activity_type": activity,
                ]
                for (key, value) in options { payload[key] = value }
                let result = try await store.api.learning("session-start", payload)
                if J.bool(result, "requires_choice"), let session = J.dict(result["session"]) {
                    pendingSession = session
                    pendingActivity = activity
                    showResumeChoice = true
                } else if let session = J.dict(result["session"]) {
                    runnerSession = session
                    showRunner = true
                } else {
                    throw APIClient.APIError.badResponse
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func resume(_ session: [String: Any]) {
        Task {
            do {
                let result = try await store.api.learning("session-resume", ["session_id": J.str(session, "id")])
                runnerSession = result
                showRunner = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func resumePending() {
        guard let pendingSession else { return }
        runnerSession = pendingSession
        showRunner = true
    }

    private func discard(_ session: [String: Any]) {
        Task {
            do {
                _ = try await store.api.learning("session-discard", ["session_id": J.str(session, "id")])
                await refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func discardPendingAndRestart() {
        guard let pendingSession else { return }
        Task {
            do {
                _ = try await store.api.learning("session-discard", ["session_id": J.str(pendingSession, "id")])
                start(pendingActivity)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

@MainActor
struct LearningSessionRunnerView: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var session: [String: Any]
    @State private var answer = ""
    @State private var selectedChoice: Int?
    @State private var selectedChoices = Set<Int>()
    @State private var selectedTrueFalse: Bool?
    @State private var testBlankAnswers: [Int: String] = [:]
    @State private var revealed = false
    @State private var isWorking = false
    @State private var error: String?
    @State private var result: [String: Any]?
    @State private var answeredQuestion: [String: Any]?
    #if os(iOS)
    @State private var completionHapticSent = false
    #endif
    @State private var questionStartedAt = Date()
    @State private var lastCheckpointAt = Date()
    @State private var secondsLeft: Int?
    private let sessionTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    let onFinished: () -> Void

    init(store: WorkspaceStore, session: [String: Any], onFinished: @escaping () -> Void) {
        self.store = store
        self.onFinished = onFinished
        _session = State(initialValue: session)
    }

    private var activityType: String { J.str(session, "activity_type") }
    private var testActivity: [String: Any] { J.dict(currentQuestion?["activity"]) ?? [:] }
    private var displayedActivity: [String: Any] { J.dict(displayedQuestion?["activity"]) ?? [:] }
    private var displayedComponent: String { J.str(displayedActivity, "component") }
    private var displayedPayload: [String: Any] { J.dict(displayedActivity["payload"]) ?? [:] }
    private var questionInstruction: String { J.str(displayedActivity, "instruction") }
    private var questionActivityTitle: String { J.str(displayedActivity, "title") }
    /// Texte d'instruction à afficher : instruction, sinon question.question —
    /// sauf si ce dernier ne fait que répéter le titre.
    private var instructionDisplayText: String {
        if !questionInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return questionInstruction
        }
        let q = J.str(displayedQuestion ?? [:], "question")
        let t = questionActivityTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.trimmingCharacters(in: .whitespacesAndNewlines) == t ? "" : q
    }
    /// activity.instruction duplique souvent question.question — on n'affiche
    /// le titre que s'il apporte une information distincte.
    private var activityTitleDistinct: Bool {
        let t = questionActivityTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let i = questionInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && (i.isEmpty || (t != i && !i.hasPrefix(t)))
    }
    /// Le composant intègre déjà le texte de l'instruction (phrase à trous,
    /// statement V/F identique…) → on ne l'affiche pas en double.
    private var componentConsumedInstruction: Bool {
        guard usesComponentAnswer else { return false }
        let instr = questionInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instr.isEmpty else { return false }
        switch resolvedDisplayedComponent {
        case "FillBlanks":
            let src = blanksSource.trimmingCharacters(in: .whitespacesAndNewlines)
            return !src.isEmpty && src == instr
        case "TrueFalse":
            let p = displayedPayload
            let stmt = ["statement", "text", "question", "affirmation", "proposition"]
                .map { J.str(p, $0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            return !stmt.isEmpty && (instr == stmt || instr.contains(stmt) || stmt.contains(instr))
        default:
            return false
        }
    }
    /// Source du texte à trous : payload.text/sentence/content/template/prompt,
    /// sinon instruction si elle contient des marqueurs (comme le web).
    private var blanksSource: String {
        for key in ["text", "sentence", "content", "template", "prompt"] {
            let v = J.str(displayedPayload, key)
            if !v.isEmpty { return v }
        }
        let instr = J.str(displayedActivity, "instruction")
        return blankMarkerCount(instr) > 0 ? instr : ""
    }
    private func blankMarkerCount(_ s: String) -> Int {
        guard !s.isEmpty else { return 0 }
        let pattern = #"_{3,}|\{\{[^}]*\}\}|\[\s*(?:blank|trou|point|…)\s*\]"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return re.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s))
    }
    private var testPayload: [String: Any] { J.dict(testActivity["payload"]) ?? [:] }
    private var testComponent: String { J.str(testActivity, "component") }

    // MARK: - rendererFor() du web (activity-runner.js)
    // L'IA dévie sur les noms de composants : alias FR/EN, casse, suffixes.
    // On normalise vers le nom canonique ; les formats sans renderer dédié
    // restent en réponse libre (le backend retombe sur la correction IA).

    private static let componentNames: [String] = [
        "ShortTextInput", "LongTextInput", "NumberInput", "MathInput", "CodeInput",
        "SingleChoice", "MultipleChoice", "TrueFalse", "FillBlanks", "MatchingPairs",
        "DragSort", "OrderingExercise", "TimelineBuilder", "CategorySort",
        "ImageLabeling", "HotspotSelection", "GraphPlotter", "DiagramBuilder",
        "TableCompletion", "ErrorCorrection", "AudioRecorder", "AudioPlayer",
        "DrawingBoard", "Flashcard",
    ]
    private static let componentAliases: [String: String] = [
        "fillinblank": "FillBlanks", "filltheblank": "FillBlanks", "blanks": "FillBlanks",
        "completion": "FillBlanks", "trous": "FillBlanks", "trousacompleter": "FillBlanks", "cloze": "FillBlanks",
        "relier": "MatchingPairs", "match": "MatchingPairs", "paires": "MatchingPairs",
        "association": "MatchingPairs", "associer": "MatchingPairs", "correspondance": "MatchingPairs",
        "ordering": "OrderingExercise", "order": "OrderingExercise", "tri": "OrderingExercise",
        "classement": "OrderingExercise", "sequencer": "OrderingExercise", "sequence": "OrderingExercise",
        "dragdrop": "DragSort", "glisser": "DragSort", "trier": "CategorySort",
        "categoriser": "CategorySort", "categorisation": "CategorySort", "categorie": "CategorySort", "triage": "CategorySort",
        "vraioufaux": "TrueFalse", "vraioufofaux": "TrueFalse", "boolean": "TrueFalse", "affirmation": "TrueFalse",
        "qcm": "SingleChoice", "choix": "SingleChoice", "choixunique": "SingleChoice", "uniquechoice": "SingleChoice",
        "qcmmultiple": "MultipleChoice", "choixmultiple": "MultipleChoice", "multipleschoices": "MultipleChoice",
        "texte": "LongTextInput", "redaction": "LongTextInput", "essai": "LongTextInput",
        "reponse": "LongTextInput", "reponsetexte": "LongTextInput", "answer": "LongTextInput",
        "textecourt": "ShortTextInput",
        "nombre": "NumberInput", "numerique": "NumberInput", "chiffre": "NumberInput",
        "equation": "MathInput", "maths": "MathInput", "formule": "MathInput", "fonction": "MathInput",
        "code": "CodeInput", "programmation": "CodeInput", "script": "CodeInput",
        "chronologie": "TimelineBuilder", "frise": "TimelineBuilder", "chronologique": "TimelineBuilder",
        "tableau": "TableCompletion", "table": "TableCompletion", "grille": "TableCompletion",
        "correction": "ErrorCorrection", "erreurs": "ErrorCorrection", "errons": "ErrorCorrection",
        "dessin": "DrawingBoard", "canvas": "DrawingBoard", "schema": "DiagramBuilder", "diagramme": "DiagramBuilder",
        "graphe": "GraphPlotter", "courbe": "GraphPlotter", "plot": "GraphPlotter",
        "audio": "AudioPlayer", "ecoute": "AudioPlayer", "ecouter": "AudioPlayer", "son": "AudioPlayer",
        "enregistrement": "AudioRecorder", "enregistreur": "AudioRecorder", "micro": "AudioRecorder",
        "flashcard": "Flashcard", "flashcards": "Flashcard", "carte": "Flashcard", "cartes": "Flashcard",
        "preuve": "ProofBuilder", "demonstration": "ProofBuilder", "demo": "ProofBuilder",
        "image": "ImageLabeling", "etiquetage": "ImageLabeling", "etiquetter": "ImageLabeling",
        "hotspots": "HotspotSelection", "pointschauds": "HotspotSelection", "cliquersur": "HotspotSelection",
    ]
    /// normComp JS : minuscules, sans accents, [a-z0-9] seulement.
    private static func normComp(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
    /// normKey JS : minuscules, [a-z] seulement (chiffres retirés).
    private static func normKey(_ s: String) -> String {
        s.lowercased().filter { $0.isASCII && $0.isLetter }
    }
    /// Radicaux comparés après strip des suffixes structurels (exercise, input…).
    private static func stripSuffix(_ s: String) -> String {
        for suf in ["exercise", "exercice", "input", "builder", "player", "recorder",
                    "selection", "completion", "sort", "base", "board", "plotter",
                    "labeling", "activity", "activite"] {
            if s.hasSuffix(suf) { return String(s.dropLast(suf.count)) }
        }
        return s
    }
    static func resolveComponent(_ raw: String) -> String {
        let n = normComp(raw)
        guard !n.isEmpty else { return raw }
        if let exact = componentNames.first(where: { normKey($0) == n }) { return exact }
        if let alias = componentAliases[n] { return alias }
        let hit = componentNames.first { stripSuffix(normKey($0)) == stripSuffix(n) }
        if let hit { return hit }
        if n.count >= 4 {
            if let sub = componentNames.first(where: {
                let nk = normKey($0)
                return nk.contains(n) || (n.contains(nk) && nk.count >= 6)
            }) { return sub }
        }
        return raw
    }
    /// Composant résolu (aliases tolérés) pour les switchs de rendu.
    private var resolvedTestComponent: String { Self.resolveComponent(testComponent) }
    private var resolvedDisplayedComponent: String { Self.resolveComponent(displayedComponent) }
    // Exercise questions may also carry an interactive activity payload
    // (format chosen by the AI); review/flashcard questions never do.
    private var usesComponentAnswer: Bool { activityType == "test" || !testComponent.isEmpty }
    private var questionFormat: String { J.str(displayedQuestion ?? [:], "format") }
    private var questionDetails: [String: Any] { J.dict(displayedQuestion?["details"]) ?? [:] }
    /// txt() du web (activity-runner.js) : l'IA envoie parfois les options en
    /// objets {text,label,…} ou en tableaux — tout est normalisé en texte.
    private func payloadText(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "" }
        if let s = v as? String { return s }
        if let b = v as? Bool { return b ? "true" : "false" }
        if let n = v as? NSNumber { return n.stringValue }
        if let arr = v as? [Any] {
            return arr.map { payloadText($0) }.filter { !$0.isEmpty }.joined(separator: " — ")
        }
        if let d = v as? [String: Any] {
            for k in ["text", "label", "title", "name", "item", "content", "value"] {
                let s = payloadText(d[k])
                if !s.isEmpty { return s }
            }
        }
        return "\(v)"
    }
    /// listOf() du web : scalaire → [scalaire], null → [].
    private func payloadList(_ v: Any?) -> [String] {
        guard let v, !(v is NSNull) else { return [] }
        let arr = v as? [Any] ?? [v]
        return arr.map { payloadText($0) }.filter { !$0.isEmpty }
    }
    /// optsOf() du web : options|choices|answers|propositions — première clé
    /// non nulle gagne (même sémantique que ?? en JS).
    private var testOptions: [String] {
        for key in ["options", "choices", "answers", "propositions"] {
            if let v = testPayload[key], !(v is NSNull) { return payloadList(v) }
        }
        return []
    }
    /// Statement V/F : payload.statement|text|question|affirmation|proposition
    /// — affiché au-dessus des boutons Vrai/Faux quand l'instruction ne le
    /// porte pas déjà.
    private var trueFalseStatement: String {
        for key in ["statement", "text", "question", "affirmation", "proposition"] {
            let s = payloadText(testPayload[key])
            if !s.isEmpty { return s }
        }
        return ""
    }
    private var testBlankCount: Int {
        // Marqueurs alignés sur le web : ___+ , {{…}} , [blank|trou|point|…]
        max(1, blankMarkerCount(blanksSource))
    }
    private var sessionId: String { J.str(session, "id") }
    private var method: String { J.str(session, "method") }
    private var chapterId: Int { J.int(session, "chapter_id") }
    private var progress: [String: Any] { J.dict(session["progress"]) ?? [:] }
    private var currentQuestion: [String: Any]? { J.dict(session["current_question"]) }
    private var displayedQuestion: [String: Any]? { result == nil ? currentQuestion : answeredQuestion }
    private var questionNumber: Int {
        guard let question = displayedQuestion else { return 1 }
        let id = J.str(question, "id")
        let questions = J.array(J.dict(session["content"])?["questions"])
        if let index = questions.firstIndex(where: { J.str($0, "id") == id }) { return index + 1 }
        return 1
    }
    private var adaptiveDifficulty: Bool {
        let options = J.dict(J.dict(session["content"])?["options"]) ?? [:]
        return activityType == "guided" && J.bool(options, "adaptive_difficulty")
    }
    private var debrief: [String: Any] { J.dict(J.dict(session["metrics"])?["debrief"]) ?? [:] }
    private var guidedHistory: [[String: Any]] { J.array(progress["history"]) }
    private var remainingQuestionIds: [Any] { progress["queue"] as? [Any] ?? [] }
    private var maxSessionMinutes: Int {
        let options = J.dict(J.dict(session["content"])?["options"]) ?? [:]
        return J.int(options, "max_minutes")
    }
    private func formatLeft(_ seconds: Int) -> String {
        String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
    private var strengths: [String] { debrief["strengths"] as? [String] ?? [] }
    private var weaknesses: [String] { debrief["weaknesses"] as? [String] ?? [] }

    var body: some View {
        NavigationStack {
            Group {
                if J.str(session, "status") == "awaiting_save" {
                    debriefView
                } else if J.str(session, "status") == "saved" {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                        Text("Séance enregistrée").font(.headline)
                        MarkdownText(text: J.str(session, "summary"), font: .callout).foregroundStyle(.secondary)
                    }
                    .padding()
                } else if activityType == "guided", !guidedHistory.isEmpty {
                    // Anciennes séances chat uniquement — les nouvelles
                    // séances guided sont des questions (exerciseView).
                    guidedView
                } else {
                    exerciseView
                }
            }
            .navigationTitle(activityType == "review" ? "Révision" : activityType == "guided" ? "Apprentissage" : "Exercices")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                if J.str(session, "status") == "active" {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Terminer") { Task { await finish() } }
                            .disabled(isWorking)
                    }
                }
            }
            .alert("Erreur", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        .frostedSheet()
        .task {
            // Relance le tuteur uniquement pour une ancienne séance chat en
            // attente de réponse ; les séances à questions n'ont pas d'historique.
            if activityType == "guided", !guidedHistory.isEmpty,
               guidedHistory.last?["role"] as? String == "user" {
                await sendGuidedMessage("")
            }
        }
    }

    private var exerciseView: some View {
        VStack(spacing: 0) {
            if let question = displayedQuestion {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Question \(questionNumber) · \(J.int(session, "question_count"))\(secondsLeft.map { " · ⏱ \(formatLeft($0))" } ?? "")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.theme.accent)
                        if adaptiveDifficulty {
                            Label("Difficulté ajustée à ta maîtrise et à tes dernières séances", systemImage: "slider.horizontal.3")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !J.str(question, "learn").isEmpty {
                            Text(J.str(question, "learn")).font(.caption).foregroundStyle(.secondary)
                        }
                        if questionFormat == "Image" {
                            let image = J.str(questionDetails, "image")
                            if !image.isEmpty {
                            if image.hasPrefix("http"), let url = URL(string: image) {
                                AsyncImage(url: url) { img in
                                    img.resizable().scaledToFit()
                                } placeholder: {
                                    ProgressView()
                                }
                                .frame(maxHeight: 260)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                Text(image).font(.callout).foregroundStyle(.secondary)
                            }
                            if !J.str(questionDetails, "caption").isEmpty {
                                Text(J.str(questionDetails, "caption")).font(.caption).foregroundStyle(.secondary)
                            }
                            }
                        }
                        if usesComponentAnswer {
                            // Le composant porte l'énoncé : titre distinct +
                            // instruction en markdown, sauf si le composant
                            // l'intègre déjà (texte à trous, statement V/F…).
                            if activityTitleDistinct {
                                Text(questionActivityTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(store.theme.accent)
                            }
                            if !componentConsumedInstruction && !instructionDisplayText.isEmpty {
                                MarkdownText(text: instructionDisplayText, font: .callout)
                            }
                        } else {
                            MarkdownText(
                                text: J.str(question, "question"),
                                font: questionFormat == "BigText" ? .title.weight(.bold) : .callout
                            )
                        }
                        if activityType == "review" {
                            if revealed {
                                MarkdownText(text: J.str(question, "answer"), font: .callout)
                                    .padding()
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                if !J.str(question, "hint").isEmpty {
                                    MarkdownText(text: "Indice : \(J.str(question, "hint"))", font: .caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Button("Afficher la réponse") { revealed = true }
                                    .buttonStyle(.bordered)
                            }
                        } else if result == nil && usesComponentAnswer {
                            testAnswerView
                        } else if result == nil {
                            TextEditor(text: $answer)
                                .frame(minHeight: 130)
                                .padding(6)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        if let result {
                            Label(
                                "\(J.bool(result, "correct") ? "Correct" : "À retravailler") · \(J.int(result, "score"))/100",
                                systemImage: J.bool(result, "correct") ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                            )
                            .foregroundStyle(J.bool(result, "correct") ? .green : .orange)
                            MarkdownText(text: J.str(result, "feedback"), font: .callout)
                            if !J.str(result, "hint").isEmpty {
                                MarkdownText(text: "Indice : \(J.str(result, "hint"))", font: .caption).foregroundStyle(.secondary)
                            }
                            if !J.str(question, "explanation").isEmpty {
                                MarkdownText(text: J.str(question, "explanation"), font: .callout)
                            }
                        }
                    }
                    .padding()
                }
                .frostedScrollSurface()

                if result != nil {
                    Button(remainingQuestionIds.isEmpty ? "Voir le bilan" : "Continuer") {
                        advance()
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                } else if activityType == "review" {
                    HStack {
                        gradeButton("↓ Peu compris", quality: 2)
                        gradeButton("→ Compris", quality: 4)
                        gradeButton("↑ Parfait", quality: 5)
                    }
                    .padding()
                } else {
                    Button("Valider la réponse") { Task { await submitAnswer(question) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(isWorking || !canSubmitAnswer)
                        .padding()
                }
            } else {
                VStack(spacing: 16) {
                    ProgressView(value: Double(J.int(session, "correct_count")), total: Double(max(1, J.int(session, "question_count"))))
                    Text("Toutes les questions sont traitées. Affichez le bilan de séance.")
                        .multilineTextAlignment(.center)
                    Button("Afficher le bilan") { Task { await finish() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(isWorking)
                }
                .padding()
            }
        }
        .overlay {
            if isWorking {
                HStack(spacing: 8) {
                    #if os(iOS)
                    AILoadingOrb(size: 20)
                    #else
                    ProgressView().controlSize(.small)
                    #endif
                    Text("L'IA travaille…")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
            }
        }
        .onAppear {
            if maxSessionMinutes > 0 && secondsLeft == nil {
                secondsLeft = maxSessionMinutes * 60
            }
        }
        .onReceive(sessionTimer) { _ in
            guard var left = secondsLeft, left > 0 else { return }
            left -= 1
            secondsLeft = left
            if left <= 0 { Task { await finish() } }
        }
    }

    @ViewBuilder
    private var testAnswerView: some View {
        switch resolvedTestComponent {
        case "SingleChoice":
            ForEach(Array(testOptions.enumerated()), id: \.offset) { index, option in
                Button {
                    selectedChoice = index
                } label: {
                    HStack {
                        Text(option)
                        Spacer()
                        if selectedChoice == index { Image(systemName: "checkmark") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(selectedChoice == index ? store.theme.accent : .secondary)
            }
        case "MultipleChoice":
            ForEach(Array(testOptions.enumerated()), id: \.offset) { index, option in
                Button {
                    if selectedChoices.contains(index) {
                        selectedChoices.remove(index)
                    } else {
                        selectedChoices.insert(index)
                    }
                } label: {
                    HStack {
                        Text(option)
                        Spacer()
                        if selectedChoices.contains(index) { Image(systemName: "checkmark") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(selectedChoices.contains(index) ? store.theme.accent : .secondary)
            }
        case "TrueFalse":
            let stmt = trueFalseStatement
            if !stmt.isEmpty {
                MarkdownText(text: stmt, font: .callout)
                    .padding(.bottom, 2)
            }
            ForEach([true, false], id: \.self) { value in
                Button(value ? "Vrai" : "Faux") {
                    selectedTrueFalse = value
                }
                .buttonStyle(.bordered)
                .tint(selectedTrueFalse == value ? store.theme.accent : .secondary)
            }
        case "FillBlanks":
            // Repli web : aucune source à trouer → réponse libre (textarea).
            if blanksSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                TextEditor(text: $answer)
                    .frame(minHeight: 110)
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if answer.isEmpty {
                            Text(questionInstruction.isEmpty ? "Votre réponse…" : questionInstruction)
                                .font(.callout).foregroundStyle(.tertiary)
                                .padding(.horizontal, 10).padding(.vertical, 12)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                // La phrase à trous doit être visible — sinon les champs
                // n'ont aucun contexte. MarkdownText gère tableaux/gras.
                MarkdownText(text: blanksSource, font: .callout)
                    .padding(.bottom, 2)
                ForEach(0..<testBlankCount, id: \.self) { index in
                    TextField("Trou \(index + 1)", text: Binding(
                        get: { testBlankAnswers[index] ?? "" },
                        set: { testBlankAnswers[index] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                }
            }
        default:
            TextEditor(text: $answer)
                .frame(minHeight: 130)
        }
    }

    private var canSubmitAnswer: Bool {
        if !usesComponentAnswer { return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch resolvedTestComponent {
        case "SingleChoice": return selectedChoice != nil
        case "MultipleChoice": return !selectedChoices.isEmpty
        case "TrueFalse": return selectedTrueFalse != nil
        case "FillBlanks":
            if blanksSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return (0..<testBlankCount).allSatisfy {
                !(testBlankAnswers[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        default: return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func testAnswer() -> Any {
        switch resolvedTestComponent {
        case "SingleChoice":
            return ["index": selectedChoice ?? -1]
        case "MultipleChoice":
            return ["indexes": selectedChoices.sorted()]
        case "TrueFalse":
            if let selectedTrueFalse { return ["value": selectedTrueFalse] }
            return [:]
        case "FillBlanks":
            if blanksSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ["blanks": [answer]]
            }
            return ["blanks": (0..<testBlankCount).map { testBlankAnswers[$0] ?? "" }]
        default:
            return ["text": answer]
        }
    }

    private var guidedView: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(guidedHistory.enumerated()), id: \.offset) { index, item in
                            HStack {
                                if J.str(item, "role") == "user" { Spacer(minLength: 30) }
                                MarkdownText(text: J.str(item, "content"), font: .callout)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .background(J.str(item, "role") == "user" ? store.theme.accent.opacity(0.18) : Color.secondary.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 14))
                                if J.str(item, "role") != "user" { Spacer(minLength: 30) }
                            }
                            .id(index)
                        }
                    }
                    .padding()
                }
                .frostedScrollSurface()
                .onChange(of: guidedHistory.count) { _, count in
                    if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }
            HStack {
                TextField("Ta réponse ou ta question…", text: $answer, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button {
                    let message = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !message.isEmpty else { return }
                    answer = ""
                    Task { await sendGuidedMessage(message) }
                } label: {
                    Image(systemName: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)
            }
            .padding()
        }
    }

    private var debriefView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(J.int(session, "points"))")
                        .font(.largeTitle.bold())
                        .foregroundStyle(store.theme.accent)
                    Text("points · \(Int((session["score"] as? NSNumber)?.doubleValue ?? 0))% · \(J.int(session, "duration_seconds") / 60) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                MarkdownText(text: J.str(debrief, "summary").isEmpty ? J.str(session, "summary") : J.str(debrief, "summary"), font: .body)
                if !strengths.isEmpty {
                    Text("Points maîtrisés").font(.headline)
                    ForEach(Array(strengths.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "checkmark.circle").foregroundStyle(.green)
                            MarkdownText(text: item, font: .callout)
                        }
                    }
                }
                if !weaknesses.isEmpty {
                    Text("À revoir").font(.headline)
                    ForEach(Array(weaknesses.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "arrow.uturn.backward.circle").foregroundStyle(.orange)
                            MarkdownText(text: item, font: .callout)
                        }
                    }
                }
                if !J.str(debrief, "next_step").isEmpty {
                    MarkdownText(text: "Prochaine étape : \(J.str(debrief, "next_step"))", font: .callout)
                }
                Text("Enregistrez pour conserver cette séance dans l’historique, ou supprimez-la.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Supprimer", role: .destructive) { Task { await discardSession() } }
                    Spacer()
                    Button("Enregistrer") { Task { await saveSession() } }
                        .buttonStyle(.borderedProminent)
                }
                .disabled(isWorking)
            }
            .padding()
        }
        .frostedScrollSurface()
    }

    private func gradeButton(_ title: String, quality: Int) -> some View {
        Button(title) { Task { await submitGrade(quality) } }
            .buttonStyle(.bordered)
            .disabled(!revealed || isWorking)
    }

    private func submitAnswer(_ question: [String: Any]) async {
        await submit(
            question: question,
            payload: [
                "answer": usesComponentAnswer ? testAnswer() : answer,
                "response_seconds": Int(Date().timeIntervalSince(questionStartedAt)),
            ]
        )
    }

    private func submitGrade(_ quality: Int) async {
        guard let question = currentQuestion else { return }
        await submit(
            question: question,
            payload: ["quality": quality, "response_seconds": Int(Date().timeIntervalSince(questionStartedAt))]
        )
    }

    private func submit(question: [String: Any], payload: [String: Any]) async {
        isWorking = true
        defer { isWorking = false }
        do {
            var request = payload
            request["session_id"] = sessionId
            request["question_id"] = J.str(question, "id")
            let response = try await store.api.learning("session-answer", request)
            answeredQuestion = question
            result = J.dict(response["result"])
            #if os(iOS)
            if ["test", "exercise"].contains(activityType),
               let answerResult = J.dict(response["result"]), answerResult["correct"] != nil {
                LumarisHaptics.answerResult(correct: J.bool(answerResult, "correct"))
            }
            #endif
            session = J.dict(response["session"]) ?? session
            revealed = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func advance() {
        result = nil
        answeredQuestion = nil
        answer = ""
        selectedChoice = nil
        selectedChoices.removeAll()
        selectedTrueFalse = nil
        testBlankAnswers.removeAll()
        questionStartedAt = Date()
        if currentQuestion == nil { Task { await finish() } }
    }

    private func finish() async {
        isWorking = true
        defer { isWorking = false }
        do {
            session = try await store.api.learning("session-finish", ["session_id": sessionId])
            #if os(iOS)
            if !completionHapticSent {
                completionHapticSent = true
                LumarisHaptics.activityCompleted()
            }
            #endif
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func checkpoint(_ messages: [[String: Any]]) async throws {
        session = try await store.api.learning("session-checkpoint", [
            "session_id": sessionId,
            "progress": ["history": messages],
            "answers": messages,
            "response_seconds": max(0, Int(Date().timeIntervalSince(lastCheckpointAt))),
        ])
        lastCheckpointAt = Date()
    }

    private func sendGuidedMessage(_ message: String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let previous = guidedHistory
            var updated = previous
            if !message.isEmpty {
                updated.append(["role": "user", "content": message])
                try await checkpoint(updated)
            }
            let response = try await store.api.learning("learn", [
                "lesson_id": chapterId,
                "method": method,
                "history": previous,
                "message": message,
            ])
            updated.append(["role": "ai", "content": J.str(response, "reply")])
            try await checkpoint(updated)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveSession() async {
        isWorking = true
        defer { isWorking = false }
        do {
            session = try await store.api.learning("session-save", ["session_id": sessionId])
            if activityType == "guided", !guidedHistory.isEmpty {
                let transcript = guidedHistory.map {
                    "\((J.str($0, "role") == "user") ? "Student" : "Tutor"): \(J.str($0, "content"))"
                }.joined(separator: "\n")
                _ = try await store.api.learning("learn-debrief", [
                    "lesson_id": chapterId, "method": method, "transcript": transcript,
                ])
            }
            onFinished()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func discardSession() async {
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await store.api.learning("session-discard", ["session_id": sessionId])
            onFinished()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Exercise setup (count / duration / difficulty)

struct ExerciseSetupSheet: View {
    /// Chapitre lié optionnel : (lesson_id, label affiché).
    var focusChapters: [(id: Int, label: String)] = []
    let onStart: (Int, Int?, Int, Int, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var count = 6
    @State private var minutesText = ""
    @State private var difficulty = 3
    @State private var focusLessonId = 0
    @State private var keyboardInput = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Nombre de questions : \(count)", value: $count, in: 4...12)
                    TextField("Durée max (minutes, vide = aucune)", text: $minutesText)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    Picker("Difficulté (/5)", selection: $difficulty) {
                        ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Questions à saisie clavier", isOn: $keyboardInput)
                } footer: {
                    Text("Les exercices sont générés par l'IA à partir du cours du chapitre. Sans saisie clavier, seules des questions à correction instantanée sont générées (réponses, indices et justifications pré-calculés — aucune latence).")
                }
                if !focusChapters.isEmpty {
                    Section {
                        Picker("Chapitre lié (optionnel)", selection: $focusLessonId) {
                            Text("Aucun").tag(0)
                            ForEach(focusChapters, id: \.id) { c in
                                Text(c.label).tag(c.id)
                            }
                        }
                    } footer: {
                        Text("L'exercice appliquera la méthode/leçon choisie au contenu du chapitre (ex. paragraphes à rédiger).")
                    }
                }
            }
            .navigationTitle("Exercices")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Générer") {
                        let mins = Int(minutesText).map { max(1, min(600, $0)) }
                        onStart(count, mins, difficulty, focusLessonId, keyboardInput)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Exam setup (keyboard-input toggle)

struct ExamSetupSheet: View {
    let onStart: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var keyboardInput = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Questions à saisie clavier", isOn: $keyboardInput)
                } footer: {
                    Text("L'examen blanc pioche dans les activités générées du chapitre. Sans saisie clavier, seules les activités à correction instantanée sont servies (réponses, indices et justifications pré-calculés — aucune latence).")
                }
            }
            .navigationTitle("Examen blanc")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lancer") {
                        onStart(keyboardInput)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Rich markdown (:::encadrés, pipe tables, inline markdown)
// Mirrors the web ai-markup.js renderer: :::type boxes with colored titles,
// pipe tables as real grids, inline **bold**/*italic*/`code` via AttributedString.

struct MarkdownText: View {
    let text: String
    var accent: Color = Color(red: 0.55, green: 0.92, blue: 1.0)
    var font: Font = .callout
    @State private var copiedBlocks = Set<String>()

    private struct Block: Identifiable {
        let id: Int
        enum Kind { case markdown(String), box(String, String) }
        let kind: Kind
    }

    /// Port d'ai-markup.js extractBoxes : `:::type` ouvre un encadré, `:::` seul
    /// ferme. Imbrication gérée par profondeur ; un encadré jamais fermé est
    /// clôturé à la première frontière (titre #… ou filet ---/***/___) ou en
    /// fin de texte — le marqueur ne reste jamais visible. Les `:::` orphelins
    /// (sans ouverture) sont ignorés.
    private static func parse(_ text: String) -> [Block] {
        let lines = text.components(separatedBy: .newlines)
        var blocks: [Block] = []
        var buf: [String] = []
        var i = 0

        func flushBuf() {
            let s = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { blocks.append(Block(id: blocks.count, kind: .markdown(s))) }
            buf.removeAll()
        }
        func openType(_ line: String) -> String? {
            // /^:::[ \t]*([A-Za-zÀ-ÿ]+)[ \t]*$/ — la ligne entière = :::type
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix(":::") else { return nil }
            let rest = String(t.dropFirst(3))
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            guard !rest.isEmpty, rest.allSatisfy({ $0.isLetter }) else { return nil }
            return rest
        }
        func isClose(_ line: String) -> Bool {
            line.trimmingCharacters(in: .whitespaces) == ":::"
        }
        func isBoundary(_ line: String) -> Bool {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return false }
            if t.hasPrefix("#") {
                let hashes = t.prefix(while: { $0 == "#" }).count
                return hashes <= 6 && t.dropFirst(hashes).first == " "
            }
            // Filet horizontal : --- / *** / ___ (3+, espaces tolérés)
            let compact = t.replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "\t", with: "")
            guard compact.count >= 3, compact.allSatisfy({ "-*_".contains($0) }) else { return false }
            return Set(compact).count == 1
        }

        while i < lines.count {
            guard let type = openType(lines[i]) else {
                if !isClose(lines[i]) { buf.append(lines[i]) }
                i += 1
                continue
            }
            flushBuf()
            var depth = 1, j = i + 1, boundary = -1
            while j < lines.count && depth > 0 {
                if boundary < 0 && isBoundary(lines[j]) { boundary = j }
                if openType(lines[j]) != nil { depth += 1 }
                else if isClose(lines[j]) { depth -= 1 }
                j += 1
            }
            let end: Int, next: Int
            if depth == 0 { end = j - 1; next = j }
            else if boundary >= 0 { end = boundary; next = boundary }
            else { end = lines.count; next = lines.count }
            let inner = lines[(i + 1)..<end].joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { blocks.append(Block(id: blocks.count, kind: .box(type, inner))) }
            i = next
        }
        flushBuf()
        return blocks
    }

    /// Same normalization as the web boxClass(): lowercase, no accents, letters only.
    private static func normType(_ t: String) -> String {
        t.folding(options: .diacriticInsensitive, locale: nil)
            .lowercased().filter { $0.isLetter }
    }

    private static func boxInfo(_ type: String) -> (title: String, color: Color, dashed: Bool) {
        switch normType(type) {
        case "note", "retenir": return ("À retenir", Color(red: 0.55, green: 0.92, blue: 1.0), false)
        case "rappel": return ("Rappel", Color(red: 0.55, green: 0.92, blue: 1.0), false)
        case "important", "warning": return ("Important", Color(red: 0.98, green: 0.75, blue: 0.14), false)
        case "attention": return ("Attention", Color(red: 0.98, green: 0.75, blue: 0.14), false)
        case "piege": return ("Piège", Color(red: 0.98, green: 0.44, blue: 0.52), false)
        case "exemple", "example": return ("Exemple", Color(red: 0.43, green: 0.9, blue: 0.63), false)
        case "astuce", "tip": return ("Astuce", Color(red: 0.43, green: 0.9, blue: 0.63), false)
        case "methode", "method": return ("Méthode", Color(red: 0.77, green: 0.71, blue: 0.99), false)
        case "etapes": return ("Étapes", Color(red: 0.77, green: 0.71, blue: 0.99), false)
        case "formule", "formula", "calcul": return ("Formule", Color(red: 0.38, green: 0.65, blue: 0.98), false)
        case "definition": return ("Définition", Color(red: 0.38, green: 0.65, blue: 0.98), false)
        case "synthetise", "synthese", "resume", "summary": return ("Synthèse", Color(red: 0.96, green: 0.45, blue: 0.71), false)
        case "core", "idee": return ("Idée clé", Color(red: 0.96, green: 0.45, blue: 0.71), false)
        case "utile": return ("Utile", Color(red: 0.96, green: 0.45, blue: 0.71), false)
        case "question": return ("Question", Color.secondary, true)
        default: return ("Encadré", Color.secondary, false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Self.parse(text)) { block in
                switch block.kind {
                case .markdown(let s): MarkdownChunk(text: s, accent: accent, font: font)
                case .box(let type, let inner): boxView(type, inner)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func boxView(_ type: String, _ inner: String) -> some View {
        let info = Self.boxInfo(type)
        let isCopyBlock = ["copier", "copy", "acopier", "copyable"].contains(Self.normType(type))
        let copyKey = "\(Self.normType(type)):\(inner)"
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(isCopyBlock ? "Bloc à copier" : info.title)
                    .font(.caption.weight(.heavy))
                    .tracking(1.1)
                    .textCase(.uppercase)
                    .foregroundStyle(info.color)
                Spacer(minLength: 8)
                if isCopyBlock {
                    Button {
                        copyToClipboard(inner)
                        copiedBlocks.insert(copyKey)
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            copiedBlocks.remove(copyKey)
                        }
                    } label: {
                        Label(copiedBlocks.contains(copyKey) ? "Copié" : "Copier",
                              systemImage: copiedBlocks.contains(copyKey) ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel(copiedBlocks.contains(copyKey) ? "Bloc copié" : "Copier ce bloc")
                }
            }
            MarkdownText(text: inner, accent: accent, font: font)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 13))
        .overlay(alignment: .leading) {
            if info.dashed {
                RoundedRectangle(cornerRadius: 13)
                    .stroke(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            } else {
                RoundedRectangle(cornerRadius: 2)
                    .fill(info.color)
                    .frame(width: 3)
                    .padding(.vertical, 5)
            }
        }
    }

    private func copyToClipboard(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #endif
    }
}

/// Renders one markdown segment, splitting out pipe tables into real grids.
private struct MarkdownChunk: View {
    let text: String
    var accent: Color = Color(red: 0.55, green: 0.92, blue: 1.0)
    var font: Font = .callout

    private enum Element: Identifiable {
        case text(String)
        case table([String], [[String]])
        var id: Int {
            switch self {
            case .text(let s): return s.hashValue
            case .table(let h, _): return h.joined().hashValue
            }
        }
    }

    private static func splitCells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.contains("-") && t.allSatisfy { "|-: ".contains($0) }
    }

    private var elements: [Element] {
        let lines = text.components(separatedBy: .newlines)
        var out: [Element] = []
        var buf: [String] = []
        var i = 0
        func flush() {
            let s = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(.text(s)) }
            buf.removeAll()
        }
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|"), i + 1 < lines.count,
               lines[i + 1].trimmingCharacters(in: .whitespaces).hasPrefix("|"),
               Self.isSeparator(lines[i + 1]) {
                flush()
                var rows: [[String]] = []
                var j = i
                while j < lines.count,
                      lines[j].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let cells = Self.splitCells(lines[j])
                    if !Self.isSeparator(lines[j]) { rows.append(cells) }
                    j += 1
                }
                if rows.count >= 2 {
                    out.append(.table(rows[0], Array(rows.dropFirst())))
                } else if let only = rows.first {
                    out.append(.text(only.joined(separator: " | ")))
                }
                i = j
                continue
            }
            buf.append(line)
            i += 1
        }
        flush()
        return out
    }

    /// Une ligne de markdown bloc : titre, puce, citation, filet ou paragraphe.
    private struct MDLine: Identifiable {
        let id: Int
        enum K { case p, h(Int), b, n(Int), q, rule, code }
        let k: K
        let text: String
    }

    /// Découpe un segment en lignes classées — les marqueurs #, -, > et les
    /// filets sont interprétés au lieu de rester affichés en brut.
    private static func classify(_ s: String) -> [MDLine] {
        var out: [MDLine] = []
        var buf: [String] = []
        func flush() {
            let t = buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(MDLine(id: out.count, k: .p, text: t)) }
            buf.removeAll()
        }
        let lines = s.components(separatedBy: .newlines)
        var index = 0
        while index < lines.count {
            let raw = lines[index]
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { flush(); index += 1; continue }
            if t.hasPrefix("```") {
                flush()
                index += 1
                var code: [String] = []
                while index < lines.count && !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                out.append(MDLine(id: out.count, k: .code, text: code.joined(separator: "\n")))
                continue
            }
            if let m = t.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                flush()
                let level = t.prefix(while: { $0 == "#" }).count
                out.append(MDLine(id: out.count, k: .h(min(level, 6)),
                                  text: String(t[m.upperBound...]).trimmingCharacters(in: .whitespaces)))
            } else if let m = t.range(of: #"^(\d+)[.)]\s+"#, options: .regularExpression) {
                flush()
                let number = Int(t[..<m.upperBound].filter(\.isNumber)) ?? 1
                out.append(MDLine(id: out.count, k: .n(number),
                                  text: String(t[m.upperBound...]).trimmingCharacters(in: .whitespaces)))
            } else if t.range(of: #"^[-*•]\s+"#, options: .regularExpression) != nil || t == "-" || t == "*" || t == "•" {
                flush()
                var body = t
                if let r = body.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                    body = String(body[r.upperBound...])
                }
                out.append(MDLine(id: out.count, k: .b, text: body.trimmingCharacters(in: .whitespaces)))
            } else if t.hasPrefix(">") {
                flush()
                out.append(MDLine(id: out.count, k: .q,
                                  text: String(t.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else if t.range(of: #"^(-{3,}|\*{3,})$"#, options: .regularExpression) != nil {
                // ___+ reste un paragraphe (marqueurs de trous FillBlanks).
                flush()
                out.append(MDLine(id: out.count, k: .rule, text: ""))
            } else {
                buf.append(raw)
            }
            index += 1
        }
        flush()
        return out
    }

    /// Segments inline : texte normal, exposant ^…^, indice ~…~.
    /// Comme ai-markup.js : ~…~ ne doit pas manger les ~~barrés~~.
    private enum InlineKind { case normal, sup, sub }
    private struct InlineSeg { let kind: InlineKind; let text: String }

    private static func splitSuperSub(_ s: String) -> [InlineSeg] {
        var segs: [InlineSeg] = []
        var buf = ""
        var i = s.startIndex
        func flush() {
            if !buf.isEmpty { segs.append(InlineSeg(kind: .normal, text: buf)) }
            buf = ""
        }
        /// Prochain `marker` avant la fin de ligne — le contenu ne contient
        /// ni le marqueur ni de saut de ligne (mêmes bornes que le web).
        func findClose(_ from: String.Index, marker: Character) -> String.Index? {
            var j = from
            while j < s.endIndex {
                if s[j] == "\n" { return nil }
                if s[j] == marker { return j }
                j = s.index(after: j)
            }
            return nil
        }
        while i < s.endIndex {
            let c = s[i]
            if c == "~" {
                let next = s.index(after: i)
                // ~~ = double tilde (barré) → on le laisse intact pour
                // AttributedString, jamais interprété comme indice.
                if next < s.endIndex && s[next] == "~" {
                    buf.append("~~")
                    i = s.index(after: next)
                    continue
                }
                if let close = findClose(next, marker: "~"), close > next {
                    flush()
                    segs.append(InlineSeg(kind: .sub, text: String(s[next..<close])))
                    i = s.index(after: close)
                    continue
                }
            } else if c == "^" {
                let next = s.index(after: i)
                if let close = findClose(next, marker: "^"), close > next {
                    flush()
                    segs.append(InlineSeg(kind: .sup, text: String(s[next..<close])))
                    i = s.index(after: close)
                    continue
                }
            }
            buf.append(c)
            i = s.index(after: i)
        }
        flush()
        return segs
    }

    private static func replaceMathMatches(
        _ source: String,
        pattern: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let ns = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        var result = source
        for match in matches.reversed() {
            let groups = (1..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
            result = (result as NSString).replacingCharacters(in: match.range, with: transform(groups))
        }
        return result
    }

    private static func scripted(_ value: String, superscript: Bool) -> String {
        let map: [Character: Character] = superscript
            ? ["0":"⁰", "1":"¹", "2":"²", "3":"³", "4":"⁴", "5":"⁵", "6":"⁶", "7":"⁷", "8":"⁸", "9":"⁹", "+":"⁺", "-":"⁻", "=":"⁼", "(":"⁽", ")":"⁾", "n":"ⁿ", "i":"ⁱ"]
            : ["0":"₀", "1":"₁", "2":"₂", "3":"₃", "4":"₄", "5":"₅", "6":"₆", "7":"₇", "8":"₈", "9":"₉", "+":"₊", "-":"₋", "=":"₌", "(":"₍", ")":"₎", "a":"ₐ", "e":"ₑ", "i":"ᵢ", "n":"ₙ", "r":"ᵣ", "x":"ₓ"]
        let converted = String(value.map { map[$0] ?? $0 })
        return converted == value ? "\(superscript ? "^" : "_"){\(value)}" : converted
    }

    /// SwiftUI has no built-in TeX engine. Convert common inline/display TeX
    /// into readable Unicode math while preserving unsupported commands as text.
    private static func formatMath(_ source: String) -> String {
        let delimited = replaceMathMatches(
            source,
            pattern: #"(\\\(([\s\S]*?)\\\))|(\\\[([\s\S]*?)\\\])|(\$([^$\n]+)\$)"#
        ) { groups in
            let value = [1, 3, 5]
                .compactMap { groups.indices.contains($0) ? groups[$0] : nil }
                .first(where: { !$0.isEmpty }) ?? ""
            return formatTex(value)
        }
        return delimited
    }

    private static func formatTex(_ source: String) -> String {
        var value = source
        value = value.replacingOccurrences(of: #"\\(?:begin|end)\{[^}]+\}"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\\(?:left|right|displaystyle|textstyle|limits)\b"#, with: "", options: .regularExpression)
        value = replaceMathMatches(value, pattern: #"\\frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}"#) { "\($0[0])⁄\($0[1])" }
        value = replaceMathMatches(value, pattern: #"\\sqrt\s*\{([^{}]*)\}"#) { "√\($0[0])" }
        for (command, replacement) in [("\\mathbb{R}", "ℝ"), ("\\mathbb{N}", "ℕ"), ("\\mathbb{Z}", "ℤ"), ("\\mathbb{Q}", "ℚ"), ("\\mathbb{C}", "ℂ")] {
            value = value.replacingOccurrences(of: command, with: replacement)
        }
        value = replaceMathMatches(value, pattern: #"\\(?:mathrm|mathbf|text|operatorname)\{([^{}]*)\}"#) { $0[0] }

        let symbols: [(String, String)] = [
            ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
            ("\\epsilon", "ε"), ("\\theta", "θ"), ("\\lambda", "λ"), ("\\mu", "μ"),
            ("\\pi", "π"), ("\\rho", "ρ"), ("\\sigma", "σ"), ("\\phi", "φ"),
            ("\\omega", "ω"), ("\\Gamma", "Γ"), ("\\Delta", "Δ"), ("\\Sigma", "Σ"),
            ("\\Omega", "Ω"), ("\\times", "×"), ("\\cdot", "·"), ("\\div", "÷"),
            ("\\leq", "≤"), ("\\le", "≤"), ("\\geq", "≥"), ("\\ge", "≥"),
            ("\\neq", "≠"), ("\\approx", "≈"), ("\\equiv", "≡"), ("\\to", "→"),
            ("\\rightarrow", "→"), ("\\Rightarrow", "⇒"), ("\\Leftrightarrow", "⇔"),
            ("\\infty", "∞"), ("\\in", "∈"), ("\\notin", "∉"), ("\\subset", "⊂"),
            ("\\cup", "∪"), ("\\cap", "∩"), ("\\forall", "∀"), ("\\exists", "∃"),
            ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"), ("\\partial", "∂"),
            ("\\nabla", "∇"), ("\\degree", "°"), ("\\%", "%"), ("\\,", " "),
            ("\\cdots", "…"), ("\\dots", "…"), ("\\land", "∧"), ("\\lor", "∨"),
            ("\\neg", "¬"), ("\\mid", "|"), ("\\;", " "), ("\\quad", "  "),
            ("\\qquad", "    "),
        ]
        for (command, replacement) in symbols {
            value = value.replacingOccurrences(of: command, with: replacement)
        }
        value = replaceMathMatches(value, pattern: #"\^\{([^{}]+)\}"#) { scripted($0[0], superscript: true) }
        value = replaceMathMatches(value, pattern: #"_\{([^{}]+)\}"#) { scripted($0[0], superscript: false) }
        value = replaceMathMatches(value, pattern: #"\^([0-9])"#) { scripted($0[0], superscript: true) }
        value = replaceMathMatches(value, pattern: #"_([0-9])"#) { scripted($0[0], superscript: false) }
        value = value.replacingOccurrences(of: #"\\([A-Za-z]+)"#, with: "$1", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\\([{}_%])"#, with: "$1", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func inlineText(_ s: String, f: Font? = nil) -> Text {
        let resolved = f ?? font
        let formatted = Self.formatMath(s)
        let segs = Self.splitSuperSub(formatted)
        // Un seul segment normal → chemin direct (cas le plus fréquent).
        if segs.count == 1, segs[0].kind == .normal {
            if let attr = try? AttributedString(
                markdown: formatted,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            ) {
                return Text(attr).font(resolved).foregroundStyle(.primary)
            }
            return Text(formatted).font(resolved).foregroundStyle(.primary)
        }
        var out = Text("")
        for seg in segs {
            switch seg.kind {
            case .normal:
                if let attr = try? AttributedString(
                    markdown: seg.text,
                    options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                ) {
                    out = out + Text(attr).font(resolved).foregroundStyle(.primary)
                } else {
                    out = out + Text(seg.text).font(resolved).foregroundStyle(.primary)
                }
            case .sup, .sub:
                var attr = AttributedString(seg.text)
                // Attributs SwiftUI : décalage de base + taille réduite,
                // comme <sup>/<sub> du web.
                attr.baselineOffset = seg.kind == .sup ? 5 : -3
                out = out + Text(attr).font(resolved).foregroundStyle(.primary)
            }
        }
        return out
    }

    @ViewBuilder
    private func markdownBlock(_ s: String) -> some View {
        ForEach(Self.classify(s)) { line in
            switch line.k {
            case .p:
                inlineText(line.text)
            case .h(let level):
                inlineText(line.text, f: level <= 1 ? .title3.weight(.bold)
                    : level == 2 ? .headline
                    : .subheadline.weight(.semibold))
                    .padding(.top, 4)
            case .b:
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(accent)
                    inlineText(line.text)
                }
                .padding(.leading, 2)
            case .n(let number):
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(number).").foregroundStyle(accent).fontWeight(.semibold)
                    inlineText(line.text)
                }
                .padding(.leading, 2)
            case .q:
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1).fill(accent.opacity(0.6)).frame(width: 3)
                    inlineText(line.text).foregroundStyle(.secondary).italic()
                }
                .padding(.vertical, 2)
            case .rule:
                Divider()
            case .code:
                ScrollView(.horizontal) {
                    Text(line.text)
                        .font(.system(size: 13, weight: .regular, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                }
                .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }
        }
        .textSelection(.enabled)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(elements.enumerated()), id: \.offset) { _, el in
                switch el {
                case .text(let s):
                    markdownBlock(s)
                case .table(let header, let rows):
                    tableView(header, rows)
                }
            }
        }
    }

    private func tableView(_ header: [String], _ rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, h in
                        Text(h).font(font.weight(.bold)).foregroundStyle(.primary)
                    }
                }
                Divider().gridCellUnsizedAxes([.horizontal])
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell).font(font).foregroundStyle(.primary)
                        }
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}
