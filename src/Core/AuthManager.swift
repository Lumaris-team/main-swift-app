import Foundation
import WidgetKit

/// Session state — mirrors `lib/auth.js`: JWT (1h) + one-time refresh token
/// (30 days, single-use rotating), renewed via `/api/auth/exchange` on the
/// main worker.
@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var username: String?
    @Published private(set) var jwt: String?
    @Published private(set) var jwtExp: Date = .distantPast
    @Published private(set) var isAuthenticated = false
    /// Role carried by the verified JWT. Parent sessions are intentionally
    /// routed to a read-only workspace with no settings/account controls.
    @Published private(set) var role: String = "student"

    var isParent: Bool { role == "parent" }

    /// Readable for the web-workspace seed script; the page owns renewals.
    private(set) var oneTimeToken: String?

    /// Per-login marker stored in web storage: tells the seed script whether
    /// it already injected this session's tokens (avoids clobbering the
    /// page's self-renewed credentials on reload).
    private(set) var seedId: String?

    /// Persistent « rester connecté » session (30 days, sliding). Unlike the
    /// single-use one-time token — shared with the web session and rotated
    /// by whichever side renews first — this sessionId mints fresh JWT+OTT
    /// pairs independently, so the app and the browser stop invalidating
    /// each other's tokens.
    private(set) var sessionId: String?

    init() {
        // Whatever side renews last writes both stores: the web view mirrors
        // Keychain so neither holder of the single-use token goes stale.
        SessionBridge.shared.onSession = { [weak self] jwt, ott, user, exp in
            self?.persistFromBridge(jwt: jwt, oneTimeToken: ott, username: user, exp: exp)
        }
        restore()
    }

    private func restore() {
        guard let user = Keychain.read("username"),
              Self.validUsername(user) else { return }
        let token = Keychain.read("oneTimeToken")
        let sid = Keychain.read("sessionId")
        // Une session persistante (sessionId, 30 j) suffit à restaurer :
        // elle peut re-minter JWT+OTT via session-resolve. Exiger l'OTT
        // déconnectait l'utilisateur si cette clé manquait (rotation,
        // ancienne version, pépin Keychain) alors que la session était
        // encore valide — typiquement visible « après mise à jour ».
        guard token != nil || sid != nil else { return }
        if let expStr = Keychain.read("jwtExp"), let exp = Double(expStr) {
            jwtExp = Date(timeIntervalSince1970: exp)
        }
        username = user
        oneTimeToken = token
        seedId = Keychain.read("seedId")
        sessionId = sid
        jwt = Keychain.read("jwt")
        role = Self.roleFromJWT(jwt)
        // JWT may be expired — APIClient will renew lazily on first call.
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
        self.seedId = UUID().uuidString
        persist(jwt: jwt, oneTimeToken: ott, username: username)
        await ensurePersistentSession() // sessionId → renouvellements indépendants
        isAuthenticated = true
    }

    // MARK: - Exchange / renewal

    /// Issue d'un renouvellement :
    /// - .renewed     : nouveau JWT + OTT en poche ;
    /// - .rejected    : le serveur a définitivement refusé (jeton/session
    ///   mort — reason token_invalid / session_expired) → déconnexion juste ;
    /// - .unreachable : panne réseau ou worker — la session est probablement
    ///   encore bonne, on la CONSERVE et on réessaie au prochain appel.
    enum RenewResult { case renewed, rejected, unreachable }

    /// POST /api/auth/exchange { username, oneTimeToken } → fresh JWT.
    /// La session persistante (session-resolve) est tentée en premier :
    /// elle ne dépend pas de l'OTT, donc un renouvellement web ou un
    /// changement d'IP ne peut plus déconnecter l'app.
    private var renewal: Task<RenewResult, Never>?
    private var generation = UUID()

    @discardableResult
    func exchange() async -> RenewResult {
        if let renewal { return await renewal.value }
        let current = generation
        let task = Task { await self.rotateSession() }
        renewal = task
        let result = await task.value
        if current == generation { renewal = nil }
        return result
    }

    private func rotateSession() async -> RenewResult {
        guard let base = workerBase, let user = username else { return .unreachable }
        if let sid = sessionId {
            let r = await resolvePersistentSession(base: base, sessionId: sid)
            if r == .renewed { return .renewed }
            if r == .unreachable { return .unreachable }
            // .rejected → sessionId déjà oublié, on retombe sur l'OTT ;

        }
        guard let ott = oneTimeToken else { return .unreachable }
        var req = URLRequest(url: base.appendingPathComponent("api/auth/exchange"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "username": user,
            "oneTimeToken": ott,
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return .unreachable }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              json?["valid"] as? Bool == true,
              let newJWT = json?["jwt"] as? String,
              let newOTT = json?["oneTimeToken"] as? String else {
            // reason=token_invalid → le serveur a statué : session morte.
            // Tout le reste (panne worker, 500, JSON inattendu) → on garde
            // la session et on réessaiera — jamais de déconnexion sur une
            // simple panne réseau.
            return J.str(json ?? [:], "reason") == "token_invalid" ? .rejected : .unreachable
        }
        guard !Task.isCancelled, user == username, ott == oneTimeToken else { return .unreachable }
        jwt = newJWT
        oneTimeToken = newOTT
        persist(jwt: newJWT, oneTimeToken: newOTT, username: user)
        // Premier échange réussi sans sessionId (compte existant) → on en
        // crée une pour que les prochains renouvellements soient robustes.
        await ensurePersistentSession()
        return .renewed
    }

    // MARK: - Persistent session (« rester connecté »)

    /// POST /api/auth/remember { username, oneTimeToken } → { sessionId }.
    /// Le one-time token prouve que les identifiants viennent d'être
    /// vérifiés ; il n'est pas consommé par ce endpoint.
    private func ensurePersistentSession() async {
        guard sessionId == nil,
              let base = workerBase,
              let ott = oneTimeToken,
              let user = username else { return }
        var req = URLRequest(url: base.appendingPathComponent("api/auth/remember"))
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
              let sid = json["sessionId"] as? String, !sid.isEmpty else { return }
        guard !Task.isCancelled, username == user, oneTimeToken == ott else { return }
        sessionId = sid
        Keychain.save("sessionId", sid)
    }

    /// POST /api/auth/session-resolve { sessionId } → fresh JWT + rotated OTT.
    /// Fenêtre glissante de 30 jours — indépendante du flux OTT classique.
    /// Le sessionId n'est effacé QUE sur refus définitif (reason
    /// session_expired) : une panne réseau ne doit jamais déconnecter.
    private func resolvePersistentSession(base: URL, sessionId sid: String) async -> RenewResult {
        var req = URLRequest(url: base.appendingPathComponent("api/auth/session-resolve"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["sessionId": sid])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            return .unreachable
        }
        guard !Task.isCancelled, self.sessionId == sid else { return .unreachable }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard json?["valid"] as? Bool == true,
              let newJWT = json?["jwt"] as? String,
              let newOTT = json?["oneTimeToken"] as? String,
              let user = json?["username"] as? String ?? username, user == username else {
            if J.str(json ?? [:], "reason") == "session_expired" {
                // Session révoquée/expirée → on l'oublie et on retombe sur l'OTT.
                self.sessionId = nil
                Keychain.delete("sessionId")
                return .rejected
            }
            return .unreachable
        }
        jwt = newJWT
        oneTimeToken = newOTT
        self.username = user
        persist(jwt: newJWT, oneTimeToken: newOTT, username: user)
        return .renewed
    }

    func signOut() {
        generation = UUID()
        renewal?.cancel()
        renewal = nil
        // Révoque la session persistante côté worker (best-effort) —
        // capturée avant l'effacement car workerBase dépend de username.
        let base = workerBase
        let sid = sessionId
        // Cet appareil ne doit plus recevoir les alertes du compte quitté.
        if let base, let bearer = jwt,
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
        seedId = nil
        sessionId = nil
        isAuthenticated = false
        if let sid, let base {
            var req = URLRequest(url: base.appendingPathComponent("api/auth/session-revoke"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["sessionId": sid])
            Task { _ = try? await URLSession.shared.data(for: req) }
        }
        for key in ["jwt", "oneTimeToken", "username", "jwtExp", "seedId", "sessionId"] {
            Keychain.delete(key)
        }
        // The web workspace keeps its own copy of the session — wipe it too.
        Task { await SessionBridge.shared.clear() }
        FilesLocation.disconnect()
        WidgetSnapshotStore.clear()
        Task { await LiveActivityManager.endAll() }
        ShortcutJSONStore.clearAll()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func persist(jwt: String, oneTimeToken: String, username: String) {
        role = Self.roleFromJWT(jwt)
        // JWT exp claim → renewal time (1h lifetime set by the auth worker).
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
        if let seedId { Keychain.save("seedId", seedId) }
        // Mirror into the web workspace so the page's renewal uses the
        // freshest one-time token (single-use — stores must not diverge).
        Task {
            await SessionBridge.shared.storeSession(
                jwt: jwt, oneTimeToken: oneTimeToken, username: username, exp: jwtExp
            )
        }
    }

    /// Called by SessionBridge when the web view reports a newer session —
    /// keeps Keychain in sync without writing back to the page.
    func persistFromBridge(jwt: String, oneTimeToken: String, username: String, exp: Date) {
        guard self.username == username, isAuthenticated else { return }
        self.jwt = jwt
        self.oneTimeToken = oneTimeToken
        self.username = username
        self.role = Self.roleFromJWT(jwt)
        jwtExp = exp
        Keychain.save("jwt", jwt)
        Keychain.save("oneTimeToken", oneTimeToken)
        Keychain.save("username", username)
        Keychain.save("jwtExp", String(exp.timeIntervalSince1970))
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
