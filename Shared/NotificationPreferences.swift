import Foundation

/// Choix de l’élève, enregistrés sur le compte (settings.workspace_prefs) et
/// donc communs au site et à toutes ses apps.
struct NotificationPreferences: Equatable {
    static let setting = "notifications.push"

    var enabled = true
    var marks = true
    var courses = true
    var homeworks = true

    init() {}

    init(value: [String: Any]) {
        enabled = Self.flag(value["enabled"])
        marks = Self.flag(value["marks"])
        courses = Self.flag(value["courses"])
        homeworks = Self.flag(value["homeworks"])
    }

    private static func flag(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? true
    }

    var value: [String: Any] {
        ["enabled": enabled, "marks": marks, "courses": courses, "homeworks": homeworks]
    }

    func allows(_ kind: String) -> Bool {
        guard enabled else { return false }
        switch kind {
        case "marks": return marks
        case "courses": return courses
        case "homeworks": return homeworks
        default: return true
        }
    }
}

/// Choix des parents : gardés uniquement sur cet appareil, jamais envoyés.
enum ParentNotificationPreferences {
    static let marksKey = "lumaris.parent.notify.marks"
    static let coursesKey = "lumaris.parent.notify.courses"

    static var anyEnabled: Bool {
        UserDefaults.standard.bool(forKey: marksKey) || UserDefaults.standard.bool(forKey: coursesKey)
    }

    static func allows(_ kind: String) -> Bool {
        switch kind {
        case "marks": return UserDefaults.standard.bool(forKey: marksKey)
        case "courses": return UserDefaults.standard.bool(forKey: coursesKey)
        default: return false
        }
    }
}

/// Mémoire locale des événements déjà affichés sur cet appareil.
enum DeliveredNotifications {
    private static let key = "lumaris.deliveredNotificationIDs"
    private static let lock = NSLock()

    /// Vrai la première fois qu’un événement est présenté, faux ensuite.
    static func claim(_ id: String) -> Bool {
        guard !id.isEmpty else { return true }
        lock.lock()
        defer { lock.unlock() }
        var ids = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !ids.contains(id) else { return false }
        ids.append(id)
        UserDefaults.standard.set(Array(ids.suffix(100)), forKey: key)
        return true
    }
}
