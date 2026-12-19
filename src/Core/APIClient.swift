import Foundation

/// Authenticated API client for the per-account main-client-worker.
/// Mirrors `authedFetch` in lib/auth.js: Bearer JWT, one silent renewal on 401.
@MainActor
final class APIClient {
    let auth: AuthManager

    init(auth: AuthManager) { self.auth = auth }

    enum APIError: LocalizedError {
        case notAuthenticated
        case http(Int, String)
        case workerError(String)
        case badResponse
        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return "Session expirée — reconnectez-vous."
            case .http(let code, let msg): return "Erreur \(code) : \(msg)"
            case .workerError(let msg): return msg
            case .badResponse: return "Réponse invalide du serveur."
            }
        }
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
        guard let base = auth.workerBase else { throw APIError.notAuthenticated }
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
            var outcome: AuthManager.RenewResult = .unreachable
            var usedNative = false
            for _ in 0..<2 {
                var fresh: String? = nil
                if viaWeb && !usedNative,
                   let t = await SessionBridge.shared.forceRenew(workerBase: base) {
                    fresh = t
                    outcome = .renewed
                }
                if fresh == nil {
                    outcome = await auth.exchange()
                    usedNative = true
                    if outcome == .renewed { fresh = auth.jwt }
                }
                guard let fresh else { break }
                request = try makeRequest(base: base, path: path, method: method, body: body, token: fresh, extraHeaders: extraHeaders)
                (data, response) = try await URLSession.shared.data(for: request)
                if let r = response as? HTTPURLResponse, r.statusCode != 401 { break }
                // Toujours 401 : .rejected = session morte (stop), .renewed =
                // on retente via l'autre canal, .unreachable = inutile.
                if outcome != .renewed { break }
            }
            if let retryResponse = response as? HTTPURLResponse, retryResponse.statusCode == 401 {
                if outcome == .unreachable {
                    // Panne réseau/worker pendant le renouvellement : la
                    // session est probablement encore valide — on ne
                    // déconnecte PAS, l'appel échoue et sera retenté.
                    throw APIError.http(401, "renouvellement de session impossible — réessayez dans un instant")
                }
                auth.signOut()
                throw APIError.notAuthenticated
            }
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if http.statusCode >= 400 {
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error"))
        }
        if let resp = json?["resp"] {
            // ED cold-session responses carry ed_session_cold + a D1 `cached`
            // snapshot — they must reach the caller untouched (error field is
            // informational, not fatal).
            if (resp as? [String: Any])?["ed_session_cold"] as? Bool == true {
                return resp
            }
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
        // Les chemins peuvent porter une query (« api/x?provider=y ») —
        // appendingPathComponent l'encoderait, on la ajoute après coup.
        var url = base.appendingPathComponent(path.components(separatedBy: "?").first ?? path)
        if let qIndex = path.firstIndex(of: "?") {
            url = URL(string: "\(url.absoluteString)?\(path[path.index(after: qIndex)...])") ?? url
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        req.timeoutInterval = 30
        return req
    }

    // MARK: - Typed helpers

    func tasks(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/tasks/\(action)", body: payload)) ?? [:]
    }

    func subjects(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/subjects/\(action)", body: payload)) ?? [:]
    }

    /// GET /api/ed/<sub> — ED worker routes accept filter/new_token headers.
    func ed(_ subpath: String, headers: [String: String] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/ed/\(subpath)", method: "GET", extraHeaders: headers)) ?? [:]
    }

    func edPost(_ subpath: String, _ payload: [String: Any]) async throws -> [String: Any] {
        J.dict(try await call("api/ed/\(subpath)", body: payload)) ?? [:]
    }

    /// POST /api/ed/session/full — the native rescue flow ran the whole ED
    /// login + fetches on the device (level-3) and posts session + payloads.
    @discardableResult
    func edSessionFull(_ payload: [String: Any]) async throws -> [String: Any] {
        J.dict(try await call("api/ed/session/full", body: payload)) ?? [:]
    }

    /// POST /api/learning/<action> — chapters, flashcards, learn sessions.
    func learning(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/learning/\(action)", body: payload)) ?? [:]
    }

    /// POST /api/quiz/<action> — LumaQuiz live-quiz creation (main worker).
    func quiz(_ action: String, _ payload: [String: Any] = [:]) async throws -> [String: Any] {
        J.dict(try await call("api/quiz/\(action)", body: payload)) ?? [:]
    }

    /// GET /api/dump — full export of every D1 table (offline mirror source).
    func dump() async throws -> [String: Any] {
        J.dict(try await call("api/dump", method: "GET")) ?? [:]
    }

    /// GET /api/settings/stats → {ai, storage, d1} — settings statistics rings.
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

    /// GET /api/settings/ai-models?provider=… → catalogue live du compte (vide si absent).
    func aiModelCatalog(provider: String) async throws -> [AIModelOption] {
        let raw = try await call("api/settings/ai-models?provider=\(provider)", method: "GET")
        guard let dict = J.dict(raw), JSONSerialization.isValidJSONObject(dict) else { return [] }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(AIModelCatalog.self, from: data).models ?? []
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

    /// GET /api/files/read/<path> — public MEGA download URL.
    func fileDownloadURL(_ path: String) async throws -> URL {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let resp = J.dict(try await call("api/files/read/\(encoded)", method: "GET")) ?? [:]
        guard let urlStr = J.optStr(resp, "url"), let url = URL(string: urlStr) else {
            throw APIError.workerError(J.optStr(resp, "error") ?? "Fichier introuvable")
        }
        return url
    }

    /// POST /api/files/upload (multipart/form-data) — MEGA upload.
    /// Returns the worker payload ({nodeId, name, size, ...}).
    @discardableResult
    func fileUpload(data: Data, filename: String, mimeType: String, relativePath: String) async throws -> [String: Any] {
        guard let base = auth.workerBase else { throw APIError.notAuthenticated }
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb
                ? await SessionBridge.shared.token(workerBase: base)
                : auth.jwt else {
            throw APIError.notAuthenticated
        }
        let boundary = "LumarisBoundary\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("relativePath", relativePath)
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        func makeReq(_ tok: String) -> URLRequest {
            var req = URLRequest(url: base.appendingPathComponent("api/files/upload"))
            req.httpMethod = "POST"
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = body
            req.timeoutInterval = 300
            return req
        }

        var (respData, response) = try await URLSession.shared.data(for: makeReq(token))
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            let outcome = await auth.exchange()
            let fresh = outcome == .renewed ? auth.jwt : nil
            if let fresh {
                (respData, response) = try await URLSession.shared.data(for: makeReq(fresh))
            }
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any]
        if http.statusCode >= 400 {
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error"))
        }
        return J.dict(json?["resp"]) ?? json ?? [:]
    }

    /// POST /api/storage/files/lookup {ids} → file metadata rows.
    func storageFilesLookup(_ ids: [String]) async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/storage/files/lookup", body: ["ids": ids]))?["files"])
    }

    /// POST /api/storage/files/register {file:{id,path,name,size,source,remote_path}}
    /// — registers an ED cloud/workspace node so it behaves like a MEGA file
    /// in lookup/download flows (id = ED UNC path).
    func storageFilesRegister(_ file: [String: Any]) async throws {
        _ = try await call("api/storage/files/register", body: ["file": file])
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

    /// GET /api/ed/files/workspaces → [{id, titre, cloud, estMembre, …}]
    func edWorkspaces() async throws -> [[String: Any]] {
        J.array(J.dict(try await call("api/ed/files/workspaces", method: "GET"))?["workspaces"])
    }

    /// GET /api/ed/files/list/<scope>[/<idfolder>] — scope "E" (student cloud,
    /// mutable) or "W:{workspaceId}" (read-only). idfolder = UNC folder path.
    func edFilesList(scope: String, idfolder: String = "") async throws -> EDDir {
        var sub = "api/ed/files/list/\(scope)"
        if !idfolder.isEmpty {
            sub += "/" + (idfolder.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? idfolder)
        }
        let resp = J.dict(try await call(sub, method: "GET")) ?? [:]
        func items(_ key: String, _ folder: Bool) -> [EDFileItem] {
            J.array(resp[key]).map {
                EDFileItem(id: J.str($0, "id"), name: J.str($0, "name"),
                           size: J.int($0, "size"), date: J.str($0, "date"),
                           isFolder: folder, readonly: J.bool($0, "readonly"),
                           link: J.optStr($0, "link"), raw: $0)
            }
        }
        return EDDir(folders: items("folders", true), files: items("files", false),
                     readonly: J.bool(resp, "readonly"))
    }

    /// POST /api/ed/files/mkdir|rename|delete — student cloud only.
    func edMkdir(parent: String, name: String) async throws {
        _ = try await edPost("files/mkdir", ["parent": parent, "name": name])
    }

    func edRename(node: [String: Any], newLibelle: String) async throws {
        _ = try await edPost("files/rename", ["node": node, "newLibelle": newLibelle])
    }

    func edDelete(nodes: [[String: Any]]) async throws {
        _ = try await edPost("files/delete", ["nodes": nodes])
    }

    /// POST /api/ed/files/upload (multipart) — file into the student cloud.
    /// `parent` = UNC destination folder ("" = cloud root). Returns the node.
    @discardableResult
    func edFileUpload(data: Data, filename: String, mimeType: String, parent: String) async throws -> [String: Any] {
        guard let base = auth.workerBase else { throw APIError.notAuthenticated }
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb
                ? await SessionBridge.shared.token(workerBase: base)
                : auth.jwt else {
            throw APIError.notAuthenticated
        }
        let boundary = "LumarisBoundary\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("parent", parent)
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: base.appendingPathComponent("api/ed/files/upload"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body
        req.timeoutInterval = 300
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any]
        if http.statusCode >= 400 {
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error"))
        }
        return J.dict(json?["resp"]) ?? json ?? [:]
    }

    /// GET /api/ed/files/download/<unc> — authenticated binary stream.
    /// Returns (data, suggested filename). Caller writes it to a temp file.
    func edFileDownload(remote: String) async throws -> (data: Data, name: String) {
        guard let base = auth.workerBase else { throw APIError.notAuthenticated }
        let viaWeb = SessionBridge.shared.webView != nil
        guard let token = viaWeb
                ? await SessionBridge.shared.token(workerBase: base)
                : auth.jwt else {
            throw APIError.notAuthenticated
        }
        let encoded = remote.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? remote
        var req = URLRequest(url: base.appendingPathComponent("api/ed/files/download/\(encoded)"))
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 300
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        if http.statusCode >= 400 {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw APIError.http(http.statusCode, J.str(json ?? [:], "error") ?? "Téléchargement impossible")
        }
        let name = remote.split(separator: "\\").last.map(String.init) ?? "fichier"
        return (data, name)
    }

    // MARK: - AI (via /api/ai/*)

    /// GET /api/ai/categories → {availableModels, categorizedModels}
    func aiCategories() async throws -> [String: Any] {
        J.dict(try await call("api/ai/categories", method: "GET")) ?? [:]
    }

    /// POST /api/ai/chat — {prompt, model, category, conversationId, ...}
    /// Returns the assistant text and conversation identifiers.
    func aiChat(prompt: String, model: String? = nil, category: String = "basic",
                conversationId: String? = nil) async throws -> (text: String, conversationId: String?) {
        var body: [String: Any] = ["prompt": prompt, "category": category]
        if let model, !model.isEmpty { body["model"] = model }
        if let conversationId { body["conversationId"] = conversationId }
        let resp = J.dict(try await call("api/ai/chat", method: "POST", body: body)) ?? [:]
        let result = J.dict(resp["result"]) ?? resp
        let text = J.str(result, "response")
        let convId = J.optStr(resp, "conversationId") ?? J.optStr(result, "conversationId")
        return (text, convId)
    }

    /// GET /api/ai/conversations — chat history list.
    func aiConversations() async throws -> [[String: Any]] {
        let resp = J.dict(try await call("api/ai/conversations", method: "GET")) ?? [:]
        return J.array(resp["conversations"]) + J.array(resp["items"]) + J.array(resp["history"])
    }

    /// GET /api/ai/conversations/<id> — full transcript.
    func aiConversation(_ id: String) async throws -> [[String: Any]] {
        let resp = J.dict(try await call("api/ai/conversations/\(id)", method: "GET")) ?? [:]
        return J.array(resp["messages"]) + J.array(resp["conversation"])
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

    /// POST /api/tools/convert {type, value, from, to} → result
    func convert(type: String, value: Double, from: String, to: String) async throws -> String {
        let resp = J.dict(try await call("api/tools/convert",
            body: ["type": type, "value": value, "from": from, "to": to])) ?? [:]
        if let inner = J.dict(resp["result"]) { return J.str(inner, "result") }
        if let s = resp["result"] as? String { return s }
        return J.str(resp, "result")
    }
}
