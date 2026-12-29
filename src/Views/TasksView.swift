import SwiftUI

/// Tasks tab — mirrors the web workspace: pill filter (Aujourd'hui / Toutes
/// grouped by day / Corbeille), attribute grouping + sorting, search,
/// swipe to done/trash, detail sheet.
struct TasksView: View {
    @ObservedObject var store: WorkspaceStore
    var widgetRequest: Date? = nil
    /// Clé de filtre stable : "today" | "all" | "afterclass" | "trash".
    /// « afterclass » est la vue par défaut, comme le workspace web.
    @State private var filterKey = "afterclass"
    @State private var durFilter = ""
    @State private var selected: (table: String, row: [String: Any])?
    @State private var editingNew = false
    @State private var newTemplatePayload: [String: Any]?
    @State private var showEvaluation = false
    @AppStorage("taskGroupBy") private var groupBy = "due"
    @AppStorage("taskSortBy") private var sortBy = "date"
    @AppStorage("taskSortDir") private var sortDir = 1 // 1 asc, -1 desc
    /// Posé par TimetableView : les cours adjacents ont disparu à
    /// l'actualisation → le premier filtre fond de « Aujourd'hui » vers
    /// « Après-cours » et désigne l'affichage après-cours.
    // « edAfterClassMorph » n'est plus lu ici (barre de filtres fixe).

    private typealias Entry = (table: String, row: [String: Any])

    private var groupOptions: [(String, String)] {
        [("due", "Échéance"), ("subject", "Matière"), ("priority", "Priorité"),
         ("label", "Étiquette"), ("type", "Type"), ("path", "Dossier"), ("none", "Aucun")]
            .filter { key, _ in
                let field = ["due": "remind_date", "subject": "subject_id", "priority": "priority_id", "label": "labels_id", "type": "type_id", "path": "path"][key]
                return field == nil || store.taskFieldIsVisible(field!)
            }
    }
    private var sortOptions: [(String, String)] {
        [("date", "Date"), ("priority", "Priorité"), ("title", "Titre"), ("recent", "Récent")]
            .filter { key, _ in key == "date" ? store.taskFieldIsVisible("remind_date") : key != "priority" || store.taskFieldIsVisible("priority_id") }
    }
    private let sortDefaultDir: [String: Int] = ["date": 1, "priority": -1, "title": 1, "recent": -1]

    private var allEntries: [Entry] { store.allRows() }

    private var trashEntries: [Entry] {
        ["trash_tasks", "trash_events"].flatMap { t in
            (store.tables[t] ?? []).map { (t, $0) }
        }
    }

    /// Duration quick-filter buckets (minutes) — same as the web DUR_FILTERS.
    private func durMatch(_ e: Entry) -> Bool {
        let m = J.int(e.row, "duration")
        switch durFilter {
        case "has": return m > 0
        case "none": return m <= 0
        case "le30": return m > 0 && m <= 30
        case "m30_90": return m > 30 && m <= 90
        case "gt90": return m > 90
        default: return true
        }
    }

    private let durOptions: [(String, String)] = [
        ("", "Durées"), ("has", "Avec durée"), ("none", "Sans durée"),
        ("le30", "≤ 30 min"), ("m30_90", "30–90 min"), ("gt90", "> 90 min"),
    ]

    private func isToday(_ e: Entry) -> Bool {
        guard let d = J.rowDate(e.row, e.table) else { return false }
        return Calendar.current.isDateInToday(d)
    }

    // MARK: - Grouping

    /// Identifiable par `sid` (clé de bucket stable) — pas par index :
    /// sinon une section qui apparaît/disparaît décale les identités et
    /// une ligne déplacée vers « Terminées » peut être perdue par le List.
    private struct Group: Identifiable {
        var title: String
        var color: String
        var rows: [Entry]
        var sid: String = ""
        var id: String { sid.isEmpty ? title : sid }
    }

    /// Filtre fixes : Après-cours · Toutes · Corbeille.
    private var pickerEntries: [(key: String, icon: String, title: String)] {
        [
            ("afterclass", "moon.stars", "Après-cours"),
            ("all", "square.grid.2x2", "Toutes"),
            ("trash", "trash", "Corbeille"),
        ]
    }

    /// La clé demandée si elle existe dans le sélecteur courant, sinon la
    /// première entrée (le morph peut faire disparaître « Aujourd'hui »).
    private var effectiveFilterKey: String {
        let keys = pickerEntries.map(\.key)
        return keys.contains(filterKey) ? filterKey : keys[0]
    }

    private var filterSelection: Binding<Int> {
        Binding(
            get: { pickerEntries.firstIndex { $0.key == effectiveFilterKey } ?? 0 },
            set: { filterKey = pickerEntries[$0].key }
        )
    }

    private var visibleEntries: [Entry] {
        let base: [Entry]
        switch effectiveFilterKey {
        case "afterclass":
            // Après-cours = uniquement les tâches prévues aujourd'hui.
            base = allEntries.filter(isToday)
        case "trash": base = trashEntries
        case "today": base = allEntries.filter(isToday)
        case "recurring": base = allEntries.filter { $0.table.hasPrefix("repeat") }
        case "events": base = allEntries.filter { $0.table.hasSuffix("events") }
        default: base = allEntries
        }
        return base.filter(durMatch)
    }

    private func lookup(_ key: String, idKey: String, id: Int, fallback: String) -> (name: String, color: String) {
        guard id > 0 else { return ("", "") }
        guard let o = store.lookupOptions(key, idKey: idKey).first(where: { $0.id == id }) else {
            return (fallback, "")
        }
        return (o.name.isEmpty ? fallback : o.name, o.color)
    }

    private func folderName(_ path: String) -> String {
        guard path != "/", !path.isEmpty else { return "Racine" }
        return (store.meta["folders"] ?? []).first { J.str($0, "path") == path }
            .map { J.str($0, "name").isEmpty ? path : J.str($0, "name") } ?? path
    }

    /// Bucket key for the "Échéance" grouping — same buckets as the web
    /// (overdue / today / this week / later / no date / done).
    private func dueBucket(_ e: Entry) -> String {
        if J.rowDone(e.row, e.table) { return "done" }
        guard let d = J.rowDate(e.row, e.table) else { return "nodate" }
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: Date())
        let startTomorrow = cal.date(byAdding: .day, value: 1, to: startToday)!
        // « Cette semaine » = lundi → dimanche : borne = lundi prochain.
        // weekday : 1 = dimanche … 7 = samedi.
        let weekday = cal.component(.weekday, from: startToday)
        let toMonday = (9 - weekday) % 7
        let startWeek = cal.date(byAdding: .day, value: toMonday == 0 ? 7 : toMonday, to: startToday)!
        if d < startToday { return "overdue" }
        if d < startTomorrow { return "today" }
        if d < startWeek { return "week" }
        return "later"
    }

    private let dueOrder = ["overdue", "today", "week", "later", "nodate", "done"]
    private let dueTitles = [
        "overdue": "En retard", "today": "Aujourd'hui", "week": "Cette semaine",
        "later": "Plus tard", "nodate": "Sans date", "done": "Terminées",
    ]

    /// (key, title, color) for attribute grouping modes.
    private func attrGroup(_ e: Entry) -> (key: String, title: String, color: String) {
        let row = e.row
        switch groupBy {
        case "subject":
            let id = J.int(row, "subject_id")
            return ("s\(id)", id > 0 ? store.subjectName(id) : "Sans matière", "")
        case "priority":
            let o = lookup("priorities", idKey: "priority_id", id: J.int(row, "priority_id"), fallback: "")
            return ("p\(J.int(row, "priority_id"))",
                    o.name.isEmpty ? (J.int(row, "priority_id") > 0 ? "Priorité \(J.int(row, "priority_id"))" : "Sans priorité") : o.name,
                    o.color)
        case "label":
            let id = J.int(row, "labels_id")
            let o = lookup("labels", idKey: "label_id", id: id, fallback: "")
            return ("l\(id)", o.name.isEmpty ? (id > 0 ? "Étiquette \(id)" : "Sans étiquette") : o.name, o.color)
        case "type":
            let id = J.int(row, "type_id")
            let o = lookup("types", idKey: "type_id", id: id, fallback: "")
            return ("t\(id)", o.name.isEmpty ? (id > 0 ? "Type \(id)" : "Sans type") : o.name, o.color)
        case "path":
            let p = J.str(row, "path")
            return ("d\(p)", folderName(p.isEmpty ? "/" : p), "")
        default:
            return ("", "", "")
        }
    }

    private var groups: [Group] {
        let entries = visibleEntries
        guard !entries.isEmpty else { return [] }

        var result: [Group]

        if groupBy == "none" || (groupBy == "due" && effectiveFilterKey == "afterclass") {
            // « Après-cours » + échéance → liste plate, pas de sections par jour.
            result = [Group(title: "", color: "", rows: sortRows(entries), sid: "_flat")]
        } else if ["subject", "priority", "label", "type", "path"].contains(groupBy) {
            var buckets: [String: Group] = [:]
            var order: [String] = []
            for e in entries {
                let g = attrGroup(e)
                if buckets[g.key] == nil {
                    buckets[g.key] = Group(title: g.title, color: g.color, rows: [], sid: g.key)
                    order.append(g.key)
                }
                buckets[g.key]!.rows.append(e)
            }
            result = order.compactMap { buckets[$0] }
                .sorted {
                    let aEmpty = $0.title.hasPrefix("Sans") || $0.title == "Racine"
                    let bEmpty = $1.title.hasPrefix("Sans") || $1.title == "Racine"
                    if aEmpty != bEmpty { return !aEmpty }
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                .map { Group(title: $0.title, color: $0.color, rows: sortRows($0.rows), sid: $0.sid) }
        } else if effectiveFilterKey == "all" {
            // « Toutes » + échéance → sections par jour (comportement d'origine)
            result = dayGroups(entries)
        } else {
            // Échéance hors « Toutes » → buckets retard/aujourd'hui/semaine/…
            var buckets: [String: [Entry]] = [:]
            for e in entries { buckets[dueBucket(e), default: []].append(e) }
            result = dueOrder.compactMap { k in
                buckets[k].map { Group(title: dueTitles[k] ?? k, color: "", rows: sortRows($0), sid: "due-\(k)") }
            }
        }

        // Les tâches cochées coulent en bas dans « Terminées », comme avant —
        // sinon elles restaient noyées dans leur section d'origine.
        if effectiveFilterKey != "trash" {
            var doneRows: [Entry] = []
            result = result.compactMap { g in
                var rows = g.rows
                doneRows.append(contentsOf: rows.filter { J.rowDone($0.row, $0.table) })
                rows.removeAll { J.rowDone($0.row, $0.table) }
                return rows.isEmpty ? nil : Group(title: g.title, color: g.color, rows: rows, sid: g.sid)
            }
            if !doneRows.isEmpty {
                result.append(Group(title: "Terminées", color: "", rows: sortRows(doneRows), sid: "done"))
            }
        }
        return result
    }

    private var taskListAnimationKey: [String] {
        groups.flatMap { group in
            group.rows.map { "\($0.table)-\(J.int($0.row, "task_id"))-\(J.rowDone($0.row, $0.table))" }
        }
    }

    private func identifiedRows(_ rows: [Entry]) -> [IdentifiedRow] {
        rows.map { IdentifiedRow(id: "\($0.table)-\(J.int($0.row, "task_id"))", entry: $0) }
    }

    /// « Toutes » day sections — chronological buckets, "Sans date" last.
    private func dayGroups(_ entries: [Entry]) -> [Group] {
        let cal = Calendar.current
        var buckets: [Date: [Entry]] = [:]
        var undated: [Entry] = []
        for e in entries {
            if let d = J.rowDate(e.row, e.table) {
                buckets[cal.startOfDay(for: d), default: []].append(e)
            } else {
                undated.append(e)
            }
        }
        func title(for day: Date) -> String {
            if cal.isDateInToday(day) { return "Aujourd'hui" }
            if cal.isDateInTomorrow(day) { return "Demain" }
            let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR")
            f.dateFormat = "EEEE d MMMM"
            return f.string(from: day).capitalized
        }
        var groups = buckets.keys.sorted().map { day in
            Group(title: title(for: day), color: "", rows: sortRows(buckets[day]!),
                  sid: "day-\(day.timeIntervalSince1970)")
        }
        if !undated.isEmpty { groups.append(Group(title: "Sans date", color: "", rows: sortRows(undated), sid: "day-nodate")) }
        return groups
    }

    // MARK: - Sorting

    private func sortKey(_ e: Entry) -> Date? {
        J.rowDate(e.row, e.table)
    }

    private func compare(_ a: Entry, _ b: Entry) -> Bool {
        let ra = a.row, rb = b.row
        var c = 0
        switch sortBy {
        case "priority":
            c = J.int(ra, "priority_id") - J.int(rb, "priority_id")
        case "title":
            c = J.str(ra, "title").localizedCaseInsensitiveCompare(J.str(rb, "title")) == .orderedAscending ? -1
              : J.str(ra, "title").localizedCaseInsensitiveCompare(J.str(rb, "title")) == .orderedDescending ? 1 : 0
        case "recent":
            c = J.int(ra, "task_id") - J.int(rb, "task_id")
        default: // date — sans date toujours à la fin
            let da = sortKey(a), db = sortKey(b)
            if da == nil && db == nil { c = 0 }
            else if da == nil { return false }
            else if db == nil { return true }
            else { c = da!.timeIntervalSince(db!) < 0 ? -1 : da == db ? 0 : 1 }
        }
        if c == 0 { c = J.int(ra, "task_id") - J.int(rb, "task_id") }
        return sortDir == 1 ? c < 0 : c > 0
    }

    private func sortRows(_ rows: [Entry]) -> [Entry] {
        rows.sorted(by: compare)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                    ForEach(groups) { group in
                        if !group.title.isEmpty {
                            Section {
                                ForEach(identifiedRows(group.rows)) { item in
                                    taskRow(item.entry)
                                }
                            } header: {
                                SectionChip(title: group.title, color: group.color,
                                            count: group.rows.count, accent: store.theme.accent)
                                    .padding(.vertical, 3)
                            }
                        } else {
                            Section {
                                ForEach(identifiedRows(group.rows)) { item in
                                    taskRow(item.entry)
                                }
                            } header: {
                                // Patch invisible : juste l'écart vertical
                                // d'un en-tête de groupe, sans la hauteur
                                // qu'occuperait le texte de la pastille —
                                // sinon les tâches décollent trop de la
                                // barre en « après-cours » sans regroupement.
                                Color.clear.frame(height: 6)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .contentMargins(.top, 0)
                .softTopScrollEdge()
                .animation(.easeInOut(duration: 0.25), value: taskListAnimationKey)
                .overlay {
                    if groups.isEmpty && !store.isLoading {
                        if let error = store.taskLoadError {
                            ContentUnavailableView {
                                Label("Chargement impossible", systemImage: "exclamationmark.triangle")
                            } description: {
                                Text(error)
                            } actions: {
                                Button("Réessayer") { Task { await store.loadAll() } }
                                    .buttonStyle(.borderedProminent)
                            }
                        } else {
                            ContentUnavailableView(
                                "Rien ici",
                                systemImage: "tray",
                                description: Text("Aucune tâche dans cette vue.")
                            )
                        }
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    GlassPicker(
                        items: pickerEntries.map { (icon: $0.icon as String?, title: $0.title) },
                        selection: filterSelection,
                        accent: store.theme.accent
                    )
                    .padding(.horizontal)
                    .padding(.top, -4)
                    .padding(.bottom, 4)
                }
            .background { store.theme.backgroundView() }
            .toolbar {
                NavActionsToolbarItem(accent: store.theme.accent) {
                    sortFilterMenu
                    let tpls = store.templatesOfKind("task")
                    Menu {
                        Button { newTemplatePayload = nil; editingNew = true } label: {
                            Label("Nouvelle tâche", systemImage: "plus")
                        }
                        Button { showEvaluation = true } label: {
                            Label("Nouvelle évaluation", systemImage: "checklist")
                        }
                        if !tpls.isEmpty {
                            Divider()
                            ForEach(tpls, id: \.self.templateRowId) { t in
                                Button(J.str(t, "name")) {
                                    newTemplatePayload = templatePayload(t)
                                    editingNew = true
                                }
                            }
                            Divider()
                            ForEach(tpls, id: \.self.templateRowId) { t in
                                Button(J.str(t, "name"), role: .destructive) {
                                    Task { await store.templateDelete(templateId: J.int(t, "template_id")) }
                                }
                            }
                        }
                    } label: {
                        NavActionLabel(icon: "plus", accent: store.theme.accent)
                    }
                    .menuIndicator(.hidden)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
            }
            .refreshable {
                // Login ED complet d'abord (données fraîches depuis ED via
                // l'appareil) puis rechargement — les tâches synchronisées
                // depuis ED (devoirs…) et les widgets en profitent.
                let outcome = await EDSessionKeeper.shared.refreshNow(api: store.api)
                await store.loadAll()
                if outcome == .done { await WidgetSync.refresh(store: store, force: true) }
            }
            .onChange(of: widgetRequest, initial: true) { _, request in
                if request != nil { filterKey = "all"; durFilter = "" }
            }
            .sheet(item: Binding(
                get: { selected.map { IdentifiedRow(id: "\($0.table)-\(J.int($0.row, "task_id"))", entry: $0) } },
                set: { if $0 == nil { selected = nil } }
            )) { item in
                TaskDetailView(store: store, table: item.entry.table, row: item.entry.row) {
                    selected = nil
                }
            }
            .sheet(isPresented: $editingNew) {
                TaskEditorView(store: store, table: "tasks", row: nil, prefill: newTemplatePayload) {
                    editingNew = false
                    newTemplatePayload = nil
                }
            }
            .sheet(isPresented: $showEvaluation) {
                EvaluationSheet(store: store)
            }
        }
    }

    /// template.payload may come back as a dict or a JSON string.
    private func templatePayload(_ t: [String: Any]) -> [String: Any] {
        if let d = J.dict(t["payload"]) { return d }
        if let s = t["payload"] as? String, !s.isEmpty,
           let data = s.data(using: .utf8),
           let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return d
        }
        return [:]
    }

    /// Bouton « trier » de la toolbar — un menu natif regroupe les trois
    /// réglages autrefois portés par les pilules du haut : critère + ordre,
    /// regroupement, filtre durées.
    private var sortFilterMenu: some View {
        Menu {
            Section("Trier") {
                Picker("Critère", selection: $sortBy) {
                    ForEach(sortOptions, id: \.0) { Text($0.1).tag($0.0) }
                }
                Button {
                    withAnimation(.snappy) { sortDir = -sortDir }
                } label: {
                    Label(sortDir == 1 ? "Ordre croissant" : "Ordre décroissant",
                          systemImage: sortDir == 1 ? "arrow.up" : "arrow.down")
                }
            }
            Section("Grouper") {
                Picker("Par", selection: $groupBy) {
                    ForEach(groupOptions, id: \.0) { Text($0.1).tag($0.0) }
                }
            }
            Section("Durées") {
                Picker("Filtre", selection: $durFilter) {
                    ForEach(durOptions, id: \.0) { Text($1).tag($0) }
                }
            }
        } label: {
            NavActionLabel(icon: "arrow.up.arrow.down", accent: store.theme.accent,
                           font: .footnote.weight(.semibold))
        }
        .menuIndicator(.hidden)
        .onChange(of: store.taskFieldVisibility) { _, fields in
            let groupField = ["due": "remind_date", "subject": "subject_id", "priority": "priority_id", "label": "labels_id", "type": "type_id", "path": "path"][groupBy]
            if let groupField, fields[groupField] == false { groupBy = "none" }
            if (sortBy == "priority" && fields["priority_id"] == false) || (sortBy == "date" && fields["remind_date"] == false) { sortBy = "title" }
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .onChange(of: sortBy) { _, new in
            if let d = sortDefaultDir[new] { sortDir = d }
        }
    }

    @ViewBuilder
    private func taskRow(_ entry: Entry) -> some View {
        TaskRow(entry: entry, store: store, showDate: effectiveFilterKey != "afterclass") {
            selected = entry
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !entry.table.hasPrefix("trash") {
                Button {
                    Task { await store.deleteTask(table: entry.table, taskId: J.int(entry.row, "task_id")) }
                } label: { Label("Corbeille", systemImage: "trash") }
                .tint(.orange)
            } else {
                Button {
                    Task {
                        _ = try? await store.api.tasks("restore", ["table": entry.table, "task_id": J.int(entry.row, "task_id")])
                        await store.loadAll()
                    }
                } label: { Label("Restaurer", systemImage: "arrow.uturn.backward") }
                .tint(.blue)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !entry.table.hasPrefix("trash") {
                Button {
                    Task { await store.toggleDone(table: entry.table, taskId: J.int(entry.row, "task_id")) }
                } label: {
                    Label(J.rowDone(entry.row, entry.table) ? "À faire" : "Fait", systemImage: J.rowDone(entry.row, entry.table) ? "arrow.uturn.backward.circle" : "checkmark.circle")
                }
                .tint(.green)
            }
        }
    }
}

private struct IdentifiedRow: Identifiable {
    let id: String
    let entry: (table: String, row: [String: Any])
}

private extension Dictionary where Key == String, Value == Any {
    var taskId: Int { J.int(self, "task_id") }
    var templateRowId: Int { J.int(self, "template_id") }
}

// MARK: - Row

struct TaskRow: View {
    let entry: (table: String, row: [String: Any])
    @ObservedObject var store: WorkspaceStore
    var showDate = true
    let onTap: () -> Void

    private var dueBucket: String {
        guard let d = J.rowDate(entry.row, entry.table) else { return "none" }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "today" }
        if d < Date() { return "overdue" }
        return "later"
    }

    private var isDone: Bool { J.rowDone(entry.row, entry.table) }

    private var checkIcon: some View {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isDone ? store.theme.accent : .secondary)
            .font(.title3)
            .frame(width: 40, height: 40)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if entry.table.hasPrefix("trash") {
                Button(action: onTap) { checkIcon }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ouvrir la tâche")
            } else {
                Button {
                    Task { await store.toggleDone(table: entry.table, taskId: J.int(entry.row, "task_id")) }
                } label: {
                    checkIcon
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isDone ? "Marquer à faire" : "Marquer comme terminée")
            }
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(J.str(entry.row, "title").isEmpty ? "Sans titre" : J.str(entry.row, "title"))
                        .font(.body.weight(.medium))
                        .strikethrough(isDone)
                        .foregroundStyle(isDone ? .secondary : .primary)
                    HStack(spacing: 8) {
                        if showDate, store.taskFieldIsVisible("remind_date"), let d = J.rowDate(entry.row, entry.table) {
                            Label(J.fmtDate(d), systemImage: "calendar")
                                .font(.caption)
                                .foregroundStyle(dueBucket == "overdue" ? .red : .secondary)
                        }
                        if store.taskFieldIsVisible("chapter_id"), J.int(entry.row, "chapter_id") > 0 {
                            Text(store.chapterName(J.int(entry.row, "chapter_id")))
                                .font(.caption2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(store.theme.accent.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        if store.taskFieldIsVisible("frequency"), !J.str(entry.row, "frequency").isEmpty {
                            Image(systemName: "repeat")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        let dur = J.fmtDuration(J.int(entry.row, "duration"))
                        if store.taskFieldIsVisible("duration"), !dur.isEmpty {
                            Label(dur, systemImage: "clock")
                                .font(.caption2)
                                .foregroundStyle(store.theme.accent)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .themeCard()
    }
}
