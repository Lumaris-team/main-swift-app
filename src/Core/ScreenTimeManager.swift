// Absent de la v1 : voir « Réactiver Temps d'écran » dans docs/APP_STORE_SOUMISSION.md.
#if SCREEN_TIME
import Combine
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// Règle de blocage : masquer une sélection d'apps/catégories/sites tant
/// qu'il reste au moins `minTasks` tâches à faire (réglages → Temps d'écran).
struct ScreenTimeRule: Identifiable, Codable {
    var id = UUID()
    var selection: FamilyActivitySelection
    var minTasks: Int
    var enabled: Bool
    var label: String

    init(selection: FamilyActivitySelection = FamilyActivitySelection(),
         minTasks: Int = 3, enabled: Bool = true, label: String = "") {
        self.selection = selection
        self.minTasks = minTasks
        self.enabled = enabled
        self.label = label
    }
}

/// Temps d'écran — autorisation FamilyControls, boucliers ManagedSettings,
/// enregistrement des moniteurs DeviceActivity et consommation des hits
/// écrits par l'extension `LumarisDeviceActivity` dans l'App Group.
@MainActor
final class ScreenTimeManager: ObservableObject {
    static let shared = ScreenTimeManager()
    static let groupID = "group.fr.lumaris.shared"
    static let hitsFile = "screen_time_hits.json"

    struct Hit {
        let activity: String  // "lumaris.task.<table>.<task_id>"
        let date: String      // "YYYY-MM-DD" — jour de l'intervalle mesuré
    }

    @Published private(set) var authorized = false
    @Published var rules: [ScreenTimeRule] = [] { didSet { saveRules() } }
    @Published private(set) var lastError: String?

    /// `true` uniquement si le provisioning profile embarque l'entitlement
    /// Family Controls — réservé aux comptes Apple Developer payants. Sans
    /// lui (équipe personnelle gratuite) on ne touche jamais à
    /// AuthorizationCenter : la feature reste simplement inactive.
    static let familyControlsAvailable: Bool = {
        #if targetEnvironment(simulator)
        return false
        #else
        // Les versions App Store et TestFlight n’embarquent pas de profil :
        // Apple a déjà validé l’entitlement avant de distribuer l’app.
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else { return true }
        guard let raw = try? Data(contentsOf: url),
              let text = String(data: raw, encoding: .isoLatin1),
              let s = text.range(of: "<?xml"),
              let e = text.range(of: "</plist>", options: .backwards), e.lowerBound > s.lowerBound,
              let plistData = text[s.lowerBound..<e.upperBound].data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return false }
        return (entitlements["com.apple.developer.family-controls"] as? Bool) == true
        #endif
    }()

    private let shieldStore = ManagedSettingsStore()
    private let activityCenter = DeviceActivityCenter()
    private var monitored: [String: Int] = [:]  // activity name → minutes
    private var pendingCount = 0

    private init() {
        loadRules()
        refreshAuthorization()
    }

    // MARK: - Autorisation

    func refreshAuthorization() {
        guard Self.familyControlsAvailable else { authorized = false; return }
        let status = AuthorizationCenter.shared.authorizationStatus
        if #available(iOS 26.4, *) {
            authorized = status == .approved || status == .approvedWithDataAccess
        } else {
            authorized = status == .approved
        }
    }

    func requestAuthorization() async {
        guard Self.familyControlsAvailable else {
            lastError = "Le temps d'écran nécessite un compte Apple Developer payant."
            return
        }
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            lastError = error.localizedDescription
        }
        refreshAuthorization()
    }

    // MARK: - Règles persistées

    private static let rulesKey = "screenTime.rules.v1"

    private func loadRules() {
        guard let data = UserDefaults.standard.data(forKey: Self.rulesKey),
              let decoded = try? JSONDecoder().decode([ScreenTimeRule].self, from: data) else { return }
        rules = decoded
    }

    private func saveRules() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: Self.rulesKey)
        }
        applyShields()
    }

    /// Appelé par WorkspaceStore après chaque chargement : applique les
    /// boucliers en fonction du nombre de tâches restantes.
    func reevaluate(pendingCount: Int) {
        self.pendingCount = pendingCount
        applyShields()
    }

    private func applyShields() {
        guard Self.familyControlsAvailable else { return }
        var apps = Set<ApplicationToken>()
        var cats = Set<ActivityCategoryToken>()
        var domains = Set<WebDomainToken>()
        var active = false
        if authorized {
            for rule in rules where rule.enabled {
                guard pendingCount >= max(1, rule.minTasks) else { continue }
                let sel = rule.selection
                if sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty { continue }
                active = true
                apps.formUnion(sel.applicationTokens)
                cats.formUnion(sel.categoryTokens)
                domains.formUnion(sel.webDomainTokens)
            }
        }
        if active {
            shieldStore.shield.applications = apps.isEmpty ? nil : apps
            shieldStore.shield.applicationCategories = cats.isEmpty ? nil : .specific(cats)
            shieldStore.shield.webDomains = domains.isEmpty ? nil : domains
        } else {
            shieldStore.shield.applications = nil
            shieldStore.shield.applicationCategories = nil
            shieldStore.shield.webDomains = nil
        }
    }

    // MARK: - Moniteurs DeviceActivity (liens tâche ↔ apps/sites)

    /// (re)enregistre les moniteurs pour les tâches liées. `key` =
    /// "<table>.<task_id>" ; l'activité est nommée "lumaris.task.<key>".
    func syncTaskMonitoring(_ links: [(key: String, selection: FamilyActivitySelection, minutes: Int)]) {
        guard authorized else { return }
        var wanted: [String: (selection: FamilyActivitySelection, minutes: Int)] = [:]
        for link in links {
            let sel = link.selection
            guard !sel.applicationTokens.isEmpty || !sel.categoryTokens.isEmpty || !sel.webDomainTokens.isEmpty else { continue }
            wanted["lumaris.task.\(link.key)"] = (sel, max(1, link.minutes))
        }
        for name in monitored.keys where wanted[name] == nil {
            activityCenter.stopMonitoring([DeviceActivityName(name)])
        }
        for (name, link) in wanted {
            guard monitored[name] != link.minutes else { continue }
            // Intervalle journalier complet (00:00 → 23:59) qui se répète.
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: 0, minute: 0),
                intervalEnd: DateComponents(hour: 23, minute: 59),
                repeats: true
            )
            let event = DeviceActivityEvent(
                applications: link.selection.applicationTokens,
                categories: link.selection.categoryTokens,
                webDomains: link.selection.webDomainTokens,
                threshold: DateComponents(minute: link.minutes)
            )
            try? activityCenter.startMonitoring(
                DeviceActivityName(name),
                during: schedule,
                events: [DeviceActivityEvent.Name(name): event]
            )
        }
        monitored = wanted.mapValues { $0.minutes }
    }

    // MARK: - Hits (extension → App Group → app)

    func consumeHits() -> [Hit] {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.groupID) else { return [] }
        let url = dir.appendingPathComponent(Self.hitsFile)
        guard let data = try? Data(contentsOf: url),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        try? FileManager.default.removeItem(at: url)
        return arr.compactMap { d in
            guard let a = d["activity"] as? String, let day = d["date"] as? String else { return nil }
            return Hit(activity: a, date: day)
        }
    }

    // MARK: - Codec FamilyActivitySelection ↔ JSON (additional_data)

    static func selectionToJSON(_ sel: FamilyActivitySelection) -> Any? {
        guard let data = try? JSONEncoder().encode(sel),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return obj
    }

    static func selectionFromJSON(_ obj: Any?) -> FamilyActivitySelection? {
        guard let obj, JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }
}
#endif
