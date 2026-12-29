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

    /// Push silencieux : l'app vérifie ses réglages locaux avant d'afficher.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task {
            let shown = await PushManager.shared.handleRemote(userInfo)
            completionHandler(shown ? .newData : .noData)
        }
    }

    /// Actions rapides de l'icône d'accueil — le type encode la
    /// WidgetDestination (« …shortcut.tasks » → .tasks), routée comme
    /// un deep-link widget une fois SwiftUI prêt.
    func application(_ application: UIApplication,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     withCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        let key = shortcutItem.type.split(separator: ".").last.map(String.init) ?? ""
        if let dest = WidgetDestination(rawValue: key) {
            ShortcutRouter.shared.pending = dest
            completionHandler(true)
        } else {
            completionHandler(false)
        }
    }
}
