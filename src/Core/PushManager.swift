import Foundation
import UIKit
import UserNotifications

/// Notifications de l’app iOS.
///
/// - Élève : le serveur envoie une alerte selon les réglages du compte.
/// - Parent : le serveur envoie un push silencieux, filtré ici avec les
///   réglages locaux de l’appareil.
/// - Import ÉcoleDirecte fait par cet appareil : il affiche lui-même les
///   nouveautés, et le serveur ne lui renvoie pas l’alerte.
final class PushManager: NSObject {
    static let shared = PushManager()

    private static let tokenKey = "lumaris.pushDeviceToken"
    private var uploader: ((String) async -> Void)?

    private(set) var currentToken: String? {
        get { UserDefaults.standard.string(forKey: Self.tokenKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: Self.tokenKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.tokenKey) }
        }
    }

    /// Called by AppDelegate when APNs vends a device token.
    func didRegister(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        currentToken = hex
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
            guard let token = currentToken else { return }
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
                "platform": "ios",
                "token": token,
                "app_version": version ?? "",
                "device_name": UIDevice.current.name,
            ])
        }
        if let token = currentToken {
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

    // MARK: - Événements détectés par cet appareil

    @MainActor
    func deliverImportEvents(_ events: [[String: Any]], api: APIClient) async {
        guard !events.isEmpty else { return }
        let entry = (try? await api.workspacePrefs())?[NotificationPreferences.setting] as? [String: Any]
        let preferences = NotificationPreferences(value: entry?["value"] as? [String: Any] ?? [:])
        for event in events {
            guard let kind = event["kind"] as? String, preferences.allows(kind),
                  let id = event["id"] as? String,
                  let title = event["title"] as? String,
                  let body = event["body"] as? String else { continue }
            _ = await present(id: id, kind: kind, title: title, body: body)
        }
    }

    // MARK: - Push silencieux (parents)

    func handleRemote(_ userInfo: [AnyHashable: Any]) async -> Bool {
        guard let info = userInfo["lumaris"] as? [String: Any],
              let title = info["title"] as? String,
              let body = info["body"] as? String,
              let kind = info["kind"] as? String,
              ParentNotificationPreferences.allows(kind) else { return false }
        return await present(id: info["id"] as? String ?? UUID().uuidString,
                             kind: kind, title: title, body: body)
    }

    private func present(id: String, kind: String, title: String, body: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }
        guard DeliveredNotifications.claim(id) else { return false }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["lumaris": ["id": id, "kind": kind]]
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            return true
        } catch {
            NSLog("Local notification failed: %@", error.localizedDescription)
            return false
        }
    }
}

// MARK: - Présentation et ouverture

extension PushManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let request = notification.request
        let info = request.content.userInfo["lumaris"] as? [String: Any]
        // Une alerte distante déjà affichée par cet appareil reste muette.
        if request.trigger is UNPushNotificationTrigger, let id = info?["id"] as? String,
           !DeliveredNotifications.claim(id) {
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo["lumaris"] as? [String: Any]
        let destination: WidgetDestination?
        switch info?["kind"] as? String {
        case "marks": destination = .grades
        case "courses": destination = .planning
        case "homeworks": destination = .homework
        default: destination = nil
        }
        if let destination {
            Task { @MainActor in ShortcutRouter.shared.pending = destination }
        }
        completionHandler()
    }
}
