import Foundation

/// Réveil planifié dans l'emploi du temps — persisté localement
/// (les alarmes sont propres à l'appareil) et reflété dans le
/// calendrier « Lumaris » avec une alarme EventKit.
struct WakeUp: Codable, Identifiable, Equatable {
    var id = UUID()
    var label: String = "Réveil"
    var time: String = "07:00"          // "HH:MM"
    var mode: String = "everyDay"       // everyDay|weekdays|weekend|courseDays|holidays|custom|once
    var days: [Int] = []                // custom — weekdays JS (0=dim…6=sam)
    var date: String? = nil             // once — "yyyy-MM-dd"
    var skipHolidays = false            // ignorer les jours fériés FR
    var enabled = true
}

@MainActor
final class WakeUpManager: ObservableObject {
    static let shared = WakeUpManager()
    @Published var wakeUps: [WakeUp] = [] { didSet { save() } }

    private static let storageKey = "wakeUps.v1"

    private init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([WakeUp].self, from: data) else { return }
        wakeUps = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(wakeUps) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: - Occurrence

    /// Weekday JS (0=dim…6=sam) d'une date.
    static func jsWeekday(_ day: Date, cal: Calendar = .current) -> Int {
        let wd = cal.component(.weekday, from: day) // 1 = dimanche
        return wd == 1 ? 0 : wd - 1
    }

    /// Le réveil sonne-t-il ce jour-là ? `courseDays` = weekdays JS ayant
    /// au moins un cours ED (union semaines A/B), résolu par le builder.
    static func occurs(_ w: WakeUp, on day: Date, courseDays: Set<Int>,
                       cal: Calendar = .current) -> Bool {
        let js = jsWeekday(day, cal: cal)
        switch w.mode {
        case "once":
            guard let d = w.date else { return false }
            return TimetableView.dayKey(day) == d
        case "weekdays":
            guard (1...5).contains(js) else { return false }
        case "weekend":
            guard js == 0 || js == 6 else { return false }
        case "courseDays":
            guard courseDays.contains(js) else { return false }
        case "holidays":
            guard TimetableView.isFrenchHoliday(day, cal: cal) else { return false }
            return true   // mode « fériés » = uniquement les fériés
        case "custom":
            guard w.days.contains(js) else { return false }
        default: break  // everyDay
        }
        if w.skipHolidays, TimetableView.isFrenchHoliday(day, cal: cal) { return false }
        return true
    }

    /// "HH:MM" → (hour, minute).
    static func parseTime(_ s: String) -> (Int, Int)? {
        let parts = s.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }

    static func modeLabel(_ mode: String) -> String {
        switch mode {
        case "weekdays": return "Semaine (lun–ven)"
        case "weekend": return "Week-end"
        case "courseDays": return "Jours de cours"
        case "holidays": return "Jours fériés"
        case "custom": return "Jours précis"
        case "once": return "Date précise"
        default: return "Tous les jours"
        }
    }
}
