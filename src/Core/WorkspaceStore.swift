import Combine
#if SCREEN_TIME
import FamilyControls
#endif
import Foundation

/// Workspace data store — mirrors `loadAll()` in workspace/script.js:
/// tasks tables + subjects/chapters + lookup metadata.
@MainActor
final class WorkspaceStore: ObservableObject {
    static let taskFieldOptions: [(String, String)] = [
        ("priority_id", "Priorité"), ("attention_level_id", "Attention"),
        ("subject_id", "Matière"), ("chapter_id", "Chapitre"),
        ("methods_id", "Méthode"), ("learn_method", "Méthode d’apprentissage"),
        ("flags_id", "Drapeau"), ("labels_id", "Étiquette"), ("type_id", "Type"),
        ("path", "Dossier"), ("text_body", "Détails"), ("comments", "Commentaires"),
        ("linked_action", "Action liée"), ("remind_date", "Échéance"),
        ("reminder", "Rappel"), ("push_tasks", "Notifications"), ("duration", "Durée estimée"),
        ("steps", "Étapes"), ("urls", "Liens"), ("attachements_id", "Pièces jointes"),
        ("is_homework", "Marqueur devoir"), ("after_class", "Après le cours"),
        ("allow_luma_to_do_it", "Action réalisable par Luma"),
        ("scope", "Domaine"), ("daypart", "Moment de la journée"), ("chapter_part_id", "Partie du chapitre"),
        ("ai_comments", "Commentaire IA"), ("homeworks_id", "Devoir ÉcoleDirecte"), ("ed_blocks", "Interactions ÉcoleDirecte"),
        ("frequency", "Récurrence"), ("periods", "Périodes incluses"), ("excludes_periods", "Périodes exclues"),
    ]
    static let taskFieldsSetting = "tasks.field_visibility"
    @Published var tables: [String: [[String: Any]]] = [:]
    @Published var subjects: [[String: Any]] = []
    @Published var chapters: [[String: Any]] = []
    @Published var meta: [String: [[String: Any]]] = [:]
    @Published var templates: [[String: Any]] = []
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var taskLoadError: String?
    @Published var theme = AppTheme()
    @Published var taskFieldVisibility: [String: Bool] = Dictionary(
        uniqueKeysWithValues: taskFieldOptions.map { ($0.0, true) }
    )

    let api: APIClient

    private let mirror: LocalMirror
    private var hydrated = false
    private var loadVersion = 0

    init(api: APIClient) {
        self.api = api
        mirror = LocalMirror(username: api.auth.username ?? "anonymous")
    }

    static let tableOrder = ["tasks", "repeat_tasks", "events", "repeat_events", "trash_tasks", "trash_events"]

    /// Populate the store from the on-disk mirror so the app works fully
    /// offline; the network refresh in loadAll() overwrites it.
    /// Lecture miroir hors MainActor — parser toutes les tables en JSON
    /// synchrone sur le main gelait le lancement sur les gros comptes.
    private func hydrateFromMirror() async {
        let mirror = self.mirror
        let tableOrder = Self.tableOrder
        let snapshot = await Task.detached(priority: .userInitiated) {
            var t: [String: [[String: Any]]] = [:]
            for table in tableOrder {
                let rows = mirror.rows(database: "timetable", table: table)
                if !rows.isEmpty { t[table] = rows }
            }
            let s = mirror.rows(database: "subjects_data", table: "subjects")
            let c = mirror.rows(database: "subjects_data", table: "chapters")
            let customization = mirror.rows(database: "settings", table: "customization")
            return (t, s, c, customization)
        }.value
        let (t, s, c, customization) = snapshot
        guard tables.isEmpty else { return }
        if !t.isEmpty { tables = t }
        if !s.isEmpty { subjects = s }
        if !c.isEmpty { chapters = c }
        // customization est clé/valeur : une ligne par setting, `active` = valeur.
        var themeSettings: [String: Any] = [:]
        for row in customization {
            let key = J.str(row, "setting")
            let value = J.str(row, "active")
            if !key.isEmpty, !value.isEmpty { themeSettings[key] = value }
        }
        // Compat ancien dump wide-row (background_color_1…) : une seule ligne.
        // Only when the row actually looks like settings — key/value rows
        // would otherwise produce an all-default theme.
        if themeSettings.isEmpty, let row = customization.first, !row.isEmpty,
           row["color1"] != nil || row["background_color_1"] != nil || row["color2"] != nil {
            themeSettings = row
        }
        if !themeSettings.isEmpty {
            theme = AppTheme(settings: themeSettings)
            WidgetSnapshotStore.updateAppearance(WidgetAppearance(settings: themeSettings))
        }
    }

    /// Cache disque du fond (settings/customization, une ligne {setting, active}
    /// par préférence) : hydrateFromMirror le relit au lancement, avant le réseau.
    private func persistTheme(_ settings: [String: Any]) {
        var rows: [[String: Any]] = []
        for (key, raw) in settings {
            let value = (raw as? [String: Any]).map { J.str($0, "value") } ?? J.str(settings, key)
            if !value.isEmpty { rows.append(["setting": key, "active": value]) }
        }
        guard !rows.isEmpty else { return }
        let mirror = self.mirror
        Task.detached(priority: .utility) {
            mirror.save(database: "settings", table: "customization", rows: rows)
        }
    }

    /// Rewrite the core tables to the mirror, then fetch /api/dump in the
    /// background to mirror every other D1 table (emails, school_data, …).
    private func persistAndDump(tasksTables: [String: [[String: Any]]],
                                subjectsRows: [[String: Any]],
                                chapterRows: [[String: Any]]) {
        let mirror = self.mirror
        let tasksTablesCopy = tasksTables
        let subjectsRowsCopy = subjectsRows
        let chapterRowsCopy = chapterRows
        // Écriture miroir hors MainActor — prettyPrinted sur toutes les
        // tables est trop lourd pour le thread UI.
        Task.detached(priority: .utility) {
            for (table, rows) in tasksTablesCopy { mirror.save(database: "timetable", table: table, rows: rows) }
            mirror.save(database: "subjects_data", table: "subjects", rows: subjectsRowsCopy)
            mirror.save(database: "subjects_data", table: "chapters", rows: chapterRowsCopy)
        }
        let apiClient = api
        Task.detached(priority: .utility) {
            guard let dump = try? await apiClient.dump(),
                  let dbs = J.dict(dump["databases"]) else { return }
            for (db, tables) in dbs {
                guard let tableMap = tables as? [String: Any] else { continue }
                for (table, rows) in tableMap {
                    if db == "timetable" && tasksTablesCopy[table] != nil { continue }
                    if db == "subjects_data" && ["subjects", "chapters"].contains(table) { continue }
                    // settings/customization belongs to persistTheme — the dump
                    // only carries rows the user actually POSTed, so it would
                    // clobber the canonical key set with a partial one.
                    if db == "settings" && table == "customization" { continue }
                    mirror.save(database: db, table: table, rows: rows)
                }
            }
        }
    }

    func loadAll() async {
        loadVersion += 1
        let version = loadVersion
        isLoading = true
        if !hydrated {
            hydrated = true
            await hydrateFromMirror()
            guard version == loadVersion else { return }
        }
        lastError = nil
        taskLoadError = nil
        defer { if version == loadVersion { isLoading = false } }

        async let subjectsResp = api.subjects("list", ["all_chapters": true])
        async let metaResp = api.tasks("meta")
        async let templatesResp = api.tasks("templates")
        async let settingsResp = api.call("api/settings/customization", method: "GET")
        async let workspacePrefsResp = api.workspacePrefs()

        do {
            let response = try await api.tasks("list", ["tables": Self.tableOrder, "today": J.todayKey()])
            guard let taskTables = J.dict(response["tables"]) else {
                throw APIClient.APIError.badResponse
            }
            var loadedTables: [String: [[String: Any]]] = [:]
            for table in Self.tableOrder {
                guard let rows = taskTables[table] as? [[String: Any]] else {
                    throw APIClient.APIError.badResponse
                }
                loadedTables[table] = rows
            }
            guard version == loadVersion else { return }
            tables = loadedTables
        } catch {
            guard version == loadVersion else { return }
            taskLoadError = error.localizedDescription
            lastError = error.localizedDescription
            return
        }

        // A missing template table must not hide a successful subjects response.
        do {
            let response = try await subjectsResp
            guard version == loadVersion else { return }
            subjects = J.array(response["subjects"])
            chapters = J.array(response["chapters"])
        } catch {
            guard version == loadVersion else { return }
            lastError = error.localizedDescription
        }
        let m = try? await metaResp
        let tpl = try? await templatesResp
        let settingsResponse = try? await settingsResp
        let workspacePrefs = try? await workspacePrefsResp
        guard version == loadVersion else { return }
        if let m { meta = J.dict(m["meta"])?.mapValues { J.array($0) } ?? [:] }
        if let tpl { templates = J.array(tpl["templates"]) }
        if let workspacePrefs,
           let entry = J.dict(workspacePrefs[Self.taskFieldsSetting]),
           let value = J.dict(entry["value"]) {
            taskFieldVisibility = Dictionary(uniqueKeysWithValues: Self.taskFieldOptions.map { key, _ in
                (key, (value[key] as? Bool) ?? true)
            })
        }
        if let settings = J.dict(J.dict(settingsResponse)?["settings"]),
           settings["color1"] != nil || settings["color2"] != nil || settings["background_color_1"] != nil {
            theme = AppTheme(settings: settings)
            persistTheme(settings)
            WidgetSnapshotStore.updateAppearance(WidgetAppearance(settings: settings))
        }
        persistAndDump(tasksTables: tables, subjectsRows: subjects, chapterRows: chapters)
        // Refresh home-screen widgets with the fresh data (throttled).
        Task { await WidgetSync.refresh(store: self) }
        #if SCREEN_TIME
        await applyScreenTime()
        #endif
        Task { await CalendarSyncManager.shared.syncIfNeeded(self) }
    }

    func taskFieldIsVisible(_ key: String) -> Bool { taskFieldVisibility[key] != false }

    func applyTaskFieldVisibility(_ value: [String: Any]) {
        taskFieldVisibility = Dictionary(uniqueKeysWithValues: Self.taskFieldOptions.map { key, _ in
            (key, (value[key] as? Bool) ?? true)
        })
    }

    func setTaskFieldVisibility(_ key: String, visible: Bool) async {
        guard Self.taskFieldOptions.contains(where: { $0.0 == key }) else { return }
        taskFieldVisibility[key] = visible
        do {
            try await api.workspacePrefPut(setting: Self.taskFieldsSetting, value: taskFieldVisibility)
        } catch {
            lastError = "Préférence de champs non synchronisée : \(error.localizedDescription)"
        }
    }

    #if SCREEN_TIME
    // MARK: - Temps d'écran (FamilyControls / DeviceActivity)

    /// Après chaque chargement : consomme les hits d'usage (→ coche les
    /// tâches liées), (re)enregistre les moniteurs DeviceActivity et applique
    /// les boucliers « N tâches restantes ».
    private func applyScreenTime() async {
        let st = ScreenTimeManager.shared
        st.refreshAuthorization()

        // 1) Hits d'usage → cocher l'occurrence du jour correspondante.
        let hits = st.consumeHits()
        if !hits.isEmpty {
            var toggles: [(table: String, id: Int, date: String?)] = []
            for hit in hits {
                let parts = hit.activity.split(separator: ".")
                guard parts.count == 4, parts[0] == "lumaris", parts[1] == "task",
                      let taskId = Int(parts[3]) else { continue }
                let table = String(parts[2])
                guard let rows = tables[table],
                      let row = rows.first(where: { J.int($0, "task_id") == taskId }) else { continue }
                if table.hasPrefix("repeat") {
                    if !TimetableView.doneDates(row).contains(hit.date) {
                        toggles.append((table, taskId, hit.date))
                    }
                } else if !J.bool(row, "is_done") {
                    toggles.append((table, taskId, nil))
                }
            }
            for t in toggles {
                var payload: [String: Any] = ["table": t.table, "task_id": t.id, "today": J.todayKey()]
                if let d = t.date { payload["date"] = d }
                if let result = try? await api.tasks("toggle", payload) {
                    await syncLinkedHomeworkIfAvailable(result)
                }
            }
            if !toggles.isEmpty { await loadAll(); return }
        }

        // 2) Moniteurs DeviceActivity depuis les liens additional_data.screen_time.
        var links: [(key: String, selection: FamilyActivitySelection, minutes: Int)] = []
        for table in ["tasks", "repeat_tasks", "events", "repeat_events"] {
            for row in tables[table] ?? [] {
                guard let link = Self.screenTimeLink(row) else { continue }
                links.append((key: "\(table).\(J.int(row, "task_id"))", selection: link.0, minutes: link.1))
            }
        }
        st.syncTaskMonitoring(links)

        // 3) Boucliers selon le nombre de tâches restantes.
        st.reevaluate(pendingCount: pendingTaskCount)
    }

    /// Lien « temps d'écran » d'une ligne : additional_data.screen_time =
    /// {enabled, minutes, selection(<FamilyActivitySelection JSON>)}.
    private static func screenTimeLink(_ row: [String: Any]) -> (FamilyActivitySelection, Int)? {
        let raw = J.str(row, "additional_data")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let st = obj["screen_time"] as? [String: Any] else { return nil }
        let enabled = st["enabled"] as? Bool == true || (st["enabled"] as? NSNumber)?.intValue == 1
        guard enabled,
              let sel = ScreenTimeManager.selectionFromJSON(st["selection"]) else { return nil }
        let minutes = max(1, (st["minutes"] as? NSNumber)?.intValue ?? 15)
        return (sel, minutes)
    }

    /// Tâches « à faire » : non terminées (one-shot) + récurrentes ayant une
    /// prochaine occurrence — alimente les règles de blocage.
    private var pendingTaskCount: Int {
        var n = 0
        for table in ["tasks", "events"] {
            for row in tables[table] ?? [] where !J.bool(row, "is_done") { n += 1 }
        }
        for table in ["repeat_tasks", "repeat_events"] {
            for row in tables[table] ?? [] where !J.str(row, "next_date").isEmpty { n += 1 }
        }
        return n
    }

    #endif

    // MARK: - Row helpers

    func allRows() -> [(table: String, row: [String: Any])] {
        var out: [(String, [String: Any])] = []
        for table in Self.tableOrder where !table.hasPrefix("trash") {
            for row in tables[table] ?? [] { out.append((table, row)) }
        }
        return out
    }

    func taskEntry(taskId: Int) -> (table: String, row: [String: Any])? {
        allRows().first { J.int($0.row, "task_id") == taskId }
    }

    func subtasks(of taskId: Int) -> [(table: String, row: [String: Any])] {
        let linkedIDs = taskEntry(taskId: taskId).map {
            referencedTaskIDs($0.row["subtasks_id"])
        } ?? []
        return allRows().filter { entry in
            let childId = J.int(entry.row, "task_id")
            return childId != taskId &&
                (J.int(entry.row, "parenttasks_id") == taskId || linkedIDs.contains(childId))
        }
    }

    private func referencedTaskIDs(_ value: Any?) -> Set<Int> {
        guard let value else { return [] }
        if let id = value as? Int { return id > 0 ? [id] : [] }
        if let ids = value as? [Any] {
            return Set(ids.compactMap { item in
                if let id = item as? Int, id > 0 { return id }
                if let text = item as? String, let id = Int(text), id > 0 { return id }
                return nil
            })
        }
        guard let raw = value as? String else { return [] }
        if let data = raw.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data),
           let ids = parsed as? [Any] {
            return referencedTaskIDs(ids)
        }
        return Set(raw.split(whereSeparator: { ",; \n\t".contains($0) })
            .compactMap { Int($0) }
            .filter { $0 > 0 })
    }

    func chaptersOf(_ subjectId: Int) -> [[String: Any]] {
        chapters.filter { J.int($0, "subject_id") == subjectId }
    }

    func subjectName(_ id: Int) -> String {
        subjects.first { J.int($0, "subject_id") == id }.map { J.str($0, "subject_name") } ?? ""
    }

    func subjectOf(_ id: Int) -> [String: Any]? {
        subjects.first { J.int($0, "subject_id") == id }
    }

    /// Même sémantique que flagOn() du web : true, 1, "1", "true".
    static func flagOn(_ v: Any?) -> Bool {
        // NSNumber d'abord : en JSON, true/false et 1/0 arrivent en NSNumber
        // et `as? Bool` sur NSNumber(2) renverrait aussi true.
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
            return n.intValue == 1
        }
        if let b = v as? Bool { return b }
        let s = (v as? String)?.lowercased()
        return s == "1" || s == "true"
    }

    /// Le flag matière « Schéma dans les chapitres » — comme flagOn(subj.chapters_diagram) web.
    func subjectDiagramAllowed(_ subjectId: Int) -> Bool {
        Self.flagOn(subjectOf(subjectId)?["chapters_diagram"])
    }

    /// Le cours généré par l'IA existe-t-il ? = clé "generated" du body JSON
    /// (miroir de chapterGeneratedText() web — les jours datés/importés ne comptent pas).
    static func hasGeneratedCourse(_ chapter: [String: Any]) -> Bool {
        let raw = J.str(chapter, "body")
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gen = obj["generated"] as? String else { return false }
        return !gen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func chapterName(_ id: Int) -> String {
        chapters.first { J.int($0, "lesson_id") == id }.map { J.str($0, "lesson_name") } ?? ""
    }

    static func courseDays(of chapter: [String: Any]) -> [(day: String, content: String)] {
        let raw = J.str(chapter, "body")
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var parsed: Any?
        if let data = raw.data(using: .utf8) { parsed = try? JSONSerialization.jsonObject(with: data) }
        if let dictionary = parsed as? [String: Any] {
            let hasDateKey = dictionary.keys.contains { isCourseDay($0) }
            // "generated" = clé réservée au cours généré par l'IA.
            if hasDateKey || dictionary["legacy"] is String || dictionary["generated"] is String {
                var days = dictionary.compactMapValues { value -> String? in
                    if let text = value as? String { return text }
                    guard JSONSerialization.isValidJSONObject(value),
                          let data = try? JSONSerialization.data(withJSONObject: value),
                          let text = String(data: data, encoding: .utf8) else { return nil }
                    return text
                }
                days = days.filter { isCourseDay($0.key) || $0.key == "legacy" || $0.key == "generated" }
                return days.keys.sorted {
                    let rank: (String) -> Int = { $0 == "generated" ? 0 : ($0 == "legacy" ? 2 : 1) }
                    let ra = rank($0), rb = rank($1)
                    if ra != rb { return ra < rb }
                    return $0 > $1
                }.compactMap { key in
                    guard let content = days[key], !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    return (day: key, content: content)
                }
            }
        }
        let fallback = J.str(chapter, "session_date").prefix(10)
        let day = isCourseDay(String(fallback)) ? String(fallback) : "legacy"
        return [(day: day, content: raw)]
    }

    static func serializeCourseDays(_ days: [String: String]) -> String {
        let content = days.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !content.isEmpty, JSONSerialization.isValidJSONObject(content),
              let data = try? JSONSerialization.data(withJSONObject: content, options: [.sortedKeys]),
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    private static func isCourseDay(_ value: String) -> Bool {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    // MARK: - Génération de cours (miroir de runCourseGeneration web)

    /// Flux complet : course-status (reprise d'un job inachevé) → course-plan →
    /// course-section × N → course-status (can_restore). Retourne le job_id —
    /// l'appelant peut ensuite proposer « Restaurer la version précédente ».
    @discardableResult
    func generateCourse(lessonId: Int, withDiagram: Bool, regenerate: Bool,
                        onStatus: ((String) -> Void)? = nil) async throws -> (jobId: Int, canRestore: Bool) {
        var jobId = 0
        var outline: [[String: Any]] = []
        var done: [Bool] = []

        // Reprise d'un job inachevé — mais une régénération ne reprend jamais
        // un job « append » (payload.regenerate != true), comme sur le web.
        if let st = try? await api.learning("course-status", ["lesson_id": lessonId]),
           let job = st["job"] as? [String: Any],
           (job["status"] as? String) != "done",
           let payload = job["payload"] as? [String: Any],
           let ol = payload["outline"] as? [Any], !ol.isEmpty,
           (!regenerate || payload["regenerate"] as? Bool == true) {
            jobId = J.int(job, "job_id")
            outline = ol.compactMap { $0 as? [String: Any] }
            let rawDone = payload["done"] as? [Any] ?? []
            done = outline.indices.map { i in
                guard i < rawDone.count else { return false }
                return (rawDone[i] as? Bool) ?? ((rawDone[i] as? NSNumber)?.boolValue ?? false)
            }
            onStatus?("Reprise de la génération précédente…")
        } else {
            onStatus?(regenerate ? "Planification de la nouvelle version…" : "Planification du plan du cours…")
            let plan = try await api.learning("course-plan", [
                "lesson_id": lessonId,
                "with_diagram": withDiagram,
                "regenerate": regenerate,
            ])
            jobId = J.int(plan, "job_id")
            outline = J.array(plan["outline"])
            guard jobId > 0, !outline.isEmpty else {
                throw APIClient.APIError.workerError("Plan invalide retourné par l'IA")
            }
            done = outline.map { _ in false }
        }

        for i in 0..<outline.count {
            if i < done.count && done[i] { continue }
            onStatus?("Section \(i + 1)/\(outline.count)…")
            let r = try await api.learning("course-section", ["job_id": jobId, "index": i])
            if i < done.count { done[i] = true }
            if (r["status"] as? String) == "done" { break }
        }

        var canRestore = false
        if let fin = try? await api.learning("course-status", ["job_id": jobId]) {
            canRestore = fin["can_restore"] as? Bool == true
        }
        onStatus?("")
        return (jobId, canRestore)
    }

    /// Restaure le body archivé par un job de régénération (course-restore web).
    func restoreCourse(jobId: Int) async throws {
        _ = try await api.learning("course-restore", ["job_id": jobId])
    }

    // MARK: - Mutations

    func toggleDone(table: String, taskId: Int) async {
        await toggleDone(table: table, taskId: taskId, date: nil)
    }

    /// `date` = "YYYY-MM-DD" de l'occurrence pour les tables repeat_* —
    /// permet de cocher une occurrence précise depuis l'emploi du temps.
    func toggleDone(table: String, taskId: Int, date: String?) async {
        var payload: [String: Any] = ["table": table, "task_id": taskId, "today": J.todayKey()]
        if let date, !date.isEmpty { payload["date"] = date }
        if let result = try? await api.tasks("toggle", payload) {
            await syncLinkedHomeworkIfAvailable(result)
        }
        await loadAll()
    }

    private func syncLinkedHomeworkIfAvailable(_ result: [String: Any]) async {
        guard let sync = result["ed_homework_sync"] as? [String: Any],
              let id = sync["id"] as? String,
              let done = sync["done"] as? Bool,
              let base = api.auth.workerBase else { return }
        if await EDSessionKeeper.shared.edRequestPauseMessage(api: api) == nil {
            do {
                try await EDDirectClient.setHomeworkDone(id: id, done: done, domain: DriveAccess.domain(for: base))
                if (try? await api.edPost("homeworks/done", ["id": id, "done": done])) == nil {
                    _ = try? await api.edPost("homeworks/queue-done", ["id": id, "done": done])
                }
                return
            } catch { /* Fall through and persist the desired state below. */ }
        }
        _ = try? await api.edPost("homeworks/queue-done", ["id": id, "done": done])
    }

    func updateTask(table: String, taskId: Int, fields: [String: Any]) async throws {
        let result = try await api.tasks("update", ["table": table, "task_id": taskId, "fields": fields])
        await syncLinkedHomeworkIfAvailable(result)
        await loadAll()
    }

    func deleteTask(table: String, taskId: Int) async {
        _ = try? await api.tasks("delete", ["table": table, "task_id": taskId])
        await loadAll()
    }

    func restoreTask(table: String, taskId: Int) async {
        _ = try? await api.tasks("restore", ["table": table, "task_id": taskId])
        await loadAll()
    }

    func purgeTask(table: String, taskId: Int) async {
        _ = try? await api.tasks("purge", ["table": table, "task_id": taskId])
        await loadAll()
    }

    // MARK: - Lookup tables admin (settings → workspace)

    func lookupEntity(_ entity: String, op: String, id: Int? = nil, fields: [String: Any] = [:]) async throws {
        var payload: [String: Any] = ["entity": entity, "op": op]
        if let id { payload["id"] = id }
        payload["fields"] = fields
        _ = try await api.tasks("lookup", payload)
        await loadAll()
    }

    func templateSave(kind: String, name: String, payload: [String: Any]) async throws {
        _ = try await api.tasks("template-save", ["kind": kind, "name": name, "payload": payload])
        await loadAll()
    }

    func templateDelete(templateId: Int) async {
        _ = try? await api.tasks("template-delete", ["template_id": templateId])
        await loadAll()
    }

    func templatesOfKind(_ kind: String) -> [[String: Any]] {
        templates.filter { J.str($0, "kind") == kind }
    }

    func createTask(table: String, fields: [String: Any]) async throws {
        _ = try await api.tasks("create", ["table": table, "fields": fields])
        await loadAll()
    }

    func createSubject(fields: [String: Any]) async throws {
        _ = try await api.subjects("create-subject", ["fields": fields])
        await loadAll()
    }

    func updateSubject(subjectId: Int, fields: [String: Any]) async throws {
        _ = try await api.subjects("update-subject", ["subject_id": subjectId, "fields": fields])
        await loadAll()
    }

    func deleteSubject(subjectId: Int) async {
        _ = try? await api.subjects("delete-subject", ["subject_id": subjectId])
        await loadAll()
    }

    func createChapter(fields: [String: Any]) async throws {
        _ = try await api.subjects("create-chapter", ["fields": fields])
        await loadAll()
    }

    func updateChapter(lessonId: Int, fields: [String: Any]) async throws {
        _ = try await api.subjects("update-chapter", ["lesson_id": lessonId, "fields": fields])
        await loadAll()
    }

    /// Génération fractionnée : le worker expose des étapes ("summary" puis
    /// "exercises"/"cards" par lots de 3) — chaque appel est plus petit donc
    /// plus fiable, et `progress` rapporte l'avancement réel (0…1 + libellé).
    func synthesize(amount: Int, unit: String, mode: String, subjectId: Int? = nil,
                    progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> [String: Any] {
        var payload: [String: Any] = ["amount": amount, "unit": unit, "mode": mode]
        if let subjectId { payload["subject_id"] = subjectId }

        progress(0.08, mode == "exercises" ? "Synthèse et plan d'exercices…" : "Synthèse des cours…")
        var session = try await api.learning("synthesis", payload.merging(["step": "summary"]) { _, new in new })

        if mode == "exercises" {
            let plan = J.array(session["plan"])
            guard !plan.isEmpty else { throw APIClient.APIError.workerError("L'IA n'a pas planifié d'exercices") }
            let batches = stride(from: 0, to: plan.count, by: 3).map { Array(plan[$0..<min($0 + 3, plan.count)]) }
            var exercises: [[String: Any]] = []
            for (i, batch) in batches.enumerated() {
                progress(0.12 + 0.8 * Double(i) / Double(batches.count),
                         "Exercices \(i * 3 + 1)–\(min(plan.count, (i + 1) * 3)) sur \(plan.count)…")
                var p = payload; p["step"] = "exercises"; p["items"] = batch
                let r = try await api.learning("synthesis", p)
                exercises += J.array(r["exercises"])
            }
            session["exercises"] = exercises
            return session
        }

        let missing = J.array(session["missing"])
        var cards = J.array(session["existing_cards"])
        if missing.isEmpty {
            guard !cards.isEmpty else { throw APIClient.APIError.workerError("Aucune flashcard disponible dans cette période.") }
            session["cards"] = cards
            return session
        }
        let batches = stride(from: 0, to: missing.count, by: 3).map { Array(missing[$0..<min($0 + 3, missing.count)]) }
        for (i, batch) in batches.enumerated() {
            progress(0.12 + 0.8 * Double(i) / Double(batches.count),
                     "Flashcards — séances \(i * 3 + 1)–\(min(missing.count, (i + 1) * 3)) sur \(missing.count)…")
            var p = payload; p["step"] = "cards"; p["sessions"] = batch
            let r = try await api.learning("synthesis", p)
            cards += J.array(r["cards"])
        }
        guard !cards.isEmpty else { throw APIClient.APIError.workerError("Aucune flashcard produite pour cette période.") }
        session["cards"] = cards
        return session
    }

    func gradeFlashcard(lessonId: Int, cardId: String, front: String, quality: Int) async throws {
        _ = try await api.learning("review-log", [
            "lesson_id": lessonId,
            "grades": [["card_id": cardId, "front": front, "q": quality]],
        ])
    }

    func deleteChapter(lessonId: Int) async {
        _ = try? await api.subjects("delete-chapter", ["lesson_id": lessonId])
        await loadAll()
    }

    // MARK: - Lookup options (meta)

    func lookupOptions(_ key: String, idKey: String, nameKey: String = "name") -> [(id: Int, name: String, color: String)] {
        (meta[key] ?? []).map {
            (J.int($0, idKey), J.str($0, nameKey), J.str($0, "color"))
        }
    }

    func methodOptions() -> [(id: Int, name: String)] {
        lookupOptions("methods", idKey: "method_id").map { ($0.id, $0.name.isEmpty ? "Méthode \($0.id)" : $0.name) }
    }
}
