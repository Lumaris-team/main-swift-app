import SwiftUI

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
                    start("exercise")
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
                    start("test")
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

    private func start(_ activity: String) {
        loading = true
        error = nil
        Task {
            defer { loading = false }
            do {
                let result = try await store.api.learning("session-start", [
                    "lesson_id": J.int(chapter, "lesson_id"),
                    "activity_type": activity,
                ])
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
    @State private var questionStartedAt = Date()
    @State private var lastCheckpointAt = Date()
    let onFinished: () -> Void

    init(store: WorkspaceStore, session: [String: Any], onFinished: @escaping () -> Void) {
        self.store = store
        self.onFinished = onFinished
        _session = State(initialValue: session)
    }

    private var activityType: String { J.str(session, "activity_type") }
    private var testActivity: [String: Any] { J.dict(currentQuestion?["activity"]) ?? [:] }
    private var testPayload: [String: Any] { J.dict(testActivity["payload"]) ?? [:] }
    private var testComponent: String { J.str(testActivity, "component") }
    private var testOptions: [String] { J.array(testPayload["options"]).compactMap { $0 as? String } }
    private var testBlankCount: Int {
        max(1, J.str(testPayload, "text").components(separatedBy: "___").count - 1)
    }
    private var sessionId: String { J.str(session, "id") }
    private var method: String { J.str(session, "method") }
    private var chapterId: Int { J.int(session, "chapter_id") }
    private var progress: [String: Any] { J.dict(session["progress"]) ?? [:] }
    private var currentQuestion: [String: Any]? { J.dict(session["current_question"]) }
    private var displayedQuestion: [String: Any]? { result == nil ? currentQuestion : answeredQuestion }
    private var debrief: [String: Any] { J.dict(J.dict(session["metrics"])?["debrief"]) ?? [:] }
    private var guidedHistory: [[String: Any]] { J.array(progress["history"]) }
    private var remainingQuestionIds: [Any] { progress["queue"] as? [Any] ?? [] }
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
                        Text(J.str(session, "summary")).foregroundStyle(.secondary)
                    }
                    .padding()
                } else if activityType == "guided" {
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
            if activityType == "guided", guidedHistory.isEmpty {
                await sendGuidedMessage("")
            } else if activityType == "guided", guidedHistory.last?["role"] as? String == "user" {
                await sendGuidedMessage("")
            }
        }
    }

    private var exerciseView: some View {
        VStack(spacing: 0) {
            if let question = displayedQuestion {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Question \(J.int(progress, "event_index") + 1) · \(J.int(session, "question_count"))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.theme.accent)
                        if !J.str(question, "learn").isEmpty {
                            Text(J.str(question, "learn")).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(J.str(question, "question"))
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if activityType == "review" {
                            if revealed {
                                Text(J.str(question, "answer"))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                if !J.str(question, "hint").isEmpty {
                                    Text("Indice : \(J.str(question, "hint"))").font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Button("Afficher la réponse") { revealed = true }
                                    .buttonStyle(.bordered)
                            }
                        } else if result == nil && activityType == "test" {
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
                            Text(J.str(result, "feedback"))
                            if !J.str(result, "hint").isEmpty {
                                Text("Indice : \(J.str(result, "hint"))").font(.caption).foregroundStyle(.secondary)
                            }
                            if !J.str(question, "explanation").isEmpty {
                                Text(J.str(question, "explanation")).font(.callout)
                            }
                        }
                    }
                    .padding()
                }
                .frostedScrollSurface()

                if let result {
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
            if isWorking { ProgressView().padding().background(.regularMaterial, in: Capsule()) }
        }
    }

    @ViewBuilder
    private var testAnswerView: some View {
        switch testComponent {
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
            ForEach([true, false], id: \.self) { value in
                Button(value ? "Vrai" : "Faux") {
                    selectedTrueFalse = value
                }
                .buttonStyle(.bordered)
                .tint(selectedTrueFalse == value ? store.theme.accent : .secondary)
            }
        case "FillBlanks":
            ForEach(0..<testBlankCount, id: \.self) { index in
                TextField("Réponse \(index + 1)", text: Binding(
                    get: { testBlankAnswers[index] ?? "" },
                    set: { testBlankAnswers[index] = $0 }
                ))
                .textFieldStyle(.roundedBorder)
            }
        default:
            TextEditor(text: $answer)
                .frame(minHeight: 130)
        }
    }

    private var canSubmitAnswer: Bool {
        if activityType != "test" { return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch testComponent {
        case "SingleChoice": return selectedChoice != nil
        case "MultipleChoice": return !selectedChoices.isEmpty
        case "TrueFalse": return selectedTrueFalse != nil
        case "FillBlanks":
            return (0..<testBlankCount).allSatisfy {
                !(testBlankAnswers[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        default: return !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func testAnswer() -> Any {
        switch testComponent {
        case "SingleChoice":
            return ["index": selectedChoice ?? -1]
        case "MultipleChoice":
            return ["indexes": selectedChoices.sorted()]
        case "TrueFalse":
            if let selectedTrueFalse { return ["value": selectedTrueFalse] }
            return [:]
        case "FillBlanks":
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
                                Text(J.str(item, "content"))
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
                .onChange(of: guidedHistory.count) { count in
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
                Text(J.str(debrief, "summary").isEmpty ? J.str(session, "summary") : J.str(debrief, "summary"))
                    .font(.body)
                if !strengths.isEmpty {
                    Text("Points maîtrisés").font(.headline)
                    ForEach(Array(strengths.enumerated()), id: \.offset) { _, item in
                        Label(item, systemImage: "checkmark.circle")
                    }
                }
                if !weaknesses.isEmpty {
                    Text("À revoir").font(.headline)
                    ForEach(Array(weaknesses.enumerated()), id: \.offset) { _, item in
                        Label(item, systemImage: "arrow.uturn.backward.circle")
                    }
                }
                if !J.str(debrief, "next_step").isEmpty {
                    Text("Prochaine étape : \(J.str(debrief, "next_step"))")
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
                "answer": activityType == "test" ? testAnswer() : answer,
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
            if activityType == "guided" {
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
