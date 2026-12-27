import Foundation
import WidgetKit

/// Builds the widget snapshot AND the Shortcuts JSON payloads from live
/// workspace + ÉcoleDirecte data, then pushes everything to the App Group.
/// Called after `WorkspaceStore.loadAll()` — throttled so frequent mutations
/// don't hammer the ED API — and forced on app launch. Every section is
/// best-effort: a failure keeps the rest.
@MainActor
enum WidgetSync {
    private static var lastRun: Date = .distantPast
    private static var generation = 0
    private static let minInterval: TimeInterval = 300 // 5 min

    private static let gradeTerms = ["trimestre1", "trimestre2", "trimestre3", "semestre1", "semestre2", "examen_blanc", "annee"]
    private static let termLabels = ["trimestre1": "T1", "trimestre2": "T2", "trimestre3": "T3",
                                     "semestre1": "S1", "semestre2": "S2",
                                     "examen_blanc": "EB", "annee": "Année"]
    private static let dayNames = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let dayOrder = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    static func refresh(store: WorkspaceStore, force: Bool = false) async {
        // Live Activity « prochain cours » : évaluée à chaque passage, même
        // quand la sync data est throttlée — la fenêtre T-20min/T+5min peut
        // s'ouvrir ou se fermer entre deux refreshs.
        await LiveActivityManager.refresh()
        guard store.api.isCurrentAccount else { return }
        let previous = WidgetSnapshotStore.load()
        var snap = previous ?? WidgetSnapshot()
        guard store.taskLoadError == nil || !store.tables.isEmpty else { return }
        if store.taskLoadError == nil { snap.updatedAt = Date() }

        // --- Tasks (already loaded, no extra call) ---
        var open: [(title: String, date: Date?, subject: String)] = []
        var today = 0
        let cal = Calendar.current
        for table in ["tasks", "repeat_tasks"] {
            for row in store.tables[table] ?? [] where !J.rowDone(row, table) {
                let title = J.str(row, "title")
                guard !title.isEmpty else { continue }
                let d = J.rowDate(row, table)
                let subject = store.subjectName(J.int(row, "subject_id"))
                open.append((title, d, subject))
                if let d, cal.isDateInToday(d) { today += 1 }
            }
        }
        open.sort {
            switch ($0.date, $1.date) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return $0.title < $1.title
            }
        }
        snap.tasks = open.map { .init(title: String($0.title.prefix(160)), subject: $0.subject, date: $0.date) }
        snap.tasksRemaining = open.count
        snap.tasksDueToday = today
        snap.taskItems = open.prefix(4).map {
            WidgetSnapshot.Item(title: $0.title,
                                sub: $0.subject.isEmpty ? J.fmtDate($0.date) : "\($0.subject) · \(J.fmtDate($0.date))")
        }

        // JSON: all open tasks
        saveJSON("tasksOpen", [
            "count": open.count,
            "tasks": open.map {
                ["title": $0.title, "date": isoDay($0.date), "subject": $0.subject]
            },
        ])

        // --- Next chapter test ---
        let upcoming = store.chapters
            .compactMap { c -> (name: String, subject: String, date: Date)? in
                guard let d = J.date(c, "tests_date"), d >= cal.startOfDay(for: Date()) else { return nil }
                return (J.str(c, "lesson_name"), store.subjectName(J.int(c, "subject_id")), d)
            }
            .sorted { $0.date < $1.date }
        snap.exams = upcoming.map { .init(title: $0.name, subject: $0.subject, date: $0.date) }
        snap.nextTestTitle = ""
        snap.nextTestSubject = ""
        snap.nextTestDate = ""
        snap.nextTestDays = -1
        if let next = upcoming.first {
            snap.nextTestTitle = next.name
            snap.nextTestSubject = next.subject
            snap.nextTestDate = J.fmtDate(next.date)
            snap.nextTestDays = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: next.date)).day ?? -1
        }
        saveJSON("nextTest", [
            "title": snap.nextTestTitle,
            "subject": snap.nextTestSubject,
            "date": snap.nextTestDate,
            "days": snap.nextTestDays,
        ])

        // Local edits must reach the home screen even while ED is throttled.
        if previous?.tasks != snap.tasks || previous?.exams != snap.exams {
            WidgetSnapshotStore.save(snap)
            NotificationCenter.default.post(name: .widgetSnapshotUpdated, object: nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
        if !force, previous != nil, Date().timeIntervalSince(lastRun) < minInterval { return }
        lastRun = Date()
        generation += 1
        let run = generation
        // --- Flashcards SM-2 ---
        if let status = try? await store.api.learning("review-status"), store.api.isCurrentAccount,
           run == generation, status["due"] != nil, status["total"] != nil {
            snap.cardsUpdated = Date()
            snap.cardsDue = J.int(status, "due")
            snap.cardsTotal = J.int(status, "total")
            saveJSON("flashcards", [
                "total": snap.cardsTotal, "due": snap.cardsDue,
                "mature": J.int(status, "mature"), "fresh": J.int(status, "fresh"),
            ])
        }

        // --- ÉcoleDirecte (best effort — may be slow or need QCM) ---
        guard store.api.isCurrentAccount else { return }
        guard run == generation else { return }
        await refreshED(store: store, snap: &snap, run: run)
        guard store.api.isCurrentAccount, run == generation else { return }
        // A task mutation may have completed while the requests were in flight.
        if let local = WidgetSnapshotStore.load(), local.updatedAt > snap.updatedAt {
            snap.tasks = local.tasks
            snap.exams = local.exams
            snap.taskItems = local.taskItems
            snap.tasksRemaining = local.tasksRemaining
            snap.tasksDueToday = local.tasksDueToday
            snap.updatedAt = local.updatedAt
        }

        WidgetSnapshotStore.save(snap)
        NotificationCenter.default.post(name: .widgetSnapshotUpdated, object: nil)
        WidgetCenter.shared.reloadAllTimelines()
        // The live activity now uses the dated lessons too.
        await LiveActivityManager.refresh()
    }

    // MARK: - ÉcoleDirecte: snapshot fields + JSON payloads

    private static func refreshED(store: WorkspaceStore, snap: inout WidgetSnapshot, run: Int) async {
        async let gradesReq = try? store.api.ed("grades", headers: ["filter": "true"])
        async let marksReq = try? store.api.ed("marks")
        async let hwReq = try? store.api.ed("homeworks", headers: ["filter": "true"])
        async let ttReq = try? store.api.ed("timetable", headers: ["filter": "true"])
        let (gradesResp, marksResp, hwResp, ttResp) = await (gradesReq, marksReq, hwReq, ttReq)
        guard store.api.isCurrentAccount, run == generation else { return }

        // Cold ED session: responses carry {ed_session_cold, cached} — the
        // cached D1 snapshot feeds the widgets instead of wiping them.
        func isCold(_ r: [String: Any]?) -> Bool { J.bool(r ?? [:], "ed_session_cold") }
        let cached = [gradesResp, marksResp, hwResp, ttResp].compactMap { r -> [String: Any]? in
            guard let r else { return nil }
            return J.dict(r["cached"])
        }.first
        let coldTT = isCold(ttResp) ? TimetableView.cachedTimetable(cached)?.0 : nil

        // ----- Grades -----
        var gradeItems: [[String: Any]] = []
        // ed_marks rows (source='ed') → the {term:{subject:[notes]}} shape
        // flattenGrades expects.
        let live = gradeTerms.contains { gradesResp?[$0] != nil }
        var gradeSource = live ? gradesResp : nil
        let rows = J.array(marksResp?["marks"] ?? cached?["marks"])
        for m in rows {
            if live && J.str(m,"source") == "ed" { continue }
            let term = J.str(m,"periode")
            let key = gradeTerms.contains(term) ? term : "annee"
            let subject = J.optStr(m,"matiere") ?? "Sans matière"
            var tree = gradeSource ?? [:]
            var subjects = J.dict(tree[key]) ?? [:]
            var notes = J.array(subjects[subject])
            notes.append(["titre":J.str(m,"titre"),"note":J.str(m,"note"),"noteSur":J.str(m,"note_sur"),
                          "coefficient":J.str(m,"coefficient"),"significatif":J.bool(m,"non_significatif"),
                          "date":J.str(m,"date"),"commentaire":J.str(m,"commentaire")])
            subjects[subject] = notes
            tree[key] = subjects
            gradeSource = tree
        }
        if let g = gradeSource, !J.bool(g, "qcm_required"), gradeTerms.contains(where: { g[$0] != nil }) {
            gradeItems = flattenGrades(g)
            func mark(_ row: [String: Any]) -> WidgetSnapshot.Mark {
                let value = J.optStr(row, "value20") ?? J.optStr(row, "note") ?? "—"
                return .init(subject: J.str(row, "subject"), title: J.str(row, "title"),
                             value: value.replacingOccurrences(of: ".", with: ","), date: J.str(row, "date"))
            }
            snap.marks = gradeItems.map(mark)
            snap.gradesUpdated = Date()
            snap.lastGradeTitle = ""
            snap.lastGradeValue = ""
            snap.lastGradeSubject = ""
            snap.lastGradeDate = ""
            if gradeItems.isEmpty {
                snap.lastGradeTitle = ""; snap.lastGradeSubject = ""; snap.lastGradeValue = ""; snap.lastGradeDate = ""
            }
            // Latest grade → widget
            if let latest = gradeItems.first {
                snap.lastGradeTitle = J.str(latest, "title")
                snap.lastGradeSubject = J.str(latest, "subject")
                snap.lastGradeValue = J.str(latest, "value20")
                snap.lastGradeDate = J.str(latest, "date")
            }
            // "New grades" = keys absent from the previous sync's seen set.
            let keys = Set(gradeItems.prefix(500).map { gradeKey($0) })
            if let seen = ShortcutJSONStore.seenGradeKeys() {
                let fresh = gradeItems.prefix(500).filter { !seen.contains(gradeKey($0)) }
                let prior = snap.newMarksDate.map { Calendar.current.isDateInToday($0) } == true ? snap.newMarks ?? [] : []
                let combined = fresh.map(mark) + prior
                snap.newMarks = snap.marks?.filter { combined.contains($0) }
                snap.newMarksDate = Date()
                saveJSON("newGrades", [
                    "count": fresh.count,
                    "grades": fresh,
                ])
            } else {
                saveJSON("newGrades", ["count": 0, "grades": [], "note": "first_sync"])
            }
            ShortcutJSONStore.saveSeenGradeKeys(keys)
            saveJSON("allGrades", ["count": gradeItems.count, "grades": gradeItems])
        }

        // ----- Averages -----
        var avgPayload: [String: Any] = [:]
        if let tree = gradeSource {
            // Same rules as Workspace. Weight marks within each subject, then average the subjects.
            for key in gradeTerms {
                var subjects: [Double] = []
                for (_,values) in J.dict(tree[key]) ?? [:] {
                    var total = 0.0, weight = 0.0
                    for n in J.array(values) where !J.bool(n,"significatif") {
                        func number(_ field:String, _ fallback:String = "") -> Double? {
                            Double((J.optStr(n,field) ?? fallback).trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:"."))
                        }
                        guard let value = number("note"), let scale = number("noteSur","20"), let coefficient = number("coefficient","1"),
                              value.isFinite, scale.isFinite, coefficient.isFinite, scale > 0, coefficient > 0 else { continue }
                        total += value/scale*20*coefficient
                        weight += coefficient
                    }
                    if weight > 0 && total.isFinite { subjects.append(total/weight) }
                }
                if !subjects.isEmpty { avgPayload[key] = (subjects.reduce(0,+)/Double(subjects.count)*100).rounded()/100 }
            }
            snap.averages = avgPayload.compactMapValues { $0 as? Double }
            snap.average = nil
            snap.averageLabel = ""
            // Widget: current school period first, then year, then latest term.
            let preferred = [J.optStr(tree, "currentPeriod"), "annee",
                             "trimestre3", "semestre2", "trimestre2", "semestre1",
                             "trimestre1", "examen_blanc"].compactMap { $0 }
            if let term = preferred.first(where: { avgPayload[$0] != nil }),
               let average = avgPayload[term] as? Double {
                snap.average = average
                snap.averageLabel = term == "annee" ? "Moyenne année" : "Moyenne " + (termLabels[term] ?? term)
            }
            saveJSON("averages", avgPayload)
        }

        // ----- Homeworks -----
        var hwItems: [[String: Any]] = []
        var receivedHomework = false
        let coldHomeworks = J.array(cached?["homeworks"]).filter { !J.bool($0, "deleted") }
        if isCold(hwResp), !coldHomeworks.isEmpty {
            receivedHomework = true
            // school_data.homeworks mirror — `raw` holds the original devoir.
            for r in coldHomeworks {
                var devoir: [String: Any] = [:]
                if let rawStr = J.optStr(r, "raw"), let d = rawStr.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { devoir = parsed }
                if devoir.isEmpty {
                    devoir = ["titre": J.str(r, "title"), "fait": J.bool(r, "done") ? 1 : 0]
                }
                hwItems.append([
                    "date": String(J.str(r, "date").prefix(10)),
                    "title": hwTitle(devoir),
                    "subject": hwSubject(devoir),
                    "done": J.bool(r, "done") == true || J.bool(devoir, "fait") || J.bool(devoir, "effectue")
                        || J.bool(J.dict(devoir["aFaire"]) ?? [:], "fait"),
                ])
            }
            hwItems.sort { J.str($0, "date") < J.str($1, "date") }
            let openHw = hwItems.filter { !J.bool($0, "done") }
            snap.homeworkOpen = openHw.count
            snap.homeworkItems = openHw.prefix(3).map {
                WidgetSnapshot.Item(title: J.str($0, "title"),
                                    sub: "\(J.str($0, "subject").isEmpty ? "" : "\(J.str($0, "subject")) · ")\(J.str($0, "date"))")
            }
        } else if let h = hwResp, !J.bool(h, "qcm_required"), let byDate = J.dict(h["data"]) {
            receivedHomework = true
            for (date, listAny) in byDate {
                for d in J.array(listAny) {
                    let done = J.bool(d, "fait") || J.bool(d, "effectue")
                        || J.bool(J.dict(d["aFaire"]) ?? [:], "fait")
                    hwItems.append([
                        "date": date,
                        "title": hwTitle(d),
                        "subject": hwSubject(d),
                        "done": done,
                    ])
                }
            }
            hwItems.sort { J.str($0, "date") < J.str($1, "date") }
            let openHw = hwItems.filter { !J.bool($0, "done") }
            snap.homeworkOpen = openHw.count
            snap.homeworkItems = openHw.prefix(3).map {
                WidgetSnapshot.Item(title: J.str($0, "title"),
                                    sub: "\(J.str($0, "subject").isEmpty ? "" : "\(J.str($0, "subject")) · ")\(J.str($0, "date"))")
            }
        }
        // Ne pas écraser les widgets avec du vide quand la session est froide
        // et que le snapshot D1 est lui aussi vide.
        if receivedHomework {
            snap.homeworkUpdated = Date()
            snap.homework = hwItems.filter { !J.bool($0, "done") }.map {
                .init(title: String((J.optStr($0, "title") ?? "Devoir").prefix(160)),
                      subject: J.str($0, "subject"), date: WidgetSnapshot.civilDay(J.str($0, "date")))
            }
            saveJSON("homeworksOpen", [
                "count": hwItems.filter { !J.bool($0, "done") }.count,
                "items": hwItems.filter { !J.bool($0, "done") },
            ])
        }

        // ----- Timetable: cancelled courses + today -----
        let ttSource = isCold(ttResp) ? coldTT : ttResp
        if let t = ttSource, !J.bool(t, "qcm_required"), J.dict(t["semaineA"]) != nil {
            let cal = Calendar.current
            let reference = Date() // cachedTimetable has already shifted the grid.
            let offset = (cal.component(.weekday, from: reference) + 5) % 7
            let monday = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: reference))!
            var lessons: [WidgetSnapshot.Course] = []
            for (weekIndex, key) in ["semaineA", "semaineB"].enumerated() {
                guard let week = J.dict(t[key]) else { continue }
                for (i, day) in dayOrder.enumerated() {
                    let base = cal.date(byAdding: .day, value: weekIndex * 7 + i, to: monday)!
                    for c in J.array(week[day]) {
                        guard let start = WidgetSnapshot.lessonTime(J.optStr(c, "horaireDebut") ?? J.str(c, "start"), on: base),
                              let end = WidgetSnapshot.lessonTime(J.optStr(c, "horaireFin") ?? J.str(c, "end"), on: base),
                              end > start else { continue }
                        lessons.append(.init(subject: courseSubject(c), room: J.str(c, "salle"),
                                             start: start, end: end, cancelled: isCancelled(c)))
                    }
                }
            }
            snap.courses = lessons.sorted { $0.start < $1.start }
            snap.scheduleUpdated = reference
            snap.scheduleUntil = cal.date(byAdding: .day, value: t["semaineB"] == nil ? 7 : 14, to: monday)
            var cancelled: [[String: Any]] = []
            for (weekKey, weekLabel) in [("semaineA", "A"), ("semaineB", "B")] {
                guard let week = J.dict(t[weekKey]) else { continue }
                for day in dayOrder {
                    for c in J.array(week[day]) where isCancelled(c) {
                        cancelled.append([
                            "week": weekLabel, "day": day,
                            "subject": courseSubject(c),
                            "start": J.str(c, "horaireDebut"), "end": J.str(c, "horaireFin"),
                            "teacher": J.str(c, "enseignant"), "room": J.str(c, "salle"),
                        ])
                    }
                }
            }
            saveJSON("cancelledCourses", ["count": cancelled.count, "courses": cancelled])

            // Today's courses (current week, not cancelled)
            let todayName = dayNames[Calendar.current.component(.weekday, from: Date()) - 1]
            let weekOffset = cal.dateComponents([.day],from:monday,to:cal.startOfDay(for:Date())).day ?? -1
            let currentWeek = (0..<7).contains(weekOffset) ? "semaineA" : (7..<14).contains(weekOffset) ? "semaineB" : ""
            let todayCourses = J.array(J.dict(t[currentWeek])?[todayName])
                .filter { !isCancelled($0) }
                .sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
                .map { c in
                    [
                        "subject": courseSubject(c),
                        "start": J.str(c, "horaireDebut"), "end": J.str(c, "horaireFin"),
                        "teacher": J.str(c, "enseignant"), "room": J.str(c, "salle"),
                    ] as [String: Any]
                }
            saveJSON("todayCourses", ["day": todayName, "count": todayCourses.count, "courses": todayCourses])
        }
    }

    // MARK: - Payload builders

    /// Flatten the ED grades tree into a sorted list (most recent first).
    private static func flattenGrades(_ resp: [String: Any]) -> [[String: Any]] {
        var items: [[String: Any]] = []
        for (term, matieres) in resp {
            guard gradeTerms.contains(term), let subjects = J.dict(matieres) else { continue }
            for (subject, notesAny) in subjects {
                for n in J.array(notesAny) {
                    items.append([
                        "subject": subject,
                        "title": J.str(n, "titre").isEmpty ? "Évaluation" : J.str(n, "titre"),
                        "term": termLabels[term] ?? term,
                        "note": J.str(n, "note"),
                        "noteSur": J.str(n, "noteSur"),
                        "value20": gradeValue20(n),
                        "coefficient": J.str(n, "coefficient"),
                        "date": J.str(n, "date"),
                    ])
                }
            }
        }
        items.sort { J.str($0, "date") > J.str($1, "date") }
        var seen = Set<String>()
        // The annual grade list includes copies of the term entries.
        return items.filter { seen.insert(gradeKey($0) + "|" + J.str($0,"noteSur")).inserted }
    }

    private static func gradeKey(_ g: [String: Any]) -> String {
        "\(J.str(g, "subject"))|\(J.str(g, "title"))|\(J.str(g, "date"))|\(J.str(g, "note"))"
    }

    private static func gradeValue20(_ n: [String: Any]) -> String {
        let v = J.str(n, "note").replacingOccurrences(of: ",", with: ".")
        let s = (J.optStr(n, "noteSur") ?? "20").replacingOccurrences(of: ",", with: ".")
        guard let vn = Double(v), let sn = Double(s), sn > 0 else { return "" }
        return String(format: "%.1f/20", vn / sn * 20)
    }

    private static func isCancelled(_ c: [String: Any]) -> Bool {
        J.bool(c, "isAnnule") || J.str(c, "isAnnule") == "true"
    }

    private static func courseSubject(_ c: [String: Any]) -> String {
        let s = J.str(c, "matiereEnseignee")
        return s.isEmpty ? (J.str(c, "libelle").isEmpty ? "Cours" : J.str(c, "libelle")) : s
    }

    private static func hwTitle(_ d: [String: Any]) -> String {
        for key in ["titre", "intitule", "devoir", "contenu"] {
            let s = J.str(d, key)
            if !s.isEmpty { return s }
        }
        if let af = J.dict(d["aFaire"]), let s = J.optStr(af, "devoir") { return s }
        if let af = J.dict(d["aFaire"]), let s = J.optStr(af, "intitule") { return s }
        return ""
    }

    private static func hwSubject(_ d: [String: Any]) -> String {
        if let m = J.dict(d["matiere"]), let s = J.optStr(m, "libelle") ?? J.optStr(m, "nom") { return s }
        return J.str(d, "matiereEnseignement")
    }

    // MARK: - JSON helpers

    private static func isoDay(_ d: Date?) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private static func saveJSON(_ key: String, _ payload: [String: Any]) {
        var enriched = payload
        enriched["generated_at"] = ISO8601DateFormatter().string(from: Date())
        guard JSONSerialization.isValidJSONObject(enriched),
              let data = try? JSONSerialization.data(withJSONObject: enriched, options: [.prettyPrinted, .sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        ShortcutJSONStore.save(key, json)
    }
}
