import Foundation
import UIKit
import UserNotifications

/// Remote-notification bridge for the iOS app.
///
/// AppDelegate forwards the APNs device token here; the token is persisted
/// and uploaded to `/api/devices` once an authenticated APIClient is bound
/// (from WorkspaceTabs). The hourly cron then pushes new-grade alerts to it.
final class PushManager: NSObject {
    static let shared = PushManager()

    private static let tokenKey = "lumaris.pushDeviceToken"
    private var uploader: ((String) async -> Void)?

    private var storedToken: String? {
        get { UserDefaults.standard.string(forKey: Self.tokenKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: Self.tokenKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.tokenKey) }
        }
    }

    /// Called by AppDelegate when APNs vends a device token.
    func didRegister(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        storedToken = hex
        if let uploader {
            Task { await uploader(hex) }
        }
    }

    func didFailToRegister(error: Error) {
        NSLog("APNs registration failed: %@", error.localizedDescription)
    }

    /// Binds the backend uploader and (re)registers for remote notifications.
    /// Idempotent — safe to call on every authenticated appearance.
    @MainActor
    func bind(api: APIClient) {
        uploader = { [weak api] token in
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            _ = try? await api?.call("/api/devices", method: "POST", body: [
                "action": "register",
                "platform": "ios",
                "token": token,
                "app_version": version ?? "",
                "device_name": UIDevice.current.name,
            ])
        }
        if let token = storedToken {
            Task { await uploader?(token) }
        }
        Task { await requestAuthorizationAndRegister() }
    }

    @MainActor
    private func requestAuthorizationAndRegister() async {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        UIApplication.shared.registerForRemoteNotifications()
    }
}

// MARK: - Foreground presentation

extension PushManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }
}
