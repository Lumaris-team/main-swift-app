import Foundation
import AppKit
import UserNotifications

/// Notifications de l’app macOS — même contrat que sur iOS : alerte pour
/// l’élève, push silencieux filtré localement pour les parents.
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

    /// Relie l’appareil au compte connecté. Sans risque si appelée plusieurs fois.
    @MainActor
    func bind(api: APIClient) {
        if api.auth.isParent && !ParentNotificationPreferences.anyEnabled {
            uploader = nil
            guard let token = storedToken else { return }
            Task {
                _ = try? await api.call("/api/devices", method: "POST",
                                        body: ["action": "unregister", "token": token])
            }
            return
        }
        uploader = { [weak api] token in
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            _ = try? await api?.call("/api/devices", method: "POST", body: [
                "action": "register",
                "platform": "macos",
                "token": token,
                "app_version": version ?? "",
                "device_name": Host.current().localizedName ?? "",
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
        NSApplication.shared.registerForRemoteNotifications()
    }

    /// Push silencieux (parents) : affiché seulement si le réglage local l’autorise.
    func handleRemote(_ userInfo: [String: Any]) async {
        guard let info = userInfo["lumaris"] as? [String: Any],
              let title = info["title"] as? String,
              let body = info["body"] as? String,
              let kind = info["kind"] as? String,
              ParentNotificationPreferences.allows(kind) else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let id = info["id"] as? String ?? UUID().uuidString
        guard DeliveredNotifications.claim(id) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["lumaris": ["id": id, "kind": kind]]
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

// MARK: - Foreground presentation

extension PushManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let request = notification.request
        let info = request.content.userInfo["lumaris"] as? [String: Any]
        if request.trigger is UNPushNotificationTrigger, let id = info?["id"] as? String,
           !DeliveredNotifications.claim(id) {
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound, .badge])
    }
}
