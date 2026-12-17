import UIKit
import UserNotifications
import BackgroundTasks

/// UIApplicationDelegate adaptor — forwards APNs callbacks to PushManager
/// and registers the daily file/data sync background task.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = PushManager.shared
        // Sync BG 1h/7h — enregistrer avant la fin du lancement.
        LocalSync.register()
        LocalSync.schedule()
        // Refresh ED planifié — intervalle choisi dans Réglages.
        EDRefresh.register()
        EDRefresh.schedule()
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushManager.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushManager.shared.didFailToRegister(error: error)
    }
}
