import Foundation
import WidgetKit

enum GradeDisplayFormatter {
    static func format(raw: String, scale rawScale: String?) -> String {
        let scoreText = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scoreText.isEmpty,
              let score = Double(scoreText.replacingOccurrences(of: ",", with: ".")) else { return scoreText }
        let providedScale = rawScale?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let scaleText = providedScale.isEmpty ? "20" : providedScale
        guard let scale = Double(scaleText.replacingOccurrences(of: ",", with: ".")), scale > 0 else {
            return numberText(score)
        }

        let source = "\(numberText(score))/\(numberText(scale))"
        let atMaximum = abs(score - scale) < 1e-9
        if atMaximum || abs(scale - 20) < 1e-9 { return source }

        let converted = score / scale * 20
        let rounded = (converted * 100).rounded() / 100
        let exact = abs(converted - rounded) < 1e-9
        return "\(source) · \(exact ? "=" : "≈") \(numberText(rounded, maximumFractionDigits: 2))/20"
    }

    private static func numberText(_ value: Double, maximumFractionDigits: Int = 8) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

/// Builds the widget snapshot AND the Shortcuts JSON payloads from live
/// workspace + ÉcoleDirecte data, then pushes everything to the App Group.
/// Called after `WorkspaceStore.loadAll()` — throttled so frequent mutations
/// don't hammer the ED API — and forced on app launch. Every section is
/// best-effort: a failure keeps the rest.
@MainActor
enum WidgetSync {
    private static var lastRun: Date = .distantPast
    private static let minInterval: TimeInterval = 300 // 5 min

    private static let gradeTerms = ["trimestre1", "trimestre2", "trimestre3", "semestre1", "semestre2", "examen_blanc", "annee"]
    private static let termLabels = ["trimestre1": "T1", "trimestre2": "T2", "trimestre3": "T3",
                                     "semestre1": "S1", "semestre2": "S2",
                                     "examen_blanc": "EB", "annee": "Année"]
    private static let dayNames = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let dayOrder = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    static func refresh(store: WorkspaceStore, force: Bool = false) async {
        guard store.api.isCurrentAccount else { return }
        if !force, Date().timeIntervalSince(lastRun) < minInterval { return }
        lastRun = Date()

        let prior = WidgetSnapshotStore.load()
        var snap = prior ?? WidgetSnapshot()
        if store.taskLoadError == nil { snap.updatedAt = Date() }
        guard store.taskLoadError == nil || !store.tables.isEmpty else { return }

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
        if store.taskLoadError == nil || prior?.tasks == nil {
            snap.tasksRemaining = open.count
            snap.tasksDueToday = today
            snap.taskItems = open.prefix(4).map {
                WidgetSnapshot.Item(title: $0.title,
                                    sub: $0.subject.isEmpty ? J.fmtDate($0.date) : "\($0.subject) · \(J.fmtDate($0.date))")
            }
            snap.tasksUpdated = Date()
            snap.tasks = open.map {
                WidgetSnapshot.Deadline(title: String($0.title.prefix(240)), subject: $0.subject,
                                        date: $0.date)
            }

            saveJSON("tasksOpen", [
                "count": open.count,
                "tasks": open.map {
                    ["title": $0.title, "date": isoDay($0.date), "subject": $0.subject]
                },
            ])
        }

        // --- Next chapter test ---
        let upcoming = store.chapters
            .compactMap { c -> (name: String, subject: String, date: Date)? in
                guard let d = J.date(c, "tests_date"), d >= cal.startOfDay(for: Date()) else { return nil }
                return (J.str(c, "lesson_name"), store.subjectName(J.int(c, "subject_id")), d)
            }
            .sorted { $0.date < $1.date }
        snap.exams = upcoming.map {
            WidgetSnapshot.Deadline(title: String($0.name.prefix(240)), subject: $0.subject, date: $0.date)
        }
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

        // --- Flashcards SM-2 ---
        if let status = try? await store.api.learning("review-status"), store.api.isCurrentAccount {
            snap.cardsDue = J.int(status, "due")
            snap.cardsTotal = J.int(status, "total")
            snap.cardsUpdated = Date()
            saveJSON("flashcards", [
                "total": snap.cardsTotal, "due": snap.cardsDue,
                "mature": J.int(status, "mature"), "fresh": J.int(status, "fresh"),
            ])
        }

        // --- ÉcoleDirecte (best effort — may be slow or need QCM) ---
        guard store.api.isCurrentAccount else { return }
        await refreshED(store: store, snap: &snap)
        guard store.api.isCurrentAccount else { return }

        WidgetSnapshotStore.save(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - ÉcoleDirecte: snapshot fields + JSON payloads

    private static func refreshED(store: WorkspaceStore, snap: inout WidgetSnapshot) async {
        async let gradesResp = try? store.api.ed("grades", headers: ["filter": "true"])
        async let averagesResp = try? store.api.ed("averages")
        async let hwResp = try? store.api.ed("homeworks", headers: ["filter": "true"])
        async let ttResp = try? store.api.ed("timetable", headers: ["filter": "true"])
        let (grades, averages, homeworks, timetable) = await (gradesResp, averagesResp, hwResp, ttResp)
        guard store.api.isCurrentAccount else { return }

        // ----- Grades -----
        var gradeItems: [[String: Any]] = []
        if let g = grades, !J.bool(g, "qcm_required") {
            gradeItems = flattenGrades(g)
            snap.gradesUpdated = Date()
            snap.marks = gradeItems.map {
                WidgetSnapshot.Mark(subject: J.str($0, "subject"), title: J.str($0, "title"),
                                    value: J.str($0, "value20"), date: J.str($0, "date"),
                                    term: J.str($0, "term"), rawValue: J.str($0, "note"),
                                    scale: J.str($0, "noteSur"), coefficient: J.str($0, "coefficient"),
                                    isNonSignificant: J.bool($0, "significatif"),
                                    classAverage: J.str($0, "moyenne"), classMin: J.str($0, "min"),
                                    classMax: J.str($0, "max"), enteredAt: J.str($0, "dateSaisie"),
                                    comment: J.str($0, "commentaire"), source: J.str($0, "source"))
            }
            snap.lastGradeTitle = ""
            snap.lastGradeSubject = ""
            snap.lastGradeValue = ""
            snap.lastGradeDate = ""
            // Latest grade → widget
            if let latest = gradeItems.first {
                snap.lastGradeTitle = J.str(latest, "title")
                snap.lastGradeSubject = J.str(latest, "subject")
                snap.lastGradeValue = J.str(latest, "value20")
                snap.lastGradeDate = J.str(latest, "date")
            }
            // "New grades" = keys absent from the previous sync's seen set.
            let keys = Set(gradeItems.map { gradeKey($0) })
            if let seen = ShortcutJSONStore.seenGradeKeys() {
                let fresh = gradeItems.filter { !seen.contains(gradeKey($0)) }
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
        if let a = averages, !J.bool(a, "qcm_required") {
            snap.average = nil
            snap.averageLabel = ""
            for (key, term) in a {
                guard let t = J.dict(term), let avg = t["moyenne_generale"] as? Double, avg.isFinite, avg >= 0 else { continue }
                avgPayload[key] = (avg * 100).rounded() / 100
            }
            // Widget: current school period first, then year, then latest term.
            let preferred = [J.optStr(grades ?? [:], "currentPeriod"), "annee",
                             "trimestre3", "semestre2", "trimestre2", "semestre1",
                             "trimestre1", "examen_blanc"].compactMap { $0 }
            if let term = preferred.first(where: { avgPayload[$0] != nil }),
               let average = avgPayload[term] as? Double {
                snap.average = average
                snap.averageLabel = term == "annee" ? "Moyenne année" : "Moyenne " + (termLabels[term] ?? term)
            }
            snap.averages = avgPayload.compactMapValues { $0 as? Double }
            saveJSON("averages", avgPayload)
        }

        // ----- Homeworks -----
        var hwItems: [[String: Any]] = []
        if let h = homeworks, !J.bool(h, "qcm_required"), let byDate = J.dict(h["data"]) {
            snap.homeworkUpdated = Date()
            for (date, listAny) in byDate {
                for d in J.array(listAny) {
                    let done = J.bool(d, "fait") || J.bool(d, "effectue")
                        || J.bool(J.dict(d["aFaire"]) ?? [:], "fait")
                    hwItems.append([
                        "date": date,
                        "title": hwTitle(d),
                        "subject": hwSubject(d),
                        "content": hwContent(d),
                        "kind": hwKind(d),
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
            snap.homework = openHw.map {
                WidgetSnapshot.Deadline(title: String(J.str($0, "title").prefix(240)),
                                        subject: String(J.str($0, "subject").prefix(120)),
                                        date: WidgetSnapshot.civilDay(J.str($0, "date")),
                                        content: String(J.str($0, "content").prefix(1800)),
                                        kind: String(J.str($0, "kind").prefix(80)))
            }
            saveJSON("homeworksOpen", [
                "count": openHw.count,
                "items": openHw,
            ])
        }

        // ----- Timetable: cancelled courses + today -----
        if let t = timetable, !J.bool(t, "qcm_required") {
            let calendar = Calendar.current
            let today = Date()
            let mondayOffset = (calendar.component(.weekday, from: today) + 5) % 7
            let monday = calendar.date(byAdding: .day, value: -mondayOffset,
                                       to: calendar.startOfDay(for: today)) ?? calendar.startOfDay(for: today)
            var courses: [WidgetSnapshot.Course] = []
            for (weekIndex, weekKey) in ["semaineA", "semaineB"].enumerated() {
                guard let week = J.dict(t[weekKey]) else { continue }
                for (dayIndex, dayName) in dayOrder.enumerated() {
                    guard let date = calendar.date(byAdding: .day, value: weekIndex * 7 + dayIndex, to: monday) else { continue }
                    for row in J.array(week[dayName]) {
                        guard let start = WidgetSnapshot.lessonTime(J.optStr(row, "horaireDebut") ?? J.str(row, "start"), on: date),
                              let end = WidgetSnapshot.lessonTime(J.optStr(row, "horaireFin") ?? J.str(row, "end"), on: date), end > start else { continue }
                        courses.append(.init(subject: courseSubject(row), room: J.str(row, "salle"),
                                             start: start, end: end, cancelled: isCancelled(row)))
                    }
                }
            }
            var cancelled: [[String: Any]] = []
            if let future = t["cancelledNext3Months"] as? [[String: Any]] {
                cancelled = future.map { c -> [String: Any] in
                    let dateKey = J.str(c, "date")
                    let weekday: String
                    if let day = WidgetSnapshot.civilDay(dateKey) {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "fr_FR")
                        formatter.dateFormat = "EEEE"
                        weekday = formatter.string(from: day)
                    } else { weekday = "" }
                    return [
                        "date": dateKey,
                        "day": weekday,
                        "subject": J.str(c, "subject").isEmpty ? "Cours" : J.str(c, "subject"),
                        "start": J.str(c, "horaireDebut"), "end": J.str(c, "horaireFin"),
                        "room": J.str(c, "salle"),
                    ]
                }
                for row in future {
                    let dateKey = J.str(row, "date")
                    guard let date = WidgetSnapshot.civilDay(dateKey),
                          let start = WidgetSnapshot.lessonTime(J.str(row, "horaireDebut"), on: date),
                          let end = WidgetSnapshot.lessonTime(J.str(row, "horaireFin"), on: date), end > start else { continue }
                    let subject = J.str(row, "subject").isEmpty ? "Cours" : J.str(row, "subject")
                    if !courses.contains(where: { $0.start == start && $0.subject == subject }) {
                        courses.append(.init(subject: subject, room: J.str(row, "salle"), start: start, end: end, cancelled: true))
                    }
                }
            } else {
                for (weekKey, weekLabel) in [("semaineA", "A"), ("semaineB", "B")] {
                    guard let week = J.dict(t[weekKey]) else { continue }
                    for day in dayOrder {
                        for c in J.array(week[day]) where isCancelled(c) {
                            cancelled.append([
                                "week": weekLabel, "day": day,
                                "subject": courseSubject(c),
                                "start": J.str(c, "horaireDebut"), "end": J.str(c, "horaireFin"),
                                "room": J.str(c, "salle"),
                            ])
                        }
                    }
                }
            }
            cancelled.sort {
                let left = J.str($0, "date") + " " + J.str($0, "start")
                let right = J.str($1, "date") + " " + J.str($1, "start")
                return left.localizedStandardCompare(right) == .orderedAscending
            }
            courses.sort { $0.start < $1.start }
            snap.courses = courses
            snap.scheduleUpdated = today
            snap.scheduleUntil = calendar.date(byAdding: .day, value: t["semaineB"] == nil ? 7 : 14, to: monday)
            saveJSON("cancelledCourses", ["count": cancelled.count, "courses": cancelled])

            // Today's courses (current week, not cancelled)
            let todayName = dayNames[Calendar.current.component(.weekday, from: Date())]
            let currentOffset = calendar.dateComponents([.day], from: monday,
                                                        to: calendar.startOfDay(for: today)).day ?? -1
            let currentWeekKey = (0..<7).contains(currentOffset) ? "semaineA"
                : (7..<14).contains(currentOffset) ? "semaineB" : ""
            let todayCourses = J.array(J.dict(t[currentWeekKey])?[todayName])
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
        return items
    }

    private static func gradeKey(_ g: [String: Any]) -> String {
        "\(J.str(g, "subject"))|\(J.str(g, "title"))|\(J.str(g, "date"))|\(J.str(g, "note"))"
    }

    private static func gradeValue20(_ n: [String: Any]) -> String {
        GradeDisplayFormatter.format(raw: J.str(n, "note"), scale: J.optStr(n, "noteSur"))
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
        if let af = J.dict(d["aFaire"]) {
            if let m = J.dict(af["matiere"]), let s = J.optStr(m, "libelle") ?? J.optStr(m, "nom") { return s }
            if let s = J.optStr(af, "matiereEnseignee") ?? J.optStr(af, "matiereEnseignement") ?? J.optStr(af, "matiere") { return s }
        }
        return J.optStr(d, "matiereEnseignee") ?? J.optStr(d, "matiereEnseignement") ?? J.optStr(d, "subject") ?? J.str(d, "matiere")
    }

    private static func hwContent(_ d: [String: Any]) -> String {
        let nested = J.dict(d["aFaire"]) ?? [:]
        let session = J.dict(nested["contenuDeSeance"]) ?? J.dict(d["contenuDeSeance"]) ?? [:]
        let raw = J.optStr(nested, "contenu") ?? J.optStr(session, "contenu")
            ?? J.optStr(d, "contenu") ?? J.optStr(d, "content") ?? ""
        return cleanHomework(raw)
    }

    private static func hwKind(_ d: [String: Any]) -> String {
        for key in ["typeDevoir", "type", "nature"] {
            let value = J.str(d, key)
            if !value.isEmpty { return value }
        }
        return ""
    }

    private static func cleanHomework(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 8, !value.contains(where: \.isWhitespace),
           value.range(of: #"^[A-Za-z0-9+/_=-]+$"#, options: .regularExpression) != nil {
            let normalized = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let padded = normalized + String(repeating: "=", count: (4 - normalized.count % 4) % 4)
            if let bytes = Data(base64Encoded: padded), let decoded = String(data: bytes, encoding: .utf8) { value = decoded }
        }
        value = value.replacingOccurrences(of: #"(?i)<\s*br\s*/?\s*>|</\s*(p|div|li)\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        for (entity, replacement) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            value = value.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        return value.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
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
