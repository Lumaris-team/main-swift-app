import Foundation
import FileProvider
import UniformTypeIdentifiers

struct DriveNode: Codable, Equatable {
    let id: String
    let parent: String
    var name: String
    let scope: String
    var path = ""
    var directory = true
    var writable = false
    var size: Int64?
    var stamp = ""
    var link: String?

    static let rootID = NSFileProviderItemIdentifier.rootContainer.rawValue
    static let root = DriveNode(id:rootID,parent:rootID,name:"Lumaris",scope:"root")
    static let sources = [
        DriveNode(id:"mega",parent:rootID,name:"MEGA",scope:"mega",writable:true),
        DriveNode(id:"cloud",parent:rootID,name:"Cloud ÉcoleDirecte",scope:"E",writable:true),
        DriveNode(id:"spaces",parent:rootID,name:"Espaces de travail",scope:"spaces")
    ]

    static func filename(_ raw: String) -> String {
        let cleaned = raw.components(separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"/:\\"))).joined(separator:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "Document" : cleaned
    }

    var requestPath: String {
        switch scope {
        case "mega": return "api/files/" + (directory ? "list/" : "content/") + DriveAccess.segment(path)
        case "spaces": return "api/ed/files/workspaces"
        default:
            if directory { return "api/ed/files/list/" + scope + (path.isEmpty ? "" : "/" + DriveAccess.segment(path)) }
            return "api/ed/files/download/" + DriveAccess.segment(path)
        }
    }

    func children(_ response: [String:Any]) throws -> [DriveNode] {
        if response["ed_session_cold"] as? Bool == true || response["qcm_required"] as? Bool == true {
            throw NSFileProviderError(.notAuthenticated)
        }
        var result: [DriveNode] = []
        if scope == "spaces" {
            guard let spaces = response["workspaces"] as? [[String:Any]] else { throw NSFileProviderError(.serverUnreachable) }
            for space in spaces where space["cloud"] as? Bool == true {
                guard let wid = Int(String(describing:space["id"] ?? "")), wid > 0 else { continue }
                let title = Self.filename(space["titre"] as? String ?? "Espace \(wid)")
                result.append(.init(id:"workspace-\(wid)",parent:id,name:title,scope:"W:\(wid)"))
            }
        } else {
            for section in ["folders","files"] {
                guard let rows = response[section] as? [[String:Any]] else { throw NSFileProviderError(.serverUnreachable) }
                for row in rows {
                    guard let key = row[scope == "mega" ? "path" : "id"] as? String, !key.isEmpty,
                          let title = row["name"] as? String else { continue }
                    let directory = section == "folders"
                    let target = row["link"] as? String
                    if let target, URL(string:target)?.scheme?.lowercased() != "https" { continue }
                    var filename = Self.filename(title)
                    if target != nil && !filename.hasSuffix(".webloc") { filename += ".webloc" }
                    let version = String(describing:row["timestamp"] ?? row["modified"] ?? row["date"] ?? "")
                    let readonly = row["readonly"] as? Bool == true || response["readonly"] as? Bool == true
                    let identifier = DriveAccess.identifier(scope + "|" + key + (directory ? "|dir" : "|file"))
                    result.append(.init(id:identifier,parent:id,name:filename,scope:scope,path:key,directory:directory,
                                        writable:directory && writable && !readonly,
                                        size:directory || target != nil ? nil : (row["size"] as? NSNumber)?.int64Value,
                                        stamp:version+"|"+(row["nodeId"] as? String ?? ""),link:target))
                }
            }
        }
        var seen = Set<String>()
        var names = Set<String>()
        var unique: [DriveNode] = []
        for node in result where seen.insert(node.id).inserted {
            var name = node.name
            var suffix = 1
            while !names.insert(name.lowercased()).inserted {
                suffix += 1
                let original = node.name as NSString
                let ext = original.pathExtension
                name = original.deletingPathExtension + " (\(suffix))" + (ext.isEmpty ? "" : "."+ext)
            }
            var item = node
            item.name = name
            unique.append(item)
        }
        return unique
    }
}

final class DriveItem: NSObject, NSFileProviderItem {
    let node: DriveNode
    init(_ node: DriveNode) { self.node = node }
    var itemIdentifier: NSFileProviderItemIdentifier { .init(rawValue:node.id) }
    var parentItemIdentifier: NSFileProviderItemIdentifier { .init(rawValue:node.parent) }
    var filename: String { node.name }
    var contentType: UTType {
        if node.directory { return .folder }
        return UTType(filenameExtension:(node.name as NSString).pathExtension) ?? .data
    }
    var documentSize: NSNumber? { node.size.map { NSNumber(value:$0) } }
    var fileSystemFlags: NSFileProviderFileSystemFlags {
        if !node.directory { return [.userReadable] }
        return node.writable ? [.userReadable,.userExecutable,.userWritable] : [.userReadable,.userExecutable]
    }
    var capabilities: NSFileProviderItemCapabilities {
        if node.id == DriveNode.rootID { return .allowsContentEnumerating }
        if !node.directory { return [.allowsReading,.allowsRenaming] }
        return node.writable ? [.allowsContentEnumerating,.allowsAddingSubItems] : [.allowsContentEnumerating,.allowsRenaming]
    }
    var itemVersion: NSFileProviderItemVersion {
        let stamp = node.stamp + "|\(node.size ?? -1)|" + (node.link ?? "")
        return .init(contentVersion:Data(DriveAccess.identifier(stamp).utf8),
                     metadataVersion:Data(DriveAccess.identifier(node.parent+node.name+stamp+String(node.writable)).utf8))
    }
}
