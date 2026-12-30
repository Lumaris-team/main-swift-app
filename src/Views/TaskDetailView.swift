#if SCREEN_TIME
import FamilyControls
#endif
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
    case learnMaterial(chapter: [String: Any], key: String)
    case spaced(chapter: [String: Any])
    case flashcards(chapter: [String: Any])
    case testSetup(chapter: [String: Any])
    case synthesis(subjectId: Int)

    var id: String {
        switch self {
        case .editor(let table, let row, let parentTaskId, _):
            return "editor-\(table)-\(J.int(row ?? [:], "task_id"))-\(parentTaskId ?? 0)"
        case .detail(let table, let row):
            return "detail-\(table)-\(J.int(row, "task_id"))"
        case .learnMaterial(let c, let k): return "learnmat-\(J.int(c, "lesson_id"))-\(k)"
        case .spaced(let c): return "spaced-\(J.int(c, "lesson_id"))"
        case .flashcards(let c): return "flash-\(J.int(c, "lesson_id"))"
        case .testSetup(let c): return "test-\(J.int(c, "lesson_id"))"
        case .synthesis(let sid): return "synthesis-\(sid)"
        }
    }
}

/// Routes de la pile interne : matière/chapitre liés poussés en
/// navigation (slide depuis la droite) au lieu d'une sheet.
private enum TaskDetailRoute: Hashable {
    case subject(Int)
    case chapter(Int)
}

struct TaskDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let table: String
    let row: [String: Any]
    let onClose: () -> Void
    @State private var activeSheet: TaskDetailSheet?
    /// Pile matière/chapitre liés — poussés en navigation (slide depuis
    /// la droite) plutôt qu'en sheet, comme dans l'onglet Matières.
    @State private var path: [TaskDetailRoute] = []
    @State private var confirmPurge = false
    @State private var trashBusy = false
    @State private var runnerSession: [String: Any]? = nil
    @State private var pendingSession: [String: Any]? = nil
    @State private var pendingLaunch: (chapter: [String: Any], key: String)? = nil
    @State private var showResumeChoice = false
    @State private var launchError: String? = nil
    @State private var aiLaunching = false
    @State private var aiLaunchTitle = ""
    @State private var aiLaunchStatus = ""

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
        if store.taskFieldIsVisible("remind_date"), let date = J.rowDate(currentRow, table) {
            facts.append(TaskDetailFact(label: "Échéance", value: J.fmtDateTime(date)))
        }
        let frequency = store.taskFieldIsVisible("frequency") ? J.str(currentRow, "frequency") : ""
        if !frequency.isEmpty {
            facts.append(TaskDetailFact(label: "Fréquence", value: freqLabel(frequency)))
        }
        if table.hasPrefix("repeat") {
            if store.taskFieldIsVisible("remind_date"), let next = J.date(currentRow, "next_date") {
                facts.append(TaskDetailFact(label: "Prochaine occurrence", value: J.fmtDate(next)))
            }
            if store.taskFieldIsVisible("frequency"), let rec = recurrenceLabel(currentRow) {
                facts.append(TaskDetailFact(label: "Récurrence", value: rec))
            }
            let included = store.taskFieldIsVisible("periods") ? periodRangeLines(currentRow["periods"]) : ""
            if !included.isEmpty {
                facts.append(TaskDetailFact(label: "Périodes incluses", value: included))
            }
            let excluded = store.taskFieldIsVisible("excludes_periods") ? excludedPeriodLines(currentRow) : ""
            if !excluded.isEmpty {
                facts.append(TaskDetailFact(label: "Périodes exclues", value: excluded))
            }
        }
        let duration = store.taskFieldIsVisible("duration") ? J.fmtDuration(J.int(currentRow, "duration")) : ""
        if !duration.isEmpty {
            facts.append(TaskDetailFact(label: "Durée estimée", value: duration))
        }
        let ad = additionalData(currentRow)
        let mode = J.str(ad, "reminder_mode")
        let reminderLabel = mode == "day_before" ? "La veille"
            : mode == "same_day" ? "Le jour même"
            : mode == "custom" ? "Personnalisé à \(J.str(ad, "reminder_time"))"
            : J.bool(currentRow, "remind") ? "Actif" : ""
        if store.taskFieldIsVisible("reminder"), !reminderLabel.isEmpty {
            facts.append(TaskDetailFact(label: "Rappel", value: reminderLabel))
        }
        if store.taskFieldIsVisible("push_tasks"), J.bool(currentRow, "push_tasks") {
            facts.append(TaskDetailFact(label: "Notification", value: "Activée"))
        }
        if table.hasPrefix("trash") {
            let deleted = J.date(currentRow, "deleted_at")
            facts.append(TaskDetailFact(label: "Supprimé le", value: deleted.map { J.fmtDateTime($0) } ?? "—"))
        }
        return facts
    }

    private var organizationFacts: [TaskDetailFact] {
        var facts: [TaskDetailFact] = []
        let scope = J.str(currentRow, "scope").isEmpty ? "school" : J.str(currentRow, "scope")
        if store.taskFieldIsVisible("scope") { facts.append(TaskDetailFact(label: "Domaine", value: scope == "extra" ? "Extrascolaire" : "Scolaire")) }
        let subjectId = J.int(currentRow, "subject_id")
        let subject = store.subjectName(subjectId)
        if store.taskFieldIsVisible("subject_id"), subjectId > 0 && !subject.isEmpty {
            facts.append(TaskDetailFact(label: "Matière", value: subject))
        }
        let chapterId = J.int(currentRow, "chapter_id")
        let chapter = store.chapterName(chapterId)
        if store.taskFieldIsVisible("chapter_id"), chapterId > 0 && !chapter.isEmpty {
            var value = chapter
            let part = J.int(currentRow, "chapter_part_id")
            if store.taskFieldIsVisible("chapter_part_id"), part > 0 { value += " · partie \(part)" }
            facts.append(TaskDetailFact(label: "Chapitre", value: value))
        }
        let methodId = J.int(currentRow, "methods_id")
        if store.taskFieldIsVisible("methods_id"), methodId > 0, let method = store.methodOptions().first(where: { $0.id == methodId }) {
            facts.append(TaskDetailFact(label: "Méthode", value: method.name))
        }
        for (label, key, idKey, rowKey) in [
            ("Type", "types", "type_id", "type_id"),
            ("Priorité", "priorities", "priority_id", "priority_id"),
            ("Attention", "attention", "attention_level_id", "attention_level_id"),
            ("Drapeau", "flags", "flag_id", "flags_id"),
            ("Étiquette", "labels", "label_id", "labels_id"),
        ] {
            let prefKey = ["type_id": "type_id", "priority_id": "priority_id", "attention_level_id": "attention_level_id", "flags_id": "flags_id", "labels_id": "labels_id"][rowKey] ?? rowKey
            guard store.taskFieldIsVisible(prefKey) else { continue }
            let id = J.int(currentRow, rowKey)
            if id > 0,
               let option = store.lookupOptions(key, idKey: idKey).first(where: { $0.id == id }),
               !option.name.isEmpty {
                facts.append(TaskDetailFact(label: label, value: option.name))
            }
        }
        let action = J.str(currentRow, "linked_action")
        if store.taskFieldIsVisible("linked_action"), !action.isEmpty {
            facts.append(TaskDetailFact(label: "Action", value: actionLabel(action)))
        }
        let learnKey = J.str(currentRow, "learn_method")
        if store.taskFieldIsVisible("learn_method"), !learnKey.isEmpty, let m = ReviewCatalog.method(learnKey) {
            facts.append(TaskDetailFact(label: "Méthode d’apprentissage", value: m.label))
        }
        let path = J.str(currentRow, "path")
        if store.taskFieldIsVisible("path"), !path.isEmpty && path != "/" {
            facts.append(TaskDetailFact(label: "Dossier", value: folderLabel(path)))
        }
        if store.taskFieldIsVisible("after_class"), J.bool(currentRow, "after_class") {
            facts.append(TaskDetailFact(label: "Après le cours", value: "Oui"))
        }
        let hw = J.str(currentRow, "homeworks_id")
        if store.taskFieldIsVisible("homeworks_id"), !hw.isEmpty {
            facts.append(TaskDetailFact(label: "Réf. devoir", value: hw))
        }
        #if SCREEN_TIME
        if let st = J.dict(additionalData(currentRow)["screen_time"]), J.bool(st, "enabled") {
            facts.append(TaskDetailFact(label: "Temps d'écran", value: "Coché auto après \(J.int(st, "minutes")) min"))
        }
        #endif
        return facts
    }

    private var urlLinks: [String] {
        let raw = J.str(currentRow, "urls")
        guard !raw.isEmpty else { return [] }
        var links: [String] = []
        if let data = raw.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
            links = arr
        } else if let arr = currentRow["urls"] as? [Any] {
            links = arr.compactMap { $0 as? String }
        }
        return links.filter { !$0.isEmpty }
    }

    private var stepItems: [(text: String, minutes: Int)] {
        let raw = J.str(currentRow, "steps")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return arr.compactMap { item in
            if let d = item as? [String: Any] {
                let t = J.str(d, "t").isEmpty ? J.str(d, "text") : J.str(d, "t")
                return (t, J.int(d, "m"))
            }
            if let s = item as? String { return (s, 0) }
            return nil
        }
    }

    private func additionalData(_ r: [String: Any]) -> [String: Any] {
        let raw = J.str(r, "additional_data")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    private func recurrenceLabel(_ r: [String: Any]) -> String? {
        let rec = J.dict(additionalData(r)["recurrence"]) ?? [:]
        let freq = J.str(rec, "freq")
        guard !freq.isEmpty else { return nil }
        let time = J.str(rec, "time")
        let timeSuffix = time.isEmpty ? "" : " à \(time)"
        let base: String
        switch freq {
        case "daily": base = "Quotidien"
        case "weekly":
            let names = ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]
            let days = (rec["days"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
            let label = days.isEmpty ? "Jour de départ" : days.sorted().compactMap { names.indices.contains($0) ? names[$0] : nil }.joined(separator: ", ")
            base = "Hebdomadaire (\(label))"
        case "monthly":
            let dom = J.int(rec, "dom")
            let doms = (rec["doms"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
            let label: String
            if dom > 0 { label = "jour \(dom)" }
            else if !doms.isEmpty { label = "jours " + doms.sorted().map(String.init).joined(separator: ", ") }
            else { label = "chaque mois" }
            base = "Mensuel (\(label))"
        case "yearly":
            base = "Annuel (\(J.int(rec, "month"))/\(J.int(rec, "day")))"
        default: return nil
        }
        // Exclusions récurrentes (recurrence.skip)
        let skip = J.dict(rec["skip"]) ?? [:]
        var excl: [String] = []
        if J.bool(skip, "weekend") { excl.append("hors week-end") }
        if J.bool(skip, "holidays") { excl.append("hors jours fériés") }
        let cds = (skip["course_days"] as? [Any]) ?? []
        if !cds.isEmpty { excl.append("hors jours de cours") }
        let exclSuffix = excl.isEmpty ? "" : " — " + excl.joined(separator: ", ")
        return base + timeSuffix + exclSuffix
    }

    private func excludedPeriodLines(_ r: [String: Any]) -> String {
        periodRangeLines(r["excludes_periods"])
    }

    private func periodRangeLines(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        var entries: [Any] = []
        if let raw = value as? String {
            if let data = raw.data(using: .utf8), let array = try? JSONSerialization.jsonObject(with: data) as? [Any] {
                entries = array
            } else if !raw.isEmpty {
                entries = raw.components(separatedBy: .newlines).filter { !$0.isEmpty }
            }
        } else if let array = value as? [Any] {
            entries = array
        }
        let output = entries.compactMap { entry -> String? in
            let start: String
            let end: String
            if let item = entry as? [String: Any] {
                start = J.str(item, "start").isEmpty ? J.str(item, "from") : J.str(item, "start")
                end = J.str(item, "end").isEmpty ? J.str(item, "to") : J.str(item, "end")
            } else if let line = entry as? String {
                let parts = line.components(separatedBy: "→")
                if parts.count == 2 { start = parts[0].trimmingCharacters(in: .whitespaces); end = parts[1].trimmingCharacters(in: .whitespaces) }
                else { return line }
            } else { return nil }
            return start.isEmpty || end.isEmpty ? nil : "\(start) → \(end)"
        }
        return output.joined(separator: " · ")
    }

    private func folderLabel(_ p: String) -> String {
        if p == "/" || p.isEmpty { return "Racine" }
        return (store.meta["folders"] ?? []).first { J.str($0, "path") == p }
            .map { J.str($0, "name").isEmpty ? p : J.str($0, "name") } ?? p
    }

    var body: some View {
        NavigationStack(path: $path) {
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
                            if store.taskFieldIsVisible("is_homework"), J.bool(currentRow, "is_homework") {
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
                    if !table.hasPrefix("trash") { learningLinkCard }
                    let details = store.taskFieldIsVisible("text_body") ? J.str(currentRow, "text_body").trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    if !details.isEmpty {
                        textCard("Détails", text: details)
                    }
                    let comments = store.taskFieldIsVisible("comments") ? J.str(currentRow, "comments").trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    if !comments.isEmpty {
                        textCard("Commentaires", text: comments)
                    }
                    let aiComments = store.taskFieldIsVisible("ai_comments") ? J.str(currentRow, "ai_comments").trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    if !aiComments.isEmpty {
                        textCard("Commentaire IA", text: aiComments)
                    }
                    let steps = store.taskFieldIsVisible("steps") ? stepItems : []
                    if !steps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Étapes")
                                .font(.headline)
                            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                                HStack(spacing: 8) {
                                    Text("•").foregroundStyle(.secondary)
                                    Text(step.text).font(.body)
                                    if step.minutes > 0 {
                                        Text("· \(step.minutes) min")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard()
                    }
                    if !urlLinks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Liens")
                                .font(.headline)
                            ForEach(urlLinks, id: \.self) { url in
                                if let link = URL(string: url), link.scheme != nil {
                                    Link(destination: link) {
                                        Label(url, systemImage: "link")
                                            .font(.subheadline)
                                            .lineLimit(1)
                                    }
                                } else {
                                    Text(url).font(.subheadline)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard()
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
            .softTopScrollEdge()
            .frostedScrollSurface()
            .navigationTitle("Tâche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { onClose() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if table.hasPrefix("trash") {
                        HStack {
                            Button(trashBusy ? "…" : "Restaurer") {
                                Task {
                                    trashBusy = true
                                    await store.restoreTask(table: table, taskId: J.int(currentRow, "task_id"))
                                    trashBusy = false
                                    onClose()
                                }
                            }
                            .disabled(trashBusy)
                            Button(role: .destructive) {
                                confirmPurge = true
                            } label: {
                                Image(systemName: "trash")
                            }
                            .disabled(trashBusy)
                        }
                    } else {
                        HStack {
                            Button {
                                Task { await store.toggleDone(table: table, taskId: J.int(currentRow, "task_id")) }
                            } label: {
                                Image(systemName: J.rowDone(currentRow, table) ? "circle" : "checkmark.circle")
                            }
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
                            Button("Modifier") {
                                activeSheet = .editor(table: table, row: currentRow, parentTaskId: nil, closeDetailOnDone: true)
                            }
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
                case .learnMaterial(let ch, let key):
                    LearnMaterialView(store: store, chapter: ch, methodKey: key)
                case .spaced(let ch):
                    SpacedReviewSheet(store: store, chapter: ch)
                case .flashcards(let ch):
                    FlashcardReviewSheet(store: store, chapter: ch)
                case .testSetup(let ch):
                    TestSetupSheet(quizCount: Self.quizCount(of: ch)) { notation, maxMinutes, keyboardInput in
                        activeSheet = nil
                        // Launch the mock-exam session directly.
                        aiLaunching = true
                        aiLaunchTitle = "Génération de l'examen"
                        aiLaunchStatus = "L'IA prépare l'examen blanc…"
                        Task {
                            defer { aiLaunching = false }
                            do {
                                var payload: [String: Any] = [
                                    "lesson_id": J.int(ch, "lesson_id"),
                                    "activity_type": "test",
                                    "method": "mock_exam",
                                    "notation": notation,
                                    "keyboard_input": keyboardInput,
                                    "task_id": J.int(currentRow, "task_id"),
                                ]
                                if let maxMinutes { payload["max_minutes"] = maxMinutes }
                                let result = try await store.api.learning("session-start", payload)
                                if let session = J.dict(result["session"]) {
                                    runnerSession = session
                                }
                            } catch { launchError = error.localizedDescription }
                        }
                    }
                case .synthesis(let sid):
                    GlobalSynthesisView(store: store, subjectId: sid)
                }
            }
            .navigationDestination(for: TaskDetailRoute.self) { route in
                switch route {
                case .subject(let id):
                    if let subj = store.subjects.first(where: { J.int($0, "subject_id") == id }) {
                        SubjectDetailView(store: store, subject: subj, onPickChapter: { picked in
                            if let picked {
                                path.append(.chapter(J.int(picked, "lesson_id")))
                            } else {
                                path.removeLast()
                            }
                        })
                    }
                case .chapter(let id):
                    if let ch = store.chapters.first(where: { J.int($0, "lesson_id") == id }) {
                        ChapterDetailView(store: store, chapter: ch) {
                            path.removeLast()
                        }
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { runnerSession != nil },
                set: { if !$0 { runnerSession = nil } }
            )) {
                if let s = runnerSession {
                    LearningSessionRunnerView(store: store, session: s) {
                        Task { await store.loadAll() }
                    }
                }
            }
            .confirmationDialog(
                "Une séance existe déjà",
                isPresented: $showResumeChoice,
                titleVisibility: .visible
            ) {
                Button("Reprendre") {
                    if let s = pendingSession { runnerSession = s }
                }
                Button("Supprimer et recommencer", role: .destructive) {
                    if let s = pendingSession, let launch = pendingLaunch {
                        let key = launch.key
                        Task {
                            _ = try? await store.api.learning("session-discard", ["session_id": J.str(s, "id")])
                            startGuided(chapter: launch.chapter, key: key, taskId: J.int(currentRow, "task_id"))
                        }
                    }
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Reprenez la progression sauvegardée ou supprimez-la pour recommencer.")
            }
            .alert("Lancement impossible", isPresented: Binding(
                get: { launchError != nil },
                set: { if !$0 { launchError = nil } }
            )) {
                Button("OK") { launchError = nil }
            } message: {
                Text(launchError ?? "")
            }
            .confirmationDialog(
                "Supprimer définitivement ?",
                isPresented: $confirmPurge,
                titleVisibility: .visible
            ) {
                Button("Supprimer définitivement", role: .destructive) {
                    Task {
                        trashBusy = true
                        await store.purgeTask(table: table, taskId: J.int(currentRow, "task_id"))
                        trashBusy = false
                        onClose()
                    }
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Cette action est irréversible.")
            }
            .fullScreenCover(isPresented: $aiLaunching) {
                AILoadingOverlay(title: aiLaunchTitle, status: aiLaunchStatus)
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

    // MARK: - Learning link (subject / chapter / method → guide or launch)

    private var linkedChapter: [String: Any]? {
        let cid = J.int(currentRow, "chapter_id")
        guard cid > 0 else { return nil }
        return store.chapters.first { J.int($0, "lesson_id") == cid }
    }

    private var linkedSubject: [String: Any]? {
        let sid = J.int(currentRow, "subject_id")
        guard sid > 0 else { return nil }
        return store.subjects.first { J.int($0, "subject_id") == sid }
    }

    private var learnMethodKey: String { J.str(currentRow, "learn_method") }

    private var learningLinkCard: some View {
        let ch = linkedChapter
        let subj = linkedSubject
        let lm = ReviewCatalog.method(learnMethodKey)
        let act = store.taskFieldIsVisible("linked_action") ? J.str(currentRow, "linked_action") : ""
        let hasLink = (store.taskFieldIsVisible("chapter_id") && ch != nil) ||
            (store.taskFieldIsVisible("subject_id") && subj != nil) ||
            (store.taskFieldIsVisible("learn_method") && lm != nil) || !act.isEmpty
        return Group {
            if hasLink {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Lien d’apprentissage").font(.headline)
                    if store.taskFieldIsVisible("learn_method"), let ch, let lm {
                        Button { launchLearning(chapter: ch, key: lm.key) } label: {
                            Label("Lancer — \(lm.label)", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.uiAccent)
                    }
                    if store.taskFieldIsVisible("chapter_id"), let ch {
                        Button { path.append(.chapter(J.int(ch, "lesson_id"))) } label: {
                            Label("Ouvrir le chapitre — \(J.str(ch, "lesson_name"))", systemImage: "book")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    } else if store.taskFieldIsVisible("subject_id"), let subj {
                        Button { path.append(.subject(J.int(subj, "subject_id"))) } label: {
                            Label("Ouvrir la matière — \(J.str(subj, "subject_name"))", systemImage: "books.vertical")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                    if !act.isEmpty, let ch {
                        Button { path.append(.chapter(J.int(ch, "lesson_id"))) } label: {
                            Label("\(actionLabel(act)) — \(J.str(ch, "lesson_name"))", systemImage: "bolt")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                    Text(ch != nil && lm != nil
                         ? "La séance lancée coche cette tâche automatiquement à l'enregistrement."
                         : ch != nil ? "Ouvre le chapitre lié pour choisir une méthode ou un outil."
                         : subj != nil ? "Ouvre la matière liée pour choisir un chapitre."
                         : "Choisis une méthode ou un chapitre pour rendre cette tâche lançable.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .themeCard()
            }
        }
    }

    /// Route a learn-method key exactly like ChapterDetailView.pickMethod.
    private func launchLearning(chapter ch: [String: Any], key: String) {
        guard let m = ReviewCatalog.method(key) else { return }
        let taskId = J.int(currentRow, "task_id")
        switch m.key {
        case "flashcards":
            activeSheet = .flashcards(chapter: ch)
        case "activities":
            activeSheet = .testSetup(chapter: ch)
        case "spaced":
            activeSheet = .spaced(chapter: ch)
        case "global_synthesis":
            activeSheet = .synthesis(subjectId: J.int(ch, "subject_id"))
        default:
            if m.gen {
                activeSheet = .learnMaterial(chapter: ch, key: m.key)
            } else {
                startGuided(chapter: ch, key: m.key, taskId: taskId)
            }
        }
    }

    /// session-start guided + task link; mirrors ChapterDetailView.startSession.
    private func startGuided(chapter ch: [String: Any], key: String, taskId: Int) {
        launchError = nil
        aiLaunching = true
        aiLaunchTitle = "Préparation de la séance"
        aiLaunchStatus = "L'IA prépare le contenu…"
        Task {
            defer { aiLaunching = false }
            do {
                var payload: [String: Any] = [
                    "lesson_id": J.int(ch, "lesson_id"),
                    "activity_type": "guided",
                    "method": key,
                ]
                if taskId > 0 { payload["task_id"] = taskId }
                let result = try await store.api.learning("session-start", payload)
                if J.bool(result, "requires_choice"), let session = J.dict(result["session"]) {
                    pendingSession = session
                    pendingLaunch = (ch, key)
                    showResumeChoice = true
                } else if let session = J.dict(result["session"]) {
                    runnerSession = session
                } else {
                    throw APIClient.APIError.badResponse
                }
            } catch {
                launchError = error.localizedDescription
            }
        }
    }

    private static func quizCount(of chapter: [String: Any]) -> Int {
        let raw = J.str(chapter, "tests")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let acts = obj["activities"] as? [Any] else { return 0 }
        return acts.count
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

/// Native form covering every task column — mirrors the web field spec
/// (TASK_SECTIONS): details, planning (échéance + rappel + récurrence),
/// organisation (matière → dossier), URLs, notes IA et modèles.
struct TaskEditorView: View {
    @ObservedObject var store: WorkspaceStore
    let table: String
    let row: [String: Any]?
    var parentTaskId: Int? = nil
    var prefill: [String: Any]? = nil
    let onDone: () -> Void

    @State private var entityTable = "tasks"   // tasks|events|repeat_tasks|repeat_events (new only)
    @State private var title = ""
    @State private var bodyText = ""
    @State private var comments = ""
    @State private var aiComments = ""
    @State private var aiBusy = false
    @State private var hasDate = false
    @State private var remindDate = Date()
    @State private var reminderMode = "none"   // none|day_before|same_day|custom
    @State private var reminderTime = Date()
    @State private var isHomework = false
    @State private var allowLumaToDoIt = false
    @State private var pushTasks = false
    @State private var afterClass = false
    @State private var isDone = false
    @State private var scope = "school"        // school|extra
    @State private var subjectId = 0
    @State private var chapterId = 0
    @State private var chapterPartId = 0
    @State private var methodId = 0
    @State private var typeId = 0
    @State private var priorityId = 0
    @State private var attentionId = 0
    @State private var flagId = 0
    @State private var labelId = 0
    @State private var path = "/"
    @State private var linkedAction = ""
    @State private var learnMethod = ""
    @State private var frequency = ""
    @State private var homeworksId = ""
    @State private var edSync = false
    @State private var daypart = ""
    @State private var edHomeworkItems: [[String: Any]] = []
    @State private var edHwLoading = false
    @State private var urlsText = ""
    @State private var includedPeriods: [TaskPeriodRange] = []
    @State private var excludedPeriods: [TaskPeriodRange] = []
    @State private var legacyIncludedPeriods: [String] = []
    @State private var legacyExcludedPeriods: [String] = []
    @State private var steps: [TaskStep] = []
    @State private var durHours = 0
    @State private var durMinutes = 0
    // Récurrence structurée (additional_data.recurrence)
    @State private var recTime = Date()
    @State private var recDays: Set<Int> = []
    @State private var recDoms: Set<Int> = []
    @State private var recMonth = 1
    @State private var recDay = 1
    @State private var recAnnualOverride = false
    // Exclusions de récurrence (recurrence.skip) — week-end / fériés /
    // jours de cours (weekdays « JS » résolus depuis l'emploi du temps ED).
    @State private var skipWeekend = false
    @State private var skipHolidays = false
    @State private var skipCourseDays = false
    @State private var skipCourseDaySet: Set<Int> = []
    @State private var resolvingCourseDays = false
    #if SCREEN_TIME
    // Lien « temps d'écran » (additional_data.screen_time) — cocher
    // automatiquement après N minutes d'usage sur les apps/sites choisis.
    @State private var stEnabled = false
    @State private var stSelection = FamilyActivitySelection()
    @State private var stMinutes = 15
    #endif
    @State private var busy = false
    @State private var error: String?
    @State private var showSaveTemplate = false
    @State private var templateName = ""

    struct TaskStep: Identifiable {
        let id = UUID()
        var text = ""
        var minutes = 0
    }

    struct TaskPeriodRange: Identifiable {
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
    private let reminderOptions: [(String, String)] = [
        ("none", "Aucun"), ("day_before", "La veille"),
        ("same_day", "Le jour même"), ("custom", "Personnalisé"),
    ]
    private let entityOptions: [(String, String)] = [
        ("tasks", "Tâche"), ("events", "Événement"),
        ("repeat_tasks", "Tâche récurrente"), ("repeat_events", "Événement récurrent"),
    ]
    private let scopeOptions: [(String, String)] = [("school", "Scolaire"), ("extra", "Extrascolaire")]
    private let daypartOptions: [(String, String)] = [("", "—"), ("morning", "Matin"), ("afternoon", "Après-midi"), ("allday", "Toute la journée")]
    private let actions: [(String, String)] = [
        ("", "—"), ("import", "Importer une leçon"), ("course", "Générer le cours"),
        ("flashcards", "Flashcards"), ("activities", "Activités / tests"),
        ("review", "Révision"), ("examplan", "Planifier le contrôle"),
        ("ask", "Poser une question IA"), ("edit", "Modifier le cours"), ("eval", "Évaluation"),
    ]
    private let weekdays = [(1, "L"), (2, "M"), (3, "M"), (4, "J"), (5, "V"), (6, "S"), (0, "D")]
    private let months = ["janvier", "février", "mars", "avril", "mai", "juin",
                          "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

    private var isNew: Bool { row == nil }
    private var isRepeat: Bool { taskTable.hasPrefix("repeat") }
    private var isEvent: Bool { taskTable.hasSuffix("events") }
    private var isSchoolTask: Bool { !isEvent }
    private var taskTable: String {
        if isNew {
            if parentTaskId != nil { return "tasks" }
            return entityTable
        }
        return table
    }
    /// school-scoped fields hide when the scope is "extra" (web fscope rule)
    /// and school columns don't exist on event tables anyway.
    private var showSchoolFields: Bool { isSchoolTask && scope != "extra" }

    private var selectedLearningMethodTitle: String {
        guard !learnMethod.isEmpty else { return "—" }
        return ReviewCatalog.method(learnMethod)?.label ?? learnMethod
    }

    private var learningMethodMenu: some View {
        Menu {
            Button {
                learnMethod = ""
            } label: {
                Label("Aucune méthode", systemImage: learnMethod.isEmpty ? "checkmark" : "minus.circle")
            }
            ForEach(ReviewCatalog.categories) { category in
                Section(category.title) {
                    ForEach(category.methods) { method in
                        let selected = learnMethod == method.key
                        Button {
                            learnMethod = selected ? "" : method.key
                        } label: {
                            if selected {
                                Label("\(method.label) · retirer", systemImage: "checkmark")
                            } else {
                                Text(method.label)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text("Méthode d’apprentissage").foregroundStyle(.primary)
                Spacer(minLength: 4)
                Text(selectedLearningMethodTitle)
                    .foregroundStyle(learnMethod.isEmpty ? Color.secondary : store.theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Méthode d’apprentissage : \(selectedLearningMethodTitle). Choisir ou retirer")
    }

    private var workMethodMenu: some View {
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
                    .foregroundStyle(methodId == 0 ? Color.secondary : store.theme.accent)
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

    private var folderPaths: [String] {
        var paths = ["/"]
        for f in store.meta["folders"] ?? [] {
            let p = J.str(f, "path")
            if !p.isEmpty && !paths.contains(p) { paths.append(p) }
        }
        return paths.sorted()
    }

    private func folderLabel(_ p: String) -> String {
        if p == "/" || p.isEmpty { return "Racine" }
        return (store.meta["folders"] ?? []).first { J.str($0, "path") == p }
            .map { J.str($0, "name").isEmpty ? p : J.str($0, "name") } ?? p
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew && parentTaskId == nil {
                    Section("Nature") {
                        Picker("Élément", selection: $entityTable) {
                            ForEach(entityOptions, id: \.0) { Text($1).tag($0) }
                        }
                    }
                }

                Section("Tâche") {
                    TextField("Titre", text: $title)
                    if store.taskFieldIsVisible("text_body") {
                        TextField("Détails", text: $bodyText, axis: .vertical).lineLimit(3...6)
                    }
                    if store.taskFieldIsVisible("steps") { stepsEditor }
                    if !isRepeat {
                        Toggle("Terminée", isOn: $isDone)
                    }
                    if isSchoolTask {
                        if store.taskFieldIsVisible("is_homework") { Toggle("Devoir", isOn: $isHomework) }
                        if store.taskFieldIsVisible("after_class") { Toggle("Après le cours", isOn: $afterClass) }
                    }
                    if store.taskFieldIsVisible("push_tasks") { Toggle("Notifications push", isOn: $pushTasks) }
                }

                if ["tasks", "repeat_tasks"].contains(taskTable), store.taskFieldIsVisible("allow_luma_to_do_it") {
                    Section("Luma") {
                        Toggle("Luma peut s’en charger", isOn: $allowLumaToDoIt)
                        Text("Autorise Luma à réaliser l’action décrite par cette tâche. Cela ne coche pas la tâche comme terminée.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Planification") {
                    if store.taskFieldIsVisible("remind_date") { Toggle(isRepeat ? "Date de première échéance" : "Date d’échéance", isOn: $hasDate) }
                    if store.taskFieldIsVisible("remind_date"), hasDate {
                        DatePicker(isRepeat ? "Première occurrence" : "Échéance", selection: $remindDate, displayedComponents: [.date, .hourAndMinute])
                    }
                    if isRepeat {
                        Text("Cette échéance sert aussi de date de départ à la récurrence.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if store.taskFieldIsVisible("reminder") { Picker("Rappel", selection: $reminderMode) {
                        ForEach(reminderOptions, id: \.0) { Text($1).tag($0) }
                    } }
                    if store.taskFieldIsVisible("reminder"), reminderMode == "custom" {
                        DatePicker("Heure du rappel", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    }
                    if store.taskFieldIsVisible("duration") {
                        Stepper("Durée : \(durHours) h", value: $durHours, in: 0...99)
                        Stepper("Durée : \(durMinutes) min", value: $durMinutes, in: 0...59)
                    }
                }

                if isRepeat {
                    Section("Récurrence") {
                        if store.taskFieldIsVisible("frequency") { Picker("Fréquence", selection: $frequency) {
                            ForEach(freqOptions, id: \.0) { Text($1).tag($0) }
                        } }
                        if store.taskFieldIsVisible("frequency"), frequency == "daily" || frequency == "weekly" || frequency == "monthly" || frequency == "yearly" {
                            DatePicker("Heure", selection: $recTime, displayedComponents: .hourAndMinute)
                        }
                        if store.taskFieldIsVisible("frequency"), frequency == "weekly" {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                                ForEach(weekdays, id: \.0) { d, l in
                                    Button {
                                        if recDays.contains(d) { recDays.remove(d) } else { recDays.insert(d) }
                                    } label: {
                                        Text(l).font(.caption.weight(.bold))
                                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                                            .background(recDays.contains(d) ? store.theme.accent.opacity(0.3) : Color(.secondarySystemBackground))
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }.buttonStyle(.plain)
                                }
                            }
                            Text("Choisissez les jours voulus. Sans sélection, la tâche reprend le jour de semaine de sa première échéance.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if store.taskFieldIsVisible("frequency"), frequency == "monthly" {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                                ForEach(1...31, id: \.self) { n in
                                    Button {
                                        if recDoms.contains(n) { recDoms.remove(n) } else { recDoms.insert(n) }
                                    } label: {
                                        Text("\(n)").font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                                            .background(recDoms.contains(n) ? store.theme.accent.opacity(0.3) : Color(.secondarySystemBackground))
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }.buttonStyle(.plain)
                                }
                            }
                            Text("Choisissez les jours voulus. Sans sélection, la tâche reprend le jour de sa première échéance.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if store.taskFieldIsVisible("frequency"), frequency == "yearly" {
                            Toggle("Date annuelle différente de l’échéance", isOn: $recAnnualOverride)
                                .onChange(of: recAnnualOverride) { _, enabled in
                                    guard enabled else { return }
                                    let components = Calendar.current.dateComponents([.month, .day], from: remindDate)
                                    recMonth = components.month ?? 1
                                    recDay = components.day ?? 1
                                }
                            if recAnnualOverride {
                                Picker("Mois", selection: $recMonth) {
                                    ForEach(1...12, id: \.self) { Text(months[$0 - 1]).tag($0) }
                                }
                                Stepper("Jour : \(recDay)", value: $recDay, in: 1...31)
                            }
                            Text("Sans exception, le mois et le jour viennent de la première échéance.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if store.taskFieldIsVisible("frequency"), frequency == "daily" || frequency == "weekly" || frequency == "monthly" || frequency == "yearly" {
                            Divider()
                            Text("À exclure").font(.subheadline.weight(.semibold))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], alignment: .leading, spacing: 8) {
                                recurrenceExclusionChip("Week-end", selected: skipWeekend) { skipWeekend.toggle() }
                                recurrenceExclusionChip("Jours fériés", selected: skipHolidays) { skipHolidays.toggle() }
                                recurrenceExclusionChip("Jours de cours", selected: skipCourseDays) {
                                    skipCourseDays.toggle()
                                    if skipCourseDays { Task { await resolveCourseDays() } }
                                }
                            }
                            if skipCourseDays {
                                Text(courseDaysCaption).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if store.taskFieldIsVisible("periods") { periodRangeEditor("Périodes à inclure", ranges: $includedPeriods) }
                        if store.taskFieldIsVisible("excludes_periods") { periodRangeEditor("Périodes à exclure", ranges: $excludedPeriods) }
                    }
                }

                Section("Organisation") {
                    if store.taskFieldIsVisible("scope") { Picker("Domaine", selection: $scope) {
                        ForEach(scopeOptions, id: \.0) { Text($1).tag($0) }
                    } }
                    if store.taskFieldIsVisible("daypart") { Picker("Moment de la journée", selection: $daypart) {
                        ForEach(daypartOptions, id: \.0) { Text($1).tag($0) }
                    } }
                    if showSchoolFields {
                        if store.taskFieldIsVisible("subject_id") { Picker("Matière", selection: $subjectId) {
                            Text("—").tag(0)
                            ForEach(store.subjects, id: \.self.subjectId) { s in
                                Text(J.str(s, "subject_name")).tag(J.int(s, "subject_id"))
                            }
                        } }
                        if store.taskFieldIsVisible("chapter_id") { Picker("Chapitre", selection: $chapterId) {
                            Text("—").tag(0)
                            ForEach(store.chapters.filter { subjectId == 0 || J.int($0, "subject_id") == subjectId }, id: \.self.lessonId) { c in
                                Text(J.str(c, "lesson_name")).tag(J.int(c, "lesson_id"))
                            }
                        } }
                        if store.taskFieldIsVisible("chapter_part_id"), chapterId > 0 {
                            Stepper("Partie du chapitre : \(chapterPartId)", value: $chapterPartId, in: 0...50)
                        }
                        if store.taskFieldIsVisible("linked_action") { Picker("Action liée", selection: $linkedAction) {
                            ForEach(actions, id: \.0) { Text($1).tag($0) }
                        } }
                        if store.taskFieldIsVisible("learn_method") { learningMethodMenu }
                    }
                    if isSchoolTask {
                        if store.taskFieldIsVisible("methods_id") { workMethodMenu }
                        if store.taskFieldIsVisible("type_id") { Picker("Type", selection: $typeId) {
                            Text("—").tag(0)
                            ForEach(store.lookupOptions("types", idKey: "type_id"), id: \.id) { o in
                                Text(o.name.isEmpty ? "Type \(o.id)" : o.name).tag(o.id)
                            }
                        } }
                    }
                    if store.taskFieldIsVisible("priority_id") { Picker("Priorité", selection: $priorityId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("priorities", idKey: "priority_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Priorité \(o.id)" : o.name).tag(o.id)
                        }
                    } }
                    if isSchoolTask {
                        if store.taskFieldIsVisible("attention_level_id") { Picker("Attention", selection: $attentionId) {
                            Text("—").tag(0)
                            ForEach(store.lookupOptions("attention", idKey: "attention_level_id"), id: \.id) { o in
                                Text(o.name.isEmpty ? "Attention \(o.id)" : o.name).tag(o.id)
                            }
                        } }
                    }
                    if store.taskFieldIsVisible("flags_id") { Picker("Drapeau", selection: $flagId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("flags", idKey: "flag_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Drapeau \(o.id)" : o.name).tag(o.id)
                        }
                    } }
                    if store.taskFieldIsVisible("labels_id") { Picker("Étiquette", selection: $labelId) {
                        Text("—").tag(0)
                        ForEach(store.lookupOptions("labels", idKey: "label_id"), id: \.id) { o in
                            Text(o.name.isEmpty ? "Étiquette \(o.id)" : o.name).tag(o.id)
                        }
                    } }
                    if store.taskFieldIsVisible("path") { Picker("Dossier", selection: $path) {
                        ForEach(folderPaths, id: \.self) { p in
                            Text(folderLabel(p)).tag(p)
                        }
                    } }
                }

                Section("Liens & références") {
                    if store.taskFieldIsVisible("urls") {
                        TextField("URLs (une par ligne)", text: $urlsText, axis: .vertical).lineLimit(2...6)
                    }
                    if isSchoolTask {
                        if store.taskFieldIsVisible("homeworks_id"), edHomeworkItems.isEmpty && !edHwLoading {
                            TextField("Réf. devoir ÉcoleDirecte", text: $homeworksId)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        } else if store.taskFieldIsVisible("homeworks_id") {
                            Picker("Devoir ÉcoleDirecte", selection: $homeworksId) {
                                Text("— Aucun devoir —").tag("")
                                ForEach(Array(edHomeworkItems.enumerated()), id: \.offset) { _, item in
                                    Text(J.str(item, "label")).tag(J.str(item, "id"))
                                }
                            }
                        }
                        if store.taskFieldIsVisible("homeworks_id"), !homeworksId.isEmpty {
                            Toggle("Synchroniser sur ÉcoleDirecte", isOn: $edSync)
                        }
                    }
                }

                #if SCREEN_TIME
                if ScreenTimeManager.familyControlsAvailable {
                Section {
                    Toggle("Cocher après usage d'apps", isOn: $stEnabled)
                    if stEnabled {
                        FamilyActivityPicker(selection: $stSelection)
                        Stepper("Après \(stMinutes) min d'utilisation", value: $stMinutes, in: 1...240)
                        Text("La tâche sera cochée automatiquement quand le temps passé sur les apps, catégories ou sites choisis atteint ce seuil dans la journée — pour les récurrentes, chaque jour.")
                            .font(.caption).foregroundStyle(.secondary)
                        if !ScreenTimeManager.shared.authorized {
                            Text("Autorise d'abord le temps d'écran dans Réglages → Temps d'écran.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                } header: {
                    Text("Temps d'écran")
                } footer: {
                    Text("Option avancée : utilise l'accès « Temps d'écran » d'iOS (FamilyControls) pour mesurer l'usage et cocher la tâche automatiquement.")
                }
                }
                #endif

                Section("Notes") {
                    if store.taskFieldIsVisible("comments") {
                        TextField("Commentaires", text: $comments, axis: .vertical).lineLimit(2...5)
                    }
                    if store.taskFieldIsVisible("ai_comments") { HStack {
                        Text("Commentaire IA").foregroundStyle(.secondary)
                        Spacer()
                        Button(aiBusy ? "…" : (aiComments.isEmpty ? "Générer" : "Régénérer")) {
                            Task { await generateAiComment() }
                        }
                        .disabled(aiBusy)
                    } }
                    if store.taskFieldIsVisible("ai_comments"), !aiComments.isEmpty {
                        Text(aiComments).font(.callout).foregroundStyle(.secondary)
                    }
                }

                if isNew {
                    Section("Modèles") {
                        Button("Enregistrer comme modèle…") { showSaveTemplate = true }
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouvel élément" : "Modifier")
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
            .task { await loadEdHomeworkOptions() }
            .alert("Nom du modèle", isPresented: $showSaveTemplate) {
                TextField("ex. Devoir type", text: $templateName)
                Button("Enregistrer") { Task { await saveTemplate() } }
                Button("Annuler", role: .cancel) {}
            }
        }
        .frostedSheet()
        .aiLoading(aiBusy, title: "Commentaire IA", status: "Rédaction par l'IA…")
    }

    @ViewBuilder
    private var stepsEditor: some View {
        ForEach($steps) { $step in
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 24, height: 36)
                    .contentShape(Rectangle())
                    .draggable(step.id.uuidString)
                    .accessibilityLabel("Déplacer l’étape")
                TextField("Étape…", text: $step.text)
                TextField("min", value: $step.minutes, format: .number)
                    .keyboardType(.numberPad)
                    .frame(width: 52)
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
        if let p = prefill { applyPrefill(p) }
        guard let row else { return }
        title = J.str(row, "title")
        bodyText = J.str(row, "text_body")
        comments = J.str(row, "comments")
        aiComments = J.str(row, "ai_comments")
        isDone = J.rowDone(row, table)
        isHomework = J.bool(row, "is_homework")
        allowLumaToDoIt = J.bool(row, "allow_luma_to_do_it")
        pushTasks = J.bool(row, "push_tasks")
        afterClass = J.int(row, "after_class") == 1
        scope = J.str(row, "scope").isEmpty ? "school" : J.str(row, "scope")
        subjectId = J.int(row, "subject_id")
        chapterId = J.int(row, "chapter_id")
        chapterPartId = J.int(row, "chapter_part_id")
        methodId = J.int(row, "methods_id")
        typeId = J.int(row, "type_id")
        priorityId = J.int(row, "priority_id")
        attentionId = J.int(row, "attention_level_id")
        flagId = J.int(row, "flags_id")
        labelId = J.int(row, "labels_id")
        linkedAction = J.str(row, "linked_action")
        learnMethod = J.str(row, "learn_method")
        frequency = J.str(row, "frequency")
        homeworksId = J.str(row, "homeworks_id")
        daypart = J.str(row, "daypart")
        path = J.str(row, "path").isEmpty ? "/" : J.str(row, "path")
        urlsText = linesText(row["urls"])
        (includedPeriods, legacyIncludedPeriods) = parsePeriodRanges(row["periods"])
        (excludedPeriods, legacyExcludedPeriods) = parsePeriodRanges(row["excludes_periods"])
        steps = parseSteps(row["steps"])
        if let d = J.date(row, "remind_date") {
            hasDate = true
            remindDate = d
        }
        let ad = additionalDataDict(row)
        edSync = J.bool(ad, "ed_sync")
        reminderMode = J.str(ad, "reminder_mode").isEmpty
            ? (J.bool(row, "remind") ? "same_day" : "none")
            : J.str(ad, "reminder_mode")
        if reminderMode == "custom", let t = parseHM(J.str(ad, "reminder_time")) {
            reminderTime = t
        }
        let rec = J.dict(ad["recurrence"]) ?? [:]
        recDays = Set((rec["days"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue })
        let doms = (rec["doms"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        recDoms = Set(doms + [J.int(rec, "dom")].filter { $0 > 0 })
        recAnnualOverride = J.int(rec, "month") > 0 || J.int(rec, "day") > 0
        let anchorComponents = Calendar.current.dateComponents([.month, .day], from: remindDate)
        recMonth = J.int(rec, "month") > 0 ? J.int(rec, "month") : (anchorComponents.month ?? 1)
        recDay = J.int(rec, "day") > 0 ? J.int(rec, "day") : (anchorComponents.day ?? 1)
        if let t = parseHM(J.str(rec, "time")) { recTime = t }
        let skip = J.dict(rec["skip"]) ?? [:]
        skipWeekend = J.bool(skip, "weekend")
        skipHolidays = J.bool(skip, "holidays")
        let cds = (skip["course_days"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? Int("\($0)") } ?? []
        skipCourseDaySet = Set(cds)
        skipCourseDays = !cds.isEmpty
        #if SCREEN_TIME
        if let st = ad["screen_time"] as? [String: Any], J.bool(st, "enabled") {
            stEnabled = true
            stMinutes = max(1, J.int(st, "minutes"))
            stSelection = ScreenTimeManager.selectionFromJSON(st["selection"]) ?? FamilyActivitySelection()
        }
        #endif
        let total = J.int(row, "duration")
        durHours = total / 60
        durMinutes = total % 60
    }

    /// Template payload → same field mapping as load().
    private func applyPrefill(_ p: [String: Any]) {
        func s(_ k: String) -> String { J.str(p, k) }
        func i(_ k: String) -> Int { J.int(p, k) }
        if !s("title").isEmpty { title = s("title") }
        if !s("text_body").isEmpty { bodyText = s("text_body") }
        if !s("comments").isEmpty { comments = s("comments") }
        subjectId = i("subject_id"); chapterId = i("chapter_id")
        chapterPartId = i("chapter_part_id"); methodId = i("methods_id")
        typeId = i("type_id"); priorityId = i("priority_id")
        attentionId = i("attention_level_id"); flagId = i("flags_id")
        labelId = i("labels_id")
        if !s("linked_action").isEmpty { linkedAction = s("linked_action") }
        if !s("learn_method").isEmpty { learnMethod = s("learn_method") }
        if !s("frequency").isEmpty { frequency = s("frequency") }
        if !s("scope").isEmpty { scope = s("scope") }
        if !s("path").isEmpty { path = s("path") }
        if J.bool(p, "is_homework") { isHomework = true }
        if J.bool(p, "allow_luma_to_do_it") { allowLumaToDoIt = true }
        if J.bool(p, "after_class") { afterClass = true }
        if J.bool(p, "push_tasks") { pushTasks = true }
        if J.int(p, "duration") > 0 { durHours = J.int(p, "duration") / 60; durMinutes = J.int(p, "duration") % 60 }
        urlsText = linesText(p["urls"])
        (includedPeriods, legacyIncludedPeriods) = parsePeriodRanges(p["periods"])
        (excludedPeriods, legacyExcludedPeriods) = parsePeriodRanges(p["excludes_periods"])
        steps = parseSteps(p["steps"])
    }

    // MARK: - ED devoir picker

    /// Fetches the ED homework feed once and flattens it into picker items
    /// {id, label, done} — mirrors the web hwFields() extraction.
    private func loadEdHomeworkOptions() async {
        guard isSchoolTask, edHomeworkItems.isEmpty, !edHwLoading else { return }
        edHwLoading = true
        defer { edHwLoading = false }
        do {
            let resp = try await store.api.ed("homeworks", headers: ["filter": "true"])
            var items: [[String: Any]] = []
            if let byDate = J.dict(resp["data"]) {
                for (date, list) in byDate.sorted(by: { $0.key < $1.key }) {
                    for d in (list as? [[String: Any]] ?? []) {
                        let id = hwField(d, [["aFaire", "idDevoir"], ["idDevoir"], ["aFaire", "id"], ["id"]])
                        guard !id.isEmpty else { continue }
                        let title = hwField(d, [["titre"], ["intitule"], ["devoir"], ["aFaire", "devoir"], ["matiere", "aFaire", "devoir"], ["contenu"]])
                        let matiere = J.dict(d["matiere"]) ?? [:]
                        let subject = J.str(matiere, "libelle").isEmpty ? J.str(matiere, "nom") : J.str(matiere, "libelle")
                        let done = hwDone(d)
                        items.append(["id": id, "label": [date, title.isEmpty ? "Devoir" : title, subject].filter { !$0.isEmpty }.joined(separator: " · "), "done": done])
                    }
                }
            }
            edHomeworkItems = items
        } catch { /* picker falls back to the manual id field */ }
    }

    private func hwDig(_ d: [String: Any], _ path: [String]) -> Any? {
        var cur: Any? = d
        for k in path {
            guard let dict = cur as? [String: Any] else { return nil }
            cur = dict[k]
        }
        return cur
    }

    private func hwField(_ d: [String: Any], _ paths: [[String]]) -> String {
        for p in paths {
            guard let v = hwDig(d, p) else { continue }
            if v is Bool || v is Int || v is Double {
                let n = (v as? NSNumber)?.intValue ?? 0
                if n != 0 { return String(describing: v) }
                continue
            }
            let s = String(describing: v)
            if !s.isEmpty && s != "nil" { return s }
        }
        return ""
    }

    private func hwDone(_ d: [String: Any]) -> Bool {
        for p in [["fait"], ["effectue"], ["aFaire", "fait"], ["aFaire", "effectue"]] {
            guard let v = hwDig(d, p) else { continue }
            if let b = v as? Bool { if b { return true } }
            else if let n = (v as? NSNumber)?.intValue, n != 0 { return true }
            else if let s = v as? String, s.lowercased() == "true" { return true }
        }
        return false
    }

    // MARK: - Field codecs (mirror the web collectFields formats)

    private func additionalDataDict(_ r: [String: Any]) -> [String: Any] {
        let raw = J.str(r, "additional_data")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    private func linesText(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "" }
        if let s = v as? String {
            if let data = s.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] {
                return arr.compactMap { $0 as? String }.joined(separator: "\n")
            }
            return s
        }
        if let arr = v as? [Any] { return arr.compactMap { $0 as? String }.joined(separator: "\n") }
        return ""
    }

    private func linesJSON(_ text: String) -> String {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: lines),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    private func parsePeriodRanges(_ value: Any?) -> ([TaskPeriodRange], [String]) {
        guard let value, !(value is NSNull) else { return ([], []) }
        let entries: [Any]
        if let string = value as? String {
            if let data = string.data(using: .utf8), let array = try? JSONSerialization.jsonObject(with: data) as? [Any] {
                entries = array
            } else {
                entries = string.components(separatedBy: .newlines).filter { !$0.isEmpty }
            }
        } else if let array = value as? [Any] { entries = array }
        else { return ([], []) }

        var ranges: [TaskPeriodRange] = []
        var legacy: [String] = []
        for entry in entries {
            var start: String?
            var end: String?
            if let object = entry as? [String: Any] {
                start = object["start"] as? String ?? object["from"] as? String ?? object["start_date"] as? String
                end = object["end"] as? String ?? object["to"] as? String ?? object["end_date"] as? String
            } else if let pair = entry as? [String], pair.count == 2 {
                start = pair[0]; end = pair[1]
            } else if let line = entry as? String,
                      let regex = try? NSRegularExpression(pattern: #"(\d{4}-\d{2}-\d{2})\s*(?:→|->|–|—|\.\.)\s*(\d{4}-\d{2}-\d{2})"#),
                      let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let startRange = Range(match.range(at: 1), in: line),
                      let endRange = Range(match.range(at: 2), in: line) {
                start = String(line[startRange]); end = String(line[endRange])
            } else if let line = entry as? String {
                legacy.append(line)
                continue
            }
            guard let start, let end,
                  let from = dateFromOnlyString(start), let to = dateFromOnlyString(end) else {
                if let data = try? JSONSerialization.data(withJSONObject: entry), let raw = String(data: data, encoding: .utf8) { legacy.append(raw) }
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

    private func dateOnlyString(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: value)
    }

    private func periodRangesJSON(_ ranges: [TaskPeriodRange], legacy: [String]) -> String {
        var values: [Any] = legacy
        for range in ranges {
            values.append(["start": dateOnlyString(range.start), "end": dateOnlyString(range.end)])
        }
        guard !values.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: values),
              let string = String(data: data, encoding: .utf8) else { return "" }
        return string
    }

    private func parseSteps(_ v: Any?) -> [TaskStep] {
        guard let v, !(v is NSNull) else { return [] }
        var items: [Any] = []
        if let s = v as? String, let data = s.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            items = arr
        } else if let arr = v as? [Any] { items = arr }
        return items.compactMap { item in
            if let d = item as? [String: Any] {
                var st = TaskStep()
                st.text = J.str(d, "t").isEmpty ? J.str(d, "text") : J.str(d, "t")
                st.minutes = J.int(d, "m")
                return st.text.isEmpty && st.minutes == 0 ? nil : st
            }
            if let s = item as? String, !s.isEmpty {
                var st = TaskStep(); st.text = s; return st
            }
            return nil
        }
    }

    private func stepsJSON() -> String {
        let items: [[String: Any]] = steps.compactMap { st in
            let t = st.text.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty || st.minutes > 0 else { return nil }
            return st.minutes > 0 ? ["t": t, "m": st.minutes] : ["t": t]
        }
        guard !items.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: items),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    private func parseHM(_ s: String) -> Date? {
        let parts = s.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date())
    }

    private func hmString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func recurrenceObject() -> [String: Any]? {
        guard isRepeat, !frequency.isEmpty, frequency != "custom" else { return nil }
        var rec: [String: Any] = ["freq": frequency]
        let hm = hmString(recTime)
        if frequency != "custom" { rec["time"] = hm }
        switch frequency {
        case "weekly":
            let days = recDays.sorted()
            if !days.isEmpty { rec["days"] = days }
        case "monthly":
            let doms = recDoms.sorted()
            if doms.count == 1 { rec["dom"] = doms[0] }
            else if !doms.isEmpty { rec["doms"] = doms }
        case "yearly":
            if recAnnualOverride {
                rec["month"] = recMonth
                rec["day"] = recDay
            }
        default: break
        }
        var skip: [String: Any] = [:]
        if skipWeekend { skip["weekend"] = true }
        if skipHolidays { skip["holidays"] = true }
        let cds = skipCourseDays ? skipCourseDaySet.sorted() : []
        if !cds.isEmpty { skip["course_days"] = cds }
        if !skip.isEmpty { rec["skip"] = skip }
        return rec
    }

    // MARK: - Exclusions « jours de cours »

    private var courseDaysCaption: String {
        if resolvingCourseDays { return "Recherche des jours de cours…" }
        if skipCourseDaySet.isEmpty { return "Aucun jour de cours trouvé — l'exclusion est inactive." }
        let labels = ["dim", "lun", "mar", "mer", "jeu", "ven", "sam"]
        return "Exclus : " + skipCourseDaySet.sorted().map { labels[$0] }.joined(separator: ", ")
    }

    private func recurrenceExclusionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(selected ? store.theme.accent.opacity(0.18) : Color(.secondarySystemBackground), in: Capsule())
            .overlay(Capsule().stroke(selected ? store.theme.accent.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1))
            .foregroundStyle(selected ? store.theme.accent : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "Activé" : "Désactivé")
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
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(store.theme.accent)
            }
            ForEach(ranges) { $range in
                VStack(spacing: 4) {
                    HStack {
                        Text("Période").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            let id = range.id
                            ranges.wrappedValue.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").font(.caption)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Retirer cette période")
                    }
                    DatePicker("Du", selection: $range.start, displayedComponents: .date)
                        .onChange(of: range.start) { _, newStart in
                            if range.end < newStart { $range.wrappedValue.end = newStart }
                        }
                    DatePicker("Au", selection: $range.end, displayedComponents: .date)
                        .onChange(of: range.end) { _, newEnd in
                            if range.start > newEnd { $range.wrappedValue.start = newEnd }
                        }
                }
                .padding(11)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.07), lineWidth: 1))
            }
        }
    }

    /// Résout les weekdays « JS » (0=dim…6=sam) ayant au moins un cours dans
    /// l'emploi du temps ED — union des semaines A et B, comme le web.
    private func resolveCourseDays() async {
        resolvingCourseDays = true
        defer { resolvingCourseDays = false }
        do {
            let resp = try await store.api.ed("timetable", headers: ["filter": "true"])
            var grid = J.dict(resp) ?? [:]
            if grid["semaineA"] == nil {
                if let t = J.dict(resp["timetable"]), t["semaineA"] != nil { grid = t }
                else if let c = TimetableView.cachedTimetable(J.dict(resp["cached"])) { grid = c.0 }
            }
            let names: [(String, Int)] = [
                ("lundi", 1), ("mardi", 2), ("mercredi", 3), ("jeudi", 4),
                ("vendredi", 5), ("samedi", 6), ("dimanche", 0),
            ]
            var days = Set<Int>()
            for (name, js) in names {
                for wk in ["semaineA", "semaineB"] {
                    let courses = J.array(J.dict(grid[wk])?[name])
                    let has = courses.contains { c in
                        let v = c["isAnnule"]
                        return !(v as? Bool == true || (v as? NSNumber)?.intValue == 1 || (v as? String) == "true")
                    }
                    if has { days.insert(js); break }
                }
            }
            skipCourseDaySet = days
        } catch { /* emploi du temps indisponible — exclusion reste vide */ }
    }

    private func mergedAdditionalData() -> String {
        var ad = row.map { additionalDataDict($0) } ?? [:]
        // reminder
        if reminderMode == "none" {
            ad.removeValue(forKey: "reminder_mode"); ad.removeValue(forKey: "reminder_time")
        } else {
            ad["reminder_mode"] = reminderMode
            if reminderMode == "custom" { ad["reminder_time"] = hmString(reminderTime) }
            else { ad.removeValue(forKey: "reminder_time") }
        }
        // recurrence (repeat tables only)
        if isRepeat {
            if let rec = recurrenceObject() { ad["recurrence"] = rec }
            else { ad.removeValue(forKey: "recurrence") }
        }
        // ED devoir sync is strictly opt-in (web rule: additional_data.ed_sync)
        if isSchoolTask {
            if edSync && !homeworksId.isEmpty { ad["ed_sync"] = true }
            else { ad.removeValue(forKey: "ed_sync") }
        }
        #if SCREEN_TIME
        // Lien temps d'écran (opt-in) — additional_data.screen_time
        let selEmpty = stSelection.applicationTokens.isEmpty
            && stSelection.categoryTokens.isEmpty && stSelection.webDomainTokens.isEmpty
        if stEnabled, !selEmpty, let selJSON = ScreenTimeManager.selectionToJSON(stSelection) {
            ad["screen_time"] = ["enabled": true, "minutes": max(1, stMinutes), "selection": selJSON]
        } else {
            ad.removeValue(forKey: "screen_time")
        }
        #endif
        guard !ad.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ad),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    private func fields() -> [String: Any] {
        var f: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "text_body": bodyText,
            "comments": comments,
            "ai_comments": aiComments,
            "is_done": isDone ? 1 : 0,
            "is_homework": isHomework ? 1 : 0,
            "push_tasks": pushTasks ? 1 : 0,
            "after_class": afterClass ? 1 : 0,
            "remind": reminderMode == "none" ? 0 : 1,
            "scope": scope,
            "daypart": daypart.isEmpty ? NSNull() : daypart,
            "subject_id": subjectId,
            "chapter_id": chapterId,
            "chapter_part_id": chapterPartId,
            "methods_id": methodId,
            "type_id": typeId,
            "priority_id": priorityId,
            "attention_level_id": attentionId,
            "flags_id": flagId,
            "labels_id": labelId,
            "path": path.isEmpty ? "/" : path,
            "linked_action": linkedAction,
            "learn_method": learnMethod,
            "frequency": isRepeat ? frequency : "",
            "duration": durHours * 60 + durMinutes,
            "steps": stepsJSON(),
            "urls": linesJSON(urlsText),
            "additional_data": mergedAdditionalData(),
        ]
        if ["tasks", "repeat_tasks"].contains(taskTable), store.taskFieldIsVisible("allow_luma_to_do_it") {
            f["allow_luma_to_do_it"] = allowLumaToDoIt ? 1 : 0
        }
        if isRepeat {
            f["periods"] = periodRangesJSON(includedPeriods, legacy: legacyIncludedPeriods)
            f["excludes_periods"] = periodRangesJSON(excludedPeriods, legacy: legacyExcludedPeriods)
        }
        if isSchoolTask {
            f["homeworks_id"] = homeworksId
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
        // A hidden preference is presentation-only: omit that column from the
        // patch so editing another field can never clear stored task data.
        for (preferenceKey, _) in WorkspaceStore.taskFieldOptions
        where !store.taskFieldIsVisible(preferenceKey) {
            f.removeValue(forKey: preferenceKey == "reminder" ? "remind" : preferenceKey)
        }
        return f
    }

    private func generateAiComment() async {
        aiBusy = true
        defer { aiBusy = false }
        do {
            let context = [title, bodyText].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
            let res = try await store.api.learning("ai-comment", ["context": context])
            aiComments = J.str(res, "comment")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveTemplate() async {
        let name = templateName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        do {
            try await store.templateSave(kind: "task", name: name, payload: fields())
        } catch {
            self.error = error.localizedDescription
        }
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
