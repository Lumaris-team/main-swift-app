import SwiftUI

/// Matières tab — subject cards → chapter list → chapter detail/editor.
struct SubjectsView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var selectedSubject: [String: Any]?
    @State private var selectedChapter: [String: Any]?
    @State private var newSubject = false
    @State private var showGlobalSynthesis = false

    var body: some View {
        NavigationStack {
            List {
                Section("Révision") {
                    Button { showGlobalSynthesis = true } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Synthèse · Révision globale").font(.body.weight(.semibold))
                                Text("Cours récents · exercices rapides ou flashcards")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(store.theme.accent)
                        }
                    }.listRowBackground(Color.clear)
                }

                Section("Matières") {
                    if store.subjects.isEmpty && !store.isLoading {
                        ContentUnavailableView("Aucune matière", systemImage: "book.closed",
                                               description: Text("Créez votre première matière avec +."))
                            .listRowBackground(Color.clear)
                    }
                    ForEach(store.subjects, id: \.self.subjectRowId) { s in
                        Button {
                            selectedSubject = s
                        } label: {
                            HStack(spacing: 12) {
                                Text(String(J.str(s, "subject_name").prefix(1)).uppercased())
                                    .font(.title3.weight(.bold))
                                    .frame(width: 44, height: 44)
                                    .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(J.str(s, "subject_name")).font(.body.weight(.medium))
                                    let chs = store.chaptersOf(J.int(s, "subject_id"))
                                    Text("\(chs.count) chapitre\(chs.count > 1 ? "s" : "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .themeCard()
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle("Matières")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { newSubject = true } label: { Image(systemName: "plus") }
                }
            }
            .refreshable { await store.loadAll() }
            .sheet(item: Binding(
                get: { selectedSubject.map { IdentifiedSubject(id: String(J.int($0, "subject_id")), row: $0) } },
                set: { if $0 == nil { selectedSubject = nil } }
            )) { item in
                SubjectDetailView(store: store, subject: item.row) { sel in
                    selectedSubject = nil
                    selectedChapter = sel
                }
            }
            .sheet(item: Binding(
                get: { selectedChapter.map { IdentifiedChapter(id: String(J.int($0, "lesson_id")), row: $0) } },
                set: { if $0 == nil { selectedChapter = nil } }
            )) { item in
                ChapterDetailView(store: store, chapter: item.row) { selectedChapter = nil }
            }
            .sheet(isPresented: $newSubject) {
                SubjectEditorView(store: store) { newSubject = false }
            }
            .sheet(isPresented: $showGlobalSynthesis) {
                GlobalSynthesisView(store: store)
            }
        }
    }
}

private struct IdentifiedSubject: Identifiable { let id: String; let row: [String: Any] }
private struct IdentifiedChapter: Identifiable { let id: String; let row: [String: Any] }

private extension Dictionary where Key == String, Value == Any {
    var subjectRowId: Int { J.int(self, "subject_id") }
}

// MARK: - Subject detail

struct SubjectDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let subject: [String: Any]
    let onPickChapter: ([String: Any]?) -> Void
    @State private var editing = false
    @State private var newChapter = false
    @State private var confirmDelete = false
    @State private var showSynthesis = false
    @State private var showQuiz = false
    @State private var showSubjectErrors = false

    private var chapters: [[String: Any]] {
        store.chaptersOf(J.int(subject, "subject_id"))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Révision globale") {
                    Button { showSynthesis = true } label: {
                        Label("Synthèse de \(J.str(subject, "subject_name"))", systemImage: "sparkles")
                    }
                    Button { showSubjectErrors = true } label: {
                        Label("Journal des erreurs · \(MacSubjectErrorJournal.entries(subjects: [subject], chapters: chapters, subjectId: J.int(subject, "subject_id")).count)", systemImage: "exclamationmark.bubble")
                    }
                    Button { showQuiz = true } label: {
                        Label("Créer un LumaQuiz", systemImage: "sparkles.rectangle.stack")
                    }
                }
                Section {
                    LabeledContent("Nom", value: J.str(subject, "subject_name"))
                    if !J.str(subject, "ed_subject_code").isEmpty {
                        LabeledContent("Code ED", value: J.str(subject, "ed_subject_code"))
                    }
                }

                Section {
                    ForEach(chapters, id: \.self.lessonRowId) { c in
                        Button {
                            onPickChapter(c)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(J.str(c, "lesson_name")).foregroundStyle(.primary)
                                    HStack(spacing: 8) {
                                        if J.bool(c, "awaiting_evaluation") {
                                            Text("En attente d'évaluation")
                                                .font(.caption2).foregroundStyle(.orange)
                                        }
                                        let fcCount = ChapterDetailView.flashcards(of: c).count
                                        if fcCount > 0 {
                                            Label("\(fcCount)", systemImage: "rectangle.on.rectangle")
                                                .font(.caption2).foregroundStyle(store.theme.accent)
                                        }
                                    }
                                }
                                Spacer()
                                if let d = J.date(c, "tests_date") {
                                    Text("Test : \(J.fmtDate(d))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    Button { newChapter = true } label: {
                        Label("Ajouter un chapitre", systemImage: "plus")
                    }
                } header: {
                    Text("Chapitres (\(chapters.count))")
                }
            }
            .frostedScrollSurface()
            .navigationTitle(J.str(subject, "subject_name"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { onPickChapter(nil) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Modifier") { editing = true }
                        Button("Supprimer", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Supprimer la matière et ses chapitres ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    Task {
                        await store.deleteSubject(subjectId: J.int(subject, "subject_id"))
                        onPickChapter(nil)
                    }
                }
                Button("Annuler", role: .cancel) {}
            }
            .sheet(isPresented: $editing) {
                SubjectEditorView(store: store, subject: subject) { editing = false }
            }
            .sheet(isPresented: $newChapter) {
                ChapterEditorView(store: store, chapter: nil, subjectId: J.int(subject, "subject_id")) { newChapter = false }
            }
            .sheet(isPresented: $showSynthesis) {
                GlobalSynthesisView(store: store, subjectId: J.int(subject, "subject_id"),
                                    subjectName: J.str(subject, "subject_name"))
            }
            .sheet(isPresented: $showSubjectErrors) {
                MacSubjectErrorsView(store: store, subjectId: J.int(subject, "subject_id"))
            }
            .sheet(isPresented: $showQuiz) {
                MacLumaQuizView(store: store, subjectID: J.int(subject, "subject_id"),
                                subjectName: J.str(subject, "subject_name"))
            }
        }
        .frostedSheet()
    }
}

// MARK: - Chapter detail

struct ChapterDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let onClose: () -> Void
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var revealed: Set<Int> = []
    @State private var askQuestion = ""
    @State private var askAnswer = ""
    @State private var askError: String?
    @State private var askBusy = false
    @State private var askCategories: [String: Any] = [:]
    @State private var askCategory = "basic"
    @State private var askModel = ""
    @State private var askQuota = ""
    @State private var showAskPreferences = false
    @State private var showGrapher = false
    @State private var showQuiz = false
    @State private var showSubjectErrors = false
    @AppStorage("ai.chat.style") private var chatStyle = "balanced"
    @AppStorage("ai.chat.detail") private var chatDetail = "balanced"
    @AppStorage("ai.chat.language") private var chatLanguage = "auto"
    @AppStorage("ai.chat.presentation") private var chatPresentation = "structured"
    @AppStorage("ai.chat.customInstructions") private var chatCustomInstructions = ""

    private var askCategoryNames: [String] {
        let rows = J.dict(askCategories["categorizedModels"]) ?? [:]
        return rows.keys.filter { $0 != "pictures" && !J.array(rows[$0]).isEmpty }.sorted()
    }

    private var askModels: [AIChatModel] {
        let rows = J.dict(askCategories["categorizedModels"]) ?? [:]
        return J.array(rows[askCategory]).compactMap { row in
            let id = J.str(row, "id")
            guard !id.isEmpty else { return nil }
            return AIChatModel(id: id, name: J.str(row, "name"), brand: J.str(row, "brand"),
                               provider: J.optStr(row, "provider") ?? "workers",
                               nativeId: J.optStr(row, "nativeId") ?? id,
                               limits: J.str(row, "limitSummary"))
        }
    }

    private var selectedAskModel: AIChatModel? {
        askModels.first { $0.id == askModel } ?? askModels.first
    }

    private var askPreferences: [String: Any] {
        ["style": chatStyle, "detail": chatDetail, "language": chatLanguage,
         "presentation": chatPresentation,
         "customInstructions": String(chatCustomInstructions.prefix(1600))]
    }

    private func loadAskModels() async {
        askCategories = (try? await store.api.aiCategories()) ?? [:]
        let names = askCategoryNames
        askCategory = names.contains("basic") ? "basic" : (names.first ?? "basic")
        if let model = selectedAskModel { askModel = model.id }
    }

    private func askAI() async {
        let question = askQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !askBusy else { return }
        askBusy = true
        askError = nil
        defer { askBusy = false }
        do {
            var payload: [String: Any] = ["lesson_id": J.int(chapter, "lesson_id"),
                                          "question": question, "preferences": askPreferences]
            if let model = selectedAskModel?.id { payload["model"] = model }
            let result = try await store.api.learning("ask", payload)
            askAnswer = J.str(result, "answer")
        } catch {
            askError = error.localizedDescription
        }
    }

    /// Parse the `flashcards` JSON column → [{front, back, ...}].
    static func flashcards(of chapter: [String: Any]) -> [[String: Any]] {
        let raw = J.str(chapter, "flashcards")
        guard !raw.isEmpty, raw != "[]",
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let dict = json as? [String: Any], let cards = dict["cards"] as? [[String: Any]] { return cards }
        if let arr = json as? [[String: Any]] { return arr }
        return []
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text(J.str(chapter, "lesson_name")).font(.title3.weight(.semibold))
                        Spacer()
                        if J.bool(chapter, "awaiting_evaluation") {
                            Text("Évaluation attendue").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }

                ChapterLearningSection(store: store, chapter: chapter)

                Section("Outils du chapitre") {
                    Button {
                        showGrapher = true
                    } label: {
                        Label("Ouvrir le grapheur de cette matière", systemImage: "chart.xyaxis.line")
                    }
                    Text("Les études peuvent porter un titre, des explications et être enregistrées dans la matière ou exportées en fichier JSON.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button { showQuiz = true } label: {
                        Label("Créer un LumaQuiz sur ce chapitre", systemImage: "sparkles.rectangle.stack")
                    }
                    Button { showSubjectErrors = true } label: {
                        Label("Journal des erreurs de la matière", systemImage: "exclamationmark.bubble")
                    }
                }

                Section("Questionner l’IA sur ce chapitre") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("La réponse utilise le contenu et les informations de ce chapitre.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Picker("Type", selection: $askCategory) {
                                ForEach(askCategoryNames, id: \.self) { Text(askCategoryLabel($0)).tag($0) }
                            }
                            .onChange(of: askCategory) { _, _ in askModel = "" }
                            Spacer()
                            Button { showAskPreferences = true } label: {
                                Label("Personnaliser", systemImage: "slider.horizontal.3")
                            }
                            .buttonStyle(.borderless)
                        }
                        if let selected = selectedAskModel {
                            Picker("Modèle", selection: Binding(
                                get: { selected.id }, set: { askModel = $0 }
                            )) {
                                ForEach(askModels) { item in
                                    Text("\(item.brand) · \(item.name)").tag(item.id)
                                }
                            }
                            if !selected.limits.isEmpty {
                                Text(selected.limits).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                            }
                            Text(askQuota).font(.caption2).foregroundStyle(.secondary)
                                .task(id: selected.id) {
                                    askQuota = "Lecture des quotas…"
                                    let value = try? await store.api.aiQuota(provider: selected.provider,
                                                                             model: selected.nativeId)
                                    if !Task.isCancelled { askQuota = value ?? "Quotas indisponibles" }
                                }
                        } else {
                            Text("Aucun modèle texte disponible.").font(.caption).foregroundStyle(.secondary)
                        }
                        TextField("Ta question…", text: $askQuestion, axis: .vertical)
                            .lineLimit(2...5)
                        Button {
                            Task { await askAI() }
                        } label: {
                            Label(askBusy ? "Réflexion…" : "Envoyer", systemImage: "arrow.up.circle.fill")
                        }
                        .disabled(askBusy || selectedAskModel == nil || askQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let askError {
                            Text(askError).font(.caption).foregroundStyle(.red)
                        }
                        if !askAnswer.isEmpty {
                            HStack {
                                Text("Réponse").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Spacer()
                                AICopyAction(text: askAnswer, title: "Copier la réponse")
                            }
                            AIMessageBody(text: askAnswer)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                Section("Infos") {
                    LabeledContent("Matière", value: store.subjectName(J.int(chapter, "subject_id")))
                    if let d = J.date(chapter, "session_date") {
                        LabeledContent("Séance", value: J.fmtDate(d))
                    }
                    if let d = J.date(chapter, "tests_date") {
                        LabeledContent("Prochain test", value: J.fmtDate(d))
                    }
                }

                if !J.str(chapter, "teacher_notes").isEmpty {
                    Section("Notes de la prof") {
                        Text(J.str(chapter, "teacher_notes")).font(.callout)
                    }
                }

                let courseDays = WorkspaceStore.courseDays(of: chapter)
                if !courseDays.isEmpty {
                    Section("Cours") {
                        ForEach(Array(courseDays.enumerated()), id: \.offset) { _, entry in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(entry.day == "legacy" ? "Date inconnue" : entry.day)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(store.theme.accent)
                                Text(entry.content).font(.callout).textSelection(.enabled)
                            }
                        }
                    }
                }

                if !J.str(chapter, "raw_lessons").isEmpty {
                    Section("Support de cours") {
                        Text(J.str(chapter, "raw_lessons"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                let fcCards = Self.flashcards(of: chapter)
                if !fcCards.isEmpty {
                    Section("Flashcards (\(fcCards.count)) — touchez pour retourner") {
                        ForEach(fcCards.indices, id: \.self) { i in
                            FlashcardRow(card: fcCards[i], index: i, accent: store.theme.accent, revealed: revealed.contains(i)) {
                                if revealed.contains(i) { revealed.remove(i) } else { revealed.insert(i) }
                            }
                        }
                    }
                }
            }
            .frostedScrollSurface()
            .navigationTitle("Chapitre")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { onClose() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Modifier") { editing = true }
                        Button("Supprimer", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Supprimer ce chapitre ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    Task {
                        await store.deleteChapter(lessonId: J.int(chapter, "lesson_id"))
                        onClose()
                    }
                }
                Button("Annuler", role: .cancel) {}
            }
            .sheet(isPresented: $editing) {
                ChapterEditorView(store: store, chapter: chapter) { editing = false }
            }
            .sheet(isPresented: $showAskPreferences) {
                AIChatPreferencesSheet(style: $chatStyle, detail: $chatDetail,
                                       language: $chatLanguage, presentation: $chatPresentation,
                                       customInstructions: $chatCustomInstructions)
            }
            .sheet(isPresented: $showGrapher) {
                NavigationStack {
                    MacGrapherView(store: store, initialSubjectID: J.int(chapter, "subject_id"))
                }
                .frame(minWidth: 1050, minHeight: 720)
            }
            .sheet(isPresented: $showQuiz) {
                MacLumaQuizView(store: store,
                                subjectID: J.int(chapter, "subject_id"),
                                subjectName: store.subjectName(J.int(chapter, "subject_id")),
                                chapterID: J.int(chapter, "lesson_id"),
                                chapterName: J.str(chapter, "lesson_name"))
            }
            .sheet(isPresented: $showSubjectErrors) {
                MacSubjectErrorsView(store: store, subjectId: J.int(chapter, "subject_id"))
            }
            .task { await loadAskModels() }
        }
        .frostedSheet()
    }

    private func askCategoryLabel(_ category: String) -> String {
        ["ai": "IA", "search-web": "Recherche web", "reasoning": "Raisonnement",
         "reasonning": "Raisonnement", "search_web": "Recherche web", "basic": "Standard"][category] ?? category
    }
}

private extension Dictionary where Key == String, Value == Any {
    var lessonRowId: Int { J.int(self, "lesson_id") }
}

// MARK: - Flashcard row (tap to flip)

private struct FlashcardRow: View {
    let card: [String: Any]
    let index: Int
    let accent: Color
    let revealed: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Carte \(index + 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                    Spacer()
                    if !J.str(card, "learn").isEmpty {
                        Text(J.str(card, "learn")).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let kind = J.optStr(card, "kind"), !kind.isEmpty {
                        Text(kind).font(.caption2).foregroundStyle(.secondary)
                    }
                    Image(systemName: revealed ? "eye.fill" : "eye")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(J.str(card, "front"))
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.leading)
                if revealed {
                    Divider()
                    Text(J.str(card, "back"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    if !J.str(card, "hint").isEmpty {
                        Text("Indice : \(J.str(card, "hint"))").font(.caption).foregroundStyle(.secondary)
                    }
                    if !J.str(card, "ai_commentary").isEmpty {
                        Text(J.str(card, "ai_commentary")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard(padding: 12)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
}

// MARK: - Subject editor

struct SubjectEditorView: View {
    @ObservedObject var store: WorkspaceStore
    var subject: [String: Any]? = nil
    let onDone: () -> Void

    @State private var name = ""
    @State private var edCode = ""
    @State private var edName = ""
    @State private var comments = ""
    @State private var teacherNotes = ""
    @State private var busy = false
    @State private var error: String?

    private var isNew: Bool { subject == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Matière") {
                    TextField("Nom", text: $name)
                    TextField("Code ED", text: $edCode)
                    TextField("Nom ED", text: $edName)
                }
                Section("Notes") {
                    TextField("Commentaires", text: $comments, axis: .vertical).lineLimit(2...4)
                    TextField("Notes de la prof — attentes & style de test", text: $teacherNotes, axis: .vertical).lineLimit(3...6)
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouvelle matière" : "Modifier la matière")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let s = subject else { return }
                name = J.str(s, "subject_name")
                edCode = J.str(s, "ed_subject_code")
                edName = J.str(s, "ed_subject_name")
                comments = J.str(s, "comments")
                teacherNotes = J.str(s, "teacher_notes")
            }
        }
        .frostedSheet()
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let fields: [String: Any] = [
            "subject_name": name.trimmingCharacters(in: .whitespaces),
            "ed_subject_code": edCode,
            "ed_subject_name": edName,
            "comments": comments,
            "teacher_notes": teacherNotes,
        ]
        do {
            if isNew { try await store.createSubject(fields: fields) }
            else if let s = subject { try await store.updateSubject(subjectId: J.int(s, "subject_id"), fields: fields) }
            onDone()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Chapter editor

struct ChapterEditorView: View {
    @ObservedObject var store: WorkspaceStore
    var chapter: [String: Any]? = nil
    var subjectId: Int = 0
    let onDone: () -> Void

    @State private var name = ""
    @State private var subject = 0
    @State private var desc = ""
    @State private var teacherNotes = ""
    @State private var bodyText = ""
    @State private var courseDays: [String: String] = [:]
    @State private var selectedCourseDay = "legacy"
    @State private var hasTest = false
    @State private var testDate = Date()
    @State private var hasSession = true
    @State private var sessionDate = Date()
    @State private var awaitingEval = false
    @State private var isYearly = false
    @State private var busy = false
    @State private var error: String?

    private var isNew: Bool { chapter == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Chapitre") {
                    TextField("Nom", text: $name)
                    Picker("Matière", selection: $subject) {
                        Text("—").tag(0)
                        ForEach(store.subjects, id: \.self.subjectRowId) { s in
                            Text(J.str(s, "subject_name")).tag(J.int(s, "subject_id"))
                        }
                    }

TextField("Description", text: $desc, axis: .vertical).lineLimit(2...4)
                }
                Section("Dates") {
                    Toggle("Date de séance", isOn: $hasSession)
                    if hasSession { DatePicker("Séance", selection: $sessionDate, displayedComponents: .date) }
                    Toggle("Prochain test", isOn: $hasTest)
                    if hasTest { DatePicker("Test", selection: $testDate, displayedComponents: .date) }
                    Toggle("En attente d'évaluation", isOn: $awaitingEval)
                    Toggle("Annuel", isOn: $isYearly)
                }
                Section("Notes") {
                    TextField("Notes de la prof — attentes & style de test", text: $teacherNotes, axis: .vertical).lineLimit(3...6)
                }
                Section("Cours") {
                    Button("Charger ou ajouter la séance choisie") {
                        selectCourseDay(for: sessionDate)
                    }
                    .font(.caption)
                    TextField("Corps du cours", text: $bodyText, axis: .vertical).lineLimit(5...12)
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouveau chapitre" : "Modifier le chapitre")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty || subject == 0)
                }
            }
            .onAppear {
                if let c = chapter {
                    name = J.str(c, "lesson_name")
                    subject = J.int(c, "subject_id")
                    desc = J.str(c, "lesson_description")
                    teacherNotes = J.str(c, "teacher_notes")
                    let entries = WorkspaceStore.courseDays(of: c)
                    courseDays = Dictionary(entries.map { ($0.day, $0.content) }, uniquingKeysWith: { first, _ in first })
                    let sessionDay = String(J.str(c, "session_date").prefix(10))
                    selectedCourseDay = courseDays[sessionDay] != nil
                        ? sessionDay
                        : entries.first(where: { $0.day != "legacy" })?.day ?? (courseDays["legacy"] != nil ? "legacy" : sessionDay)
                    bodyText = courseDays[selectedCourseDay] ?? ""
                    awaitingEval = J.bool(c, "awaiting_evaluation")
                    isYearly = J.bool(c, "is_yearly")
                    if let d = J.date(c, "tests_date") { hasTest = true; testDate = d }
                    if let d = J.date(c, "session_date") { hasSession = true; sessionDate = d }
                    else { hasSession = selectedCourseDay != "legacy" }
                    if let d = J.date(["date": selectedCourseDay], "date") { sessionDate = d }
                } else {
                    subject = subjectId
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy-MM-dd"
                    selectedCourseDay = formatter.string(from: sessionDate)
                }
            }
            .onChange(of: sessionDate) { _, newDate in
                if hasSession { selectCourseDay(for: newDate) }
            }
        }
        .frostedSheet()
    }

    private func selectCourseDay(for date: Date) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let nextDay = formatter.string(from: date)
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            courseDays.removeValue(forKey: selectedCourseDay)
        } else {
            courseDays[selectedCourseDay] = bodyText
        }
        if selectedCourseDay == "legacy", !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if courseDays[nextDay] == nil { courseDays[nextDay] = bodyText }
            courseDays.removeValue(forKey: "legacy")
        }
        selectedCourseDay = nextDay
        bodyText = courseDays[nextDay] ?? ""
        hasSession = true
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            courseDays.removeValue(forKey: selectedCourseDay)
        } else {
            courseDays[selectedCourseDay] = bodyText
        }
        let fields: [String: Any] = [
            "lesson_name": name.trimmingCharacters(in: .whitespaces),
            "subject_id": subject,
            "lesson_description": desc,
            "teacher_notes": teacherNotes,
            "body": WorkspaceStore.serializeCourseDays(courseDays),
            "awaiting_evaluation": awaitingEval ? 1 : 0,
            "is_yearly": isYearly ? 1 : 0,
            "tests_date": hasTest ? day.string(from: testDate) : "",
            "session_date": hasSession ? day.string(from: sessionDate) : "",
        ]
        do {
            if isNew { try await store.createChapter(fields: fields) }
            else if let c = chapter { try await store.updateChapter(lessonId: J.int(c, "lesson_id"), fields: fields) }
            onDone()
        } catch { self.error = error.localizedDescription }
    }
}

private struct GlobalSynthesisView: View {
    @ObservedObject var store: WorkspaceStore
    var subjectId: Int? = nil
    var subjectName: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var amount = 1
    @State private var unit = "weeks"
    @State private var mode = "exercises"
    @State private var session: [String: Any]?
    @State private var index = 0
    @State private var revealed = false
    @State private var loading = false
    @State private var saving = false
    @State private var complete = false
    @State private var error: String?
    @State private var showErrorJournal = false

    private var exercises: [[String: Any]] { J.array(session?["exercises"]) }
    private var cards: [[String: Any]] { J.array(session?["cards"]) }
    private var isFlashcardMode: Bool { J.str(session ?? [:], "mode") == "flashcards" }
    private var currentItems: [[String: Any]] { isFlashcardMode ? cards : exercises }
    private var weekErrors: [MacSubjectErrorEntry] {
        MacSubjectErrorJournal.entries(subjects: store.subjects, chapters: store.chapters,
                                       subjectId: subjectId, weekOnly: true)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let session {
                    sessionContent(session)
                } else {
                    setupContent
                }
            }
            .navigationTitle("Révision globale")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .frostedSheet()
    }

    private var setupContent: some View {
        Form {
            Section("Période") {
                Stepper("Cours des \(amount) \(unit == "weeks" ? "semaine(s)" : "jour(s)")",
                        value: $amount, in: 1...(unit == "weeks" ? 52 : 365))
                Picker("Unité", selection: $unit) {
                    Text("Semaines").tag("weeks")
                    Text("Jours").tag("days")
                }
                .onChange(of: unit) { _, newUnit in
                    amount = min(amount, newUnit == "weeks" ? 52 : 365)
                }
            }
            Section("Méthode") {
                Picker("Réviser avec", selection: $mode) {
                    Text("Exercices rapides").tag("exercises")
                    Text("Flashcards").tag("flashcards")
                }
            }
            Section("Erreurs de la semaine · \(weekErrors.count)") {
                if weekErrors.isEmpty {
                    Text("Aucune erreur enregistrée cette semaine.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(weekErrors) { error in MacSubjectErrorCard(entry: error) }
                }
                Button("Ouvrir le journal complet", systemImage: "list.bullet.rectangle") {
                    showErrorJournal = true
                }
            }
            if !subjectName.isEmpty {
                Section("Matière") { Text(subjectName) }
            }
            Section {
                Button {
                    Task { await prepare() }
                } label: {
                    HStack {
                        if loading { ProgressView().padding(.trailing, 4) }
                        Text(loading ? "Préparation…" : "Préparer ma révision")
                    }
                }
                .disabled(loading)
            }
            if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
        }
        .frostedScrollSurface()
        .sheet(isPresented: $showErrorJournal) {
            MacSubjectErrorsView(store: store, subjectId: subjectId, initialWeekOnly: true)
        }
    }

    private func sessionContent(_ value: [String: Any]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Synthèse · \(J.str(value, "from")) → \(J.str(value, "through"))")
                        .font(.headline)
                    Text(J.str(value, "summary"))
                        .font(.callout)
                        .textSelection(.enabled)
                    Text("\(J.array(value["lessons"]).count) séance(s) incluse(s) · Révision globale")
                        .font(.caption).foregroundStyle(.secondary)
                    if J.int(value, "undated_count") > 0 {
                        Text("\(J.int(value, "undated_count")) chapitre(s) avec un cours sans date fiable ne sont pas inclus.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))

                if complete || index >= currentItems.count {
                    ContentUnavailableView("Révision terminée", systemImage: "checkmark.circle",
                                           description: Text(isFlashcardMode
                                               ? "Tes progrès de flashcards ont été enregistrés."
                                               : "Tu as parcouru tous les exercices de cette révision."))
                    Button("Terminer") { dismiss() }.buttonStyle(.borderedProminent)
                } else if isFlashcardMode {
                    flashcardContent(currentItems[index])
                } else {
                    exerciseContent(currentItems[index])
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .focusable()
        }
        .frostedScrollSurface()
        .onKeyPress(.rightArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(4)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(2)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(5)
            return .handled
        }
    }

    private func flashcardContent(_ card: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Flashcard \(index + 1)/\(cards.count)").font(.caption.weight(.semibold))
                Spacer()
                Text([J.str(card, "source_lesson_name"), J.str(card, "source_date")]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(J.str(card, "learn")).font(.headline).foregroundStyle(store.theme.accent)
            Text(J.str(card, "front")).font(.title3.weight(.medium)).textSelection(.enabled)
            if revealed {
                Divider()
                Text(J.str(card, "back")).font(.body).textSelection(.enabled)
                if !J.str(card, "hint").isEmpty {
                    Text("Indice : \(J.str(card, "hint"))").font(.callout).foregroundStyle(.secondary)
                }
                if !J.str(card, "ai_commentary").isEmpty {
                    Text(J.str(card, "ai_commentary")).font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("↓ Peu compris") { gradeCard(2) }.disabled(saving)
                    Button("→ Compris") { gradeCard(4) }.disabled(saving)
                    Button("↑ Parfait") { gradeCard(5) }.buttonStyle(.borderedProminent).disabled(saving)
                }
                .buttonStyle(.bordered)
                Text("Flèches : ↓ peu compris · → compris · ↑ parfait")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Button("Afficher la réponse") { revealed = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func exerciseContent(_ exercise: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Exercice \(index + 1)/\(exercises.count)").font(.caption.weight(.semibold))
                Spacer()
                Text(J.str(exercise, "source_date")).font(.caption).foregroundStyle(.secondary)
            }
            Text(J.str(exercise, "question")).font(.title3.weight(.medium)).textSelection(.enabled)
            if revealed {
                Divider()
                Text(J.str(exercise, "answer")).font(.body).textSelection(.enabled)
                if !J.str(exercise, "hint").isEmpty {
                    Text("Indice : \(J.str(exercise, "hint"))").font(.callout).foregroundStyle(.secondary)
                }
                Button(index + 1 == exercises.count ? "Terminer" : "Exercice suivant") {
                    index += 1
                    revealed = false
                    if index >= exercises.count { complete = true }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Voir la réponse") { revealed = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func prepare() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            session = try await store.synthesize(amount: amount, unit: unit, mode: mode, subjectId: subjectId)
            index = 0
            revealed = false
            complete = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func gradeCard(_ quality: Int) {
        guard index < cards.count else { return }
        let card = cards[index]
        saving = true
        error = nil
        Task {
            do {
                try await store.gradeFlashcard(
                    lessonId: J.int(card, "source_lesson_id"),
                    cardId: J.str(card, "card_id"),
                    front: J.str(card, "front"),
                    quality: quality
                )
                index += 1
                revealed = false
                if index >= cards.count {
                    complete = true
                    await store.loadAll()
                }
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}

// MARK: - Subject error journal (macOS)

private struct MacSubjectErrorEntry: Identifiable {
    let id: String
    let subjectId: Int
    let subjectName: String
    let lessonName: String
    let notion: String
    let question: String
    let given: String
    let expected: String
    let feedback: String
    let degree: String
    let difficulty: Int?
    let date: String
    let lastSeen: String
    let count: Int
    let method: String
    let source: String
    let origin: String

    var dateLabel: String {
        let key = String((lastSeen.isEmpty ? date : lastSeen).prefix(10))
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let value = parser.date(from: key) else { return "Date inconnue" }
        let output = DateFormatter()
        output.locale = Locale(identifier: "fr_FR")
        output.dateFormat = "EEE d MMM yyyy"
        return output.string(from: value)
    }
}

private enum MacSubjectErrorJournal {
    private static func errors(_ rawValue: Any?) -> [[String: Any]] {
        guard let raw = rawValue as? String, let data = raw.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return value["errors"] as? [[String: Any]] ?? []
    }

    static func entries(subjects: [[String: Any]], chapters: [[String: Any]],
                        subjectId: Int? = nil, weekOnly: Bool = false) -> [MacSubjectErrorEntry] {
        var result: [MacSubjectErrorEntry] = []
        for subject in subjects {
            let sid = J.int(subject, "subject_id")
            guard subjectId == nil || subjectId == sid else { continue }
            let name = J.str(subject, "subject_name")
            let subjectChapters = chapters.filter { J.int($0, "subject_id") == sid }
            for (index, error) in errors(subject["error_log"]).enumerated() {
                let id = J.optStr(error, "id") ?? "\(index)"
                let lessonId = J.int(error, "lesson_id")
                let lessonName = J.str(error, "lesson_name").isEmpty
                    ? subjectChapters.first(where: { J.int($0, "lesson_id") == lessonId }).map { J.str($0, "lesson_name") } ?? ""
                    : J.str(error, "lesson_name")
                result.append(make(error, id: "subject-\(sid)-\(id)", subjectId: sid,
                                   subjectName: name, lessonName: lessonName, origin: "subject"))
            }
            for chapter in subjectChapters {
                for (index, error) in errors(chapter["error_log"]).enumerated() {
                    let id = J.optStr(error, "id") ?? "\(index)"
                    result.append(make(error, id: "chapter-\(J.int(chapter, "lesson_id"))-\(id)",
                                       subjectId: sid, subjectName: name,
                                       lessonName: J.str(chapter, "lesson_name"), origin: "chapter"))
                }
            }
        }
        let range = weekRange()
        return result.filter { entry in
            guard weekOnly else { return true }
            return [entry.date, entry.lastSeen].contains { key in
                let day = String(key.prefix(10))
                return day >= range.from && day <= range.through
            }
        }.sorted {
            let left = $0.lastSeen.isEmpty ? $0.date : $0.lastSeen
            let right = $1.lastSeen.isEmpty ? $1.date : $1.lastSeen
            return left == right ? $0.notion.localizedCaseInsensitiveCompare($1.notion) == .orderedAscending : left > right
        }
    }

    private static func make(_ value: [String: Any], id: String, subjectId: Int,
                             subjectName: String, lessonName: String, origin: String) -> MacSubjectErrorEntry {
        let difficulty = J.int(value, "difficulty")
        return MacSubjectErrorEntry(id: id, subjectId: subjectId, subjectName: subjectName,
                                    lessonName: lessonName, notion: J.str(value, "notion"),
                                    question: J.str(value, "question"), given: J.str(value, "given"),
                                    expected: J.str(value, "expected"), feedback: J.str(value, "feedback"),
                                    degree: J.str(value, "degree"), difficulty: (1...5).contains(difficulty) ? difficulty : nil,
                                    date: J.str(value, "date"), lastSeen: J.str(value, "last_seen"),
                                    count: max(1, J.int(value, "count")), method: J.str(value, "method"),
                                    source: J.str(value, "source"), origin: origin)
    }

    private static func weekRange(now: Date = Date()) -> (from: String, through: String) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return (formatter.string(from: start), formatter.string(from: end))
    }
}

private struct MacSubjectErrorCard: View {
    let entry: MacSubjectErrorEntry

    private var degreeColor: Color {
        switch entry.degree {
        case "forte": return .red
        case "legere": return .yellow
        default: return .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(entry.degree == "forte" ? "Forte" : entry.degree == "legere" ? "Légère" : "Moyenne")
                    .font(.caption2.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(degreeColor.opacity(0.14), in: Capsule()).foregroundStyle(degreeColor)
                Text(entry.notion.isEmpty ? "Notion à préciser" : entry.notion).font(.subheadline.weight(.semibold))
                Spacer()
                Text(entry.dateLabel).font(.caption2).foregroundStyle(.secondary)
            }
            if !entry.question.isEmpty { Text(entry.question).font(.callout) }
            if !entry.given.isEmpty { Text("Réponse donnée · \(entry.given)").font(.caption).foregroundStyle(.red) }
            if !entry.expected.isEmpty { Text("Réponse attendue · \(entry.expected)").font(.caption).foregroundStyle(.green) }
            if !entry.feedback.isEmpty { Text(entry.feedback).font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 7) {
                Text(entry.subjectName)
                if !entry.lessonName.isEmpty { Text(entry.lessonName) }
                if let difficulty = entry.difficulty { Text("Difficulté \(difficulty)/5") }
                if entry.count > 1 { Text("×\(entry.count)") }
                if !entry.method.isEmpty { Text(entry.method) }
            }.font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct MacSubjectErrorsView: View {
    @ObservedObject var store: WorkspaceStore
    private let fixedSubjectId: Int?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSubjectId: Int
    @State private var query = ""
    @State private var weekOnly: Bool
    @State private var showingAdd = false
    @State private var alertMessage: String?

    init(store: WorkspaceStore, subjectId: Int? = nil, initialWeekOnly: Bool = false) {
        self.store = store
        fixedSubjectId = subjectId
        _selectedSubjectId = State(initialValue: subjectId ?? 0)
        _weekOnly = State(initialValue: initialWeekOnly)
    }

    private var entries: [MacSubjectErrorEntry] {
        let scoped = fixedSubjectId ?? (selectedSubjectId == 0 ? nil : selectedSubjectId)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return MacSubjectErrorJournal.entries(subjects: store.subjects, chapters: store.chapters,
                                              subjectId: scoped, weekOnly: weekOnly).filter { entry in
            q.isEmpty || [entry.notion, entry.question, entry.given, entry.expected,
                          entry.feedback, entry.subjectName, entry.lessonName]
                .contains { $0.localizedLowercase.contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if fixedSubjectId == nil {
                    Picker("Matière", selection: $selectedSubjectId) {
                        Text("Toutes les matières").tag(0)
                        ForEach(store.subjects.indices, id: \.self) { index in
                            let subject = store.subjects[index]
                            Text(J.str(subject, "subject_name")).tag(J.int(subject, "subject_id"))
                        }
                    }.pickerStyle(.menu).padding(.horizontal).padding(.top, 8)
                }
                Toggle("Afficher uniquement cette semaine", isOn: $weekOnly)
                    .font(.subheadline).padding(.horizontal).padding(.vertical, 8)
                if entries.isEmpty {
                    ContentUnavailableView("Aucune erreur", systemImage: "checkmark.seal",
                                           description: Text(query.isEmpty ? "Ajoute une erreur manuellement ou termine une séance." : "Aucun résultat pour « \(query) »."))
                        .frame(maxHeight: .infinity)
                } else {
                    List {
                        ForEach(entries) { entry in
                            MacSubjectErrorCard(entry: entry)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .contextMenu {
                                    if entry.origin == "subject" && entry.source == "manual" {
                                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                                            Task { await delete(entry) }
                                        }
                                    }
                                }
                        }
                    }.listStyle(.plain).scrollContentBackground(.hidden)
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Journal des erreurs · \(entries.count)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: { Label("Ajouter", systemImage: "plus") }
                }
            }
            .searchable(text: $query, prompt: "Rechercher une erreur")
            .sheet(isPresented: $showingAdd) {
                MacManualSubjectErrorView(store: store,
                                          subjectId: fixedSubjectId ?? (selectedSubjectId == 0 ? nil : selectedSubjectId))
            }
            .alert("Journal des erreurs", isPresented: Binding(
                get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("OK") { alertMessage = nil }
            } message: { Text(alertMessage ?? "") }
        }
        .frostedSheet()
    }

    private func delete(_ entry: MacSubjectErrorEntry) async {
        do {
            let errorId = entry.id.replacingOccurrences(of: "subject-\(entry.subjectId)-", with: "")
            _ = try await store.api.subjects("delete-subject-error", ["subject_id": entry.subjectId, "error_id": errorId])
            await store.loadAll()
        } catch { alertMessage = error.localizedDescription }
    }
}

private struct MacManualSubjectErrorView: View {
    @ObservedObject var store: WorkspaceStore
    private let fixedSubjectId: Int?
    @Environment(\.dismiss) private var dismiss
    @State private var subjectId: Int
    @State private var lessonId = 0
    @State private var notion = ""
    @State private var question = ""
    @State private var given = ""
    @State private var expected = ""
    @State private var feedback = ""
    @State private var date = Date()
    @State private var degree = "moyenne"
    @State private var difficulty = 0
    @State private var count = 1
    @State private var method = ""
    @State private var saving = false
    @State private var error: String?

    init(store: WorkspaceStore, subjectId: Int? = nil) {
        self.store = store
        fixedSubjectId = subjectId
        _subjectId = State(initialValue: subjectId ?? store.subjects.first.map { J.int($0, "subject_id") } ?? 0)
    }

    private var chapters: [[String: Any]] {
        store.chapters.filter { J.int($0, "subject_id") == subjectId && !J.bool($0, "is_book") }
    }

    var body: some View {
        NavigationStack {
            Form {
                if fixedSubjectId == nil {
                    Section("Matière") {
                        Picker("Matière", selection: $subjectId) {
                            ForEach(store.subjects.indices, id: \.self) { index in
                                let subject = store.subjects[index]
                                Text(J.str(subject, "subject_name")).tag(J.int(subject, "subject_id"))
                            }
                        }
                    }
                }
                Section("Repères") {
                    Picker("Chapitre", selection: $lessonId) {
                        Text("Erreur générale de la matière").tag(0)
                        ForEach(chapters.indices, id: \.self) { index in
                            let chapter = chapters[index]
                            Text(J.str(chapter, "lesson_name")).tag(J.int(chapter, "lesson_id"))
                        }
                    }
                    TextField("Notion", text: $notion, prompt: Text("Ex. dérivée d’un produit"))
                    DatePicker("Date de l’erreur", selection: $date, displayedComponents: .date)
                }
                Section("Erreur") {
                    TextField("Question ou contexte", text: $question, axis: .vertical).lineLimit(3...7)
                    TextField("Réponse donnée (facultatif)", text: $given, axis: .vertical).lineLimit(2...5)
                    TextField("Réponse attendue (facultatif)", text: $expected, axis: .vertical).lineLimit(2...5)
                    TextField("Correction ou conseil (facultatif)", text: $feedback, axis: .vertical).lineLimit(2...5)
                }
                Section("Suivi") {
                    Picker("Gravité", selection: $degree) {
                        Text("Légère").tag("legere"); Text("Moyenne").tag("moyenne"); Text("Forte").tag("forte")
                    }
                    Picker("Difficulté", selection: $difficulty) {
                        Text("Non évaluée").tag(0)
                        ForEach(1...5, id: \.self) { value in Text("\(value) / 5").tag(value) }
                    }
                    Stepper("Observée \(count) fois", value: $count, in: 1...100)
                    TextField("Méthode associée (facultatif)", text: $method)
                }
                if let error { Section { Text(error).font(.footnote).foregroundStyle(.red) } }
            }
            .navigationTitle("Ajouter une erreur")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Enregistrement…" : "Enregistrer") { Task { await save() } }
                        .disabled(saving || subjectId <= 0 || notion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: subjectId) { _, _ in lessonId = 0 }
        }.frostedSheet()
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var row: [String: Any] = ["notion": notion.trimmingCharacters(in: .whitespacesAndNewlines),
                                  "question": question.trimmingCharacters(in: .whitespacesAndNewlines),
                                  "given": given.trimmingCharacters(in: .whitespacesAndNewlines),
                                  "expected": expected.trimmingCharacters(in: .whitespacesAndNewlines),
                                  "feedback": feedback.trimmingCharacters(in: .whitespacesAndNewlines),
                                  "degree": degree, "date": formatter.string(from: date),
                                  "count": count, "method": method.trimmingCharacters(in: .whitespacesAndNewlines)]
        if lessonId > 0 { row["lesson_id"] = lessonId }
        if difficulty > 0 { row["difficulty"] = difficulty }
        do {
            _ = try await store.api.subjects("add-subject-error", ["subject_id": subjectId, "error": row])
            await store.loadAll()
            dismiss()
        } catch let caught { self.error = caught.localizedDescription }
    }
}
