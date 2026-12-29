import Foundation
import WidgetKit

/// Snapshot of workspace data shared with the widget extension through the
/// App Group. The app refreshes it on launch and after data loads; widgets
/// only read it (they cannot renew the single-use session token themselves).
struct WidgetSnapshot: Codable {
    struct Item: Codable {
        var title: String
        var sub: String
    }

    var updatedAt: Date = .distantPast
    // Optional keeps snapshots encoded by older app versions decodable.
    var widgetAppearance: WidgetAppearance?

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

    /// Parses the date formats used by ÉcoleDirecte (`yyyy-MM-dd`,
    /// `dd/MM/yyyy`, and ISO date-times) without silently accepting invalid
    /// calendar days.
    static func gradeDate(_ raw: String, calendar: Calendar = .current) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if value.contains("T"),
           let instant = try? Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains(".")).parse(value) {
            return instant
        }
        if let date = civilDay(value, calendar: calendar) { return date }

        let datePart = String(value.prefix(10))
        let parts = datePart.split(whereSeparator: { $0 == "/" || $0 == "-" || $0 == "." })
            .compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let day: Int
        let month: Int
        var year: Int
        if datePart.contains("/") || datePart.contains(".") {
            (day, month, year) = (parts[0], parts[1], parts[2])
        } else {
            (year, month, day) = (parts[0], parts[1], parts[2])
        }
        if year >= 0 && year < 100 { year += year < 70 ? 2000 : 1900 }
        let components = DateComponents(year: year, month: month, day: day)
        guard year >= 1900, components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    /// Most recent first. Missing dates stay after known dates; the other
    /// grade date is used only to keep rows with the same/missing primary date
    /// in a predictable order.
    static func sortedMarks(_ marks: [Mark], byEntryDate: Bool,
                            calendar: Calendar = .current) -> [Mark] {
        marks.sorted { left, right in
            let leftPrimary = gradeDate(byEntryDate ? (left.enteredAt ?? "") : left.date, calendar: calendar)
            let rightPrimary = gradeDate(byEntryDate ? (right.enteredAt ?? "") : right.date, calendar: calendar)
            if leftPrimary != rightPrimary {
                if let leftPrimary, let rightPrimary { return leftPrimary > rightPrimary }
                return leftPrimary != nil
            }
            let leftSecondary = gradeDate(byEntryDate ? left.date : (left.enteredAt ?? ""), calendar: calendar)
            let rightSecondary = gradeDate(byEntryDate ? right.date : (right.enteredAt ?? ""), calendar: calendar)
            if leftSecondary != rightSecondary {
                if let leftSecondary, let rightSecondary { return leftSecondary > rightSecondary }
                return leftSecondary != nil
            }
            let subjectOrder = left.subject.localizedCaseInsensitiveCompare(right.subject)
            if subjectOrder != .orderedSame { return subjectOrder == .orderedAscending }
            let titleOrder = left.title.localizedCaseInsensitiveCompare(right.title)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return left.id.localizedStandardCompare(right.id) == .orderedAscending
        }
    }

    /// Converts the HTML fragments returned by ÉcoleDirecte into readable
    /// Markdown while retaining paragraphs, lists, and inline emphasis.
    /// The output remains plain text when it is later consumed by older views.
    static func cleanHomeworkContent(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if !text.hasPrefix("<"), let decoded = decodeHomeworkBase64(text) { text = decoded }

        text = text.replacingOccurrences(
            of: #"(?is)<span\b[^>]*font-weight\s*:\s*(?:bold|[6-9]00)[^>]*>(.*?)</span\s*>"#,
            with: "**$1**", options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"(?is)<span\b[^>]*font-style\s*:\s*italic[^>]*>(.*?)</span\s*>"#,
            with: "*$1*", options: .regularExpression)
        let replacements: [(String, String)] = [
            (#"(?i)<\s*br\s*/?\s*>"#, "\n"),
            (#"(?i)<\s*(strong|b)(?:\s+[^>]*)?>"#, "**"),
            (#"(?i)</\s*(strong|b)\s*>"#, "**"),
            (#"(?i)<\s*(em|i)(?:\s+[^>]*)?>"#, "*"),
            (#"(?i)</\s*(em|i)\s*>"#, "*"),
            (#"(?i)<\s*h[1-6](?:\s+[^>]*)?>"#, "## "),
            (#"(?i)</\s*h[1-6]\s*>"#, "\n\n"),
            (#"(?i)<\s*li(?:\s+[^>]*)?>"#, "\n- "),
            (#"(?i)</\s*li\s*>"#, "\n"),
            (#"(?i)</\s*(p|div|ul|ol|blockquote)\s*>"#, "\n\n"),
            (#"(?i)<\s*hr\s*/?\s*>"#, "\n---\n"),
            (#"(?i)<[^>]*>"#, ""),
        ]
        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&ensp;", " "), ("&emsp;", " "),
            ("&ndash;", "–"), ("&mdash;", "—"), ("&bull;", "•"),
            ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&rdquo;", "”"), ("&ldquo;", "“"),
            ("&eacute;", "é"), ("&egrave;", "è"), ("&ecirc;", "ê"), ("&agrave;", "à"),
            ("&ccedil;", "ç"), ("&ocirc;", "ô"), ("&ugrave;", "ù"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"),
        ]
        for (entity, value) in entities {
            text = text.replacingOccurrences(of: entity, with: value, options: .caseInsensitive)
        }
        text = decodeHomeworkNumericEntities(text)

        var lines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                if !lines.isEmpty && lines.last != "" { lines.append("") }
            } else {
                lines.append(line)
            }
        }
        while lines.last == "" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    private static func decodeHomeworkBase64(_ raw: String) -> String? {
        if raw.contains(where: { $0.isWhitespace }) { return nil }
        let normalized = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard normalized.count >= 8,
              normalized.range(of: #"^[A-Za-z0-9+/]*={0,2}$"#, options: .regularExpression) != nil,
              normalized.count % 4 != 1 else { return nil }
        let padded = normalized + String(repeating: "=", count: (4 - normalized.count % 4) % 4)
        guard let data = Data(base64Encoded: padded) else { return nil }
        let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        guard let decoded,
              !decoded.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) && ![9, 10, 13].contains($0.value)
              }) else { return nil }
        return decoded
    }

    private static func decodeHomeworkNumericEntities(_ raw: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"&#(x[0-9a-f]+|[0-9]+);"#, options: [.caseInsensitive]) else { return raw }
        let source = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return raw }
        var result = ""
        var cursor = 0
        for match in matches {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let code = source.substring(with: match.range(at: 1))
            let scalarValue = code.lowercased().hasPrefix("x")
                ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            if let scalarValue, let scalar = Unicode.Scalar(scalarValue) {
                result.append(String(scalar))
            } else {
                result += source.substring(with: match.range)
            }
            cursor = NSMaxRange(match.range)
        }
        result += source.substring(from: cursor)
        return result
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

    func teachingMinutes(on day: Date, calendar: Calendar = .current) -> Int {
        classes(on: day, calendar: calendar).reduce(0) { total, course in
            let seconds = course.end.timeIntervalSince(course.start)
            guard seconds > 0 else { return total }
            return total + Int((seconds / 60).rounded())
        }
    }

    func teachingDurationLabel(on day: Date, calendar: Calendar = .current) -> String {
        let minutes = teachingMinutes(on: day, calendar: calendar)
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(minutes) min" }
        return remainder == 0 ? "\(hours) h" : "\(hours) h \(remainder)"
    }

    func upcoming(at date: Date) -> Course? {
        courses?.first { !$0.cancelled && $0.end > date }
    }

    func upcomingWithinTwoHours(at date: Date) -> Course? {
        let cutoff = date.addingTimeInterval(2 * 60 * 60)
        return courses?.first { !$0.cancelled && $0.end > date && $0.start <= cutoff }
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

    func entryDates(from now: Date, includeNextCourseVisibilityChanges: Bool = false,
                    calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.startOfDay(for: now)
        let days = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
        let limit = days.last ?? now
        let edges = (courses ?? []).flatMap { [$0.start, $0.end] }.filter { $0 > now && $0 < limit }
        let visibilityChanges = includeNextCourseVisibilityChanges
            ? (courses ?? []).filter { !$0.cancelled }.map { $0.start.addingTimeInterval(-2 * 60 * 60) }.filter { $0 > now && $0 < limit }
            : []
        return Set([now] + days + edges + visibilityChanges).sorted()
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

    static func updateAppearance(_ appearance: WidgetAppearance) {
        var snapshot = load() ?? WidgetSnapshot()
        snapshot.widgetAppearance = appearance
        save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func load() -> WidgetSnapshot? {
        guard let defaults, let data = defaults.data(forKey: dataKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func clear() {
        defaults?.removeObject(forKey: dataKey)
    }
}
