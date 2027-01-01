import Foundation

/// Authenticated API client for the per-account main-client-worker.
/// Mirrors `authedFetch` in lib/auth.js: Bearer JWT, one silent renewal on 401.
/// Platform-neutral variant for macOS/watchOS (no web-view session bridge).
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
            case .http(let code, let msg): return "Erreur \(code) : \(msg)"
            case .workerError(let msg): return msg
            case .badResponse: return "Réponse invalide du serveur."
            }
        }
    }

    // MARK: - Core request

    /// Returns the decoded `resp` payload (the worker wraps everything in {resp}).
    @discardableResult
    func call(_ path: String, method: String = "POST", body: [String: Any]? = nil,
              extraHeaders: [String: String] = [:]) async throws -> Any? {
        guard isCurrentAccount, let base = auth.workerBase else { throw APIError.notAuthenticated }
        guard let token = auth.jwt else { throw APIError.notAuthenticated }
        var request = try makeRequest(base: base, path: path, method: method, body: body, token: token, extraHeaders: extraHeaders)
        var (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            // JWT rejected — rotate and retry once.
            guard auth.workerBase == base else { throw APIError.notAuthenticated }
            let renewed = auth.jwt != token ? auth.isJWTValid : await auth.exchange()
            if renewed, let fresh = auth.jwt, auth.workerBase == base {
                request = try makeRequest(base: base, path: path, method: method, body: body, token: fresh, extraHeaders: extraHeaders)
                (data, response) = try await URLSession.shared.data(for: request)
            }
            if let retryResponse = response as? HTTPURLResponse, retryResponse.statusCode == 401 {
                throw APIError.http(401, "Impossible de renouveler la session. Réessayez ou reconnectez-vous.")
            }
        }

        guard isCurrentAccount else { throw APIError.notAuthenticated }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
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
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL, url.host == base.host, url.scheme == base.scheme else { throw APIError.badResponse }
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
        if await edRequestsAreAllowed() {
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

    func edRequestsAreAllowed() async -> Bool {
        guard let prefs = try? await workspacePrefs() else { return false }
        let entry = J.dict(prefs["ed.requests.policy"])
        let policy = J.dict(entry?["value"]) ?? [:]
        let paused = (policy["paused"] as? Bool == true) || (policy["paused"] as? NSNumber)?.boolValue == true
        guard paused else { return true }
        if policy["until"] is NSNull { return false }
        let rawUntil = policy["until"] as? NSNumber
        let until = rawUntil?.doubleValue ?? Double(String(describing: policy["until"] ?? ""))
        guard let until, until > Date().timeIntervalSince1970 * 1000 else { return true }
        return false
    }

    /// GET /api/dump — full export of every D1 table (offline mirror source).
    func dump() async throws -> [String: Any] {
        J.dict(try await call("api/dump", method: "GET")) ?? [:]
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

    /// GET /api/settings/workspace → {prefs: {setting: {value, ...}}}.
    func workspacePrefs() async throws -> [String: Any] {
        J.dict(try await call("api/settings/workspace", method: "GET"))?["prefs"] as? [String: Any] ?? [:]
    }

    /// PUT /api/settings/workspace — persist one account-scoped preference.
    func workspacePrefPut(setting: String, value: Any) async throws {
        _ = try await call("api/settings/workspace", method: "PUT", body: ["setting": setting, "value": value])
    }

    func workspacePrefDelete(setting: String) async throws {
        _ = try await call("api/settings/workspace", method: "DELETE", body: ["setting": setting])
    }

    // MARK: - Luma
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

    func fileDelete(_ path: String) async throws {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        _ = try await call("api/files/delete/\(encoded)", method: "DELETE")
    }

    func fileRename(oldPath: String, newName: String) async throws {
        _ = try await call("api/files/rename", body: ["oldPath": oldPath, "newName": newName])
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
        let safeOffset = max(0, offset), safeLimit = min(100, max(1, limit))
        let resp = J.dict(try await call("api/ai/conversations?offset=\(safeOffset)&limit=\(safeLimit)", method: "GET")) ?? [:]
        let conversations = J.array(resp["conversations"])
        if !conversations.isEmpty { return conversations }
        let items = J.array(resp["items"])
        return items.isEmpty ? J.array(resp["history"]) : items
    }

    /// GET /api/ai/conversations/<id> — paginated transcript.
    func aiConversation(_ id: String, offset: Int = 0, limit: Int = 100) async throws -> [[String: Any]] {
        let safeOffset = max(0, offset), safeLimit = min(100, max(1, limit))
        let resp = J.dict(try await call("api/ai/conversations/\(id)?offset=\(safeOffset)&limit=\(safeLimit)", method: "GET")) ?? [:]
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
/// in the website (lib/luma-voice.js) and src/Core/APIClient.swift.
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
