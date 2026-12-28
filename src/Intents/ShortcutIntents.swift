import AppIntents
import Foundation

// MARK: - Formats & filtres

/// Format de sortie proposé par chaque bloc : JSON brut complet ou texte
/// simplifié avec l'essentiel.
enum ShortcutFormat: String, AppEnum {
    case json, text
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Format")
    static var caseDisplayRepresentations: [ShortcutFormat: DisplayRepresentation] = [
        .json: "JSON complet",
        .text: "Texte simplifié",
    ]
}

/// Période des notes (clés brutes de la réponse averages / labels des items).
enum GradeTerm: String, AppEnum {
    case tous = "", t1 = "trimestre1", t2 = "trimestre2", t3 = "trimestre3",
         s1 = "semestre1", s2 = "semestre2",
         eb = "examen_blanc", annee = "annee"
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Période")
    static var caseDisplayRepresentations: [GradeTerm: DisplayRepresentation] = [
        .tous: "Toutes", .t1: "Trimestre 1", .t2: "Trimestre 2", .t3: "Trimestre 3",
        .s1: "Semestre 1", .s2: "Semestre 2",
        .eb: "Examen blanc", .annee: "Année",
    ]
    /// Libellé stocké dans les items de notes (T1, T2…).
    var gradeLabel: String? {
        switch self {
        case .tous: return nil
        case .t1: return "T1"; case .t2: return "T2"; case .t3: return "T3"
        case .s1: return "S1"; case .s2: return "S2"
        case .eb: return "EB"; case .annee: return "Année"
        }
    }
}

enum CourseWeek: String, AppEnum {
    case toutes = "", a = "A", b = "B"
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Semaine")
    static var caseDisplayRepresentations: [CourseWeek: DisplayRepresentation] = [
        .toutes: "Toutes", .a: "Semaine A", .b: "Semaine B",
    ]
}

enum CourseDay: String, AppEnum {
    case tous = "", lundi, mardi, mercredi, jeudi, vendredi, samedi, dimanche
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Jour")
    static var caseDisplayRepresentations: [CourseDay: DisplayRepresentation] = [
        .tous: "Tous", .lundi: "Lundi", .mardi: "Mardi", .mercredi: "Mercredi",
        .jeudi: "Jeudi", .vendredi: "Vendredi", .samedi: "Samedi", .dimanche: "Dimanche",
    ]
}

// MARK: - Moteur de rendu

/// Charge le payload synchronisé, applique les filtres demandés puis rend
/// soit le JSON complet, soit un texte simplifié.
private func renderShortcut(
    _ key: String,
    format: ShortcutFormat,
    term: GradeTerm = .tous,
    subject: String? = nil,
    week: CourseWeek = .toutes,
    day: CourseDay = .tous
) -> String {
    guard let raw = ShortcutJSONStore.load(key) else {
        return #"{"error":"Pas encore synchronisé — ouvrez Lumaris une fois pour générer les données."}"#
    }
    guard let data = raw.data(using: .utf8),
          var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return raw }

    obj = applyFilters(key, obj, term: term, subject: subject, week: week, day: day)

    if format == .text { return textOutput(key, obj) }

    guard let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
          let s = String(data: out, encoding: .utf8)
    else { return raw }
    return s
}

private func normSubject(_ s: String?) -> String? {
    guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty else { return nil }
    return s
}

private func applyFilters(
    _ key: String, _ obj: [String: Any],
    term: GradeTerm, subject: String?, week: CourseWeek, day: CourseDay
) -> [String: Any] {
    var out = obj
    let subj = normSubject(subject)
    switch key {
    case "newGrades", "allGrades":
        guard var arr = obj["grades"] as? [[String: Any]] else { break }
        if term != .tous, let label = term.gradeLabel {
            arr = arr.filter { J.str($0, "term") == label }
        }
        if let subj {
            arr = arr.filter { J.str($0, "subject").lowercased().contains(subj) }
        }
        out["grades"] = arr
        out["count"] = arr.count
    case "averages":
        if term != .tous {
            // Payload plat {trimestre1: 12.5, …} — on ne garde que la période
            // demandée (+ generated_at).
            var o: [String: Any] = [:]
            for (k, v) in obj where k == term.rawValue || k == "generated_at" { o[k] = v }
            out = o
        }
    case "cancelledCourses":
        guard var arr = obj["courses"] as? [[String: Any]] else { break }
        if week != .toutes { arr = arr.filter { !J.str($0, "date").isEmpty || J.str($0, "week") == week.rawValue } }
        if day != .tous { arr = arr.filter { J.str($0, "day") == day.rawValue } }
        out["courses"] = arr
        out["count"] = arr.count
    case "homeworksOpen":
        guard var arr = obj["items"] as? [[String: Any]], let subj else { break }
        arr = arr.filter {
            J.str($0, "subject").lowercased().contains(subj)
                || J.str($0, "title").lowercased().contains(subj)
        }
        out["items"] = arr
        out["count"] = arr.count
    case "tasksOpen":
        guard var arr = obj["tasks"] as? [[String: Any]], let subj else { break }
        arr = arr.filter {
            J.str($0, "subject").lowercased().contains(subj)
                || J.str($0, "title").lowercased().contains(subj)
        }
        out["tasks"] = arr
        out["count"] = arr.count
    default:
        break
    }
    return out
}

// MARK: - Rendu texte simplifié

private func textOutput(_ key: String, _ obj: [String: Any]) -> String {
    switch key {
    case "newGrades", "allGrades":
        let items = obj["grades"] as? [[String: Any]] ?? []
        var lines = ["\(items.count) note\(items.count > 1 ? "s" : "")"]
        for g in items {
            let parts = [J.str(g, "subject"), J.str(g, "value20"), J.str(g, "term"), J.str(g, "date")]
            let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty { lines.append(line) }
        }
        return lines.joined(separator: "\n")

    case "averages":
        let order = ["trimestre1", "trimestre2", "trimestre3", "semestre1", "semestre2", "examen_blanc", "annee"]
        let labels = ["trimestre1": "Trimestre 1", "trimestre2": "Trimestre 2",
                      "trimestre3": "Trimestre 3", "semestre1": "Semestre 1", "semestre2": "Semestre 2",
                      "examen_blanc": "Examen blanc", "annee": "Année"]
        var lines: [String] = []
        for k in order {
            guard let v = obj[k] as? Double, v > 0 else { continue }
            lines.append("\(labels[k] ?? k) : \(String(format: "%.2f", v))")
        }
        return lines.isEmpty ? "Aucune moyenne" : lines.joined(separator: "\n")

    case "cancelledCourses":
        let items = obj["courses"] as? [[String: Any]] ?? []
        var lines = ["\(items.count) cours annulé\(items.count > 1 ? "s" : "")"]
        for c in items {
            let date = J.str(c, "date")
            let day = date.isEmpty ? J.str(c, "day").capitalized : cancellationDateOutput(date)
            let week = J.str(c, "week")
            let subj = J.str(c, "subject")
            let start = J.str(c, "start"), end = J.str(c, "end")
            let hours = start.isEmpty && end.isEmpty ? "" : " \(start)–\(end)"
            var line = "\(day)\(week.isEmpty ? "" : " · \(week)") · \(subj)\(hours)"
            let room = J.str(c, "room")
            if !room.isEmpty { line += " · \(room)" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")

    case "todayCourses":
        let items = obj["courses"] as? [[String: Any]] ?? []
        let day = J.str(obj, "day").capitalized
        var lines = ["\(day) — \(items.count) cours"]
        for c in items {
            let subj = J.str(c, "subject")
            let hours = "\(J.str(c, "start"))–\(J.str(c, "end"))"
            var line = "\(subj) \(hours)"
            let extras = [J.str(c, "teacher"), J.str(c, "room")].filter { !$0.isEmpty }.joined(separator: " · ")
            if !extras.isEmpty { line += " · \(extras)" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")

    case "homeworksOpen":
        let items = obj["items"] as? [[String: Any]] ?? []
        var lines = ["\(items.count) devoir\(items.count > 1 ? "s" : "") à rendre"]
        for h in items {
            let parts = [J.str(h, "subject"), J.str(h, "title"), J.str(h, "date")]
            let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty { lines.append(line) }
        }
        return lines.joined(separator: "\n")

    case "tasksOpen":
        let items = obj["tasks"] as? [[String: Any]] ?? []
        var lines = ["\(items.count) tâche\(items.count > 1 ? "s" : "") restante\(items.count > 1 ? "s" : "")"]
        for t in items {
            let parts = [J.str(t, "title"), J.str(t, "subject"), J.str(t, "date")]
            let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty { lines.append(line) }
        }
        return lines.joined(separator: "\n")

    case "flashcards":
        let total = obj["total"] as? Int ?? 0
        let due = obj["due"] as? Int ?? 0
        let mature = obj["mature"] as? Int ?? 0
        let fresh = obj["fresh"] as? Int ?? 0
        return "\(total) cartes — \(due) dues aujourd'hui, \(fresh) nouvelles, \(mature) matures"

    case "nextTest":
        let title = J.str(obj, "title")
        let subject = J.str(obj, "subject")
        let date = J.str(obj, "date")
        let days = obj["days"] as? Int ?? -1
        guard !title.isEmpty else { return "Aucun test planifié" }
        var line = "Prochain test : \(title)"
        if !subject.isEmpty { line += " (\(subject))" }
        if !date.isEmpty { line += " — \(date)" }
        if days >= 0 { line += ", dans \(days) jour\(days > 1 ? "s" : "")" }
        return line

    default:
        return ""
    }
}

private func cancellationDateOutput(_ raw: String) -> String {
    guard let date = WidgetSnapshot.civilDay(raw) else { return raw }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "fr_FR")
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter.string(from: date)
}

// MARK: - Intents

struct NewGradesIntent: AppIntent {
    static var title: LocalizedStringResource = "Nouvelles notes"
    static var description = IntentDescription("Notes ÉcoleDirecte apparues depuis la dernière synchronisation.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Période", default: .tous) var term: GradeTerm
    @Parameter(title: "Matière") var subject: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("newGrades", format: format, term: term, subject: subject))
    }
}

struct AllGradesIntent: AppIntent {
    static var title: LocalizedStringResource = "Toutes les notes"
    static var description = IntentDescription("Toutes les notes ÉcoleDirecte, triées de la plus récente à la plus ancienne.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Période", default: .tous) var term: GradeTerm
    @Parameter(title: "Matière") var subject: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("allGrades", format: format, term: term, subject: subject))
    }
}

struct AveragesIntent: AppIntent {
    static var title: LocalizedStringResource = "Moyennes"
    static var description = IntentDescription("Moyennes par période (trimestres, semestres, année) ÉcoleDirecte.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Période", default: .tous) var term: GradeTerm

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("averages", format: format, term: term))
    }
}

struct CancelledCoursesIntent: AppIntent {
    static var title: LocalizedStringResource = "Cours annulés"
    static var description = IntentDescription("Les cours annulés des trois prochains mois.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Semaine", default: .toutes) var week: CourseWeek
    @Parameter(title: "Jour", default: .tous) var day: CourseDay

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("cancelledCourses", format: format, week: week, day: day))
    }
}

struct TodayCoursesIntent: AppIntent {
    static var title: LocalizedStringResource = "Cours du jour"
    static var description = IntentDescription("Les cours d'aujourd'hui (semaine A, hors annulés).")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("todayCourses", format: format))
    }
}

struct HomeworksOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "Devoirs à rendre"
    static var description = IntentDescription("Tous les devoirs ÉcoleDirecte non faits, triés par date.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Filtre") var filter: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("homeworksOpen", format: format, subject: filter))
    }
}

struct TasksOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "Tâches restantes"
    static var description = IntentDescription("Toutes les tâches et récurrentes non terminées, triées par échéance.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat
    @Parameter(title: "Filtre") var filter: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("tasksOpen", format: format, subject: filter))
    }
}

struct FlashcardsIntent: AppIntent {
    static var title: LocalizedStringResource = "Flashcards SM-2"
    static var description = IntentDescription("État de la répétition espacée : total, dues, matures et nouvelles cartes.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("flashcards", format: format))
    }
}

struct NextTestIntent: AppIntent {
    static var title: LocalizedStringResource = "Prochain test"
    static var description = IntentDescription("Le chapitre dont le prochain contrôle arrive le plus tôt.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Format", default: .json) var format: ShortcutFormat

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: renderShortcut("nextTest", format: format))
    }
}
