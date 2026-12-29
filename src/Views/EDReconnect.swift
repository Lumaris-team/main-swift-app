import SwiftUI

/// Mémoire persistante des réponses au QCM 2FA ÉcoleDirecte — stockée dans
/// le Keychain (qui survit à la réinstallation de l'app), pas en mémoire
/// vive : une question déjà résolue est auto-répondue aux prochaines
/// connexions. JSON {question_normalisée: proposition}.
enum QCMMemory {
    private static let account = "ed_qcm_answers"

    private static func norm(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            // Espaces internes variables — ED reformule parfois la même
            // question avec une césure/espacement différent.
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func load() -> [String: String] {
        guard let raw = Keychain.read(account),
              let data = raw.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else { return [:] }
        return dict
    }

    /// Index de la proposition correspondant à la réponse mémorisée — nil si
    /// la question est inconnue ou si la réponse n'est plus proposée.
    static func answerIndex(for question: String, in props: [String]) -> Int? {
        guard let stored = load()[norm(question)] else { return nil }
        let target = norm(stored)
        return props.firstIndex { norm($0) == target }
    }

    static func record(question: String, answer: String) {
        var map = load()
        map[norm(question)] = answer
        guard let data = try? JSONSerialization.data(withJSONObject: map),
              let raw = String(data: data, encoding: .utf8) else { return }
        Keychain.save(account, raw)
    }
}

/// Native ÉcoleDirecte login and sync. URLSession runs the login, 2FA and
/// feed requests on-device; only the filtered school feeds go to Lumaris.
@MainActor
final class EDReconnectModel: ObservableObject, Identifiable {
    let id = UUID()
    enum Phase { case idle, running, qcm, done, failed }

    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var error: String?
    /// Login réussi mais un flux ED n'a pas pu être importé.
    @Published var dataWarning: String?
    /// Vrai quand un login SILENCIEUX est suspendu sur le QCM 2FA : les
    /// identifiants sont validés, seule la question reste — le keeper
    /// présente alors la sheet directement sur le QCM (flag lu par le
    /// watcher $phase, pas besoin d'être @Published).
    var qcmAwaitingUser = false

    // Credentials — the whole ED flow (GTK → login → 2FA QCM → data) runs
    // natively on-device; nothing GTK-related is ever shown to the user.
    @Published var username = ""
    @Published var password = ""

    // Consentement post-connexion : enregistrer identifiant + mot de passe
    // ED dans le Keychain pour les prochaines reconnexions.
    @Published var credentialPrompt = false
    private var pendingCreds: (user: String, pass: String)?

    // QCM relay
    @Published var qcmQuestion = ""
    @Published var qcmOptions: [String] = []

    private var qcmContinuation: CheckedContinuation<Int, Never>?
    private let api: APIClient
    var onDone: (() -> Void)?
    /// Mode silencieux (EDSessionKeeper) : identifiants lus du Keychain,
    /// aucun prompt — le QCM 2FA n'est tenté que si la réponse est déjà
    /// mémorisée, sinon le flow échoue proprement.
    var silent = false
    /// onDone ne doit partir qu'une fois : après succès sans prompt
    /// d'identifiants, après la réponse au consentement, ou à la fermeture
    /// de la sheet une fois le flow terminé.
    private var completionSent = false

    /// Déclenche onDone une seule fois (recharge du planning côté parent).
    func complete() {
        guard !completionSent else { return }
        completionSent = true
        onDone?()
    }

    init(api: APIClient) {
        self.api = api
        // Identifiants mémorisés → pré-remplis : « Tout connecter » suffit.
        username = Keychain.read("ed_username") ?? ""
        password = Keychain.read("ed_password") ?? ""
    }

    func acceptCredentialSave() {
        guard let c = pendingCreds else { credentialPrompt = false; complete(); return }
        Keychain.save("ed_username", c.user)
        Keychain.save("ed_password", c.pass)
        pendingCreds = nil
        credentialPrompt = false
        complete()
    }

    func declineCredentialSave() {
        pendingCreds = nil
        credentialPrompt = false
        complete()
    }

    // MARK: - Native flow

    func startFull() {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = password
        guard !u.isEmpty, !p.isEmpty else {
            let message = "Identifiant et mot de passe requis."
            error = message
            EDSessionKeeper.shared.recordLoginError(message)
            return
        }
        run { await self.fullFlow(user: u, pass: p) }
    }

    /// Login de fond pour EDSessionKeeper : identifiants Keychain, même flow
    /// complet, zéro UI. Sans réponse 2FA mémorisée → échec silencieux.
    func startSilent() {
        guard let rawUser = Keychain.read("ed_username"),
              let pass = Keychain.read("ed_password") else { return }
        let user = rawUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !pass.isEmpty else { return }
        silent = true
        run { await self.fullFlow(user: user, pass: pass) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        phase = .running; error = nil; status = ""
        EDSessionKeeper.shared.clearLoginStatus()
        Task {
            do { try await work() } catch { self.fail(error.localizedDescription) }
        }
    }

    private func fail(_ message: String) {
        phase = .failed
        error = message
        status = ""
        EDSessionKeeper.shared.recordLoginError(message)
        // Mode silencieux : prévenir le keeper (onDone = reset + éventuel
        // fallback sheet côté vue) — sinon `running` resterait bloqué.
        if silent { complete() }
    }

    // ---------- ED HTTP helpers (native URLSession, residential IP) ----------

    private struct EDCredentials { var user: String; var pass: String }

    // Empreinte de l'app mobile officielle — le token est lié au
    // User-Agent et l'auth « mobile » exige ce fingerprint sur toutes les
    // requêtes (sinon ED répond « Accès par relais non autorisé »).
    private let edUA = "EDMOBILE"

    private struct EDHTTPResult {
        var json: [String: Any]
        var xToken: String
        var twoFaToken: String
        var xGtk: String
    }

    // Jar de cookies local, construit depuis les Set-Cookie reçus par cette
    // session native. HTTPCookieStorage
    // ignorait silencieusement le GTK (en-têtes fusionnés / attributs
    // exotiques) : on parse nous-mêmes et on envoie le header Cookie
    // explicitement sur chaque requête.
    private var edJar: [String: String] = [:]
    private var latestEdToken: String?

    // Une seule URLSession ephemeral pour tout le flow — créer une session
    // par requête faisait spammer « cannot add handler to 0 from 0 » dans la
    // console Xcode (sessions détruites pendant que QUIC draine encore).
    private lazy var sharedEdSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        // Pas de stockage automatique : toutes les cookies ED passent par
        // edJar + header Cookie explicite (rien d'autre ne doit fuiter).
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 30
        return URLSession(configuration: cfg)
    }()

    private func edSession() -> URLSession { sharedEdSession }

    private func cookieHeader() -> String {
        edJar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func edGET(_ url: String, token: String? = nil) async throws -> (json: [String: Any], response: HTTPURLResponse?, body: String) {
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: api) {
            throw APIClient.APIError.workerError(message)
        }
        var req = URLRequest(url: URL(string: url)!)
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(edUA, forHTTPHeaderField: "User-Agent")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        let cookie = cookieHeader()
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, response) = try await edSession().data(for: req)
        harvestSetCookies(response as? HTTPURLResponse)
        let body = String(data: data.prefix(600), encoding: .utf8) ?? ""
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return (json, response as? HTTPURLResponse, body)
    }

    // Parse les paires « NOM=valeur » des en-têtes Set-Cookie bruts et les
    // verse dans edJar. Les en-têtes peuvent être fusionnés en une seule
    // string (« c1…; Path=/, c2…; HttpOnly ») : une nouvelle paire commence
    // après « , » — les attributs suivent « ; » et ne matchent pas. Les
    // virgules dans Expires (« Wed, 21 Oct… ») sont sans danger : pas de
    // « NOM= » juste après.
    private func harvestSetCookies(_ response: HTTPURLResponse?) {
        guard let response else { return }
        for header in setCookieHeaders(response) {
            for (name, value) in cookiePairs(in: header) {
                if value.isEmpty { edJar.removeValue(forKey: name) }
                else { edJar[name] = value }
            }
        }
    }

    private func cookiePairs(in header: String) -> [(String, String)] {
        let attrNames: Set<String> = ["path", "domain", "expires", "max-age", "secure", "httponly", "samesite", "partitioned", "priority"]
        guard let re = try? NSRegularExpression(pattern: "(?:^|,\\s*)([A-Za-z0-9_\\-]+)=([^;,]*)") else { return [] }
        let ns = header as NSString
        var out: [(String, String)] = []
        re.enumerateMatches(in: header, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m,
                  let nr = Range(m.range(at: 1), in: header),
                  let vr = Range(m.range(at: 2), in: header) else { return }
            let name = String(header[nr])
            let value = String(header[vr]).trimmingCharacters(in: .whitespaces)
            if !attrNames.contains(name.lowercased()) { out.append((name, value)) }
        }
        return out
    }

    private func edFormPOST(_ url: String, token: String?, formFields: [(String, String)], extraHeaders: [String: String] = [:]) async throws -> [String: Any] {
        try await edPost(url, token: token, formFields: formFields, extraHeaders: extraHeaders, browserHeaders: true).json
    }

    /// Fetch best-effort d'un payload ED : nil si la requête échoue ou si
    /// la réponse est vide — l'appelant saute alors la clé au lieu de faire
    /// échouer tout l'import.
    private func edPayload(_ url: String, token: String?, fields: [(String, String)]) async -> [String: Any]? {
        guard let json = try? await edFormPOST(url, token: latestEdToken ?? token, formFields: fields),
              !json.isEmpty else { return nil }
        return json
    }

    /// Écrit les cochages demandés depuis Lumaris directement chez ED avant
    /// de télécharger le prochain miroir. Si ED refuse ou si l'accusé de
    /// réception échoue, la ligne reste dans la file et sera retentée.
    private func flushPendingHomeworkWrites(ED: String, V: String, studentID: Int, token: String) async {
        guard let response = try? await api.ed("homeworks/pending"),
              let pending = response["homeworks"] as? [[String: Any]], !pending.isEmpty else { return }
        for item in pending {
            let id = String(describing: item["id"] ?? "")
            guard id.range(of: "^[1-9]\\d{0,14}$", options: .regularExpression) != nil,
                  let homeworkID = Int(id), homeworkID > 0,
                  let done = item["done"] as? Bool else { continue }
            status = "Mise à jour des devoirs ÉcoleDirecte…"
            let data: [String: Any] = [
                "idDevoirsEffectues": done ? [homeworkID] : [],
                "idDevoirsNonEffectues": done ? [] : [homeworkID],
            ]
            guard let result = await edPayload("\(ED)/Eleves/\(studentID)/cahierdetexte.awp?verbe=put&v=\(V)",
                token: latestEdToken ?? token, fields: [("data", edDataJSON(data))]),
                  J.int(result, "code") == 200,
                  result["error"] == nil,
                  J.bool(result, "success") != false else { continue }
            _ = try? await api.edPost("homeworks/done", ["id": id, "done": done])
        }
    }

    private func parisDateKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func nextThreeMonthRange(from date: Date) -> (start: String, end: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        let start = calendar.startOfDay(for: date)
        let parts = calendar.dateComponents([.year, .month, .day], from: start)
        let monthStart = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1)) ?? start
        let targetMonth = calendar.date(byAdding: .month, value: 3, to: monthStart) ?? start
        let followingMonth = calendar.date(byAdding: .month, value: 1, to: targetMonth) ?? targetMonth
        let lastTargetDay = calendar.component(.day, from: calendar.date(byAdding: .day, value: -1, to: followingMonth) ?? targetMonth)
        let end = calendar.date(byAdding: .day, value: min(parts.day ?? 1, lastTargetDay) - 1, to: targetMonth) ?? targetMonth
        return (parisDateKey(start), parisDateKey(end))
    }

    private func homeworkID(_ row: [String: Any]) -> String {
        let assignment = J.dict(row["aFaire"]) ?? [:]
        return J.optStr(assignment, "idDevoir") ?? J.optStr(row, "idDevoir")
            ?? J.optStr(assignment, "id") ?? J.optStr(row, "id") ?? ""
    }

    private func homeworkHasContent(_ row: [String: Any]) -> Bool {
        let assignment = J.dict(row["aFaire"]) ?? [:]
        let session = J.dict(row["contenuDeSeance"]) ?? [:]
        let nestedSession = J.dict(assignment["contenuDeSeance"]) ?? [:]
        return [J.optStr(row, "contenu"), J.optStr(assignment, "contenu"),
                J.optStr(session, "contenu"), J.optStr(nestedSession, "contenu")]
            .contains { !($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func homeworkDatesMissingDetails(_ payload: [String: Any]) -> [String] {
        let byDate = edObject(payload["data"])
        return byDate.keys.sorted().filter { date in
            guard date.range(of: #"^\d{4}-\d\d-\d\d$"#, options: .regularExpression) != nil else { return false }
            return J.array(byDate[date]).contains { row in
                let assignment = J.dict(row["aFaire"])
                let hasAssignment = assignment != nil || !J.str(row, "idDevoir").isEmpty
                return hasAssignment && !homeworkHasContent(row)
            }
        }
    }

    private func detailHomeworkRows(_ detail: [String: Any]) -> [[String: Any]] {
        let data = edObject(detail["data"])
        let rows = J.array(data["matieres"]).isEmpty
            ? (J.array(data["cours"]).isEmpty ? J.array(detail["matieres"]) : J.array(data["cours"]))
            : J.array(data["matieres"])
        return rows.flatMap { row -> [[String: Any]] in
            let assignments = J.array(row["aFaire"])
            guard !assignments.isEmpty else { return [row] }
            return assignments.map { item in
                var merged = row
                merged["aFaire"] = item
                return merged
            }
        }
    }

    private func mergeHomeworkDetails(_ payload: [String: Any], date: String, detail: [String: Any]) -> [String: Any] {
        var result = payload
        var byDate = edObject(payload["data"])
        let original = J.array(byDate[date])
        let details = detailHomeworkRows(detail)
        guard !original.isEmpty, !details.isEmpty else { return payload }
        let detailsByID = Dictionary(details.compactMap { item -> (String, [String: Any])? in
            let id = homeworkID(item)
            return id.isEmpty ? nil : (id, item)
        }, uniquingKeysWith: { first, _ in first })
        let rows = original.map { row -> [String: Any] in
            guard let detailRow = detailsByID[homeworkID(row)], !homeworkID(row).isEmpty else { return row }
            var merged = row.merging(detailRow, uniquingKeysWith: { _, newer in newer })
            var assignment = (J.dict(row["aFaire"]) ?? [:]).merging(J.dict(detailRow["aFaire"]) ?? [:], uniquingKeysWith: { _, newer in newer })
            for key in ["fait", "effectue", "done"] {
                if let value = row[key] { merged[key] = value }
                if let value = J.dict(row["aFaire"])?[key] { assignment[key] = value }
            }
            if !assignment.isEmpty { merged["aFaire"] = assignment }
            return merged
        }
        byDate[date] = rows
        result["data"] = byDate
        return result
    }

    // Requête native vers ED. browserHeaders=false reproduit le verbe=post du QCM
    // (Content-Type + X-Token + Cookie + UA uniquement, pas de Referer/Origin).
    private func edPost(_ url: String, token: String?, formFields: [(String, String)], extraHeaders: [String: String] = [:], browserHeaders: Bool = true) async throws -> EDHTTPResult {
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: api) {
            throw APIClient.APIError.workerError(message)
        }
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if browserHeaders {
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        }
        req.setValue(edUA, forHTTPHeaderField: "User-Agent")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        let cookie = cookieHeader()
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        // urlQueryAllowed keeps & = + unescaped — strip them so JSON payloads
        // (passwords, choices) survive form encoding intact.
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))
        req.httpBody = formFields.map {
            "\($0.0)=\(($0.1).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await edSession().data(for: req)
        harvestSetCookies(response as? HTTPURLResponse)
        let http = response as? HTTPURLResponse
        // ED répond parfois 4xx/5xx avec un corps JSON porteur du vrai message
        // (ex. 403 « Accès refusé », page anti-bot) — le remonter tel quel
        // plutôt qu'un json vide qui fera échouer plus loin sans explication.
        if let http, http.statusCode >= 400 {
            let snippet = String(data: data.prefix(300), encoding: .utf8)?
                .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) ?? ""
            throw APIClient.APIError.workerError(
                "ÉcoleDirecte a répondu HTTP \(http.statusCode)\(snippet.isEmpty ? "" : " : \(snippet)")")
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let xToken = http?.value(forHTTPHeaderField: "x-token") ?? ""
        // X-Token tourne à chaque réponse ; le 2FA-Token du login 250 est
        // exigé sur doubleauth.awp — capturés pour la suite du flow.
        let twoFa = http?.value(forHTTPHeaderField: "2fa-token") ?? ""
        let xGtk = http?.value(forHTTPHeaderField: "x-gtk") ?? ""
        if !xToken.isEmpty { latestEdToken = xToken }
        return EDHTTPResult(json: json, xToken: xToken, twoFaToken: twoFa, xGtk: xGtk)
    }

    private func gtkCookie() -> String? {
        guard let gtk = edJar["GTK"], !gtk.isEmpty else { return nil }
        return gtk
    }

    private func allEDCookies() -> [String] {
        edJar.map { "\($0.key)=\($0.value)" }
    }

    private func b64encode(_ s: String) -> String {
        Data(s.utf8).base64EncodedString()
    }

    private func b64decode(_ s: String) -> String {
        guard let d = Data(base64Encoded: s) else { return s }
        return String(data: d, encoding: .utf8) ?? s
    }

    /// `data` ED arrive en dict ou en string JSON selon les endpoints.
    private func edObject(_ value: Any?) -> [String: Any] {
        if let d = value as? [String: Any] { return d }
        if let s = value as? String, let raw = s.data(using: .utf8),
           let d = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] { return d }
        return [:]
    }

    private func edDataJSON(_ obj: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private func sanitizedEDImport(_ value: Any, parents: [String] = []) -> Any {
        if let rows = value as? [Any] { return rows.map { sanitizedEDImport($0, parents: parents) } }
        guard let object = value as? [String: Any] else { return value }
        let subjectContext: Set<String> = ["matiere", "subject", "discipline", "module", "classe"]
        var clean: [String: Any] = [:]
        for (key, item) in object {
            let lower = key.lowercased()
            let compact = lower.replacingOccurrences(of: "[_-]", with: "", options: .regularExpression)
            let personalName = ["nom", "prenom", "name", "firstname", "lastname"].contains(lower)
                && !parents.contains(where: { subjectContext.contains($0.lowercased()) })
            let privateField = compact.contains("token") || compact.contains("cookie") || compact == "gtk"
                || compact == "fa" || compact == "cn" || compact == "cv" || compact == "login"
                || compact.contains("password") || compact.contains("motdepasse") || compact.contains("identifiant")
                || compact.contains("authorization") || compact.contains("username") || compact.contains("email")
                || compact == "commentaires" || compact == "comments"
                || compact == "mail" || compact.contains("telephone") || compact.contains("phone")
                || compact.contains("adresse") || compact.contains("address") || compact.contains("enseignant")
                || compact.contains("professeur") || compact == "prof" || compact.contains("teacher")
                || compact.contains("formateur") || compact.contains("personnel") || compact.contains("intervenant")
                || compact.contains("responsable") || compact.contains("auteur") || compact.contains("author")
                || compact.contains("createdby") || compact.contains("ideleve") || compact.contains("idetudiant")
                || compact.contains("idstudent") || compact.contains("idutilisateur") || compact.contains("idaccount")
                || compact.contains("idcompte") || compact.contains("idpersonne") || compact.contains("idprof")
                || compact.contains("idteacher") || compact.contains("idenseignant") || compact.contains("idintervenant")
                || ["eleve", "etudiant", "student", "account", "accounts", "compte", "personne", "utilisateur", "user"].contains(compact)
                || ((["nom", "prenom", "name", "firstname", "lastname"].contains(compact) == false)
                    && ["nomeleve", "prenomeleve", "nometudiant", "prenometudiant", "nomstudent", "prenomstudent",
                        "nompersonne", "prenompersonne", "nomutilisateur", "prenomutilisateur", "nomuser", "prenomuser",
                        "nomaccount", "prenomaccount", "nomcompte", "prenomcompte", "nomprof", "prenomprof",
                        "nomprofesseur", "prenomprofesseur", "nomenseignant", "prenomenseignant", "nomteacher", "prenomteacher",
                        "nomintervenant", "prenomintervenant"].contains(compact))
            if privateField || personalName || key == "__proto__" { continue }
            clean[key] = sanitizedEDImport(item, parents: Array((parents + [key]).suffix(4)))
        }
        return clean
    }

    // GET login.awp?gtk=1 puis lecture des cookies déposés localement.
    // edGET verse déjà les en-têtes Set-Cookie dans edJar.
    private func fetchGtk(ED: String, V: String) async throws -> (gtk: String, cookies: [String]) {
        // ED dépose parfois un cookie anti-bot (httponly, nom opaque) AVANT
        // le GTK : la 2e requête, cookie anti-bot renvoyé, peut être celle
        // qui donne GTK. On tente donc jusqu'à 2 fois en gardant le jar.
        var lastHeaders: [String] = []
        var lastStatus = 0
        for attempt in 0..<2 {
            let res = try await edGET("\(ED)/login.awp?gtk=1&v=\(V)")
            _ = res.json
            lastHeaders = res.response.map { setCookieHeaders($0) } ?? []
            lastStatus = res.response?.statusCode ?? 0
            if gtkCookie() != nil { break }
            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        guard let gtk = gtkCookie(), !gtk.isEmpty else {
            // Remonter la vraie réponse ED : code HTTP + noms des cookies
            // reçus (jamais les valeurs) — le nom du cookie anti-bot
            // dira si ED a servi une page de blocage.
            let attrNames: Set<String> = ["path", "domain", "expires", "max-age", "secure", "samesite", "httponly"]
            var names: [String] = []
            for header in lastHeaders {
                // Paires « NOM=valeur » aux frontières (, ou ;) — filtre les
                // attributs (Path=, Domain=…) pour ne garder que les cookies.
                let re = try? NSRegularExpression(pattern: "(?:^|[;,]\\s*)([A-Za-z0-9_\\-]{2,})=")
                let ns = header as NSString
                re?.enumerateMatches(in: header, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                    guard let m, let r = Range(m.range(at: 1), in: header) else { return }
                    let n = String(header[r])
                    if !attrNames.contains(n.lowercased()) && !names.contains(n) {
                        names.append(n.count > 24 ? String(n.prefix(24)) + "…" : n)
                    }
                }
            }
            let cookieTrace = lastHeaders.isEmpty
                ? "aucun en-tête Set-Cookie reçu"
                : "\(lastHeaders.count) en-tête(s) Set-Cookie reçu(s) mais GTK absent — cookies : \(names.joined(separator: ", "))"
            throw APIClient.APIError.workerError(
                "ÉcoleDirecte n'a pas fourni de session (HTTP \(lastStatus), \(cookieTrace))")
        }
        return (gtk, allEDCookies())
    }

    // Tous les en-têtes Set-Cookie — allHeaderFields peut les fusionner en
    // une seule string ou un tableau selon la version d'iOS. La clé peut
    // arriver en minuscules (« set-cookie ») : comparaison insensible à la
    // casse, value(forHTTPHeaderField:) en secours (insensible aussi).
    private func setCookieHeaders(_ response: HTTPURLResponse) -> [String] {
        var out: [String] = []
        for (k, v) in response.allHeaderFields {
            guard let key = k as? String, key.caseInsensitiveCompare("set-cookie") == .orderedSame else { continue }
            if let arr = v as? [String] { out.append(contentsOf: arr) }
            else if let s = v as? String { out.append(s) }
        }
        if out.isEmpty, let merged = response.value(forHTTPHeaderField: "Set-Cookie") {
            out.append(merged)
        }
        return out
    }

    // UUID d'appareil stable pour l'auth « mobile » ED (sesouvenirdemoi) —
    // comme l'app officielle : ED mémorise l'appareil et ne redemande le
    // QCM 2FA qu'une fois par device. Persisté dans le Keychain.
    private func edDeviceUUID() -> String {
        if let u = Keychain.read("ed_device_uuid"), !u.isEmpty { return u }
        let u = UUID().uuidString
        Keychain.save("ed_device_uuid", u)
        return u
    }

    // Miroir de edLogin() : POST login.awp avec data={identifiant,motdepasse,
    // isRelogin:false,uuid[,fa]} + X-Gtk + Cookie explicites ; token = header
    // « x-token » sinon le token présent dans la réponse ED.
    // sesouvenirdemoi+uuid = auth « mobile » de l'app officielle — le chemin
    // « classique » (uuid vide) renvoie 70018 resCountNotes côté ED depuis
    // que Aplim l'a cassé pour les clients tiers.
    private func edLoginAttempt(ED: String, V: String, gtk: String, user: String, pass: String, fa: [[String: Any]]?, cn: String? = nil, cv: String? = nil) async throws -> (json: [String: Any], token: String, twoFaToken: String) {
        var data: [String: Any] = [
            "identifiant": user,
            "motdepasse": pass,
            "isReLogin": false,
            "sesouvenirdemoi": true,
            "uuid": edDeviceUUID(),
        ]
        // cn/cv au niveau racine EN PLUS de fa[] — comme le client web ED.
        if let cn { data["cn"] = cn }
        if let cv { data["cv"] = cv }
        if let fa { data["fa"] = fa }
        let jsonData = try JSONSerialization.data(withJSONObject: data)
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"
        // Cookie header = edJar → « Cookie: … » explicite via edPost —
        // Envoie explicitement le cookie jar local sur le login.
        let res = try await edPost("\(ED)/login.awp?v=\(V)", token: nil,
                                   formFields: [("data", jsonStr)],
                                   extraHeaders: ["X-Gtk": gtk])
        let jsonToken = J.str(res.json, "token")
        // data peut arriver en string JSON — edObject gère les deux formes.
        let dataToken = J.str(edObject(res.json["data"]), "token")
        let token = !res.xToken.isEmpty ? res.xToken : (!jsonToken.isEmpty ? jsonToken : dataToken)
        return (res.json, token, res.twoFaToken)
    }

    // MARK: - Flow

    private func fullFlow(user: String, pass: String) async {
        let ED = "https://api.ecoledirecte.com/v3"
        // Version de l'app mobile ED — doit être récente : doubleauth refuse
        // les tokens émis sous une version trop ancienne (code 520).
        let V = "6.15.1"
        do {
            // Jar propre à chaque tentative, sans reprendre les cookies
            // d'un essai précédent.
            edJar.removeAll()
            latestEdToken = nil
            status = "Récupération du GTK…"
            var gtkRes = try await fetchGtk(ED: ED, V: V)

            status = "Connexion à ÉcoleDirecte…"
            var loginStage = "login"
            let login = try await edLoginAttempt(ED: ED, V: V, gtk: gtkRes.gtk, user: user, pass: pass, fa: nil)
            var loginJSON = login.json
            var token = login.token
            var twoFaToken = login.twoFaToken
            var gtk = gtkRes.gtk
            var cookies = gtkRes.cookies

            if J.int(loginJSON, "code") == 250 {
                let pendingToken = !token.isEmpty ? token
                    : (J.str(J.dict(loginJSON["data"]) ?? [:], "token"))
                guard !pendingToken.isEmpty else {
                    throw APIClient.APIError.workerError("Token absent sur le login 250: \(String(data: (try? JSONSerialization.data(withJSONObject: loginJSON)) ?? Data(), encoding: .utf8) ?? "{}")")
                }
                // data.totp=true → 2FA par application (code à 6 chiffres), pas
                // le questionnaire à choix — doubleauth.awp répondrait 520.
                if J.dict(loginJSON["data"])?["totp"] as? Bool == true {
                    throw APIClient.APIError.workerError("ÉcoleDirecte exige une vérification par application (TOTP) — désactive-la dans les réglages ED ou reconnecte-toi sur ecoledirecte.com")
                }
                status = "Vérification demandée…"
                // verbe=get — X-Token + 2FA-Token exigés ; X-Token tourne à
                // chaque réponse et est recapturé pour la suite.
                var qHeaders: [String: String] = [:]
                if !twoFaToken.isEmpty { qHeaders["2FA-Token"] = twoFaToken }
                let qRes = try await edPost("\(ED)/connexion/doubleauth.awp?verbe=get&v=\(V)",
                                            token: pendingToken.isEmpty ? nil : pendingToken,
                                            formFields: [("data", "{}")],
                                            extraHeaders: qHeaders)
                if !qRes.xToken.isEmpty { token = qRes.xToken }
                if !qRes.twoFaToken.isEmpty { twoFaToken = qRes.twoFaToken }
                let q = qRes.json
                if J.int(q, "code") == 520 {
                    throw APIClient.APIError.workerError("Token invalide pendant l'accès au QCM")
                }
                guard J.int(q, "code") == 200, q["data"] != nil else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: q)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("QCM 2FA introuvable : \(raw.prefix(200))")
                }
                // ED renvoie parfois `data` en dict, parfois en string JSON —
                // et `propositions` peut contenir des strings ou des objets.
                var qData = J.dict(q["data"]) ?? [:]
                if qData.isEmpty, let s = J.optStr(q, "data"),
                   let d = s.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    qData = parsed
                }
                if qData.isEmpty { qData = q }
                let rawProps = qData["propositions"] as? [Any] ?? []
                var props: [String] = []
                for item in rawProps {
                    if let s = item as? String {
                        props.append(b64decode(s))
                    } else if let d = item as? [String: Any] {
                        // {texte|label|content|reponse|question} objects
                        for k in ["texte", "label", "content", "reponse", "question", "answer", "choice"] {
                            if let v = J.optStr(d, k), !v.isEmpty { props.append(b64decode(v)); break }
                        }
                    }
                }
                // Fallback: certaines réponses ED listent les choix autrement.
                if props.isEmpty {
                    for k in ["choix", "choices", "reponses", "options", "questions"] {
                        if let arr = qData[k] as? [Any] {
                            for item in arr {
                                if let s = item as? String { props.append(b64decode(s)) }
                                else if let d = item as? [String: Any], let v = J.optStr(d, "texte") ?? J.optStr(d, "label") { props.append(b64decode(v)) }
                            }
                            if !props.isEmpty { break }
                        }
                    }
                }
                let question = b64decode(J.str(qData, "question"))
                guard !question.isEmpty, !props.isEmpty else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: q)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("QCM 2FA introuvable : \(raw.prefix(300))")
                }
                // Réponse mémorisée sur l'appareil (Keychain) → auto-sélection
                // sans afficher le panneau ; sinon le QCM est posé à
                // l'utilisateur et la réponse est enregistrée une fois
                // validée par ED (persistant, même après réinstallation).
                var sel: String
                if let known = QCMMemory.answerIndex(for: question, in: props) {
                    sel = props[known]
                    status = "Réponse 2FA connue — validation…"
                } else if silent {
                    // Login de fond sans réponse 2FA mémorisée : on NE
                    // échoue pas — on bascule en QCM interactif. Le keeper
                    // présente la sheet sur la question : l'utilisateur ne
                    // ressaisit pas ses identifiants (déjà validés).
                    qcmAwaitingUser = true
                    qcmQuestion = question
                    qcmOptions = props
                    phase = .qcm
                    let idx = await waitQCMChoice()
                    qcmAwaitingUser = false
                    guard idx >= 0, idx < props.count else {
                        throw APIClient.APIError.workerError("QCM 2FA annulé")
                    }
                    sel = props[idx]
                } else {
                    qcmQuestion = question
                    qcmOptions = props
                    phase = .qcm
                    let idx = await waitQCMChoice()
                    guard idx >= 0, idx < props.count else {
                        phase = .idle; return
                    }
                    sel = props[idx]
                }
                // verbe=post — cn/cv reviennent pour le relogin final.
                status = "Validation 2FA…"
                var paHeaders: [String: String] = [:]
                if !twoFaToken.isEmpty { paHeaders["2FA-Token"] = twoFaToken }
                let paRes = try await edPost("\(ED)/connexion/doubleauth.awp?verbe=post&v=\(V)",
                                             token: token.isEmpty ? nil : token,
                                             formFields: [("data", edDataJSON(["choix": b64encode(sel)]))],
                                             extraHeaders: paHeaders,
                                             browserHeaders: false)
                if !paRes.xToken.isEmpty { token = paRes.xToken }
                if !paRes.twoFaToken.isEmpty { twoFaToken = paRes.twoFaToken }
                let pa = paRes.json
                guard J.int(pa, "code") == 200,
                      let paData = J.dict(pa["data"]),
                      !J.str(paData, "cn").isEmpty, !J.str(paData, "cv").isEmpty else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: pa)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("Échec QCM : \(raw.prefix(300))")
                }
                // Réponse validée par ED → mémorisée dans le Keychain.
                QCMMemory.record(question: question, answer: sel)
                let cn = J.str(paData, "cn"), cv = J.str(paData, "cv")

                // Re-login avec les facteurs — cn/cv au niveau racine ET dans
                // fa[] (comme le client web ED), getGtk refait un gtk=1 frais.
                status = "Connexion (2e étape)…"
                if let fresh = try? await fetchGtk(ED: ED, V: V) {
                    gtkRes = fresh
                }
                gtk = gtkRes.gtk; cookies = gtkRes.cookies
                loginStage = "relogin 2FA"
                let relogin = try await edLoginAttempt(ED: ED, V: V, gtk: gtk, user: user, pass: pass,
                                                       fa: [["cn": cn, "cv": cv, "uniq": false]],
                                                       cn: cn, cv: cv)
                loginJSON = relogin.json
                token = relogin.token
                twoFaToken = relogin.twoFaToken
            }

            guard J.int(loginJSON, "code") == 200 else {
                throw APIClient.APIError.workerError("Login failed (\(loginStage)) with code \(J.int(loginJSON, "code")) — \(J.str(loginJSON, "message"))")
            }
            // ED renvoie parfois `data` en string JSON — J.dict échouerait
            // dessus et eleveId resterait 0 (« Session ED incomplète »).
            let loginData = edObject(loginJSON["data"])
            if token.isEmpty {
                token = J.str(loginJSON, "token")
                if token.isEmpty { token = J.str(loginData, "token") }
            }
            // ED peut renvoyer `data` en string JSON, en tableau, ou avec
            // l'élève ailleurs que data.accounts[0] — on cherche l'id à tous
            // les niveaux plausibles avant d'échouer.
            var eleveId = J.int(J.array(loginData["accounts"]).first ?? [:], "id")
            if eleveId <= 0 {
                for key in ["id", "eleve_id", "eleveId", "student_id"] where J.int(loginData, key) > 0 {
                    eleveId = J.int(loginData, key); break
                }
            }
            if eleveId <= 0 {
                for key in ["eleve", "etudiant", "student", "compte", "account", "utilisateur", "user", "profile"] {
                    guard let d = J.dict(loginData[key]) else { continue }
                    for ik in ["id", "eleve_id", "eleveId"] where J.int(d, ik) > 0 {
                        eleveId = J.int(d, ik); break
                    }
                    if eleveId > 0 { break }
                }
            }
            if eleveId <= 0, let arr = loginJSON["data"] as? [[String: Any]], let first = arr.first {
                eleveId = J.int(first, "id")
                if eleveId <= 0 { eleveId = J.int(J.array(first["accounts"]).first ?? [:], "id") }
            }
            guard !token.isEmpty, eleveId > 0 else {
                let keys = loginData.keys.sorted().joined(separator: ",")
                throw APIClient.APIError.workerError(
                    "Session ED incomplète (code 200 mais token=\(token.isEmpty ? "absent" : "ok"), eleveId=\(eleveId), clés data: \(keys.isEmpty ? "aucune" : keys))")
            }

            await flushPendingHomeworkWrites(ED: ED, V: V, studentID: eleveId, token: token)
            status = "Récupération des données…"
            let now = Date()
            let timetableRange = nextThreeMonthRange(from: now)
            // Chaque endpoint est best-effort : un seul refus ED (notes.awp,
            // timeline.awp…) ne doit JAMAIS empêcher la session d'être
            // postée — sinon aucune donnée n'est récupérée du tout.
            var payloads: [String: Any] = [:]
            if let tt = await edPayload("\(ED)/eleves/\(eleveId)/emploidutemps.awp?verbe=get&v=\(V)",
                token: token, fields: [("data", edDataJSON(["dateDebut": timetableRange.start, "dateFin": timetableRange.end, "avecTrous": true]))]) {
                payloads["timetable"] = tt
            }
            if let hw = await edPayload("\(ED)/Eleves/\(eleveId)/cahierdetexte.awp?verbe=get&v=\(V)",
                token: token, fields: [("data", edDataJSON(["anneeScolaire": ""]))]) {
                var enriched = hw
                let dates = homeworkDatesMissingDetails(hw)
                for (index, date) in dates.enumerated() {
                    status = "Récupération des consignes ED (\(index + 1)/\(dates.count))…"
                    if let detail = await edPayload("\(ED)/Eleves/\(eleveId)/cahierdetexte/\(date).awp?verbe=get&v=\(V)",
                        token: token, fields: [("data", "{}")]), J.int(detail, "code") == 200 {
                        enriched = mergeHomeworkDetails(enriched, date: date, detail: detail)
                    }
                }
                payloads["homeworks"] = enriched
            }
            if let notes = await edPayload("\(ED)/eleves/\(eleveId)/notes.awp?verbe=get&v=\(V)",
                token: token, fields: [("data", edDataJSON(["anneeScolaire": ""]))]) {
                payloads["grades"] = ["notes": notes]
            }
            token = latestEdToken ?? token
            guard let workerBase = api.auth.workerBase else { throw APIClient.APIError.notAuthenticated }
            let localSession = EDLocalSession(accountDomain: DriveAccess.domain(for: workerBase), studentID: eleveId,
                token: token, cookies: cookies.isEmpty ? allEDCookies() : cookies,
                expires: Date().addingTimeInterval(24 * 60))
            try localSession.save()

            status = "Synchronisation des données utiles…"
            let cleanPayloads = sanitizedEDImport(payloads) as? [String: Any] ?? [:]
            let res = try await api.edImport(cleanPayloads)
            if J.bool(res, "ok") == false, let err = J.optStr(res, "error"), !err.isEmpty {
                throw APIClient.APIError.workerError(err)
            }
            if let imported = J.dict(res["imported"]) {
                let missing = ["grades", "homeworks", "timetable"].filter { imported[$0] as? Bool != true }
                if !missing.isEmpty {
                    dataWarning = "Certaines données ÉcoleDirecte sont indisponibles (" + missing.joined(separator: ", ") + ")."
                } else {
                    dataWarning = nil
                }
            }
            // Identifiants déjà en Keychain et identiques → pas de question ;
            // sinon on demande le consentement avant de les enregistrer.
            // onDone est différé quand le prompt est affiché : complete()
            // part après accept/decline (ou à la fermeture de la sheet) —
            // sinon la sheet se fermerait avant que l'utilisateur puisse
            // répondre et le consentement ne serait jamais vu.
            // En mode silencieux les identifiants viennent du Keychain :
            // le prompt de consentement est sauté par construction.
            if silent || (Keychain.read("ed_username") == user && Keychain.read("ed_password") == pass) {
                credentialPrompt = false
            } else {
                pendingCreds = (user, pass)
                credentialPrompt = true
            }
            phase = .done
            status = "Session ÉcoleDirecte rétablie — données synchronisées."
            if !credentialPrompt { complete() }
        } catch {
            fail(error.localizedDescription)
        }
    }

    // MARK: - QCM continuation

    private func waitQCMChoice() async -> Int {
        await withCheckedContinuation { cont in
            qcmContinuation = cont
        }
    }

    func chooseQCM(_ index: Int) {
        qcmContinuation?.resume(returning: index)
        qcmContinuation = nil
        // Le panneau disparaît aussitôt — la suite du flow affiche son propre statut.
        qcmQuestion = ""
        qcmOptions = []
        phase = .running
    }

    func cancelQCM() {
        qcmContinuation?.resume(returning: -1)
        qcmContinuation = nil
        qcmQuestion = ""
        qcmOptions = []
        phase = .idle
    }
}

// MARK: - Sheet UI

struct EDReconnectSheet: View {
    @ObservedObject var model: EDReconnectModel
    @Environment(\.dismiss) private var dismiss
    @State private var showInstructions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if model.phase == .qcm { qcmPanel } else { fullPanel }
                    if !model.status.isEmpty {
                        HStack(spacing: 8) {
                            if model.phase == .running { ProgressView().controlSize(.small) }
                            Text(model.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let err = model.error {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                            Text(err).font(.footnote).multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(AppTheme.uiDanger)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.uiDanger.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if model.phase == .done {
                        if model.credentialPrompt {
                            credentialConsentCard
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text("Connecté — les données ont été synchronisées.")
                                    .font(.subheadline)
                            }
                        }
                        Button("Fermer") { dismiss() }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .navigationTitle("Reconnecter ÉcoleDirecte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { model.cancelQCM(); dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Si l'utilisateur ferme la sheet pendant que le consentement
        // d'identifiants est affiché (phase .done), on termine quand même :
        // le parent recharge le planning. On ne complète PAS sur les autres
        // phases — sinon fermer la sheet ouverte automatiquement sur session
        // froide relancerait load() → cold → réouverture en boucle.
        .onDisappear {
            if model.phase == .done { model.complete() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2.weight(.semibold))
                .foregroundStyle(AppTheme.uiAccent)
            VStack(alignment: .leading, spacing: 6) {
                Text("ÉcoleDirecte bloque nos serveurs")
                    .font(.headline)
                Text("L'app peut faire toute la connexion elle-même depuis ton iPhone — entre juste tes identifiants ÉcoleDirecte, l'app gère le reste (GTK, 2FA, données).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    /// Consentement post-connexion : enregistrer identifiant + mot de passe
    /// ED dans le Trousseau de l'appareil pour les prochaines reconnexions.
    private var credentialConsentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Connecté — les données ont été synchronisées.")
                    .font(.subheadline)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("Enregistrer tes identifiants ÉcoleDirecte ?", systemImage: "key.fill")
                    .font(.headline)
                Text("Identifiant : \(model.username)")
                    .font(.subheadline)
                Text("Mot de passe : ••••••••")
                    .font(.subheadline)
                Text("Ils seront conservés dans le Trousseau de l'appareil pour les prochaines reconnexions — jamais envoyés à des serveurs Lumaris.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(AppTheme.uiLine, lineWidth: 1)
            )
            HStack(spacing: 10) {
                Button("Ignorer") { model.declineCredentialSave() }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                Button("Enregistrer") { model.acceptCredentialSave() }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var fullPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            edField(icon: "person.fill") {
                TextField("Identifiant ÉcoleDirecte", text: $model.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .foregroundStyle(AppTheme.uiText)
            }
            edField(icon: "lock.fill") {
                SecureField("Mot de passe", text: $model.password)
                    .foregroundStyle(AppTheme.uiText)
            }
            Button {
                model.startFull()
            } label: {
                Group {
                    if model.phase == .running {
                        ProgressView()
                    } else {
                        Label("Tout connecter", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.phase == .running || model.username.isEmpty || model.password.isEmpty)
        }
        .padding(16)
        .background {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                    )
            }
        }
    }

    /// Champ de saisie « liquid glass » — glassEffect sur iOS 26, matériau
    /// dépoli en dessous (même pattern que themeCard dans Components.swift).
    private func edField<Content: View>(icon: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.uiAccent)
                .frame(width: 20)
            content()
                .font(.body)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                    )
            }
        }
    }

    private var qcmPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.qcmQuestion)
                .font(.headline)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                )
            ForEach(model.qcmOptions.indices, id: \.self) { i in
                Button {
                    model.chooseQCM(i)
                } label: {
                    HStack(spacing: 12) {
                        Text(String(UnicodeScalar(65 + i)!))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.uiAccent)
                            .frame(width: 28, height: 28)
                            .background(AppTheme.uiAccent.opacity(0.15), in: Circle())
                        Text(model.qcmOptions[i])
                            .font(.body)
                            .foregroundStyle(AppTheme.uiText)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.uiMuted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Button("Annuler") { model.cancelQCM() }
                .font(.subheadline).foregroundStyle(AppTheme.uiMuted)
                .frame(maxWidth: .infinity)
        }
    }
}
