import Foundation
import WidgetKit

/// Session state — mirrors `lib/auth.js`: JWT (1h) + one-time refresh token
/// (30 days, single-use rotating), renewed via `/api/auth/exchange` on the
/// main worker. Platform-neutral variant for macOS/watchOS (no web bridge).
@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var username: String?
    @Published private(set) var jwt: String?
    @Published private(set) var jwtExp: Date = .distantPast
    @Published private(set) var isAuthenticated = false
    @Published private(set) var role: String = "student"
    var isParent: Bool { role == "parent" }

    private(set) var oneTimeToken: String?

    init() { restore() }

    private func restore() {
        guard let user = Keychain.read("username"),
              Self.validUsername(user),
              let token = Keychain.read("oneTimeToken"),
              let expStr = Keychain.read("jwtExp"),
              let exp = Double(expStr) else { return }
        username = user
        oneTimeToken = token
        jwtExp = Date(timeIntervalSince1970: exp)
        jwt = Keychain.read("jwt")
        role = Self.roleFromJWT(jwt)
        isAuthenticated = true
    }

    var workerBase: URL? {
        username.map { Config.mainWorkerBase(username: $0) }
    }

    var isJWTValid: Bool {
        jwt != nil && jwtExp > Date().addingTimeInterval(30)
    }

    // MARK: - Login (authentication-client-worker)

    private static func validUsername(_ value: String) -> Bool {
        value.range(of: #"^[a-zA-Z0-9_-]{1,64}$"#, options: .regularExpression) != nil
    }

    func login(username: String, password: String) async throws {
        guard Self.validUsername(username) else { throw AuthError.invalidUsername }
        let url = Config.authWorkerBase(username: username).appendingPathComponent("api/login")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": username,
            "password": password,
            "appKey": Config.appLoginKey,
        ])

        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw AuthError.unavailable
        }
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let jwt = json["jwt"] as? String,
              let ott = json["oneTimeToken"] as? String else {
            throw AuthError.badCredentials
        }
        self.username = username
        self.jwt = jwt
        self.oneTimeToken = ott
        self.role = Self.roleFromJWT(jwt)
        persist(jwt: jwt, oneTimeToken: ott, username: username)
        isAuthenticated = true
    }

    // MARK: - Exchange / renewal

    /// POST /api/auth/exchange { username, oneTimeToken } → fresh JWT.
    private var renewal: Task<Bool, Never>?
    private var generation = UUID()

    @discardableResult
    func exchange() async -> Bool {
        if let renewal { return await renewal.value }
        let current = generation
        let task = Task { await self.rotateSession() }
        renewal = task
        let result = await task.value
        if current == generation { renewal = nil }
        return result
    }

    private func rotateSession() async -> Bool {
        guard let base = workerBase, let ott = oneTimeToken, let user = username else { return false }
        var req = URLRequest(url: base.appendingPathComponent("api/auth/exchange"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "username": user,
            "oneTimeToken": ott,
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["valid"] as? Bool == true,
              let newJWT = json["jwt"] as? String,
              let newOTT = json["oneTimeToken"] as? String else { return false }
        guard !Task.isCancelled, username == user, oneTimeToken == ott else { return false }
        jwt = newJWT
        oneTimeToken = newOTT
        persist(jwt: newJWT, oneTimeToken: newOTT, username: user)
        return true
    }

    func signOut() {
        generation = UUID()
        renewal?.cancel()
        renewal = nil
        // Cet appareil ne doit plus recevoir les alertes du compte quitté.
        if let base = workerBase, let bearer = jwt,
           let pushToken = UserDefaults.standard.string(forKey: "lumaris.pushDeviceToken") {
            var req = URLRequest(url: base.appendingPathComponent("api/devices"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["action": "unregister", "token": pushToken])
            Task { _ = try? await URLSession.shared.data(for: req) }
        }
        username = nil
        jwt = nil
        oneTimeToken = nil
        role = "student"
        isAuthenticated = false
        for key in ["jwt", "oneTimeToken", "username", "jwtExp"] {
            Keychain.delete(key)
        }
        WidgetSnapshotStore.clear()
        ShortcutJSONStore.clearAll()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func persist(jwt: String, oneTimeToken: String, username: String) {
        role = Self.roleFromJWT(jwt)
        var exp: TimeInterval = 3600
        let parts = jwt.split(separator: ".")
        if parts.count >= 2,
           let payload = Data(base64Encoded: padBase64(String(parts[1]))),
           let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
           let e = json["exp"] as? Double {
            exp = e - Date().timeIntervalSince1970
        }
        jwtExp = Date().addingTimeInterval(exp)
        Keychain.save("jwt", jwt)
        Keychain.save("oneTimeToken", oneTimeToken)
        Keychain.save("username", username)
        Keychain.save("jwtExp", String(jwtExp.timeIntervalSince1970))
    }

    private func padBase64(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return t
    }

    private static func roleFromJWT(_ token: String?) -> String {
        guard let token else { return "student" }
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return "student" }
        var value = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value.append("=") }
        guard let data = Data(base64Encoded: value),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let role = object["role"] as? String else { return "student" }
        return role == "parent" ? "parent" : "student"
    }

    enum AuthError: LocalizedError {
        case badCredentials, invalidUsername, unavailable
        var errorDescription: String? {
            switch self {
            case .badCredentials: "Identifiant ou mot de passe incorrect."
            case .invalidUsername: "Utilisez votre identifiant Lumaris sans espace ni adresse e-mail."
            case .unavailable: "Connexion au serveur impossible. Vérifiez le réseau puis réessayez."
            }
        }
    }
}
