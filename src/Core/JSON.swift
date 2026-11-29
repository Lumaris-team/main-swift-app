import Foundation

/// JSON helpers — D1 rows arrive as `[String: Any]` with mixed types.
enum J {
    static func dict(_ any: Any?) -> [String: Any]? {
        any as? [String: Any]
    }

    static func array(_ any: Any?) -> [[String: Any]] {
        (any as? [[String: Any]]) ?? []
    }

    /// Row field accessors — D1 returns numbers as Int/Double/NSNumber and
    /// may send nulls or JSON-encoded strings for complex columns.
    static func str(_ row: [String: Any], _ key: String) -> String {
        guard let v = row[key], !(v is NSNull) else { return "" }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return "\(v)"
    }

    static func optStr(_ row: [String: Any], _ key: String) -> String? {
        let s = str(row, key)
        return s.isEmpty ? nil : s
    }

    static func int(_ row: [String: Any], _ key: String) -> Int {
        guard let v = row[key], !(v is NSNull) else { return 0 }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s) { return i }
        return 0
    }

    static func bool(_ row: [String: Any], _ key: String) -> Bool {
        guard let v = row[key], !(v is NSNull) else { return false }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return s == "1" || s.lowercased() == "true" }
        return false
    }

    /// Tolerant date parser: ISO strings, "YYYY-MM-DD", sqlite datetime.
    static func date(_ row: [String: Any], _ key: String) -> Date? {
        let s = str(row, key)
        guard !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s.hasSuffix("Z") ? s : s + "Z") { return d }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        day.timeZone = .current
        if let d = day.date(from: String(s.prefix(10))) { return d }
        let sqlite = DateFormatter()
        sqlite.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return sqlite.date(from: s)
    }


    /// Repeat rows (repeat_tasks / repeat_events) have no is_done column:
    /// done state is tracked per occurrence in done_dates, and next_date
    /// points at the nearest pending occurrence. A repeat row counts as done
    /// only when no occurrence remains.
    static func rowDone(_ row: [String: Any], _ table: String) -> Bool {
        table.contains("repeat") ? str(row, "next_date").isEmpty : bool(row, "is_done")
    }

    /// Display/sort date for a row: repeat rows surface their next pending
    /// occurrence rather than the (possibly old) remind_date anchor.
    static func rowDate(_ row: [String: Any], _ table: String) -> Date? {
        if table.contains("repeat"), let s = optStr(row, "next_date") {
            return date(["v": s], "v")
        }
        return date(row, "remind_date")
    }

    /// Local "YYYY-MM-DD" — sent with task toggles so the backend resolves
    /// recurring occurrences against the user's day, not UTC.
    static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    static func fmtDate(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.locale = Locale(identifier: "fr_FR")
        return f.string(from: d)
    }

    /// Estimated work time stored in minutes (may exceed 60).
    static func fmtDuration(_ minutes: Int) -> String {
        guard minutes > 0 else { return "" }
        let h = minutes / 60, m = minutes % 60
        if h > 0 && m > 0 { return "\(h)h\(String(format: "%02d", m))" }
        if h > 0 { return "\(h)h" }
        return "\(m) min"
    }

    static func fmtDateTime(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.locale = Locale(identifier: "fr_FR")
        return f.string(from: d)
    }
}
