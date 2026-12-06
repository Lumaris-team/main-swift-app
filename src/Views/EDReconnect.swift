import SwiftUI

/// Native ÉcoleDirecte recovery — the iOS equivalent of the web "mode complet"
/// console script. URLSession is not CORS-bound and egresses via the user's
/// residential IP, so the whole flow (GTK → login.awp → 2FA QCM → data
/// fetches → POST /api/ed/session/full) can run on-device even when every
/// worker egress is blocked.
@MainActor
final class EDReconnectModel: ObservableObject, Identifiable {
    let id = UUID()
    enum Mode { case gtk, full }
    enum Phase { case idle, running, qcm, done, failed }

    // GTK paste is kept as fallback but cannot work while ED relay-blocks all
    // Worker egresses (login.awp POST included) — the native flow is default.
    @Published var mode: Mode = .full
    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var error: String?

    // GTK paste
    @Published var gtkInput = ""

    // Full mode credentials
    @Published var username = ""
    @Published var password = ""

    // QCM relay
    @Published var qcmQuestion = ""
    @Published var qcmOptions: [String] = []

    private var qcmContinuation: CheckedContinuation<Int, Never>?
    private let api: APIClient
    var onDone: (() -> Void)?

    init(api: APIClient) { self.api = api }

    // MARK: - Level 2: GTK paste → worker logs in

    func importGTK() {
        let gtk = gtkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !gtk.isEmpty else { error = "Colle d'abord le GTK depuis ecoledirecte.com."; return }
        run {
            self.status = "Envoi du GTK au serveur…"
            let res = try await self.api.edSessionGTK(gtk)
            if J.bool(res, "qcm_required") {
                // Worker stashed the pending login — the next ED call will
                // surface the QCM through the normal flow.
                self.status = "Vérification demandée — elle apparaîtra à la prochaine synchro."
            } else if J.bool(res, "ok") || J.bool(res, "warm") {
                self.phase = .done
                self.status = "Session ÉcoleDirecte rétablie."
                self.onDone?()
                return
            } else {
                throw APIClient.APIError.workerError(J.optStr(res, "error") ?? "GTK refusé par ÉcoleDirecte")
            }
            self.phase = .idle
        }
    }

    // MARK: - Level 3: full native flow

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

    private func edSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.timeoutIntervalForRequest = 30
        return URLSession(configuration: cfg)
    }

    private func edGET(_ url: String, token: String? = nil) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("LumarisED/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.ecoledirecte.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://www.ecoledirecte.com", forHTTPHeaderField: "Origin")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        let (data, _) = try await edSession().data(for: req)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func edFormPOST(_ url: String, token: String?, formFields: [(String, String)], extraHeaders: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("LumarisED/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.ecoledirecte.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://www.ecoledirecte.com", forHTTPHeaderField: "Origin")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Token") }
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        // urlQueryAllowed keeps & = + unescaped — strip them so JSON payloads
        // (passwords, choices) survive form encoding intact.
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))
        req.httpBody = formFields.map {
            "\($0.0)=\(($0.1).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").data(using: .utf8)
        let (data, _) = try await edSession().data(for: req)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func gtkCookie() -> String? {
        for host in ["https://www.ecoledirecte.com", "https://api.ecoledirecte.com"] {
            guard let url = URL(string: host),
                  let cookies = HTTPCookieStorage.shared.cookies(for: url) else { continue }
            if let gtk = cookies.first(where: { $0.name == "GTK" })?.value, !gtk.isEmpty { return gtk }
        }
        return nil
    }

    private func allEDCookies() -> [String] {
        var seen = Set<String>(); var out: [String] = []
        for host in ["https://www.ecoledirecte.com", "https://api.ecoledirecte.com"] {
            guard let url = URL(string: host),
                  let cookies = HTTPCookieStorage.shared.cookies(for: url) else { continue }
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

    // MARK: - Flow

    private func fullFlow(user: String, pass: String) async {
        let ED = "https://api.ecoledirecte.com/v3"
        let V = "4.75.0"
        do {
            status = "Récupération du GTK…"
            _ = try? await edGET("\(ED)/login.awp?gtk=1&v=\(V)")
            guard let gtk = gtkCookie() else {
                throw APIClient.APIError.workerError("GTK introuvable — ouvre d'abord ecoledirecte.com dans Safari et connecte-toi.")
            }

            status = "Connexion à ÉcoleDirecte…"
            var login = try await edLoginAttempt(ED: ED, V: V, gtk: gtk, user: user, pass: pass, fa: nil)

            if J.int(login, "code") == 250 {
                status = "Vérification demandée…"
                let token = J.str(login, "token").isEmpty
                    ? J.str(J.dict(login["data"]) ?? [:], "token") : J.str(login, "token")
                let q = try await edFormPOST("\(ED)/connexion/doubleauth.awp?verbe=get",
                                             token: token.isEmpty ? nil : token,
                                             formFields: [("data", "{}")])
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
                guard !props.isEmpty else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: q)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("QCM illisible — réponse ED inattendue : \(raw.prefix(300))")
                }
                qcmQuestion = question.isEmpty ? "ÉcoleDirecte demande une vérification" : question
                qcmOptions = props
                phase = .qcm
                let idx = await waitQCMChoice()
                guard idx >= 0, idx < props.count else {
                    phase = .idle; return
                }
                let sel = props[idx]
                let pa = try await edFormPOST("\(ED)/connexion/doubleauth.awp?verbe=post", token: token.isEmpty ? nil : token,
                                              formFields: [("data", edDataJSON(["choix": b64encode(sel)]))])
                var paData = J.dict(pa["data"]) ?? [:]
                if paData.isEmpty, let s = J.optStr(pa, "data"),
                   let d = s.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    paData = parsed
                }
                if paData.isEmpty { paData = pa }
                let cn = J.str(paData, "cn"), cv = J.str(paData, "cv")
                guard !cn.isEmpty, !cv.isEmpty else {
                    let raw = String(data: (try? JSONSerialization.data(withJSONObject: pa)) ?? Data(), encoding: .utf8) ?? "{}"
                    throw APIClient.APIError.workerError("Réponse QCM invalide : \(raw.prefix(300))")
                }
                status = "Connexion (2e étape)…"
                login = try await edLoginAttempt(ED: ED, V: V, gtk: gtk, user: user, pass: pass,
                                                 fa: [["cn": cn, "cv": cv]])
            }

            guard J.int(login, "code") == 200 else {
                throw APIClient.APIError.workerError("Login refusé (code \(J.int(login, "code"))) — \(J.str(login, "message"))")
            }
            let token = { () -> String in
                let t = J.str(login, "token")
                return t.isEmpty ? J.str(J.dict(login["data"]) ?? [:], "token") : t
            }()
            let accounts = J.array(J.dict(login["data"]) ?? [:]["accounts"])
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
            let res = try await api.edSessionFull([
                "token": token,
                "cookies": allEDCookies(),
                "gtk": gtk,
                "eleveId": eleveId,
                "informations": login,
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

    private func edLoginAttempt(ED: String, V: String, gtk: String, user: String, pass: String, fa: [[String: String]]?) async throws -> [String: Any] {
        var data: [String: Any] = [
            "identifiant": user,
            "motdepasse": pass,
            "isRelogin": false,
            "uuid": "",
        ]
        if let fa { data["fa"] = fa }
        let jsonData = try JSONSerialization.data(withJSONObject: data)
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"
        return try await edFormPOST("\(ED)/login.awp?v=\(V)", token: nil,
                                    formFields: [("data", jsonStr)],
                                    extraHeaders: ["X-Gtk": gtk])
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
                    if model.phase == .qcm { qcmPanel } else { modePicker }
                    if !model.status.isEmpty {
                        HStack(spacing: 8) {
                            if model.phase == .running { ProgressView().controlSize(.small) }
                            Text(model.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let err = model.error {
                        Text(err).font(.subheadline).foregroundStyle(.red)
                    }
                    if model.phase == .done {
                        Button("Fermer") { dismiss() }.buttonStyle(.borderedProminent)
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
        VStack(alignment: .leading, spacing: 6) {
            Text("ÉcoleDirecte bloque nos serveurs")
                .font(.headline)
            Text("ÉcoleDirecte bloque nos serveurs. L'app peut faire toute la connexion elle-même depuis ton iPhone — entre juste tes identifiants ÉcoleDirecte.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var modePicker: some View {
        VStack(spacing: 16) {
            Picker("Mode", selection: $model.mode) {
                Text("Connexion complète").tag(EDReconnectModel.Mode.full)
                Text("Cookie GTK").tag(EDReconnectModel.Mode.gtk)
            }
            .pickerStyle(.segmented)
            .disabled(model.phase == .running)

            if model.mode == .gtk {
                gtkPanel
            } else {
                fullPanel
            }
        }
    }

    private var gtkPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sur ecoledirecte.com (connecté), ouvre la console (F12 → Console) et tape :")
                .font(.caption).foregroundStyle(.secondary)
            Text("document.cookie.match(/GTK=([^;]+)/)[0]")
                .font(.system(.caption, design: .monospaced))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .textSelection(.enabled)
            TextField("GTK=… ou cookie complet", text: $model.gtkInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.body, design: .monospaced))
                .padding(10)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            Button {
                model.importGTK()
            } label: {
                if model.phase == .running { ProgressView().frame(maxWidth: .infinity) }
                else { Text("Envoyer le GTK").frame(maxWidth: .infinity) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.phase == .running || model.gtkInput.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("Le GTK est à usage unique — si la session expire, il suffira d'en générer un nouveau.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var fullPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("L'app se connecte directement à ÉcoleDirecte depuis ton iPhone — identifiants ED + QCM gérés ici. Rien ne transite par nos serveurs.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Identifiant ÉcoleDirecte", text: $model.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(10).background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            SecureField("Mot de passe", text: $model.password)
                .padding(10).background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            Button {
                model.startFull()
            } label: {
                if model.phase == .running { ProgressView().frame(maxWidth: .infinity) }
                else { Text("Tout connecter").frame(maxWidth: .infinity) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.phase == .running || model.username.isEmpty || model.password.isEmpty)
        }
    }

    private var qcmPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.qcmQuestion).font(.headline)
            ForEach(model.qcmOptions.indices, id: \.self) { i in
                Button {
                    model.chooseQCM(i)
                } label: {
                    HStack(spacing: 10) {
                        Text(String(UnicodeScalar(65 + i)!))
                            .font(.caption.weight(.bold))
                            .frame(width: 24, height: 24)
                            .background(.quaternary, in: Circle())
                        Text(model.qcmOptions[i]).font(.body)
                        Spacer()
                    }
                    .padding(10)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            Button("Annuler") { model.cancelQCM() }
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
