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
                    let aiComments = J.str(currentRow, "ai_comments").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !aiComments.isEmpty {
                        textCard("Commentaire IA", text: aiComments)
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
                                            .foregroundStyle(subtaskIsDone(entry) ? Color.green : Color.secondary)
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
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button("Fermer") { onClose() }
                }
                ToolbarItem(placement: .primaryAction) {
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
    @State private var steps: [TaskStep] = []
    @State private var hasDate = false
    @State private var remindDate = Date()
    @State private var remind = false
    @State private var isHomework = false
    @State private var allowLumaToDoIt = false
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
    @State private var includedPeriods: [TaskPeriodRange] = []
    @State private var excludedPeriods: [TaskPeriodRange] = []
    @State private var legacyIncludedPeriods: [String] = []
    @State private var legacyExcludedPeriods: [String] = []
    @State private var durHours = 0
    @State private var durMinutes = 0
    @State private var busy = false
    @State private var error: String?

    private struct TaskStep: Identifiable {
        let id = UUID()
        var text = ""
        var minutes = 0
    }

    private struct TaskPeriodRange: Identifiable {
        let id = UUID()
        var start: Date
        var end: Date

        init(start: Date = Date(), end: Date = Date()) {
            self.start = start
            self.end = max(start, end)
        }
    }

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
    private var isRepeat: Bool { table.contains("repeat") }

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

    private var methodMenu: some View {
        Menu {
            Button {
                methodId = 0
            } label: {
                Label("Aucune méthode", systemImage: methodId == 0 ? "checkmark" : "minus.circle")
            }
            ForEach(store.methodOptions(), id: \.id) { method in
                let selected = methodId == method.id
                Button {
                    methodId = selected ? 0 : method.id
                } label: {
                    if selected {
                        Label("\(method.name) · retirer", systemImage: "checkmark")
                    } else {
                        Text(method.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text("Méthode").foregroundStyle(.primary)
                Spacer(minLength: 4)
                Text(store.methodOptions().first { $0.id == methodId }?.name ?? "—")
                    .foregroundStyle(methodId == 0 ? Color.secondary : AppTheme.uiAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Méthode : \(store.methodOptions().first { $0.id == methodId }?.name ?? "aucune"). Choisir ou retirer")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tâche") {
                    TextField("Titre", text: $title)
                    TextField("Détails", text: $bodyText, axis: .vertical)
                        .lineLimit(3...6)
                    stepsEditor
                    if !table.contains("repeat") {
                        Toggle("Terminée", isOn: $isDone)
                    }
                    Toggle("Devoir", isOn: $isHomework)
                    Toggle("Notifications push", isOn: $pushTasks)
                }

                if ["tasks", "repeat_tasks"].contains(table), store.taskFieldIsVisible("allow_luma_to_do_it") {
                    Section("Luma") {
                        Toggle("Luma peut s’en charger", isOn: $allowLumaToDoIt)
                        Text("Autorise Luma à réaliser l’action décrite par cette tâche. Cela ne coche pas la tâche comme terminée.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Planification") {
                    Toggle(isRepeat ? "Date de première échéance" : "Date d’échéance", isOn: $hasDate)
                    if hasDate {
                        DatePicker(isRepeat ? "Première occurrence" : "Échéance", selection: $remindDate)
                    }
                    if isRepeat {
                        Text("Cette échéance sert aussi de date de départ à la récurrence.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Rappel actif", isOn: $remind)
                    Picker("Fréquence", selection: $frequency) {
                        ForEach(freqOptions, id: \.0) { Text($1).tag($0) }
                    }
                    if isRepeat {
                        periodRangeEditor("Périodes à inclure", ranges: $includedPeriods)
                        periodRangeEditor("Périodes à exclure", ranges: $excludedPeriods)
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
                    methodMenu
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

    @ViewBuilder
    private var stepsEditor: some View {
        ForEach($steps) { $step in
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 24, height: 32)
                    .contentShape(Rectangle())
                    .draggable(step.id.uuidString)
                    .accessibilityLabel("Déplacer l’étape")
                TextField("Étape…", text: $step.text)
                TextField("min", value: $step.minutes, format: .number)
                    .frame(width: 64)
                Button(role: .destructive) {
                    steps.removeAll { $0.id == step.id }
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .dropDestination(for: String.self) { draggedIDs, _ in
                guard let draggedID = draggedIDs.first else { return false }
                return moveStep(draggedID, over: step.id)
            }
        }
        Button("+ Ajouter une étape") { steps.append(TaskStep()) }
    }

    private func moveStep(_ draggedID: String, over targetID: UUID) -> Bool {
        guard let source = steps.firstIndex(where: { $0.id.uuidString == draggedID }),
              let target = steps.firstIndex(where: { $0.id == targetID }), source != target else { return false }
        withAnimation(.snappy) {
            let item = steps.remove(at: source)
            steps.insert(item, at: min(target, steps.count))
        }
        return true
    }

    private func load() {
        guard let row else { return }
        title = J.str(row, "title")
        bodyText = J.str(row, "text_body")
        comments = J.str(row, "comments")
        steps = parseSteps(row["steps"])
        isDone = J.rowDone(row, table)
        isHomework = J.bool(row, "is_homework")
        allowLumaToDoIt = J.bool(row, "allow_luma_to_do_it")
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
        (includedPeriods, legacyIncludedPeriods) = parsePeriodRanges(row["periods"])
        (excludedPeriods, legacyExcludedPeriods) = parsePeriodRanges(row["excludes_periods"])
        if let d = J.date(row, "remind_date") {
            hasDate = true
            remindDate = d
        }
        let total = J.int(row, "duration")
        durHours = total / 60
        durMinutes = total % 60
    }

    private func parseSteps(_ value: Any?) -> [TaskStep] {
        guard let value, !(value is NSNull) else { return [] }
        let items: [Any]
        if let string = value as? String,
           let data = string.data(using: .utf8),
           let decoded = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            items = decoded
        } else if let decoded = value as? [Any] {
            items = decoded
        } else {
            return []
        }
        return items.compactMap { item in
            if let object = item as? [String: Any] {
                var step = TaskStep()
                step.text = J.str(object, "t").isEmpty ? J.str(object, "text") : J.str(object, "t")
                step.minutes = J.int(object, "m")
                return step.text.isEmpty && step.minutes == 0 ? nil : step
            }
            if let text = item as? String, !text.isEmpty {
                var step = TaskStep()
                step.text = text
                return step
            }
            return nil
        }
    }

    private func stepsJSON() -> String {
        let items: [[String: Any]] = steps.compactMap { step in
            let text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty || step.minutes > 0 else { return nil }
            return step.minutes > 0 ? ["t": text, "m": step.minutes] : ["t": text]
        }
        guard !items.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: items),
              let string = String(data: data, encoding: .utf8) else { return "" }
        return string
    }

    private func periodRangeEditor(_ title: String, ranges: Binding<[TaskPeriodRange]>) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    ranges.wrappedValue.append(TaskPeriodRange())
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
            ForEach(ranges) { $range in
                VStack {
                    HStack {
                        Text("Période").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            let id = range.id
                            ranges.wrappedValue.removeAll { $0.id == id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Retirer cette période")
                    }
                    DatePicker("Du", selection: $range.start, displayedComponents: .date)
                        .onChange(of: range.start) { _, value in if range.end < value { $range.wrappedValue.end = value } }
                    DatePicker("Au", selection: $range.end, displayedComponents: .date)
                        .onChange(of: range.end) { _, value in if range.start > value { $range.wrappedValue.start = value } }
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            }
        }
    }

    private func parsePeriodRanges(_ value: Any?) -> ([TaskPeriodRange], [String]) {
        guard let value, !(value is NSNull) else { return ([], []) }
        let entries: [Any]
        if let string = value as? String {
            if let data = string.data(using: .utf8), let array = try? JSONSerialization.jsonObject(with: data) as? [Any] { entries = array }
            else { entries = string.components(separatedBy: .newlines).filter { !$0.isEmpty } }
        } else if let array = value as? [Any] { entries = array }
        else { return ([], []) }
        var ranges: [TaskPeriodRange] = []
        var legacy: [String] = []
        for item in entries {
            var start: String?
            var end: String?
            if let object = item as? [String: Any] {
                start = object["start"] as? String ?? object["from"] as? String ?? object["start_date"] as? String
                end = object["end"] as? String ?? object["to"] as? String ?? object["end_date"] as? String
            } else if let line = item as? String {
                let parts = line.components(separatedBy: "→")
                if parts.count == 2 { start = parts[0].trimmingCharacters(in: .whitespaces); end = parts[1].trimmingCharacters(in: .whitespaces) }
                else { legacy.append(line); continue }
            }
            guard let start, let end, let from = dateFromOnlyString(start), let to = dateFromOnlyString(end) else {
                if let line = item as? String { legacy.append(line) }
                continue
            }
            ranges.append(TaskPeriodRange(start: min(from, to), end: max(from, to)))
        }
        return (ranges, legacy)
    }

    private func dateFromOnlyString(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: value), formatter.string(from: date) == value else { return nil }
        return date
    }

    private func periodRangesJSON(_ ranges: [TaskPeriodRange], legacy: [String]) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        var values: [Any] = legacy
        for range in ranges {
            values.append(["start": formatter.string(from: range.start), "end": formatter.string(from: range.end)])
        }
        guard !values.isEmpty, let data = try? JSONSerialization.data(withJSONObject: values),
              let string = String(data: data, encoding: .utf8) else { return "" }
        return string
    }

    private func fields() -> [String: Any] {
        var f: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "text_body": bodyText,
            "comments": comments,
            "steps": stepsJSON(),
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
        if ["tasks", "repeat_tasks"].contains(table), store.taskFieldIsVisible("allow_luma_to_do_it") {
            f["allow_luma_to_do_it"] = allowLumaToDoIt ? 1 : 0
        }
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
        if isRepeat {
            f["periods"] = periodRangesJSON(includedPeriods, legacy: legacyIncludedPeriods)
            f["excludes_periods"] = periodRangesJSON(excludedPeriods, legacy: legacyExcludedPeriods)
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
