import Foundation

/// Authenticated API client for the per-account main-client-worker.
/// Mirrors `authedFetch` in lib/auth.js: Bearer JWT, one silent renewal on 401.
@MainActor
final class APIClient {
    let auth: AuthManager

    private let account: String?
    var isCurrentAccount: Bool { account != nil && account == auth.username && auth.isAuthenticated }

    init(auth: AuthManager) {
        self.auth = auth
        account = auth.username
    }

    enum APIError: LocalizedError {
        case notAuthenticated
        case http(Int, String)
        case workerError(String)
        case badResponse
        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return "Session expirée — reconnectez-vous."
            case .http(let code, let msg): return Self.readable(msg) ?? Self.message(for: code)
            case .workerError(let msg): return Self.readable(msg) ?? Self.message(for: 500)
            case .badResponse: return Self.message(for: 500)
            }
        }

        /// Les codes techniques du serveur (« service_unavailable ») ne sont
        /// jamais affichés ; les phrases destinées à l’élève le restent.
        private static func readable(_ message: String) -> String? {
            message.isEmpty || message.range(of: #"^[A-Za-z0-9_.:-]+$"#, options: .regularExpression) != nil ? nil : message
        }

        private static func message(for code: Int) -> String {
            switch code {
            case 401: return "Session expirée — reconnectez-vous."
            case 403: return "Cette action n’est pas autorisée avec ce compte."
            case 404: return "Cet élément est introuvable."
            case 413: return "Ce contenu est trop volumineux."
            case 429: return "Trop de demandes. Réessayez dans quelques minutes."
            default: return "Le service est momentanément indisponible. Réessayez dans un instant."
            }
        }
    }

    private enum FileUploadPayload {
        case data(Data)
        case file(URL)
    }

    /// Vrai pour les erreurs d'annulation (refresh interrompu, vue disparue,
    /// tâche SwiftUI annulée) — à ignorer : ce ne sont pas des pannes à
    /// afficher à l'utilisateur.
    static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    // MARK: - Core request

    /// Returns the decoded `resp` payload (the worker wraps everything in {resp}).
    @discardableResult
    func call(_ path: String, method: String = "POST", body: [String: Any]? = nil,
              extraHeaders: [String: String] = [:]) async throws -> Any? {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        // The web workspace owns session renewal — read its freshest JWT.
        // Fall back to the native session only when no web view exists.
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb
                ? await SessionBridge.shared.token(workerBase: base)
                : auth.jwt else {
            throw APIError.notAuthenticated
        }
        var request = try makeRequest(base: base, path: path, method: method, body: body, token: token, extraHeaders: extraHeaders)
        var (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            // JWT rejected — renew and retry, up to 2 channels: the web
            // workspace first (it owns renewals when alive), then the native
            // sessionId as fallback — a refused web JWT must not log out a
            // still-valid native session. RenewResult distingue refus
            // définitif (.rejected → déconnexion) et panne (.unreachable →
            // on RESTE connecté, l'erreur remonte et le prochain appel
            // réessaie).
            guard auth.workerBase == base else { throw APIError.notAuthenticated }
            var fresh = auth.jwt != token && auth.isJWTValid ? auth.jwt : nil
            if fresh == nil && viaWeb {
                fresh = await SessionBridge.shared.forceRenew(workerBase: base)
            }
            if fresh == nil {
                let outcome = await auth.exchange()
                guard auth.workerBase == base else { throw APIError.notAuthenticated }
                switch outcome {
                case .renewed: fresh = auth.jwt
                case .unreachable: throw APIError.http(401, "Renouvellement indisponible. Réessayez dans un instant.")
                case .rejected:
                    auth.signOut()
                    throw APIError.notAuthenticated
                }
            }
            guard let fresh, auth.workerBase == base else { throw APIError.notAuthenticated }
            request = try makeRequest(base: base, path: path, method: method, body: body, token: fresh, extraHeaders: extraHeaders)
            (data, response) = try await URLSession.shared.data(for: request)
        }

        guard isCurrentAccount else { throw APIError.notAuthenticated }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if path.hasPrefix("api/ed/"), http.statusCode == 409 { throw APIError.workerError("Reconnecte ÉcoleDirecte dans Lumaris.") }
        if http.statusCode >= 400 {
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error"))
        }
        if let resp = json?["resp"] {
            if let err = (resp as? [String: Any]).flatMap({ $0["error"] as? String }), !err.isEmpty {
                throw APIError.workerError(err)
            }
            return resp
        }
        return json
    }

    private func makeRequest(base: URL, path: String, method: String,
                             body: [String: Any]?, token: String,
                             extraHeaders: [String: String]) throws -> URLRequest {
        // File paths are already percent encoded by the endpoint helpers.
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL,
              url.host == base.host, url.scheme == base.scheme else { throw APIError.badResponse }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        // Luma can chain several reads before answering.
        req.timeoutInterval = path.hasPrefix("api/luma/") ? 90 : 30
        return req
    }

    // MARK: - Typed helpers

    func tasks(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/tasks/\(action)", body: payload)) ?? [:]
    }

    func subjects(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/subjects/\(action)", body: payload)) ?? [:]
    }

    /// GET /api/ed/<sub> — reads sanitized account mirrors; filter selects the compact shape.
    func ed(_ subpath: String, headers: [String: String] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/ed/\(subpath)", method: "GET", extraHeaders: headers)) ?? [:]
    }

    func edPost(_ subpath: String, _ payload: [String: Any]) async throws -> [String: Any] {
        J.dict(try await call("api/ed/\(subpath)", body: payload)) ?? [:]
    }

    /// POST /api/ed/import — only sanitized grades, homework and timetable data.
    @discardableResult
    func edImport(_ payloads: [String: Any]) async throws -> [String: Any] {
        var body: [String: Any] = ["payloads": payloads]
        // Le serveur n’envoie pas d’alerte à l’appareil qui fait l’import :
        // celui-ci affiche lui-même les nouveautés reçues en réponse.
        if let token = PushManager.shared.currentToken { body["origin_token"] = token }
        let result = J.dict(try await call("api/ed/import", body: body)) ?? [:]
        await PushManager.shared.deliverImportEvents(J.array(J.dict(result["sync"])?["events"]), api: self)
        return result
    }

    /// POST /api/learning/<action> — chapters, flashcards, learn sessions.
    func learning(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        let result = J.dict(try await call("api/learning/\(action)", body: payload)) ?? [:]
        if let linkedTask = result["linked_task"] as? [String: Any] {
            await syncLinkedHomeworkIfAvailable(linkedTask)
        }
        return result
    }

    private func syncLinkedHomeworkIfAvailable(_ result: [String: Any]) async {
        guard let sync = result["ed_homework_sync"] as? [String: Any],
              let id = sync["id"] as? String,
              let done = sync["done"] as? Bool,
              let base = auth.workerBase else { return }
        if await EDSessionKeeper.shared.edRequestPauseMessage(api: self) == nil {
            do {
                try await EDDirectClient.setHomeworkDone(id: id, done: done, domain: DriveAccess.domain(for: base))
                if (try? await edPost("homeworks/done", ["id": id, "done": done])) == nil {
                    _ = try? await edPost("homeworks/queue-done", ["id": id, "done": done])
                }
                return
            } catch { /* Fall through and persist the desired state below. */ }
        }
        _ = try? await edPost("homeworks/queue-done", ["id": id, "done": done])
    }

    /// POST /api/quiz/<action> — LumaQuiz live-quiz creation (main worker).
    func quiz(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/quiz/\(action)", body: payload)) ?? [:]
    }

    /// GET /api/dump — full export of every D1 table (offline mirror source).
    func dump() async throws -> [String: Any] {
        J.dict(try await call("api/dump", method: "GET")) ?? [:]
    }

    /// GET /api/settings/stats → {ai, storage, d1, workers} — settings usage statistics.
    func stats() async throws -> [String: Any] {
        J.dict(try await call("api/settings/stats", method: "GET")) ?? [:]
    }

    // MARK: - Sections (hub pages)

    /// GET /api/settings/customization → {settings: {background_*, ...}}
    func customization() async throws -> [String: Any] {
        J.dict(try await call("api/settings/customization", method: "GET"))?["settings"] as? [String: Any] ?? [:]
    }

    /// POST /api/settings/customization — body {settings: {background_*...}}
    func saveCustomization(_ settings: [String: Any]) async throws {
        _ = try await call("api/settings/customization", method: "POST", body: ["settings": settings])
    }

    // MARK: - Workspace prefs (clé/valeur — mirrors settings/workspace.js)

    /// GET /api/settings/workspace → {prefs: {<setting>: {value, …}}}
    func workspacePrefs() async throws -> [String: Any] {
        J.dict(try await call("api/settings/workspace", method: "GET"))?["prefs"] as? [String: Any] ?? [:]
    }

    /// PUT /api/settings/workspace — upsert {setting, value}
    func workspacePrefPut(setting: String, value: Any) async throws {
        _ = try await call("api/settings/workspace", method: "PUT",
                           body: ["setting": setting, "value": value])
    }

    /// DELETE /api/settings/workspace — body {setting} removes the override
    func workspacePrefDelete(setting: String) async throws {
        _ = try await call("api/settings/workspace", method: "DELETE", body: ["setting": setting])
    }

    func lumaTurn(_ text: String, writePolicy: String = "confirm_written", initiative: String = "balanced", conversationId: String? = nil, conversationName: String? = "Luma", recent: [[String: String]] = []) async throws -> [String: Any] {
        var body: [String: Any] = ["text": text, "write_policy": writePolicy, "initiative": initiative]
        // No copy is kept by Lumaris: the app sends the last exchanges itself.
        if !recent.isEmpty { body["recent"] = recent }
        if let conversationId { body["conversation_id"] = conversationId }
        if let conversationName { body["conversation_name"] = conversationName }
        let first = J.dict(try await call("api/luma/turn", body: body)) ?? [:]
        guard first["type"] as? String == "research" else { return first }
        // First answer = what Luma wants to read; the second call reads it.
        if let plan = first["plan"] as? [String: Any] {
            body = ["text": text, "execute_plan": plan]
        } else {
            body["execute_turn_id"] = first["turn_id"] as? String ?? ""
            body["databases"] = first["databases"] as? [String] ?? []
            if let id = first["conversation_id"] as? String { body["conversation_id"] = id }
            if let name = first["conversation_name"] as? String { body["conversation_name"] = name }
        }
        return J.dict(try await call("api/luma/turn", body: body)) ?? [:]
    }

    /// Luma's voice. The short first sentences stay on the device so that they
    /// start at once; replies are never written to disk.
    func lumaSpeech(_ text: String) async throws -> Data {
        let file = LumaPhrases.cacheFile(for: text)
        if let file, let saved = try? Data(contentsOf: file) { return saved }
        guard let response = J.dict(try await call("api/luma/speak", body: ["text": text])),
              let encoded = response["audio"] as? String,
              let data = Data(base64Encoded: encoded), !data.isEmpty else { throw APIError.badResponse }
        if let file {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return data
    }

    func preloadLumaPhrases(parent: Bool) async {
        for text in LumaPhrases.all(parent: parent) {
            guard !Task.isCancelled, (try? await lumaSpeech(text)) != nil else { return }
        }
    }

    /// Questions parents may ask Luma (student account only).
    func lumaParentQuota() async throws -> LumaParentQuota {
        let raw = J.dict(try await call("api/luma/parent-quota", method: "GET")) ?? [:]
        return LumaParentQuota(limit: (raw["limit"] as? NSNumber)?.intValue,
                               period: raw["period"] as? String == "week" ? "week" : "day",
                               used: (raw["used"] as? NSNumber)?.intValue ?? 0)
    }

    func lumaParentQuotaPut(_ quota: LumaParentQuota) async throws {
        let limit: Any = quota.limit.map { $0 as Any } ?? NSNull()
        try await workspacePrefPut(setting: "luma.parent.quota", value: ["limit": limit, "period": quota.period])
    }

    func lumaHistory() async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/luma/history", method: "GET"))?["messages"])
    }

    func lumaConversations() async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/luma/conversations", method: "GET"))?["conversations"])
    }

    func lumaConversation(_ id: String) async throws -> [String: Any] {
        J.dict(try await call("api/luma/conversations/\(id)", method: "GET")) ?? [:]
    }

    func lumaConfirm(_ id: String, confirm: Bool) async throws -> [String: Any] {
        J.dict(try await call("api/luma/confirm", body: ["id": id, "confirm": confirm])) ?? [:]
    }

    func lumaReset(conversationId: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let conversationId { body["conversation_id"] = conversationId }
        _ = try await call("api/luma/reset", body: body)
    }

    /// GET /api/settings/ai-models?provider=… → catalogue live du compte (vide si absent).
    func aiModelCatalog(provider: String) async throws -> [AIModelOption] {
        let raw = try await call("api/settings/ai-models?provider=\(provider)", method: "GET")
        guard let dict = J.dict(raw), JSONSerialization.isValidJSONObject(dict) else { return [] }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(AIModelCatalog.self, from: data).models ?? []
    }

    func aiProviderDirectory() async throws -> [AIProviderOption] {
        let raw = try await call("api/settings/ai-providers", method: "GET")
        guard let dict = J.dict(raw), JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict) else { return [] }
        return (try? JSONDecoder().decode(AIProviderDirectory.self, from: data).providers) ?? []
    }

    /// GET /api/websites — saved websites [{name, url, ...}].
    func websites() async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/websites/", method: "GET"))?["websites"])
    }

    /// POST /api/websites/add — returns the refreshed websites list.
    @discardableResult
    func websiteAdd(name: String, url: String) async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/websites/add", method: "POST", body: ["name": name, "url": url]))?["websites"])
    }

    /// POST /api/websites/update {oldName, newName, newUrl}
    @discardableResult
    func websiteUpdate(oldName: String, newName: String, newUrl: String) async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/websites/update", method: "POST",
            body: ["oldName": oldName, "newName": newName, "newUrl": newUrl]))?["websites"])
    }

    func websiteDelete(name: String) async throws {
        _ = try await call("api/websites/delete/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)", method: "DELETE")
    }

    // MARK: - Files (MEGA via /api/files/*)

    struct FileItem: Identifiable {
        var id: String { path }
        let name: String
        let path: String
        let size: Int
        let modified: String
        let isFolder: Bool
    }

    /// GET /api/files/list/<path> — directory listing {files, folders, path}.
    func filesList(_ path: String = "") async throws -> (files: [FileItem], folders: [FileItem]) {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let resp = J.dict(try await call("api/files/list/\(encoded)", method: "GET")) ?? [:]
        func items(_ key: String, _ isFolder: Bool) -> [FileItem] {
            J.array(resp[key]).map {
                FileItem(name: J.str($0, "name"), path: J.str($0, "path"),
                         size: J.int($0, "size"), modified: J.str($0, "modified"), isFolder: isFolder)
            }
        }
        return (items("files", false), items("folders", true))
    }

    /// POST /api/files/upload-stream — raw streamed MEGA upload.
    /// Returns the worker payload ({nodeId, name, size, ...}).
    @discardableResult
    func fileUpload(data: Data, filename: String, mimeType: String, relativePath: String) async throws -> [String: Any] {
        try await upload(.data(data), byteCount: data.count, filename, mimeType, relativePath)
    }

    /// Upload a local file from disk without first copying its full contents
    /// into a `Data` value. URLSession streams the file to the worker.
    @discardableResult
    func fileUpload(fileURL: URL, filename: String, mimeType: String, relativePath: String) async throws -> [String: Any] {
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size >= 0 else {
            throw APIError.badResponse
        }
        return try await upload(.file(fileURL), byteCount: size, filename, mimeType, relativePath)
    }

    private func renewedFileToken(_ base:URL, viaWeb:Bool) async throws -> String? {
        guard isCurrentAccount, auth.workerBase == base else { throw APIError.notAuthenticated }
        var fresh = viaWeb ? await SessionBridge.shared.forceRenew(workerBase:base) : nil
        if fresh == nil, isCurrentAccount, await auth.exchange() == .renewed { fresh = auth.jwt }
        guard isCurrentAccount, auth.workerBase == base else { throw APIError.notAuthenticated }
        return fresh
    }

    private func upload(_ payload: FileUploadPayload, byteCount: Int, _ filename:String, _ mimeType:String, _ relativePath:String) async throws -> [String:Any] {
        guard byteCount <= 64*1024*1024 else { throw APIError.workerError("Fichier trop volumineux (64 Mo maximum).") }
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb
                ? await SessionBridge.shared.token(workerBase: base)
                : auth.jwt else {
            throw APIError.notAuthenticated
        }
        var target = URLComponents(url: base.appendingPathComponent("api/files/upload-stream"), resolvingAgainstBaseURL: false)
        target?.queryItems = [URLQueryItem(name: "path", value: relativePath)]
        guard let uploadURL = target?.url else { throw APIError.badResponse }
        _ = filename
        _ = mimeType

        func makeReq(_ tok: String) -> URLRequest {
            var req = URLRequest(url: uploadURL)
            req.httpMethod = "POST"
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.setValue(String(byteCount), forHTTPHeaderField: "X-File-Size")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 300
            return req
        }

        var (respData, response) = try await sendUpload(makeReq(token), payload: payload)
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            let fresh = try await renewedFileToken(base, viaWeb: viaWeb)
            if let fresh {
                (respData, response) = try await sendUpload(makeReq(fresh), payload: payload)
            }
        }
        guard isCurrentAccount else { throw APIError.notAuthenticated }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any]
        if http.statusCode >= 400 {
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error"))
        }
        guard let result = J.dict(json?["resp"]), result["error"] == nil,
              result["success"] as? Bool != false else {
            throw APIError.workerError("Envoi refusé. Vérifie la connexion au stockage.")
        }
        FilesLocation.refresh()
        return result
    }

    private func sendUpload(_ request: URLRequest, payload: FileUploadPayload) async throws -> (Data, URLResponse) {
        switch payload {
        case .data(let data):
            return try await URLSession.shared.upload(for: request, from: data)
        case .file(let url):
            return try await URLSession.shared.upload(for: request, fromFile: url)
        }
    }

    /// POST /api/storage/files/lookup {ids} → file metadata rows.
    func storageFilesLookup(_ ids: [String]) async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/storage/files/lookup", body: ["ids": ids]))?["files"])
    }

    /// POST /api/storage/files/register {file:{id,path,name,size,source,remote_path}}
    /// — registers an ED cloud/workspace node so it behaves like a MEGA file
    /// in lookup/download flows (id = ED UNC path).
    func storageFilesRegister(_ file: [String: Any]) async throws {
        let result = J.dict(try await call("api/storage/files/register",body:["file":file]))
        guard J.int(result ?? [:],"registered") == 1 else { throw APIError.badResponse }
    }

    /// POST /api/storage/files/list {search, limit} → registered file rows
    /// (MEGA uploads + previously linked ED files).
    func storageFilesList(search: String = "", limit: Int = 200) async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/storage/files/list",
            body: ["search": search, "limit": limit]))?["files"])
    }

    func fileDelete(_ path: String) async throws {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        _ = try await call("api/files/delete/\(encoded)", method: "DELETE")
    }

    func fileRename(oldPath: String, newName: String) async throws {
        _ = try await call("api/files/rename", body: ["oldPath": oldPath, "newName": newName])
    }

    // MARK: - ÉcoleDirecte files (cloud + espaces de travail)

    /// ED cloud node — id is the UNC path (\{RNE}\E\{id}\… or \{RNE}\W\{id}\…).
    /// `raw` keeps the original ED node for rename/delete payloads.
    struct EDFileItem: Identifiable {
        let id: String
        let name: String
        let size: Int
        let date: String
        let isFolder: Bool
        let readonly: Bool
        let link: String?
        let raw: [String: Any]
    }

    struct EDDir {
        let folders: [EDFileItem]
        let files: [EDFileItem]
        let readonly: Bool
    }

    /// Lists workspaces directly from ÉcoleDirecte on this device.
    func edWorkspaces() async throws -> [[String: Any]] {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        do { return try await EDDirectClient.workspaces(domain:DriveAccess.domain(for:base)) }
        catch { throw APIError.workerError(error.localizedDescription) }
    }

    /// Lists a student cloud or a read-only workspace directly on the device.
    func edFilesList(scope: String, idfolder: String = "") async throws -> EDDir {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        let resp: [String:Any]
        do { resp = try await EDDirectClient.list(scope:scope,folder:idfolder,domain:DriveAccess.domain(for:base)) }
        catch { throw APIError.workerError(error.localizedDescription) }
        func items(_ key: String, _ folder: Bool) -> [EDFileItem] {
            J.array(resp[key]).map {
                EDFileItem(id: J.str($0, "id"), name: J.str($0, "name"),
                           size: J.int($0, "size"), date: J.str($0, "date"),
                           isFolder: folder, readonly: J.bool($0, "readonly"),
                           link: J.optStr($0, "link"), raw: $0)
            }
        }
        let folders = items("folders", true)
        let files = items("files", false)
        if !files.isEmpty {
            let rows: [[String:Any]] = files.map { file in
                ["id":file.id,"path":file.id.replacingOccurrences(of:"\\",with:"/"),"name":file.name,
                 "size":file.size,"last_modified":file.date,"source":"ed","remote_path":file.id]
            }
            _ = try? await call("api/storage/files/register",body:["files":rows])
        }
        return EDDir(folders: folders, files: files, readonly: J.bool(resp, "readonly"))
    }

    /// Mutates the student's cloud directly on the device.
    func edMkdir(parent: String, name: String) async throws {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        do { try await EDDirectClient.mkdir(parent:parent,name:name,domain:DriveAccess.domain(for:base)); FilesLocation.refresh() }
        catch { throw APIError.workerError(error.localizedDescription) }
    }

    func edRename(node: [String: Any], newLibelle: String) async throws {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        do { try await EDDirectClient.rename(node:node,name:newLibelle,domain:DriveAccess.domain(for:base)); FilesLocation.refresh() }
        catch { throw APIError.workerError(error.localizedDescription) }
    }

    func edDelete(nodes: [[String: Any]]) async throws {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        do { try await EDDirectClient.delete(nodes:nodes,domain:DriveAccess.domain(for:base)); FilesLocation.refresh() }
        catch { throw APIError.workerError(error.localizedDescription) }
    }

    /// Uploads into the student's cloud directly on the device.
    @discardableResult
    func edFileUpload(data: Data, filename: String, mimeType: String, parent: String) async throws -> [String: Any] {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
        do {
            try await EDDirectClient.upload(data,filename:filename,parent:parent,domain:DriveAccess.domain(for:base))
            FilesLocation.refresh()
            return ["ok":true]
        } catch { throw APIError.workerError(error.localizedDescription) }
    }

    func privateFile(_ path:String, name:String, ed:Bool) async throws -> URL {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        if ed {
            if let message = await EDSessionKeeper.shared.edRequestPauseMessage(api: self) { throw APIError.workerError(message) }
            do {
                let bytes = try await EDDirectClient.download(path,domain:DriveAccess.domain(for:base))
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                let safe = name.components(separatedBy:CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"/:\\"))).joined(separator:"-")
                let file = dir.appendingPathComponent(["",".",".."].contains(safe) ? "Document" : safe)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try bytes.write(to:file,options:.atomic)
                return file
            } catch { throw APIError.workerError(error.localizedDescription) }
        }
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb ? await SessionBridge.shared.token(workerBase:base) : auth.jwt else { throw APIError.notAuthenticated }
        let route = "api/files/content/" + DriveAccess.segment(path)
        var req = try makeRequest(base:base,path:route,method:"GET",body:nil,token:token,extraHeaders:[:])
        req.timeoutInterval = 300
        req.setValue("application/octet-stream",forHTTPHeaderField:"Accept")
        var (tmp,response) = try await URLSession.shared.download(for:req)
        defer { try? FileManager.default.removeItem(at:tmp) }
        if (response as? HTTPURLResponse)?.statusCode == 401, let fresh = try await renewedFileToken(base,viaWeb:viaWeb) {
            try? FileManager.default.removeItem(at:tmp)
            req.setValue("Bearer "+fresh,forHTTPHeaderField:"Authorization")
            (tmp,response) = try await URLSession.shared.download(for:req)
        }
        guard isCurrentAccount, auth.workerBase == base else { throw APIError.notAuthenticated }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().hasPrefix("attachment") == true else {
            throw APIError.workerError(ed ? "Téléchargement impossible. Vérifie la connexion ÉcoleDirecte." : "Fichier MEGA indisponible.")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let safe = name.components(separatedBy:CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"/:\\"))).joined(separator:"-")
        let file = dir.appendingPathComponent(["",".",".."].contains(safe) ? "Document" : safe)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try FileManager.default.moveItem(at:tmp,to:file)
        return file
    }

    // MARK: - AI (via /api/ai/*)

    func aiQuota(provider: String, model: String) async throws -> String {
        var params = URLComponents()
        params.queryItems = [URLQueryItem(name: "provider", value: provider), URLQueryItem(name: "model", value: model)]
        let query = (params.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        let raw = try await call("api/ai/quota?" + query, method: "GET")
        return J.optStr(J.dict(raw) ?? [:], "quotaSummary") ?? "Quotas indisponibles"
    }

    /// GET /api/ai/categories → {availableModels, categorizedModels}
    func aiCategories() async throws -> [String: Any] {
        J.dict(try await call("api/ai/categories", method: "GET")) ?? [:]
    }

    /// POST /api/ai/chat — {prompt, model, category, conversationId, ...}
    /// Returns the assistant text and conversation identifiers.
    func aiChat(prompt: String, model: String? = nil, category: String = "basic",
                conversationId: String? = nil, conversationName: String? = nil,
                preferences: [String: Any]? = nil) async throws -> (text: String, conversationId: String?) {
        var body: [String: Any] = ["prompt": prompt, "category": category]
        if let model, !model.isEmpty { body["model"] = model }
        if let conversationId { body["conversationId"] = conversationId }
        if let conversationName { body["conversationName"] = conversationName }
        if let preferences { body["preferences"] = preferences }
        let resp = J.dict(try await call("api/ai/chat", method: "POST", body: body)) ?? [:]
        let result = J.dict(resp["result"]) ?? resp
        let text = J.str(result, "response")
        let convId = J.optStr(resp, "conversationId") ?? J.optStr(result, "conversationId")
        return (text, convId)
    }

    /// GET /api/ai/conversations — paginated chat history list.
    func aiConversations(offset: Int = 0, limit: Int = 100) async throws -> [[String: Any]] {
        let resp = J.dict(try await call("api/ai/conversations?offset=\(max(0, offset))&limit=\(min(100, max(1, limit)))", method: "GET")) ?? [:]
        let conversations = J.array(resp["conversations"])
        if !conversations.isEmpty { return conversations }
        let items = J.array(resp["items"])
        return items.isEmpty ? J.array(resp["history"]) : items
    }

    /// GET /api/ai/conversations/<id> — paginated transcript.
    func aiConversation(_ id: String, offset: Int = 0, limit: Int = 100) async throws -> [[String: Any]] {
        let resp = J.dict(try await call("api/ai/conversations/\(id)?offset=\(max(0, offset))&limit=\(min(100, max(1, limit)))", method: "GET")) ?? [:]
        let messages = J.array(resp["messages"])
        return messages.isEmpty ? J.array(resp["conversation"]) : messages
    }

    /// GET /api/ai/limits — account usage recorded by the AI gateway.
    func aiUsage() async throws -> [String: Any] {
        J.dict(try await call("api/ai/limits", method: "GET")) ?? [:]
    }

    /// DELETE /api/ai/conversations/<id>.
    func aiConversationDelete(_ id: String) async throws {
        _ = try await call("api/ai/conversations/\(id)", method: "DELETE")
    }

    /// POST /api/ai/conversations/<id>/truncate — supprime le message ciblé
    /// (role+content) et tout ce qui suit (édition de prompt / arrêt).
    @discardableResult
    func aiTruncateConversation(_ id: String, role: String, content: String) async throws -> Bool {
        let resp = J.dict(try await call("api/ai/conversations/\(id)/truncate", method: "POST",
                                         body: ["role": role, "content": content])) ?? [:]
        return J.bool(resp, "success")
    }

    // MARK: - Tools

    /// GET /api/tools/calcul-history → history entries.
    func calcHistory() async throws -> [[String: Any]] {
        let resp = J.dict(try await call("api/tools/calcul-history", method: "GET")) ?? [:]
        return J.array(resp["history"])
    }

    func calcHistoryAdd(calculation: String, result: String) async throws {
        _ = try await call("api/tools/calcul-history", body: ["calculation": calculation, "result": result])
    }

    /// DELETE /api/tools/calcul-history → efface tout l'historique.
    func calcHistoryClear() async throws {
        _ = try await call("api/tools/calcul-history", method: "DELETE")
    }

    /// GET /api/tools/convert → catalogue des types et unités de conversion.
    func convertCatalog() async throws -> [ConvertType] {
        let resp = J.dict(try await call("api/tools/convert", method: "GET")) ?? [:]
        return J.array(resp["types"]).compactMap { raw in
            guard let d = J.dict(raw), let key = J.optStr(d, "key"), let label = J.optStr(d, "label") else { return nil }
            let units = J.array(d["units"]).compactMap { u -> ConvertUnit? in
                guard let ud = J.dict(u), let id = J.optStr(ud, "id") else { return nil }
                return ConvertUnit(unitId: id, label: J.optStr(ud, "label") ?? id)
            }
            return ConvertType(key: key, label: label, units: units)
        }
    }

    /// POST /api/tools/convert {type, value, from, to} → result
    func convert(type: String, value: Double, from: String, to: String) async throws -> String {
        let resp = J.dict(try await call("api/tools/convert",
            body: ["type": type, "value": value, "from": from, "to": to])) ?? [:]
        if let inner = J.dict(resp["result"]) { return J.str(inner, "result") }
        if let s = resp["result"] as? String { return s }
        return J.str(resp, "result")
    }
}

struct LumaParentQuota: Equatable {
    /// nil = unlimited, 0 = Luma is off for parents.
    var limit: Int?
    var period: String
    var used: Int
}

/// First sentence Luma says while she works. Same rules as `announcementFor`
/// in the website (lib/luma-voice.js) and SharedCore/APIClient.swift.
enum LumaPhrases {
    static let waiting = sentence("ça")

    private static let topics: [(pattern: String, mine: String, theirs: String)] = [
        (#"\b(?:notes?|moyennes?|bulletins?|resultats?|evaluations?)\b"#, "tes notes", "les notes"),
        (#"\b(?:devoirs?|taches?|exercices?|echeances?)\b"#, "tes devoirs", "les devoirs"),
        (#"\b(?:planning|emploi du temps|agenda|calendrier|horaires?|semaine)\b"#, "ton planning", "le planning"),
    ]
    private static let longRequest = #"\b(?:compare|analyse|resume|synthese|bilan|fais le point|planifie|organise|prepare|explique[- ]moi en detail)"#
    /// « Garde ces notes » is an order, not an analysis.
    private static let order = #"^(?:garde|ajoute|cree|note|enregistre|rappelle|mets|modifie|supprime|marque|retiens|annule)\b"#

    private static func sentence(_ subject: String) -> String { "Je vais analyser \(subject), un instant." }

    /// Empty when no announcement is useful.
    static func announcement(for text: String, parent: Bool) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ pattern: String) -> Bool { plain.range(of: pattern, options: .regularExpression) != nil }
        guard !plain.isEmpty, !matches(order) else { return "" }
        if let topic = topics.first(where: { matches($0.pattern) }) { return sentence(parent ? topic.theirs : topic.mine) }
        return matches(longRequest) ? waiting : ""
    }

    static func all(parent: Bool) -> [String] { [waiting] + topics.map { sentence(parent ? $0.theirs : $0.mine) } }

    static func cacheFile(for text: String) -> URL? {
        guard all(parent: false).contains(text) || all(parent: true).contains(text),
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let name = String(String.UnicodeScalarView(text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
        return caches.appendingPathComponent("luma-voice-v1", isDirectory: true).appendingPathComponent(name + ".audio")
    }
}

/// Unité de conversion exposée par GET /api/tools/convert.
struct ConvertUnit: Hashable, Identifiable {
    var id: String { unitId }
    let unitId: String
    let label: String
}

/// Catégorie de conversion (longueur, masse, température…).
struct ConvertType: Hashable, Identifiable {
    var id: String { key }
    let key: String
    let label: String
    let units: [ConvertUnit]
}
