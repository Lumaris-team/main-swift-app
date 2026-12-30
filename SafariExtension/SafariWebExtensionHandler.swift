import Foundation
import SafariServices

/// Partie native de l'extension Safari « Lumaris ED Connect ».
/// Safari ne laisse pas une extension lire les cookies de connexion
/// ÉcoleDirecte : la page Lumaris confie donc ses requêtes à cette classe,
/// qui les envoie depuis l'appareil, comme la connexion native de l'app.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        EDBridge.send(message) { reply in
            let response = NSExtensionItem()
            response.userInfo = [SFExtensionMessageKey: reply]
            context.completeRequest(returningItems: [response], completionHandler: nil)
        }
    }
}

/// Une requête à la fois vers l'API ÉcoleDirecte, et uniquement vers elle.
/// Rien n'est enregistré ici : ni identifiants, ni jeton, ni réponse.
private enum EDBridge {
    static let host = "api.ecoledirecte.com"
    static let maxBytes = 5 * 1024 * 1024
    static let requestHeaders: Set<String> = ["accept", "content-type", "x-token", "2fa-token", "x-version"]
    static let responseHeaders = ["content-type", "content-disposition", "x-token", "2fa-token"]

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    static func send(_ message: [String: Any], completion: @escaping ([String: Any]) -> Void) {
        guard message["type"] as? String == "ed-http",
              let request = makeRequest(message) else {
            completion(["ok": false, "error": "Requête ÉcoleDirecte refusée."])
            return
        }
        if let body = request.httpBody, body.count > maxBytes {
            completion(["ok": false, "error": "Fichier trop volumineux pour l’extension Safari (5 Mo maximum)."])
            return
        }
        session.dataTask(with: request) { data, response, error in
            guard let http = response as? HTTPURLResponse, error == nil else {
                completion(["ok": false, "error": error?.localizedDescription ?? "ÉcoleDirecte n’a pas répondu."])
                return
            }
            let body = data ?? Data()
            guard body.count <= maxBytes else {
                completion(["ok": false, "error": "Fichier trop volumineux pour l’extension Safari (5 Mo maximum)."])
                return
            }
            var headers: [String: String] = [:]
            for name in responseHeaders {
                if let value = http.value(forHTTPHeaderField: name) { headers[name] = value }
            }
            completion([
                "ok": true,
                "status": http.statusCode,
                "headers": headers,
                "body": body.base64EncodedString(),
                "cookies": cookies(from: http),
            ])
        }.resume()
    }

    private static func makeRequest(_ message: [String: Any]) -> URLRequest? {
        guard let raw = message["url"] as? String,
              let parts = URLComponents(string: raw),
              parts.scheme == "https", parts.host == host,
              parts.port == nil, parts.user == nil, parts.password == nil,
              parts.path.hasPrefix("/v3/"), !parts.path.contains(".."),
              let url = parts.url else { return nil }

        var request = URLRequest(url: url)
        let isPost = message["method"] as? String != "GET"
        request.httpMethod = isPost ? "POST" : "GET"
        for (name, value) in message["headers"] as? [String: String] ?? [:]
        where requestHeaders.contains(name.lowercased()) && isSafe(value) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        // Même en-tête que la connexion native de l'app iPhone.
        request.setValue("EDMOBILE", forHTTPHeaderField: "User-Agent")

        let jar = (message["cookies"] as? [String: String] ?? [:])
            .filter { isSafe($0.key) && isSafe($0.value) && !$0.value.contains(";") }
        if !jar.isEmpty {
            request.setValue(jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "),
                             forHTTPHeaderField: "Cookie")
        }
        if isPost, parts.path == "/v3/login.awp",
           let gtk = jar.first(where: { $0.key.lowercased() == "gtk" })?.value {
            request.setValue(gtk, forHTTPHeaderField: "X-Gtk")
        }
        if isPost {
            request.httpBody = Data(base64Encoded: message["body"] as? String ?? "") ?? Data()
        }
        return request
    }

    private static func isSafe(_ value: String) -> Bool {
        value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    /// Paires « NOM=valeur » des en-têtes Set-Cookie, qu'iOS peut fusionner
    /// en une seule ligne. Une valeur vide signifie « à supprimer ».
    private static func cookies(from response: HTTPURLResponse) -> [String: String] {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie"),
              let pattern = try? NSRegularExpression(pattern: "(?:^|,\\s*)([A-Za-z0-9_\\-]+)=([^;,]*)") else { return [:] }
        var result: [String: String] = [:]
        let range = NSRange(header.startIndex..., in: header)
        for match in pattern.matches(in: header, range: range) {
            guard let name = Range(match.range(at: 1), in: header),
                  let value = Range(match.range(at: 2), in: header) else { continue }
            result[String(header[name])] = header[value].trimmingCharacters(in: .whitespaces)
        }
        return result
    }
}

/// Empêche une redirection d'emporter le jeton hors d'ÉcoleDirecte.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let allowed = request.url?.scheme == "https" && request.url?.host == EDBridge.host
        completionHandler(allowed ? request : nil)
    }
}
