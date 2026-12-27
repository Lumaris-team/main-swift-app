import Foundation
import Combine

extension Notification.Name {
    /// Login ED silencieux réussi — les vues concernées rechargent leurs données.
    static let edSessionRefreshed = Notification.Name("edSessionRefreshed")
    /// Login ED silencieux échoué — la reconnexion manuelle peut être proposée.
    static let edAutoLoginFailed = Notification.Name("edAutoLoginFailed")
    /// Login silencieux suspendu sur le QCM 2FA : identifiants validés,
    /// il ne reste que la question — RootView présente la sheet directement.
    static let edQCMNeeded = Notification.Name("edQCMNeeded")
}

/// Déclenche le login ÉcoleDirecte de fond selon la préférence des réglages.
/// Ne tourne que si des identifiants sont enregistrés dans le Keychain
/// (consentement donné lors d'une reconnexion manuelle) — jamais de saisie.
/// Si le QCM 2FA est requis sans réponse mémorisée, le flow se suspend sur
/// la question et `pendingQCMModel` permet de la présenter sans refaire le
/// login ; sans UI (tâche BG), l'attente est annulée proprement.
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

    /// Issue d'un essai de login silencieux.
    enum SilentOutcome { case done, failed, needsQCM, skipped }

    /// Vrai pendant qu'un login silencieux tourne (y compris suspendu sur
    /// le QCM) — une vue qui reçoit une session froide doit alors ATTENDRE
    /// le résultat au lieu d'ouvrir la sheet manuelle pendant l'essai.
    var isRunning: Bool { running }

    /// Raison du dernier refus/échec — pour que l'utilisateur sache pourquoi
    /// l'actualisation n'a rien donné.
    private(set) var lastError: String?
    /// Login réussi mais données partielles (session/full a signalé des
    /// endpoints ED indisponibles) — les miroirs gardent leur vieille date.
    private(set) var lastWarning: String?
    /// Modèle suspendu sur le QCM 2FA — présenté par RootView pour que
    /// l'utilisateur réponde sans ressaisir ses identifiants.
    private(set) var pendingQCMModel: EDReconnectModel?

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

    /// Login silencieux attendu jusqu'au résultat — utilisé par la tâche BG
    /// EDRefresh qui doit connaître l'issue avant de tirer les données ED.
    /// Retourne true uniquement si la session a été renouvelée avec succès.
    /// Un QCM non mémorisé ne peut pas être répondu en BG → annulé.
    func attemptSilentAwait(api: APIClient) async -> Bool {
        guard canAttempt(minInterval: Self.coldThrottle) else { return false }
        let outcome = await runSilent(api: api)
        if outcome == .needsQCM {
            pendingQCMModel?.cancelQCM()
            pendingQCMModel = nil
        }
        return outcome == .done
    }

    /// Refresh ED demandé par l'utilisateur (pull-to-refresh) : force le
    /// login silencieux COMPLET — GTK → login.awp → QCM mémorisé → payloads
    /// → session/full — sans throttle, pour récupérer des données fraîches
    /// directement depuis ED (l'egress worker est bloqué, les miroirs
    /// serveur peuvent être vieux). La préférence ed_auto_login n'est PAS
    /// requise : c'est une action manuelle, pas un comportement de fond —
    /// mais les identifiants enregistrés le sont (sinon il faudrait l'UI).
    @discardableResult
    func refreshNow(api: APIClient) async -> SilentOutcome {
        guard credentialsSaved else {
            lastError = "Identifiants ÉcoleDirecte non enregistrés — reconnecte-toi pour activer l'actualisation."
            return .skipped
        }
        guard !running else {
            lastError = "Une actualisation ÉcoleDirecte est déjà en cours."
            return .skipped
        }
        // Garde-fou : pas deux logins complets à moins de 60 s d'écart.
        if let last = lastAttempt, Date().timeIntervalSince(last) < Self.coldThrottle {
            lastError = "Une actualisation a déjà été tentée il y a moins d'une minute."
            return .skipped
        }
        lastError = nil
        lastWarning = nil
        return await runSilent(api: api)
    }

    /// Corps commun : lance EDReconnectModel.startSilent et attend onDone.
    /// Si le flow se suspend sur le QCM 2FA (`qcmAwaitingUser`), l'outcome
    /// est .needsQCM et le modèle reste dans `pendingQCMModel` — `running`
    /// reste vrai tant que la question n'est pas répondue ou annulée.
    private func runSilent(api: APIClient) async -> SilentOutcome {
        await withCheckedContinuation { cont in
            running = true
            lastAttempt = Date()
            let model = EDReconnectModel(api: api)
            var settled = false
            var qcmWatch: AnyCancellable?
            func settle(_ outcome: SilentOutcome) {
                guard !settled else { return }
                settled = true
                qcmWatch?.cancel()
                cont.resume(returning: outcome)
            }
            qcmWatch = model.$phase
                .filter { $0 == .qcm }
                .sink { [weak self, weak model] _ in
                    guard let model, model.qcmAwaitingUser else { return }
                    self?.pendingQCMModel = model
                    NotificationCenter.default.post(name: .edQCMNeeded, object: nil)
                    settle(.needsQCM)
                }
            model.onDone = { [weak self, weak model] in
                guard let self else { return }
                self.running = false
                self.pendingQCMModel = nil
                let done = model?.phase == .done
                self.lastError = done ? nil : (model?.error ?? "La connexion à ÉcoleDirecte a échoué.")
                self.lastWarning = done ? model?.dataWarning : nil
                settle(done ? .done : .failed)
                NotificationCenter.default.post(
                    name: done ? .edSessionRefreshed : .edAutoLoginFailed, object: nil)
            }
            model.startSilent()
            // Garde-fou : si le flow n'a pas démarré (phase jamais .running),
            // ne pas laisser la tâche BG suspendue indéfiniment.
            if model.phase != .running {
                running = false
                settle(.failed)
            }
        }
    }

    private func launch(api: APIClient) {
        running = true
        lastAttempt = Date()
        let model = EDReconnectModel(api: api)
        // QCM 2FA non mémorisé en login de fond : le flow se suspend sur la
        // question — on garde le modèle pour que RootView le présente
        // (l'utilisateur répond sans ressaisir ses identifiants).
        var qcmWatch: AnyCancellable?
        qcmWatch = model.$phase
            .filter { $0 == .qcm }
            .sink { [weak self, weak model] _ in
                guard let model, model.qcmAwaitingUser else { return }
                self?.pendingQCMModel = model
                NotificationCenter.default.post(name: .edQCMNeeded, object: nil)
            }
        model.onDone = { [weak self, weak model] in
            qcmWatch?.cancel()
            guard let self else { return }
            self.running = false
            self.pendingQCMModel = nil
            if model?.phase == .done {
                NotificationCenter.default.post(name: .edSessionRefreshed, object: nil)
            } else {
                NotificationCenter.default.post(name: .edAutoLoginFailed, object: nil)
            }
        }
        model.startSilent()
    }
}
