import Foundation
import BackgroundTasks

/// Background data refresh. The File Provider enumerates directories on
/// demand, so the app never crawls a user's entire account or writes listings.
@MainActor
enum LocalSync {
    static let bgTaskId = "com.danielersen.lumaris.bgrefresh"
    private static let hours = [1, 7]

    // MARK: - Scheduling

    /// Enregistre le handler BG — à appeler une fois au lancement.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskId, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            var expired = false
            refresh.expirationHandler = {
                Task { @MainActor in expired = true }
            }
            Task { @MainActor in
                await performFullSync()
                refresh.setTaskCompleted(success: !expired)
                schedule()
            }
        }
    }

    /// Prochain créneau 1h ou 7h (heure locale) — iOS peut retarder.
    static func schedule() {
        let now = Date()
        var best: Date?
        for hour in hours {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour; comps.minute = 0; comps.second = 0
            guard var candidate = Calendar.current.date(from: comps) else { continue }
            if candidate <= now { candidate = Calendar.current.date(byAdding: .day, value: 1, to: candidate) ?? candidate }
            if best == nil || candidate < best! { best = candidate }
        }
        guard let target = best else { return }
        let request = BGAppRefreshTaskRequest(identifier: bgTaskId)
        request.earliestBeginDate = target
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Actualise les données et le rattachement de Fichiers en arrière-plan.
    static func performFullSync() async {
        let auth = AuthManager()
        guard auth.isAuthenticated else { return }
        let api = APIClient(auth: auth)
        let store = WorkspaceStore(api: api)
        await store.loadAll()
        await FilesLocation.connect(api)
    }
}
