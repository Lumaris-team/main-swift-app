import Foundation

/// Snapshot of workspace data shared with the widget extension through the
/// App Group. The app refreshes it on launch and after data loads; widgets
/// only read it (they cannot renew the single-use session token themselves).
struct WidgetSnapshot: Codable {
    struct Item: Codable {
        var title: String
        var sub: String
    }

    var updatedAt: Date = .distantPast

    // Tasks
    var tasksRemaining: Int = 0
    var tasksDueToday: Int = 0
    var taskItems: [Item] = []

    // Flashcards (SM-2)
    var cardsDue: Int = 0
    var cardsTotal: Int = 0

    // Next chapter test
    var nextTestTitle: String = ""
    var nextTestSubject: String = ""
    var nextTestDate: String = ""
    var nextTestDays: Int = -1

    // ÉcoleDirecte homeworks
    var homeworkOpen: Int = 0
    var homeworkItems: [Item] = []

    // ÉcoleDirecte grades
    var lastGradeTitle: String = ""
    var lastGradeSubject: String = ""
    var lastGradeValue: String = ""
    var lastGradeDate: String = ""
    var average: Double?
    var averageLabel: String = ""
    // Optional for compatibility with the first snapshot format and the
    // other platforms. Nil means "not loaded", [] means a verified empty list.
    struct Deadline: Codable, Equatable, Identifiable {
        var title: String
        var subject: String
        var date: Date?
        var content: String? = nil
        var kind: String? = nil
        var id: String { "\(title)|\(subject)|\(date?.timeIntervalSince1970 ?? 0)|\(kind ?? "")|\(content ?? "")" }
    }
    struct Mark: Codable, Equatable, Identifiable {
        var subject: String
        var title: String
        var value: String
        var date: String
        var term: String? = nil
        var rawValue: String? = nil
        var scale: String? = nil
        var coefficient: String? = nil
        var isNonSignificant: Bool? = nil
        var classAverage: String? = nil
        var classMin: String? = nil
        var classMax: String? = nil
        var enteredAt: String? = nil
        var comment: String? = nil
        var source: String? = nil
        var id: String { [subject, title, date, term ?? "", rawValue ?? "", scale ?? "", coefficient ?? ""].joined(separator: "|") }
    }
    struct Course: Codable, Equatable {
        var subject: String
        var room: String
        var start: Date
        var end: Date
        var cancelled = false
    }
    var tasks: [Deadline]?
    var homework: [Deadline]?
    var exams: [Deadline]?
    var courses: [Course]?
    var scheduleUntil: Date?
    var marks: [Mark]?
    var newMarks: [Mark]?
    var newMarksDate: Date?
    var averages: [String: Double]?
    var cardsUpdated: Date?
    var tasksUpdated: Date?
    var scheduleUpdated: Date?
    var gradesUpdated: Date?
    var homeworkUpdated: Date?
    // macOS Pomodoro widget state; nil keeps older snapshots compatible.
    var pomodoroIsActive: Bool? = nil
    var pomodoroIsBreak: Bool? = nil
    var pomodoroStart: Date? = nil
    var pomodoroEnd: Date? = nil
    var pomodoroRemaining: Double? = nil

    func classes(on day: Date, calendar: Calendar = .current) -> [Course] {
        (courses ?? []).filter { !$0.cancelled && calendar.isDate($0.start, inSameDayAs: day) }
    }

    func upcoming(at date: Date) -> Course? {
        courses?.first { !$0.cancelled && $0.end > date }
    }

    func deadlines(_ items: [Deadline]?, on day: Date, calendar: Calendar = .current) -> [Deadline] {
        (items ?? []).filter { item in
            guard let date = item.date else { return false }
            return calendar.isDate(date, inSameDayAs: day)
        }
    }

    func nextExam(at date: Date, calendar: Calendar = .current) -> Deadline? {
        let start = calendar.startOfDay(for: date)
        return exams?.first { ($0.date ?? .distantPast) >= start }
    }

    func entryDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.startOfDay(for: now)
        let days = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
        let limit = days.last ?? now
        let edges = (courses ?? []).flatMap { [$0.start, $0.end] }.filter { $0 > now && $0 < limit }
        return Set([now] + days + edges).sorted()
    }

    // ED supplies both civil times and full date-times. Keep explicit
    // dates so cached lessons never drift into a different school week.
    static func lessonTime(_ raw: String, on day: Date, calendar: Calendar = .current) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("T") {
            if let instant = try? Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains(".")).parse(text) {
                return instant
            }
        }
        let parts = text.split(whereSeparator: { $0 == "T" || $0 == " " })
        var base = day
        if let first = parts.first, first.contains("-") {
            guard let explicit = civilDay(String(first), calendar: calendar) else { return nil }
            base = explicit
        }
        guard let clock = parts.last else { return nil }
        let hm = clock.split(separator: ":")
        guard hm.count >= 2, let h = Int(hm[0]), let m = Int(hm[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return calendar.date(bySettingHour: h, minute: m, second: 0, of: base)
    }

    static func civilDay(_ raw: String, calendar: Calendar = .current) -> Date? {
        let values = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard values.count == 3 else { return nil }
        let parts = DateComponents(year: values[0], month: values[1], day: values[2])
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
    }

}

enum WidgetSnapshotStore {
    static let suiteName = "group.com.danielersen.lumaris"
    static let dataKey = "widget_snapshot_v1"

    static let defaults: UserDefaults? = UserDefaults(suiteName: suiteName)

    static func save(_ snapshot: WidgetSnapshot) {
        guard let defaults,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: dataKey)
    }

    static func load() -> WidgetSnapshot? {
        guard let defaults, let data = defaults.data(forKey: dataKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func clear() {
        defaults?.removeObject(forKey: dataKey)
    }
}
