import SwiftUI

// MARK: - Detail (read view with quick actions)

private struct RelatedTask: Identifiable {
    let table: String
    let row: [String: Any]
    var id: String { "\(table)-\(J.int(row, "task_id"))" }
}

private struct TaskDetailFact: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

private enum TaskDetailSheet: Identifiable {
    case editor(table: String, row: [String: Any]?, parentTaskId: Int?, closeDetailOnDone: Bool)
    case detail(table: String, row: [String: Any])

    var id: String {
        switch self {
        case .editor(let table, let row, let parentTaskId, _):
            return "editor-\(table)-\(J.int(row ?? [:], "task_id"))-\(parentTaskId ?? 0)"
        case .detail(let table, let row):
            return "detail-\(table)-\(J.int(row, "task_id"))"
        }
    }
}

struct TaskDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let table: String
    let row: [String: Any]
    let onClose: () -> Void
    @State private var activeSheet: TaskDetailSheet?

    private var currentRow: [String: Any] {
        store.taskEntry(taskId: J.int(row, "task_id"))?.row ?? row
    }

    private var subtaskEntries: [RelatedTask] {
        store.subtasks(of: J.int(currentRow, "task_id")).map { RelatedTask(table: $0.table, row: $0.row) }
    }

    private var parentEntry: RelatedTask? {
        let parentId = J.int(currentRow, "parenttasks_id")
        guard parentId > 0, let entry = store.taskEntry(taskId: parentId) else { return nil }
        return RelatedTask(table: entry.table, row: entry.row)
    }

    private var scheduleFacts: [TaskDetailFact] {
        var facts: [TaskDetailFact] = []
        if let date = J.rowDate(currentRow, table) {
            facts.append(TaskDetailFact(label: "Échéance", value: J.fmtDateTime(date)))
        }
        let frequency = J.str(currentRow, "frequency")
        if !frequency.isEmpty {
            facts.append(TaskDetailFact(label: "Fréquence", value: freqLabel(frequency)))
        }
        let duration = J.fmtDuration(J.int(currentRow, "duration"))
        if !duration.isEmpty {
            facts.append(TaskDetailFact(label: "Durée estimée", value: duration))
        }
        if J.bool(currentRow, "remind") {
            facts.append(TaskDetailFact(label: "Rappel", value: "Actif"))
        }
        if J.bool(currentRow, "push_tasks") {
            facts.append(TaskDetailFact(label: "Notification", value: "Activée"))
        }
        return facts
    }

    private var organizationFacts: [TaskDetailFact] {
        var facts: [TaskDetailFact] = []
        let subjectId = J.int(currentRow, "subject_id")
        let subject = store.subjectName(subjectId)
        if subjectId > 0 && !subject.isEmpty {
            facts.append(TaskDetailFact(label: "Matière", value: subject))
        }
        let chapterId = J.int(currentRow, "chapter_id")
        let chapter = store.chapterName(chapterId)
        if chapterId > 0 && !chapter.isEmpty {
            facts.append(TaskDetailFact(label: "Chapitre", value: chapter))
        }
        let methodId = J.int(currentRow, "methods_id")
        if methodId > 0, let method = store.methodOptions().first(where: { $0.id == methodId }) {
            facts.append(TaskDetailFact(label: "Méthode", value: method.name))
        }
        for (label, key, idKey, rowKey) in [
            ("Priorité", "priorities", "priority_id", "priority_id"),
            ("Attention", "attention", "attention_level_id", "attention_level_id"),
            ("Drapeau", "flags", "flag_id", "flags_id"),
            ("Étiquette", "labels", "label_id", "labels_id"),
        ] {
            let id = J.int(currentRow, rowKey)
            if id > 0,
               let option = store.lookupOptions(key, idKey: idKey).first(where: { $0.id == id }),
               !option.name.isEmpty {
                facts.append(TaskDetailFact(label: label, value: option.name))
            }
        }
        let action = J.str(currentRow, "linked_action")
        if !action.isEmpty {
            facts.append(TaskDetailFact(label: "Action", value: actionLabel(action)))
        }
        return facts
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(J.str(currentRow, "title").isEmpty ? "Sans titre" : J.str(currentRow, "title"))
                            .font(.title2.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            if J.rowDone(currentRow, table) {
                                Label("Terminée", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.subheadline.weight(.medium))
                            }
                            if J.bool(currentRow, "is_homework") {
                                Label("Devoir", systemImage: "book.closed")
                                    .foregroundStyle(.secondary)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themeCard()

                    if !scheduleFacts.isEmpty {
                        factCard("Planification", facts: scheduleFacts)
                    }
                    if !organizationFacts.isEmpty {
                        factCard("Organisation", facts: organizationFacts)
                    }
                    let details = J.str(currentRow, "text_body").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !details.isEmpty {
                        textCard("Détails", text: details)
                    }
                    let comments = J.str(currentRow, "comments").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !comments.isEmpty {
                        textCard("Commentaires", text: comments)
                    }
                    if let parentEntry {
                        Button {
                            activeSheet = .detail(table: parentEntry.table, row: parentEntry.row)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Tâche parente")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                Label(
                                    J.str(parentEntry.row, "title").isEmpty ? "Sans titre" : J.str(parentEntry.row, "title"),
                                    systemImage: "arrow.turn.up.left"
                                )
                                .font(.body.weight(.medium))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .themeCard()
                    }
                    if !table.hasPrefix("trash"), !subtaskEntries.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Sous-tâches")
                                .font(.headline)
                            ForEach(subtaskEntries) { entry in
                                HStack(spacing: 12) {
                                    Button {
                                        Task { await store.toggleDone(table: entry.table, taskId: J.int(entry.row, "task_id")) }
                                    } label: {
                                        Image(systemName: subtaskIsDone(entry) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(subtaskIsDone(entry) ? .green : .secondary)
                                            .font(.title3)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(entry.table.contains("repeat") && J.str(entry.row, "next_date").isEmpty)

                                    Button {
                                        activeSheet = .detail(table: entry.table, row: entry.row)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(J.str(entry.row, "title").isEmpty ? "Sans titre" : J.str(entry.row, "title"))
                                                .font(.body.weight(.medium))
                                                .strikethrough(subtaskIsDone(entry))
                                                .foregroundStyle(subtaskIsDone(entry) ? .secondary : .primary)
                                            if let date = J.rowDate(entry.row, entry.table) {
                                                Text(J.fmtDate(date))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard()
                    }
                }
                .padding()
            }
            .frostedScrollSurface()
            .navigationTitle("Tâche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { onClose() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button {
                            Task { await store.toggleDone(table: table, taskId: J.int(currentRow, "task_id")) }
                        } label: {
                            Image(systemName: J.rowDone(currentRow, table) ? "circle" : "checkmark.circle")
                        }
                        if !table.hasPrefix("trash") {
                            Button {
                                activeSheet = .editor(
                                    table: "tasks",
                                    row: nil,
                                    parentTaskId: J.int(currentRow, "task_id"),
                                    closeDetailOnDone: false
                                )
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Ajouter une sous-tâche")
                        }
                        Button("Modifier") {
                            activeSheet = .editor(table: table, row: currentRow, parentTaskId: nil, closeDetailOnDone: true)
                        }
                    }
                }
            }
            .sheet(item: $activeSheet) { destination in
                switch destination {
                case .editor(let editorTable, let editorRow, let parentTaskId, let closeDetailOnDone):
                    TaskEditorView(store: store, table: editorTable, row: editorRow, parentTaskId: parentTaskId) {
                        activeSheet = nil
                        if closeDetailOnDone { onClose() }
                    }
                case .detail(let detailTable, let detailRow):
                    TaskDetailView(store: store, table: detailTable, row: detailRow) {
                        activeSheet = nil
                    }
                }
            }
            .frostedSheet()
        }
    }

    private func factCard(_ title: String, facts: [TaskDetailFact]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            ForEach(facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(fact.label)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(fact.value)
                        .multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard()
    }

    private func textCard(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard()
    }

    private func subtaskIsDone(_ entry: RelatedTask) -> Bool {
        if entry.table.contains("repeat") { return J.str(entry.row, "next_date").isEmpty }
        return J.rowDone(entry.row, entry.table)
    }

    private func actionLabel(_ action: String) -> String {
        [
            "import": "Importer une leçon", "course": "Générer le cours",
            "flashcards": "Flashcards", "activities": "Activités / tests",
            "review": "Révision", "examplan": "Planifier le contrôle",
            "ask": "Poser une question IA", "edit": "Modifier le cours",
            "eval": "Évaluation",
        ][action] ?? action
    }

    private func freqLabel(_ f: String) -> String {
        ["daily": "Quotidien", "weekly": "Hebdomadaire", "monthly": "Mensuel", "yearly": "Annuel", "custom": "Personnalisé"][f] ?? f
    }
}

// MARK: - Editor (create / edit)

/// Native form covering the main task columns — every field maps to a D1
/// column; nothing JSON is shown to the user.
struct TaskEditorView: View {
    @ObservedObject var store: WorkspaceStore
    let table: String
    let row: [String: Any]?
    var parentTaskId: Int? = nil
    let onDone: () -> Void

    @State private var title = ""
    @State private var bodyText = ""
    @State private var comments = ""
    @State private var hasDate = false
    @State private var remindDate = Date()
    @State private var remind = false
    @State private var isHomework = false
    @State private var pushTasks = false
    @State private var isDone = false
    @State private var subjectId = 0
    @State private var chapterId = 0
    @State private var methodId = 0
    @State private var priorityId = 0
    @State private var attentionId = 0
    @State private var flagId = 0
    @State private var labelId = 0
    @State private var linkedAction = ""
    @State private var frequency = ""
    @State private var durHours = 0
    @State private var durMinutes = 0
    @State private var busy = false
    @State private var error: String?

    private let freqOptions: [(String, String)] = [
        ("", "Aucune"), ("daily", "Quotidien"), ("weekly", "Hebdomadaire"),
        ("monthly", "Mensuel"), ("yearly", "Annuel"), ("custom", "Personnalisé"),
    ]
    private let actions: [(String, String)] = [
        ("", "—"), ("import", "Importer une leçon"), ("course", "Générer le cours"),
        ("flashcards", "Flashcards"), ("activities", "Activités / tests"),
        ("review", "Révision"), ("examplan", "Planifier le contrôle"),
        ("ask", "Poser une question IA"), ("edit", "Modifier le cours"), ("eval", "Évaluation"),
    ]

    private var isNew: Bool { row == nil }
    private var taskTable: String {
        if isNew {
            switch table {
            case "events", "repeat_events": return table
            default: return "tasks"
            }
        }
        return table
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tâche") {
                    TextField("Titre", text: $title)
                    TextField("Détails", text: $bodyText, axis: .vertical)
                        .lineLimit(3...6)
                    if !table.contains("repeat") {
                        Toggle("Terminée", isOn: $isDone)
                    }
                    Toggle("Devoir", isOn: $isHomework)
                    Toggle("Notifications push", isOn: $pushTasks)
                }

                Section("Planification") {
                    Toggle("Date d'échéance", isOn: $hasDate)
                    if hasDate {
                        DatePicker("Échéance", selection: $remindDate)
                    }
                    Toggle("Rappel actif", isOn: $remind)
                    Picker("Fréquence", selection: $frequency) {
                        ForEach(freqOptions, id: \.0) { Text($1).tag($0) }
                    }
                    Stepper("Durée : \(durHours) h", value: $durHours, in: 0...99)
                    Stepper("Durée : \(durMinutes) min", value: $durMinutes, in: 0...59)
                }

                Section("Organisation") {
                    Picker("Matière", selection: $subjectId) {
                        Text("—").tag(0)
                        ForEach(store.subjects, id: \.self.subjectId) { s in
                            Text(J.str(s, "subject_name")).tag(J.int(s, "subject_id"))
                        }
                    }
                    Picker("Chapitre", selection: $chapterId) {
                        Text("—").tag(0)
                        ForEach(store.chapters.filter { subjectId == 0 || J.int($0, "subject_id") == subjectId }, id: \.self.lessonId) { c in
                            Text(J.str(c, "lesson_name")).tag(J.int(c, "lesson_id"))
                        }
                    }
                    Picker("Méthode", selection: $methodId) {
                        Text("—").tag(0)
                        ForEach(store.methodOptions(), id: \.id) { Text($0.name).tag($0.id) }
                    }
                    Picker("Priorité", selection: $priorityId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("priorities", idKey: "priority_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Priorité \(o.id)" : o.name).tag(o.id)
                        }
                    }
                    Picker("Attention", selection: $attentionId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("attention", idKey: "attention_level_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Attention \(o.id)" : o.name).tag(o.id)
                        }
                    }
                    Picker("Drapeau", selection: $flagId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("flags", idKey: "flag_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Drapeau \(o.id)" : o.name).tag(o.id)
                        }
                    }
                    Picker("Étiquette", selection: $labelId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("labels", idKey: "label_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Étiquette \(o.id)" : o.name).tag(o.id)
                        }
                    }
                    Picker("Action liée", selection: $linkedAction) {
                        ForEach(actions, id: \.0) { Text($1).tag($0) }
                    }
                }

                Section("Notes") {
                    TextField("Commentaires", text: $comments, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouvelle tâche" : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { onDone() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
        .frostedSheet()
    }

    private func load() {
        guard let row else { return }
        title = J.str(row, "title")
        bodyText = J.str(row, "text_body")
        comments = J.str(row, "comments")
        isDone = J.rowDone(row, table)
        isHomework = J.bool(row, "is_homework")
        pushTasks = J.bool(row, "push_tasks")
        remind = J.bool(row, "remind")
        subjectId = J.int(row, "subject_id")
        chapterId = J.int(row, "chapter_id")
        methodId = J.int(row, "methods_id")
        priorityId = J.int(row, "priority_id")
        attentionId = J.int(row, "attention_level_id")
        flagId = J.int(row, "flags_id")
        labelId = J.int(row, "labels_id")
        linkedAction = J.str(row, "linked_action")
        frequency = J.str(row, "frequency")
        if let d = J.date(row, "remind_date") {
            hasDate = true
            remindDate = d
        }
        let total = J.int(row, "duration")
        durHours = total / 60
        durMinutes = total % 60
    }

    private func fields() -> [String: Any] {
        var f: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "text_body": bodyText,
            "comments": comments,
            "is_done": isDone ? 1 : 0,
            "is_homework": isHomework ? 1 : 0,
            "push_tasks": pushTasks ? 1 : 0,
            "remind": remind ? 1 : 0,
            "subject_id": subjectId,
            "chapter_id": chapterId,
            "methods_id": methodId,
            "priority_id": priorityId,
            "attention_level_id": attentionId,
            "flags_id": flagId,
            "labels_id": labelId,
            "linked_action": linkedAction,
            "frequency": frequency,
            "duration": durHours * 60 + durMinutes,
        ]
        if hasDate {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            f["remind_date"] = iso.string(from: remindDate)
        } else {
            f["remind_date"] = ""
        }
        if isNew, let parentTaskId {
            f["parenttasks_id"] = parentTaskId
        }
        return f
    }

    private func save() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            if isNew {
                try await store.createTask(table: taskTable, fields: fields())
            } else if let row {
                try await store.updateTask(table: table, taskId: J.int(row, "task_id"), fields: fields())
            }
            onDone()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    var subjectId: Int { J.int(self, "subject_id") }
    var lessonId: Int { J.int(self, "lesson_id") }
}
