import Foundation

/// Workspace data store — mirrors `loadAll()` in workspace/script.js:
/// tasks tables + subjects/chapters + lookup metadata.
@MainActor
final class WorkspaceStore: ObservableObject {
    @Published var tables: [String: [[String: Any]]] = [:]
    @Published var subjects: [[String: Any]] = []
    @Published var chapters: [[String: Any]] = []
    @Published var meta: [String: [[String: Any]]] = [:]
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var taskLoadError: String?
    @Published var theme = AppTheme()

    let api: APIClient

    private let mirror: LocalMirror
    private var hydrated = false
    init(api: APIClient) {
        self.api = api
        mirror = LocalMirror(username: api.auth.username ?? "anonymous")
    }

    static let tableOrder = ["tasks", "repeat_tasks", "events", "repeat_events", "trash_tasks", "trash_events"]

    /// The macOS workspace currently has no per-field visibility preference;
    /// keep the shared task editor fully visible until it exposes that setting.
    func taskFieldIsVisible(_ key: String) -> Bool { true }

    /// Populate the store from the on-disk mirror so the app works fully
    /// offline; the network refresh in loadAll() overwrites it.
    private func hydrateFromMirror() {
        let mirror = self.mirror
        var t: [String: [[String: Any]]] = [:]
        for table in Self.tableOrder {
            let rows = mirror.rows(database: "timetable", table: table)
            if !rows.isEmpty { t[table] = rows }
        }
        if !t.isEmpty { tables = t }
        let s = mirror.rows(database: "subjects_data", table: "subjects")
        if !s.isEmpty { subjects = s }
        let c = mirror.rows(database: "subjects_data", table: "chapters")
        if !c.isEmpty { chapters = c }
        // customization est clé/valeur : une ligne par setting, `active` = valeur.
        var themeSettings: [String: Any] = [:]
        for row in mirror.rows(database: "settings", table: "customization") {
            let key = J.str(row, "setting")
            let value = J.str(row, "active")
            if !key.isEmpty, !value.isEmpty { themeSettings[key] = value }
        }
        // Compat ancien dump wide-row (background_color_1…) : une seule ligne.
        if themeSettings.isEmpty, let row = mirror.rows(database: "settings", table: "customization").first, !row.isEmpty,
           row["color1"] != nil || row["background_color_1"] != nil || row["color2"] != nil {
            themeSettings = row
        }
        if !themeSettings.isEmpty {
            theme = AppTheme(settings: themeSettings)
            WidgetSnapshotStore.updateAppearance(WidgetAppearance(settings: themeSettings))
        }
    }

    /// Rewrite the core tables to the mirror, then fetch /api/dump in the
    /// background to mirror every other D1 table (emails, school_data, …).
    private func persistAndDump(tasksTables: [String: [[String: Any]]],
                                subjectsRows: [[String: Any]],
                                chapterRows: [[String: Any]]) {
        let mirror = self.mirror
        for (table, rows) in tasksTables { mirror.save(database: "timetable", table: table, rows: rows) }
        mirror.save(database: "subjects_data", table: "subjects", rows: subjectsRows)
        mirror.save(database: "subjects_data", table: "chapters", rows: chapterRows)
        Task {
            guard let dump = try? await api.dump(),
                  let dbs = J.dict(dump["databases"]) else { return }
            for (db, tables) in dbs {
                guard let tableMap = tables as? [String: Any] else { continue }
                for (table, rows) in tableMap {
                    mirror.save(database: db, table: table, rows: rows)
                }
            }
        }
    }

    func loadAll() async {
        if !hydrated { hydrateFromMirror(); hydrated = true }
        isLoading = true
        lastError = nil
        taskLoadError = nil
        defer { isLoading = false }

        async let subjectsResp = api.subjects("list", ["all_chapters": true])
        async let metaResp = api.tasks("meta")
        async let settingsResp = api.call("api/settings/customization", method: "GET")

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
            tables = loadedTables
        } catch {
            taskLoadError = error.localizedDescription
            lastError = error.localizedDescription
            return
        }

        do {
            let (s, m) = try await (subjectsResp, metaResp)
            subjects = J.array(s["subjects"])
            chapters = J.array(s["chapters"])
            meta = J.dict(m["meta"])?.mapValues { J.array($0) } ?? [:]
        } catch {
            lastError = error.localizedDescription
        }
        if let resp = try? await settingsResp,
           let settings = J.dict(J.dict(resp)?["settings"]),
           settings["color1"] != nil || settings["color2"] != nil || settings["background_color_1"] != nil {
            theme = AppTheme(settings: settings)
            WidgetSnapshotStore.updateAppearance(WidgetAppearance(settings: settings))
        }
        persistAndDump(tasksTables: tables, subjectsRows: subjects, chapterRows: chapters)
        // Refresh home-screen widgets with the fresh data (throttled).
        Task { await WidgetSync.refresh(store: self) }
    }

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
            if hasDateKey || dictionary["legacy"] is String {
                var days = dictionary.compactMapValues { value -> String? in
                    if let text = value as? String { return text }
                    guard JSONSerialization.isValidJSONObject(value),
                          let data = try? JSONSerialization.data(withJSONObject: value),
                          let text = String(data: data, encoding: .utf8) else { return nil }
                    return text
                }
                days = days.filter { isCourseDay($0.key) || $0.key == "legacy" }
                return days.keys.sorted {
                    if $0 == "legacy" { return false }
                    if $1 == "legacy" { return true }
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

    // MARK: - Mutations

    func toggleDone(table: String, taskId: Int) async {
        if let result = try? await api.tasks("toggle", ["table": table, "task_id": taskId, "today": J.todayKey()]) {
            await syncLinkedHomeworkIfAvailable(result)
        }
        await loadAll()
    }

    private func syncLinkedHomeworkIfAvailable(_ result: [String: Any]) async {
        guard let sync = result["ed_homework_sync"] as? [String: Any],
              let id = sync["id"] as? String,
              let done = sync["done"] as? Bool,
              let base = api.auth.workerBase else { return }
        if await api.edRequestsAreAllowed() {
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
