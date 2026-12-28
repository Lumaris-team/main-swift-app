import Foundation
import FileProvider

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct DriveClient {
    let domain: String
    private static let session = URLSession(configuration:.ephemeral, delegate:NoRedirect(),delegateQueue:nil)

    func access() throws -> DriveAccess {
        guard let access = DriveAccess.read(), access.domain == domain, access.expires > Date() else {
            throw NSFileProviderError(.notAuthenticated)
        }
        return access
    }

    private func request(_ path: String, method: String = "GET") throws -> URLRequest {
        let access = try access()
        guard let url = URL(string:path,relativeTo:access.base)?.absoluteURL, url.scheme == "https",
              url.host == access.base.host else { throw NSFileProviderError(.notAuthenticated) }
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:120)
        request.httpMethod = method
        request.setValue("LumarisFiles "+access.grant, forHTTPHeaderField:"Authorization")
        return request
    }

    private func check(_ response: URLResponse) throws {
        try Task.checkCancellation()
        _ = try access()
        guard let http = response as? HTTPURLResponse else { throw NSFileProviderError(.serverUnreachable) }
        switch http.statusCode {
        case 200...299: return
        case 401,403,409: throw NSFileProviderError(.notAuthenticated)
        case 404: throw NSFileProviderError(.noSuchItem)
        case 413,507: throw NSFileProviderError(.insufficientQuota)
        default: throw NSFileProviderError(.serverUnreachable)
        }
    }

    private func json(_ request: URLRequest, upload: URL? = nil) async throws -> [String:Any] {
        let response: URLResponse
        let data: Data
        if let upload {
            (data,response) = try await Self.session.upload(for: request,fromFile:upload)
        } else {
            (data,response) = try await Self.session.data(for:request)
        }
        try check(response)
        guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let resp = json["resp"] as? [String:Any] else { throw NSFileProviderError(.serverUnreachable) }
        if resp["error"] != nil || resp["success"] as? Bool == false || resp["ok"] as? Bool == false {
            throw NSFileProviderError(.serverUnreachable)
        }
        return resp
    }

    func list(_ node: DriveNode) async throws -> [DriveNode] {
        guard node.directory else { throw NSFileProviderError(.noSuchItem) }
        let access = try access()
        if node.id == DriveNode.rootID { return DriveNode.sources }
        if node.scope == "spaces" {
            let rows = try await EDDirectClient.workspaces(domain:access.domain)
            return try node.children(["workspaces":rows])
        }
        if node.scope != "mega" {
            let response = try await EDDirectClient.list(scope:node.scope,folder:node.path,domain:access.domain)
            return try node.children(response)
        }
        return try await node.children(json(request(node.requestPath)))
    }

    func fetch(_ node: DriveNode, to file: URL) async throws {
        guard !node.directory else { throw NSFileProviderError(.noSuchItem) }
        let access = try access()
        if let link = node.link {
            let data = try PropertyListSerialization.data(fromPropertyList:["URL":link],format:.xml,options:0)
            try data.write(to:file,options:.atomic)
            return
        }
        if node.scope != "mega" {
            do {
                let data = try await EDDirectClient.download(node.path,domain:access.domain)
                try data.write(to:file,options:.atomic)
                return
            } catch { throw NSFileProviderError(.serverUnreachable) }
        }
        let (source, response) = try await Self.session.download(for:request(node.requestPath))
        defer { try? FileManager.default.removeItem(at:source) }
        try check(response)
        guard let http = response as? HTTPURLResponse,
              http.value(forHTTPHeaderField:"Content-Disposition")?.hasPrefix("attachment") == true else {
            throw NSFileProviderError(.serverUnreachable)
        }
        if node.scope == "mega", let size = node.size, size > 0, (try source.resourceValues(forKeys:[.fileSizeKey])).fileSize != Int(size) {
            throw NSFileProviderError(.serverUnreachable)
        }
        try FileManager.default.moveItem(at:source,to:file)
    }

    func create(_ name:String, parent:DriveNode, contents:URL?, folder:Bool) async throws -> DriveNode {
        guard parent.writable, ["mega","E"].contains(parent.scope), !name.isEmpty,
              DriveNode.filename(name) == name else { throw CocoaError(.fileWriteNoPermission) }
        let mega = parent.scope == "mega"
        let access = try access()
        let path = parent.path.isEmpty ? name : parent.path + "/" + name
        let existing = try await list(parent)
        if existing.contains(where:{ $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw NSFileProviderError(.filenameCollision)
        }
        if folder {
            if mega {
                var req = try request("api/files/folder",method:"POST")
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject:["relativePath":path])
                _ = try await json(req)
            } else {
                do { try await EDDirectClient.mkdir(parent:parent.path,name:name,domain:access.domain) }
                catch { throw CocoaError(.fileWriteNoPermission) }
            }
        } else {
            guard let contents else { throw CocoaError(.fileReadNoSuchFile) }
            let size = try contents.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
            guard size < 64*1024*1024 - 4096 else { throw NSFileProviderError(.insufficientQuota) }
            if mega {
                var req = try request("api/files/upload",method:"POST")
                let boundary = UUID().uuidString
                req.setValue("multipart/form-data; boundary="+boundary,forHTTPHeaderField:"Content-Type")
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at:tmp) }
                let escaped = name.replacingOccurrences(of:"\"",with:"%22")
                let header = "--\(boundary)\r\nContent-Disposition: form-data; name=\"relativePath\"\r\n\r\n\(path)\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(escaped)\"\r\nContent-Type: application/octet-stream\r\n\r\n"
                try Data(header.utf8).write(to:tmp)
                let input = try FileHandle(forReadingFrom:contents)
                let output = try FileHandle(forWritingTo:tmp)
                try output.seekToEnd()
                while let chunk = try input.read(upToCount:256*1024), !chunk.isEmpty {
                    try Task.checkCancellation()
                    try output.write(contentsOf:chunk)
                }
                try output.write(contentsOf:Data("\r\n--\(boundary)--\r\n".utf8))
                try output.close()
                try input.close()
                _ = try await json(req, upload:tmp)
            } else {
                let data = try Data(contentsOf:contents,options:.mappedIfSafe)
                do { try await EDDirectClient.upload(data,filename:name,parent:parent.path,domain:access.domain) }
                catch { throw CocoaError(.fileWriteUnknown) }
            }
        }
        guard let created = try await DriveIndex.shared.load(parent,client:self).first(where: { $0.name == name && $0.directory == folder }) else {
            throw NSFileProviderError(.serverUnreachable)
        }
        return created
    }

}
