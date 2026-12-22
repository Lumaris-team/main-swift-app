import Foundation
import BackgroundTasks

/// Rafraîchissement ED planifié — BGAppRefreshTask à l'intervalle choisi
/// dans Réglages → ÉcoleDirecte. iOS décide du moment exact du passage
/// (le earliestBeginDate est un minimum, pas une garantie). À chaque
/// passage :
///   1. GET /api/ed/session → chaleur de session côté worker.
///   2. Froide + identifiants enregistrés → login silencieux complet
///      (EDSessionKeeper) qui poste session/full → EDsync côté worker.
///   3. Chaude → tire timetable/homeworks/grades (live ou miroir D1)
///      puis loadAll() pour le miroir local, les widgets et le calendrier.
@MainActor
enum EDRefresh {
    static let bgTaskId = "com.danielersen.lumaris.edrefresh"
    static let intervalKey = "ed_refresh_interval_hours"

    struct Option: Identifiable {
        let hours: Double
        let label: String
        var id: Double { hours }
    }

    /// Intervalles proposés — heures ; 0 = désactivé.
    static let options: [Option] = [
        Option(hours: 0,  label: "Désactivée"),
        Option(hours: 1,  label: "Toutes les heures"),
        Option(hours: 3,  label: "Toutes les 3 heures"),
        Option(hours: 6,  label: "Toutes les 6 heures"),
        Option(hours: 12, label: "Toutes les 12 heures"),
        Option(hours: 24, label: "Une fois par jour"),
    ]
    static let defaultHours: Double = 6

    static var intervalHours: Double {
        get { (UserDefaults.standard.object(forKey: intervalKey) as? Double) ?? defaultHours }
        set { UserDefaults.standard.set(newValue, forKey: intervalKey) }
    }

    /// Secondes avant le prochain passage ; nil = désactivé.
    static var refreshInterval: TimeInterval? {
        let h = intervalHours
        return h > 0 ? h * 3600 : nil
    }

    // MARK: - Scheduling

    /// Enregistre le handler BG — à appeler une fois au lancement.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskId, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            var expired = false
            refresh.expirationHandler = {
                Task { @MainActor in expired = true }
            }
            Task { @MainActor in
                await performRefresh()
                refresh.setTaskCompleted(success: !expired)
                schedule()
            }
        }
    }

    /// Reprogramme le prochain passage selon la préférence — une seule
    /// requête pendante à la fois (l'ancienne est remplacée, ou annulée
    /// quand la fréquence est sur « Désactivée »).
    static func schedule() {
        let identifier = bgTaskId
        let delay = refreshInterval
        BGTaskScheduler.shared.getPendingTaskRequests { requests in
            for r in requests where r.identifier == identifier {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: r.identifier)
            }
            guard let interval = delay else { return }
            let request = BGAppRefreshTaskRequest(identifier: identifier)
            request.earliestBeginDate = Date().addingTimeInterval(interval)
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    // MARK: - Refresh

    /// Passage BG : sonde la session ED, relogin silencieux si froide,
    /// tire les endpoints ED puis recharge le miroir local complet.
    static func performRefresh() async {
        let auth = AuthManager()
        guard auth.isAuthenticated else { return }
        let api = APIClient(auth: auth)

        var warm = (try? await api.ed("session")).map { J.bool($0, "warm") } ?? false
        if !warm {
            warm = await EDSessionKeeper.shared.attemptSilentAwait(api: api)
            if warm {
                warm = (try? await api.ed("session")).map { J.bool($0, "warm") } ?? false
            }
        }
        guard warm else { return }

        // Endpoints ED : le worker ressert le live ou le miroir D1 frais —
        // et réveille son cache pour les prochaines ouvertures de l'app.
        _ = try? await api.ed("timetable", headers: ["filter": "true"])
        _ = try? await api.ed("homeworks", headers: ["filter": "true"])
        _ = try? await api.ed("grades", headers: ["filter": "true"])

        // Miroir local + widgets + calendrier — loadAll déclenche déjà
        // WidgetSync, CalendarSync et le dump complet des tables D1.
        let store = WorkspaceStore(api: api)
        await store.loadAll()
    }
}
