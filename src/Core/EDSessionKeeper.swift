import Foundation

extension Notification.Name {
    /// Login ED silencieux réussi — les vues concernées rechargent leurs données.
    static let edSessionRefreshed = Notification.Name("edSessionRefreshed")
    /// Login ED silencieux échoué — la reconnexion manuelle peut être proposée.
    static let edAutoLoginFailed = Notification.Name("edAutoLoginFailed")
}

/// Déclenche le login ÉcoleDirecte de fond selon la préférence des réglages.
/// Ne tourne que si des identifiants sont enregistrés dans le Keychain
/// (consentement donné lors d'une reconnexion manuelle) — jamais de saisie,
/// jamais de QCM interactif : seule une réponse 2FA déjà mémorisée passe,
/// sinon le flow échoue et la reconnexion manuelle reste nécessaire.
@MainActor
final class EDSessionKeeper {
    static let shared = EDSessionKeeper()
    private init() {}

    static let enabledKey = "ed_auto_login"
    /// Au lancement : un essai max toutes les 30 min — ED n'aime pas le
    /// hammering et un échec réseau ne doit pas boucler à chaque ouverture.
    private static let launchThrottle: TimeInterval = 30 * 60
    /// Session froide détectée : la session est morte, un login frais est
    /// justifié — mais on garde 60 s de garde contre les polls rapprochés.
    private static let coldThrottle: TimeInterval = 60

    /// Vrai pendant qu'un login silencieux tourne — une vue qui reçoit une
    /// session froide doit alors ATTENDRE le résultat (notifications
    /// .edSessionRefreshed / .edAutoLoginFailed) au lieu d'ouvrir la sheet
    /// manuelle pendant que l'essai est encore en cours.
    var isRunning: Bool { running }

    private var running = false
    private var lastAttempt: Date?

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    /// Vrai quand l'utilisateur a accepté l'enregistrement des identifiants
    /// ED lors d'une reconnexion — c'est le consentement implicite pour le
    /// login automatique.
    var credentialsSaved: Bool {
        guard let u = Keychain.read("ed_username"),
              let p = Keychain.read("ed_password") else { return false }
        return !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !p.isEmpty
    }

    private func canAttempt(minInterval: TimeInterval) -> Bool {
        guard enabled, credentialsSaved, !running else { return false }
        if let last = lastAttempt, Date().timeIntervalSince(last) < minInterval { return false }
        return true
    }

    /// Au lancement de l'app — throttlé à 30 min.
    func maybeLogin(api: APIClient) {
        guard canAttempt(minInterval: Self.launchThrottle) else { return }
        launch(api: api)
    }

    /// Session froide détectée (`ed_session_cold`) — réessaie quasi sans
    /// throttle : la session est morte, un login frais est justifié.
    /// Retourne true si le login silencieux a été lancé — dans ce cas la
    /// sheet de reconnexion ne doit PAS s'ouvrir (sauf échec → notification).
    @discardableResult
    func attemptSilent(api: APIClient) -> Bool {
        guard canAttempt(minInterval: Self.coldThrottle) else { return false }
        launch(api: api)
        return true
    }

    private func launch(api: APIClient) {
        running = true
        lastAttempt = Date()
        let model = EDReconnectModel(api: api)
        model.onDone = { [weak self, weak model] in
            guard let self else { return }
            self.running = false
            if model?.phase == .done {
                NotificationCenter.default.post(name: .edSessionRefreshed, object: nil)
            } else {
                NotificationCenter.default.post(name: .edAutoLoginFailed, object: nil)
            }
        }
        model.startSilent()
    }
}
