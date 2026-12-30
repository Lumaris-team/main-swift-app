import Foundation

enum EDDirectClientError: LocalizedError {
    case sessionUnavailable
    case invalidPath
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .sessionUnavailable: return "Reconnecte ÉcoleDirecte dans Lumaris pour accéder aux fichiers."
        case .invalidPath: return "Chemin ÉcoleDirecte invalide."
        case .rejected(let message): return message
        }
    }
}

/// Native ÉcoleDirecte requests shared by Lumaris and its Files extension.
/// No ED request or credential is relayed through a Lumaris Worker.
enum EDDirectClient {
    static let version = "6.15.1"
    static let base = URL(string:"https://api.ecoledirecte.com/v3/")!
    private static let session = URLSession(configuration:.ephemeral)

    private static func localSession(domain:String) throws -> EDLocalSession {
        guard let value = EDLocalSession.read(for:domain) else { throw EDDirectClientError.sessionUnavailable }
        return value
    }

    private static func url(_ path:String, verb:String, params:[String:String] = [:]) throws -> URL {
        guard var components = URLComponents(string:base.absoluteString + path) else {
            throw EDDirectClientError.invalidPath
        }
        components.queryItems = [URLQueryItem(name:"verbe",value:verb),URLQueryItem(name:"v",value:version)] +
            params.sorted(by:{$0.key < $1.key}).map { URLQueryItem(name:$0.key,value:$0.value) }
        guard let result = components.url, result.scheme == "https", result.host == "api.ecoledirecte.com" else {
            throw EDDirectClientError.invalidPath
        }
        return result
    }

    private static func form(_ fields:[String:String]) -> Data {
        var components = URLComponents()
        components.queryItems = fields.sorted(by:{$0.key < $1.key}).map { URLQueryItem(name:$0.key,value:$0.value) }
        return Data((components.percentEncodedQuery ?? "").utf8)
    }

    private static func request(_ path:String, verb:String, params:[String:String] = [:], domain:String,
                                body:Data, contentType:String = "application/x-www-form-urlencoded") throws -> URLRequest {
        let session = try localSession(domain:domain)
        var req = URLRequest(url:try url(path,verb:verb,params:params),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:120)
        req.httpMethod = "POST"
        req.setValue("application/json, text/plain, */*",forHTTPHeaderField:"Accept")
        req.setValue(contentType,forHTTPHeaderField:"Content-Type")
        req.setValue("EDMOBILE",forHTTPHeaderField:"User-Agent")
        req.setValue(version,forHTTPHeaderField:"X-Version")
        req.setValue(session.token,forHTTPHeaderField:"X-Token")
        let cookies = session.cookies.joined(separator:"; ")
        if !cookies.isEmpty { req.setValue(cookies,forHTTPHeaderField:"Cookie") }
        req.httpBody = body
        return req
    }

    private static func updatedSession(domain:String, response:HTTPURLResponse) {
        guard let fresh = response.value(forHTTPHeaderField:"X-Token"), !fresh.isEmpty,
              var current = EDLocalSession.read(for:domain) else { return }
        current.token = fresh
        current.expires = Date().addingTimeInterval(24*60)
        try? current.save()
    }

    private static func json(_ path:String, verb:String = "get", params:[String:String] = [:],
                             data:[String:Any] = [:], domain:String) async throws -> [String:Any] {
        guard JSONSerialization.isValidJSONObject(data) else { throw EDDirectClientError.invalidPath }
        let jsonData = try JSONSerialization.data(withJSONObject:data,options:[.fragmentsAllowed])
        let jsonText = String(data:jsonData,encoding:.utf8) ?? "{}"
        let req = try request(path,verb:verb,params:params,domain:domain,body:form(["data":jsonText]))
        let (bytes,response) = try await session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw EDDirectClientError.rejected("Réponse ÉcoleDirecte invalide.") }
        updatedSession(domain:domain,response:http)
        let result = (try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any] ?? [:]
        let code = (result["code"] as? NSNumber)?.intValue ?? http.statusCode
        guard (200...299).contains(http.statusCode), code == 200, result["error"] == nil,
              result["success"] as? Bool != false else {
            if [401,403,520,525].contains(code) { EDLocalSession.clear() }
            throw EDDirectClientError.rejected(String((result["message"] as? String ?? "ÉcoleDirecte a refusé la requête.").prefix(180)))
        }
        return result
    }

    private static func data(_ result:[String:Any]) -> Any { result["data"] ?? result }

    static func setHomeworkDone(id:String,done:Bool,domain:String) async throws {
        guard id.range(of:"^[1-9]\\d{0,14}$",options:.regularExpression) != nil,
              // Int64 : jusqu’à 15 chiffres, trop grand pour `Int` sur certaines Apple Watch.
              let homeworkID = Int64(id), homeworkID > 0 else { throw EDDirectClientError.invalidPath }
        let session = try localSession(domain:domain)
        _ = try await json("Eleves/\(session.studentID)/cahierdetexte.awp",verb:"put",data:[
            "idDevoirsEffectues":done ? [homeworkID] : [],
            "idDevoirsNonEffectues":done ? [] : [homeworkID],
        ],domain:domain)
    }

    private static func validPath(_ value:String, domain:String, scope:String, allowRoot:Bool = true) throws {
        let session = try localSession(domain:domain)
        if value.unicodeScalars.contains(where:{$0.value < 32}) || value.contains("/") { throw EDDirectClientError.invalidPath }
        let parts = value.split(separator:"\\").map(String.init)
        if parts.contains(where:{[".",".."].contains($0.trimmingCharacters(in:.whitespacesAndNewlines))}) { throw EDDirectClientError.invalidPath }
        if !value.isEmpty {
            let entityAndID = scope == "E" ? ["E",String(session.studentID)] : Array(scope.split(separator:":").map(String.init).dropFirst())
            guard parts.count >= 3, parts[1] == (scope == "E" ? "E" : "W"),
                  parts[2] == (scope == "E" ? String(session.studentID) : (entityAndID.first ?? "")),
                  allowRoot || parts.count > 3 else { throw EDDirectClientError.invalidPath }
        }
    }

    static func workspaces(domain:String) async throws -> [[String:Any]] {
        let session = try localSession(domain:domain)
        let result = try await json("E/\(session.studentID)/espacestravail.awp",domain:domain)
        let raw = data(result) as? [String:Any]
        let rows = (data(result) as? [[String:Any]]) ?? (raw?["espacesTravail"] as? [[String:Any]]) ?? (raw?["workspaces"] as? [[String:Any]]) ?? []
        return rows.filter { ($0["cloud"] as? Bool == true) && (($0["estMembre"] as? Bool != false) || ($0["estAdmin"] as? Bool == true)) }
            .compactMap { row in
                guard let id = row["id"] else { return nil }
                return ["id":id,"titre":row["titre"] ?? "Espace de travail","cloud":true]
            }
    }

    static func list(scope:String, folder:String = "", domain:String) async throws -> [String:Any] {
        let session = try localSession(domain:domain)
        let path:String
        if scope == "E" { path = "cloud/E/\(session.studentID).awp" }
        else if scope.hasPrefix("W:"), let id = Int(scope.dropFirst(2)), id > 0 { path = "cloud/W/\(id).awp" }
        else { throw EDDirectClientError.invalidPath }
        try validPath(folder,domain:domain,scope:scope)
        let params = folder.isEmpty ? [:] : ["idfolder":folder]
        let result = try await json(path,params:params,data:["profondeur":3],domain:domain)
        let rawData = data(result)
        let rows = (rawData as? [[String:Any]]) ?? ((rawData as? [String:Any])?["children"] as? [[String:Any]]) ?? []
        var folders:[[String:Any]] = [], files:[[String:Any]] = []
        for row in rows {
            guard let id = row["id"] as? String, !id.isEmpty else { continue }
            let isFolder = row["type"] as? String == "folder"
            var node:[String:Any] = ["id":id,"name":row["libelle"] ?? "","size":row["taille"] ?? 0,
                                     "date":row["date"] ?? "","readonly":scope != "E",
                                     "loaded":row["isLoaded"] as? Bool != false]
            if let link = row["url"] as? String, URL(string:link)?.scheme?.lowercased() == "https" { node["link"] = link }
            if isFolder { folders.append(node) } else { files.append(node) }
        }
        return ["folders":folders,"files":files,"readonly":scope != "E"]
    }

    static func mkdir(parent:String,name:String,domain:String) async throws {
        let session = try localSession(domain:domain)
        try validPath(parent,domain:domain,scope:"E")
        _ = try await json("cloud/E/\(session.studentID).awp",verb:"post",data:[
            "parentNode":["id":parent,"type":"folder"],"libelle":name,"typeRessource":"folder"
        ],domain:domain)
    }

    static func rename(node:[String:Any],name:String,domain:String) async throws {
        let session = try localSession(domain:domain)
        let id = node["id"] as? String ?? ""
        try validPath(id,domain:domain,scope:"E",allowRoot:false)
        let edNode:[String:Any] = ["id":id,"libelle":node["libelle"] ?? node["name"] ?? "","type":node["type"] ?? ((node["folder"] as? Bool == true) ? "folder" : "file")]
        _ = try await json("cloud/E/\(session.studentID).awp",verb:"put",data:["node":edNode,"newLibelle":name],domain:domain)
    }

    static func delete(nodes:[[String:Any]],domain:String) async throws {
        let session = try localSession(domain:domain)
        guard !nodes.isEmpty else { throw EDDirectClientError.invalidPath }
        for node in nodes { try validPath(node["id"] as? String ?? "",domain:domain,scope:"E",allowRoot:false) }
        _ = try await json("cloud/E/\(session.studentID)/visibility.awp",verb:"delete",data:["tabNodes":nodes],domain:domain)
    }

    static func upload(_ bytes:Data,filename:String,parent:String,domain:String) async throws {
        let session = try localSession(domain:domain)
        try validPath(parent,domain:domain,scope:"E")
        let boundary = "LumarisEDBoundary\(UUID().uuidString)"
        let escaped = filename.replacingOccurrences(of:"\"",with:"%22").replacingOccurrences(of:"\r",with:"").replacingOccurrences(of:"\n",with:"")
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(escaped)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body.append(bytes)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let req = try request("televersement.awp",verb:"post",params:["mode":"CLOUD","dest":parent],domain:domain,body:body,contentType:"multipart/form-data; boundary=\(boundary)")
        let (dataBytes,response) = try await Self.session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw EDDirectClientError.rejected("Réponse ÉcoleDirecte invalide.") }
        updatedSession(domain:domain,response:http)
        let result = (try? JSONSerialization.jsonObject(with:dataBytes)) as? [String:Any] ?? [:]
        guard http.statusCode == 200, (result["code"] as? NSNumber)?.intValue == 200 else {
            throw EDDirectClientError.rejected("ÉcoleDirecte a refusé l’envoi du fichier.")
        }
    }

    static func download(_ unc:String,domain:String) async throws -> Data {
        let session = try localSession(domain:domain)
        let parts = unc.split(separator:"\\").map(String.init)
        let workspace = parts.count > 2 && parts[1] == "W" ? Int(parts[2]) : nil
        let scope = workspace.map { "W:\($0)" } ?? "E"
        try validPath(unc,domain:domain,scope:scope,allowRoot:false)
        let entity:[String:Any] = workspace.map { ["idEntity":$0,"typeEntity":"W"] } ?? ["idEntity":session.studentID,"typeEntity":"E"]
        let dataJson = String(data:try JSONSerialization.data(withJSONObject:entity),encoding:.utf8) ?? "{}"
        let body = form(["leTypeDeFichier":"CLOUD","fichierId":unc,"token":session.token,"data":dataJson])
        let req = try request("telechargement.awp",verb:"get",domain:domain,body:body)
        let (bytes,response) = try await Self.session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw EDDirectClientError.rejected("Téléchargement ÉcoleDirecte impossible.") }
        updatedSession(domain:domain,response:http)
        if http.statusCode == 200, http.value(forHTTPHeaderField:"Content-Disposition")?.lowercased().hasPrefix("attachment") == true {
            return bytes
        }
        let json = (try? JSONSerialization.jsonObject(with:bytes)) as? [String:Any] ?? [:]
        throw EDDirectClientError.rejected(String((json["message"] as? String ?? "Téléchargement ÉcoleDirecte impossible.").prefix(180)))
    }
}
