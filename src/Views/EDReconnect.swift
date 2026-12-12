import SwiftUI

/// Native ÉcoleDirecte recovery — the iOS equivalent of the web "mode complet"
/// console script. URLSession is not CORS-bound and egresses via the user's
/// residential IP, so the whole flow (GTK → login.awp → 2FA QCM → data
/// fetches → POST /api/ed/session/full) can run on-device even when every
/// worker egress is blocked.
@MainActor
final class EDReconnectModel: ObservableObject, Identifiable {
    let id = UUID()
    enum Phase { case idle, running, qcm, done, failed }

    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var error: String?

    // Credentials — the whole ED flow (GTK → login → 2FA QCM → data) runs
    // natively on-device; nothing GTK-related is ever shown to the user.
    @Published var username = ""
    @Published var password = ""

    // QCM relay
    @Published var qcmQuestion = ""
    @Published var qcmOptions: [String] = []

    private var qcmContinuation: CheckedContinuation<Int, Never>?
    private let api: APIClient
    var onDone: (() -> Void)?

    init(api: APIClient) { self.api = api }

    // MARK: - Native flow

    func startFull() {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = password
        guard !u.isEmpty, !p.isEmpty else { error = "Identifiant et mot de passe requis."; return }
        run { await self.fullFlow(user: u, pass: p) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        phase = .running; error = nil; status = ""
        Task {
            do { try await work() } catch { self.fail(error.localizedDescription) }
        }
    }

    private func fail(_ message: String) {
        phase = .failed
        error = message
        status = ""
    }

    // ---------- ED HTTP helpers (native URLSession, residential IP) ----------

    private struct EDCredentials { var user: String; var pass: String }

    // Même User-Agent que le worker ED (edUserAgent() dans informations.ts).
    private let edUA = "Lumaris-Dashboard/1.0 (+https://lumaris.fr)"

    private struct EDHTTPResult {
        var json: [String: Any]
        var xToken: String
    }

    // Jar de cookies dédié au flux ED — équivalent du tableau `cookies[]`
    // que le worker construit depuis les Set-Cookie. Privé (pas .shared) :
    // pas de cookies périmés d'autres sessions, et URLSession les attache
    // automatiquement comme le header Cookie explicite du worker.
    private let edCookieStore = HTTPCookieStorage()

    private func edSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = edCookieStore
        cfg.httpShouldSetCookies = true
        cfg.timeoutIntervalForRequest = 30
        return URLSession(configuration: cfg)
    }

    private func edGET(_ url: String, token: String? = nil) async throws -> (json: [String: Any], response: HTTPURLResponse?, body: String) {
        var req = URLRequest(url: URL(string: url)!)
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(edUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.ecoledirecte.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://www.ecoledirecte.com", forHTTPHeaderField: "Origin")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        let (data, response) = try await edSession().data(for: req)
        harvestSetCookies(response as? HTTPURLResponse, url: url)
        let body = String(data: data.prefix(600), encoding: .utf8) ?? ""
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return (json, response as? HTTPURLResponse, body)
    }

    // Le jar peut ignorer des Set-Cookie exotiques — on réinjecte tout ce que
    // HTTPCookie sait parser depuis les en-têtes bruts (miroir du worker qui
    // garde les en-têtes tels quels).
    private func harvestSetCookies(_ response: HTTPURLResponse?, url: String) {
        guard let response, let u = URL(string: url) else { return }
        for header in setCookieHeaders(response) {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: u) {
                edCookieStore.setCookie(cookie)
            }
        }
    }

    private func edFormPOST(_ url: String, token: String?, formFields: [(String, String)], extraHeaders: [String: String] = [:]) async throws -> [String: Any] {
        try await edPost(url, token: token, formFields: formFields, extraHeaders: extraHeaders, browserHeaders: true).json
    }

    // Miroir des appels edFetch du worker : headers identiques à
    // informations.ts. browserHeaders=false reproduit le verbe=post du QCM
    // (Content-Type + X-Token + Cookie + UA uniquement, pas de Referer/Origin).
    private func edPost(_ url: String, token: String?, formFields: [(String, String)], extraHeaders: [String: String] = [:], browserHeaders: Bool = true) async throws -> EDHTTPResult {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if browserHeaders {
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            req.setValue("https://www.ecoledirecte.com/", forHTTPHeaderField: "Referer")
            req.setValue("https://www.ecoledirecte.com", forHTTPHeaderField: "Origin")
        }
        req.setValue(edUA, forHTTPHeaderField: "User-Agent")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        // urlQueryAllowed keeps & = + unescaped — strip them so JSON payloads
        // (passwords, choices) survive form encoding intact.
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))
        req.httpBody = formFields.map {
            "\($0.0)=\(($0.1).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await edSession().data(for: req)
        harvestSetCookies(response as? HTTPURLResponse, url: url)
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
        return EDHTTPResult(json: json, xToken: xToken)
    }

    private func gtkCookie() -> String? {
        for host in ["https://www.ecoledirecte.com", "https://api.ecoledirecte.com", "https://ecoledirecte.com"] {
            guard let url = URL(string: host),
                  let cookies = edCookieStore.cookies(for: url) else { continue }
            if let gtk = cookies.first(where: { $0.name == "GTK" })?.value, !gtk.isEmpty { return gtk }
        }
        return nil
    }

    private func allEDCookies() -> [String] {
        var seen = Set<String>(); var out: [String] = []
        for host in ["https://www.ecoledirecte.com", "https://api.ecoledirecte.com", "https://ecoledirecte.com"] {
            guard let url = URL(string: host),
                  let cookies = edCookieStore.cookies(for: url) else { continue }
            for c in cookies {
                let pair = "\(c.name)=\(c.value)"
                if !seen.contains(pair) { seen.insert(pair); out.append(pair) }
            }
        }
        return out
    }

    private func b64encode(_ s: String) -> String {
        Data(s.utf8).base64EncodedString()
    }

    private func b64decode(_ s: String) -> String {
        guard let d = Data(base64Encoded: s) else { return s }
        return String(data: d, encoding: .utf8) ?? s
    }

    private func edDataJSON(_ obj: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: obj)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    // Miroir de fetchGtk() dans informations.ts : GET login.awp?gtk=1 puis
    // lecture des cookies déposés. Le worker lit les en-têtes Set-Cookie en
    // brut — on fait pareil ici : HTTPCookieStorage peut ignorer le cookie
    // (attributs exotiques), donc on le parse et l'injecte manuellement.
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
            if gtkCookie() == nil {
                for header in lastHeaders {
                    if let gtk = cookieValue("GTK", in: header) {
                        injectCookie(name: "GTK", value: gtk, from: header)
                        break
                    }
                }
            }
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

    private func cookieValue(_ name: String, in setCookie: String) -> String? {
        // « NAME=value » en début d'en-tête ou après « ; » / « , » — les
        // en-têtes Set-Cookie fusionnés collent les paires par des virgules.
        let pattern = "(?:^|[;,]\\s*)\(NSRegularExpression.escapedPattern(for: name))=([^;,\\s]+)"
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: setCookie, range: NSRange(setCookie.startIndex..., in: setCookie)),
              let r = Range(m.range(at: 1), in: setCookie) else { return nil }
        return String(setCookie[r])
    }

    private func injectCookie(name: String, value: String, from setCookie: String) {
        // Le domaine doit commencer par « . » : sans lui, HTTPCookie le
        // traite comme host-only et cookies(for: api.ecoledirecte.com) ne
        // le retrouve jamais — GTK « absent du jar » alors qu'il est là.
        var domain = cookieAttr("Domain", in: setCookie) ?? ".ecoledirecte.com"
        if !domain.hasPrefix(".") { domain = "." + domain }
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .path: cookieAttr("Path", in: setCookie) ?? "/",
            .domain: domain,
        ]
        if let exp = cookieAttr("Expires", in: setCookie) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let d = f.date(from: exp) { props[.expires] = d }
        }
        if setCookie.range(of: "Secure", options: .caseInsensitive) != nil { props[.secure] = "TRUE" }
        if let cookie = HTTPCookie(properties: props) {
            edCookieStore.setCookie(cookie)
        }
    }

    private func cookieAttr(_ name: String, in setCookie: String) -> String? {
        for part in setCookie.split(separator: ";").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame {
                var v = kv[1].trimmingCharacters(in: .whitespaces)
                // En-têtes Set-Cookie fusionnés : « domain=x.com, AUTRE=y » —
                // couper avant le prochain « , NOM= » sans toucher aux dates
                // « Sat, 12 Dec … » (pas de « = » après le nom de mois).
                if let r = v.range(of: ",\\s*[A-Za-z0-9_!#$%&'*+\\-.^`|~]+=", options: .regularExpression) {
                    v = String(v[..<r.lowerBound])
                }
                return v
            }
        }
        return nil
    }

    // Miroir de edLogin() : POST login.awp avec data={identifiant,motdepasse,
    // isRelogin:false,uuid[,fa]} + X-Gtk + Cookie explicites ; token = header
    // « x-token » sinon json.token (comme tokenFromHeader côté worker).
    private func edLoginAttempt(ED: String, V: String, gtk: String, user: String, pass: String, fa: [[String: String]]?) async throws -> (json: [String: Any], token: String) {
        var data: [String: Any] = [
            "identifiant": user,
            "motdepasse": pass,
            "isRelogin": false,
            "uuid": "",
        ]
        if let fa { data["fa"] = fa }
        let jsonData = try JSONSerialization.data(withJSONObject: data)
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"
        // Cookie header = auto-attached depuis edCookieStore (jar privé) —
        // équivalent du `Cookie: cookies.join("; ")` explicite du worker.
        let res = try await edPost("\(ED)/login.awp?v=\(V)", token: nil,
                                   formFields: [("data", jsonStr)],
                                   extraHeaders: ["X-Gtk": gtk])
        let jsonToken = J.str(res.json, "token")
        let dataToken = J.str(J.dict(res.json["data"]) ?? [:], "token")
        let token = !res.xToken.isEmpty ? res.xToken : (!jsonToken.isEmpty ? jsonToken : dataToken)
        return (res.json, token)
    }

    // MARK: - Flow

    private func fullFlow(user: String, pass: String) async {
        let ED = "https://api.ecoledirecte.com/v3"
        let V = "4.75.0"
        do {
            // Jar propre à chaque tentative — comme le worker qui repart
            // d'un fetchGtk frais (pas de cookies d'un essai précédent).
            edCookieStore.removeCookies(since: .distantPast)
            status = "Récupération du GTK…"
            var gtkRes = try await fetchGtk(ED: ED, V: V)

            status = "Connexion à ÉcoleDirecte…"
            var login = try await edLoginAttempt(ED: ED, V: V, gtk: gtkRes.gtk, user: user, pass: pass, fa: nil)
            var loginJSON = login.json
            var token = login.token
            var gtk = gtkRes.gtk
            var cookies = gtkRes.cookies

            if J.int(loginJSON, "code") == 250 {
                guard !token.isEmpty else {
                    throw APIClient.APIError.workerError("Token absent sur le login 250: \(String(data: (try? JSONSerialization.data(withJSONObject: loginJSON)) ?? Data(), encoding: .utf8) ?? "{}")")
                }
                status = "Vérification demandée…"
                // verbe=get — mêmes headers que EDinformations (X-Token + Cookie).
                let qRes = try await edPost("\(ED)/connexion/doubleauth.awp?verbe=get",
                                            token: token.isEmpty ? nil : token,
                                            formFields: [("data", "{}")])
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
                qcmQuestion = question
                qcmOptions = props
                phase = .qcm
                let idx = await waitQCMChoice()
                guard idx >= 0, idx < props.count else {
                    phase = .idle; return
                }
                let sel = props[idx]
                // verbe=post — miroir de completeQCMLogin : headers minimaux
                // (Content-Type + X-Token + Cookie + UA, pas de Referer/Origin).
                status = "Validation 2FA…"
                let paRes = try await edPost("\(ED)/connexion/doubleauth.awp?verbe=post",
                                             token: token.isEmpty ? nil : token,
                                             formFields: [("data", edDataJSON(["choix": b64encode(sel)]))],
                                             browserHeaders: false)
                let pa = paRes.json
                guard J.int(pa, "code") == 200,
                      let paData = J.dict(pa["data"]),
                      !J.str(paData, "cn").isEmpty, !J.str(paData, "cv").isEmpty else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: pa)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("Échec QCM : \(raw.prefix(300))")
                }
                let cn = J.str(paData, "cn"), cv = J.str(paData, "cv")

                // Re-login avec les facteurs fa — getGtk refait un gtk=1 frais
                // comme côté worker (fallback GTK précédent si échec).
                status = "Connexion (2e étape)…"
                if let fresh = try? await fetchGtk(ED: ED, V: V) {
                    gtkRes = fresh
                }
                gtk = gtkRes.gtk; cookies = gtkRes.cookies
                let relogin = try await edLoginAttempt(ED: ED, V: V, gtk: gtk, user: user, pass: pass,
                                                       fa: [["cn": cn, "cv": cv]])
                loginJSON = relogin.json
                token = relogin.token
            }

            guard J.int(loginJSON, "code") == 200 else {
                throw APIClient.APIError.workerError("Login failed with code \(J.int(loginJSON, "code")) — \(J.str(loginJSON, "message"))")
            }
            if token.isEmpty { token = J.str(loginJSON, "token") }
            let accounts = J.array(J.dict(loginJSON["data"]) ?? [:]["accounts"])
            let eleveId = J.int(accounts.first ?? [:], "id")
            guard !token.isEmpty, eleveId > 0 else {
                throw APIClient.APIError.workerError("Session ED incomplète.")
            }

            status = "Récupération des données…"
            let now = Date()
            let year = Calendar.current.component(.month, from: now) >= 9
                ? Calendar.current.component(.year, from: now)
                : Calendar.current.component(.year, from: now) - 1
            var payloads: [String: Any] = [:]
            payloads["timetable"] = try await edFormPOST("\(ED)/eleves/\(eleveId)/emploidutemps.awp?verbe=get",
                token: token, formFields: [("data", edDataJSON(["dateDebut": "\(year)-09-01", "dateFin": "\(year + 1)-08-31", "avecTrous": true]))])
            payloads["homeworks"] = try await edFormPOST("\(ED)/Eleves/\(eleveId)/cahierdetexte.awp?verbe=get",
                token: token, formFields: [("data", edDataJSON(["anneeScolaire": ""]))])
            let notes = try await edFormPOST("\(ED)/eleves/\(eleveId)/notes.awp?verbe=get",
                token: token, formFields: [("data", edDataJSON(["anneeScolaire": ""]))])
            // timeline.awp is a GET with a JSON `data` body on the web — emulate
            // with a POST form call which ED also accepts for verbe=get.
            let timeline = try await edFormPOST("\(ED)/eleves/\(eleveId)/timeline.awp?verbe=get",
                token: token, formFields: [("data", "{}")])
            payloads["grades"] = ["notes": notes, "timeline": timeline]

            status = "Envoi au serveur Lumaris…"
            // Même shape de session que le worker : {json, gtk, cookies, token}
            // + eleveId — EDimportSession lit body.json (pas informations).
            let res = try await api.edSessionFull([
                "token": token,
                "cookies": cookies.isEmpty ? allEDCookies() : cookies,
                "gtk": gtk,
                "eleveId": eleveId,
                "json": loginJSON,
                "informations": loginJSON,
                "payloads": payloads,
            ])
            if J.bool(res, "ok") == false, let err = J.optStr(res, "error"), !err.isEmpty {
                throw APIClient.APIError.workerError(err)
            }
            phase = .done
            status = "Session ÉcoleDirecte rétablie — données synchronisées."
            onDone?()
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
    }

    func cancelQCM() {
        qcmContinuation?.resume(returning: -1)
        qcmContinuation = nil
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
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Connecté — les données ont été synchronisées.")
                                .font(.subheadline)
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
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(colors: [AppTheme.uiAccent, AppTheme.uiAccentStrong],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 52, height: 52)
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("ÉcoleDirecte bloque nos serveurs")
                    .font(.headline)
                Text("L'app peut faire toute la connexion elle-même depuis ton iPhone — entre juste tes identifiants ÉcoleDirecte, l'app gère le reste (GTK, 2FA, données).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var fullPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            edField(icon: "person.fill") {
                TextField("Identifiant ÉcoleDirecte", text: $model.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            edField(icon: "lock.fill") {
                SecureField("Mot de passe", text: $model.password)
            }
            Button {
                model.startFull()
            } label: {
                ZStack {
                    if model.phase == .running {
                        ProgressView().tint(.white)
                    } else {
                        Label("Tout connecter", systemImage: "arrow.triangle.2.circlepath")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    LinearGradient(colors: [AppTheme.uiAccent, AppTheme.uiAccentStrong],
                                   startPoint: .leading, endPoint: .trailing)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(model.phase == .running || model.username.isEmpty || model.password.isEmpty)
            .opacity(model.phase == .running || model.username.isEmpty || model.password.isEmpty ? 0.55 : 1)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.uiLine, lineWidth: 1)
        )
    }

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
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.uiLine, lineWidth: 1)
        )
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
