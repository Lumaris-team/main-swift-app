import WatchKit
import UserNotifications

/// WKApplicationDelegate adaptor — forwards APNs callbacks to PushManager.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = PushManager.shared
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        PushManager.shared.didRegister(deviceToken: deviceToken)
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: Error) {
        PushManager.shared.didFailToRegister(error: error)
    }
}
