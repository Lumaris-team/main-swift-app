import SwiftUI
import WidgetKit

// Preserve the installed WidgetKit identities. Only the two information-dense
// layouts opt into large, and every accessory has its own composition.
enum Tile: String, CaseIterable {
    case today = "TodayWidget", tasks = "TasksWidget", grades = "GradesWidget"
    case cards = "FlashcardsWidget", homework = "HomeworkWidget", exam = "NextTestWidget"
    case schedule = "ScheduleWidget", course = "NextCourseWidget", cancelled = "CancelledWidget"
    case newGrades = "NewGradesWidget", averages = "AveragesWidget", overdue = "OverdueWidget"
    case dashboard = "DashboardWidget", tomorrow = "TomorrowWidget", week = "WeekWidget"
    case shortcuts = "WorkspaceShortcutsWidget"

    private var info: (String, String, String, WidgetDestination) {
        switch self {
        case .today: ("Aujourd’hui", "sun.max.fill", "Ton prochain cours, tes tâches du jour et tes révisions.", .home)
        case .tasks: ("Tâches", "checklist", "Les prochaines échéances, dans l’ordre.", .tasks)
        case .homework: ("Devoirs", "pencil.and.list.clipboard", "Les devoirs ÉcoleDirecte encore à faire.", .homework)
        case .overdue: ("En retard", "clock.badge.exclamationmark", "La plus ancienne tâche à rattraper.", .tasks)
        case .cards: ("Révisions", "rectangle.stack.fill", "Les flashcards à revoir parmi tes cartes.", .review)
        case .exam: ("Prochain contrôle", "graduationcap.fill", "Le chapitre à réviser et les jours restants.", .exams)
        case .schedule: ("Planning", "calendar", "Les cours restants, leurs horaires et leurs salles.", .planning)
        case .course: ("Prochain cours", "book.closed.fill", "La matière, la salle et le temps avant le cours ou sa fin.", .planning)
        case .cancelled: ("Cours annulés", "calendar.badge.minus", "Les annulations à venir sur ton planning.", .planning)
        case .grades: ("Résultats", "chart.line.uptrend.xyaxis", "Ta moyenne et tes dernières notes.", .grades)
        case .newGrades: ("Nouvelles notes", "sparkles", "Les résultats reçus aujourd’hui.", .grades)
        case .averages: ("Moyennes", "chart.bar.fill", "Compare tes moyennes par période.", .grades)
        case .dashboard: ("Tableau de bord", "square.grid.2x2.fill", "Ta journée, tes priorités et ton prochain contrôle.", .home)
        case .tomorrow: ("Demain", "sunrise.fill", "Les horaires, le nombre de cours et leur durée totale demain.", .tomorrow)
        case .week: ("Ma semaine", "calendar.day.timeline.left", "Repère les jours chargés et les contrôles des sept prochains jours.", .planning)
        case .shortcuts: ("Accès rapide", "bolt.fill", "Ajoute une tâche ou ouvre tes révisions, ton planning ou l’assistant.", .home)
        }
    }
    var title: String { info.0 }
    var symbol: String { info.1 }
    var summary: String { info.2 }
    func destination(_ entry: SnapshotEntry) -> WidgetDestination {
        if self == .course, let start = entry.snapshot?.upcoming(at: entry.date)?.start,
           Calendar.current.isDate(start, inSameDayAs: entry.date.addingDays(1)) { return .tomorrow }
        return info.3
    }
    var families: [WidgetFamily] {
        switch self {
        case .course: [.systemSmall, .accessoryRectangular, .accessoryInline]
        case .cards: [.systemSmall, .accessoryCircular, .accessoryRectangular]
        case .tasks: [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular]
        case .exam: [.systemSmall, .accessoryRectangular, .accessoryInline]
        case .overdue, .cancelled, .newGrades: [.systemSmall]
        case .homework: [.systemSmall, .systemMedium]
        case .dashboard: [.systemLarge]
        case .schedule: [.systemMedium, .systemLarge]
        case .tomorrow: [.systemSmall, .systemMedium]
        default: [.systemMedium]
        }
    }
}

extension Date {
    func addingDays(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: self) ?? self }
    var clock: String {
        let c = Calendar.current.dateComponents([.hour,.minute], from: self)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    var shortDay: String {
        formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.abbreviated).day().month(.abbreviated))
    }
    func dayLabel(since date: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(self, inSameDayAs: date) { return "Aujourd’hui" }
        if cal.isDate(self, inSameDayAs: date.addingDays(1)) { return "Demain" }
        return shortDay
    }
}

extension SnapshotEntry {
    static func example(now: Date = .now) -> Self {
        var s = WidgetSnapshot()
        s.updatedAt = now
        s.gradesUpdated = now
        s.homeworkUpdated = now
        s.cardsUpdated = now
        s.scheduleUpdated = now
        s.scheduleUntil = now.addingDays(7)
        s.tasks = [
            .init(title: "Terminer le croquis", subject: "Géographie", date: now.addingDays(-1)),
            .init(title: "Relire Antigone", subject: "Français", date: now),
            .init(title: "Exercices 15 à 18", subject: "Maths", date: now),
            .init(title: "Préparer l’oral", subject: "Anglais", date: now.addingDays(1)),
            .init(title: "Fiche de lecture", subject: "Français", date: now.addingDays(3)),
            .init(title: "Schéma de la cellule", subject: "SVT", date: now.addingDays(3)),
            .init(title: "Revoir le vocabulaire", subject: "Anglais", date: now.addingDays(3)),
            .init(title: "Exposé", subject: "Histoire", date: now.addingDays(5))
        ]
        s.homework = Array((s.tasks ?? []).dropFirst().prefix(3))
        s.exams = [.init(title: "Fonctions affines",subject: "Mathématiques", date: now.addingDays(2))]
        s.cardsTotal = 42
        s.cardsDue = 12
        s.average = 15.6
        s.averageLabel = "Moyenne année"
        s.averages = ["trimestre1":14.2,"trimestre2":16.4,"annee":15.6]
        s.marks = [.init(subject: "Physique", title: "Optique", value: "17/20", date: ""),
                   .init(subject: "Anglais", title: "Oral", value: "16,5/20", date: ""),
                   .init(subject: "Histoire", title: "L’Europe", value: "14/20", date: "")]
        s.newMarks = Array((s.marks ?? []).prefix(2))
        s.newMarksDate = now
        let first = Calendar.current.date(bySettingHour: 8, minute: 15, second: 0, of: now.addingDays(1))!
        let start = now.addingTimeInterval(-15*60)
        let subjects = ["Mathématiques", "Histoire", "Anglais", "Physique", "Français", "Musique"]
        s.courses = subjects.enumerated().map { index, name in
            let time = start.addingTimeInterval(Double(index * 3600))
            return .init(subject: name, room: ["B 204","A 12","C 03","Labo 2","C 14","A 07"][index],
                         start: time, end: time.addingTimeInterval(3300), cancelled: index == 3)
        }
        s.courses?.append(.init(subject: "Français",room: "C 14",start: first,end: first.addingTimeInterval(3300)))
        return .init(date: now,snapshot: s)
    }
}
