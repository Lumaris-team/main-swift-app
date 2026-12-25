import Foundation
import FileProvider

/// Identifiers are opaque hashes. Keep only the metadata needed to resolve
/// them, partitioned by domain. File contents are owned by iOS.
actor DriveIndex {
    static let shared = DriveIndex()
    private struct Listing: Codable {
        let folder: DriveNode
        let children: [DriveNode]
        let stamp: Date
    }

    private var activeDomain = ""
    private var byFolder = [String:Listing]()
    private var nodes = [String:DriveNode]()
    private var aliases = [String:String]()

    private func cache(_ client: DriveClient) throws -> URL {
        _ = try client.access()
        guard var directory = DriveAccess.directory(client.domain) else { throw NSFileProviderError(.notAuthenticated) }
        if activeDomain == client.domain { return directory }
        let files = FileManager.default
        try files.createDirectory(at:directory,withIntermediateDirectories:true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        byFolder.removeAll()
        nodes.removeAll()
        aliases.removeAll()
        for url in try files.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil) {
            guard let data = try? Data(contentsOf:url) else { continue }
            if url.lastPathComponent == "aliases" {
                aliases = (try? JSONDecoder().decode([String:String].self,from:data)) ?? [:]
            } else if let listing = try? JSONDecoder().decode(Listing.self,from:data) {
                byFolder[listing.folder.id] = listing
                for item in listing.children { nodes[item.id] = item }
            }
        }
        activeDomain = client.domain
        return directory
    }

    private func displayed(_ rows:[DriveNode]) -> [DriveNode] {
        let names = Set(rows.map { $0.name.lowercased() })
        var used = Set<String>()
        return rows.map { row in
            var item = row
            if let alias = aliases[row.id], !names.contains(alias.lowercased()), used.insert(alias.lowercased()).inserted {
                item.name = alias
            }
            return item
        }
    }

    func node(_ id:NSFileProviderItemIdentifier, client:DriveClient) throws -> DriveNode {
        _ = try cache(client)
        if id == .rootContainer { return .root }
        if let source = displayed(DriveNode.sources).first(where:{ $0.id == id.rawValue }) { return source }
        guard let item = nodes[id.rawValue] else { throw NSFileProviderError(.noSuchItem) }
        if aliases[item.id] != nil, let siblings = byFolder[item.parent]?.children,
           let named = displayed(siblings).first(where:{ $0.id == item.id }) { return named }
        return item
    }

    // Only the display name in Files changes. Never rename an ED workspace,
    // a teacher's document or an attachment referenced by another path.
    func rename(_ id:NSFileProviderItemIdentifier, name:String, client:DriveClient) throws -> DriveNode {
        var item = try node(id,client:client)
        guard id != .rootContainer, !item.writable, DriveNode.filename(name) == name else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let rows = item.parent == DriveNode.rootID ? DriveNode.sources : byFolder[item.parent]?.children ?? []
        guard !(rows + displayed(rows)).contains(where:{ $0.id != item.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw NSFileProviderError(.filenameCollision)
        }
        let url = try cache(client).appendingPathComponent("aliases")
        var next = aliases
        next[item.id] = name
        try JSONEncoder().encode(next).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        aliases = next
        item.name = name
        return item
    }

    func items(_ id:NSFileProviderItemIdentifier, client:DriveClient, refresh:Bool) async throws -> [DriveNode] {
        _ = try cache(client)
        if id == .rootContainer { return displayed(DriveNode.sources) }
        if id == .workingSet {
            // Fixed roots are always available, including at the first sync anchor.
            var result = Dictionary(uniqueKeysWithValues:displayed(DriveNode.sources).map { ($0.id,$0) })
            let recent = byFolder.values.sorted { $0.stamp > $1.stamp }.prefix(6)
            for (i,listing) in recent.enumerated() {
                let previous = displayed(listing.children)
                let rows = refresh && i < 3 ? (try? await load(listing.folder,client:client)) ?? previous : previous
                for item in rows { result[item.id] = item }
            }
            _ = try client.access()
            return Array(result.values)
        }
        let parent = try node(id,client:client)
        if refresh { return try await load(parent,client:client) }
        return displayed(byFolder[parent.id]?.children ?? [])
    }

    func load(_ folder:DriveNode, client:DriveClient) async throws -> [DriveNode] {
        let children = try await client.list(folder)
        try Task.checkCancellation()
        let url = try cache(client).appendingPathComponent(DriveAccess.identifier(folder.id)+".json")
        let listing = Listing(folder:folder,children:children,stamp:Date())
        try JSONEncoder().encode(listing).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        let ids = Set(children.map(\.id))
        for old in byFolder[folder.id]?.children ?? [] where !ids.contains(old.id) {
            removeSubtree(old.id, directory:url.deletingLastPathComponent())
        }
        byFolder[folder.id] = listing
        for item in children { nodes[item.id] = item }
        return displayed(children)
    }

    private func removeSubtree(_ id:String, directory:URL) {
        nodes[id] = nil
        aliases[id] = nil
        guard let previous = byFolder.removeValue(forKey:id) else { return }
        try? FileManager.default.removeItem(at:directory.appendingPathComponent(DriveAccess.identifier(id)+".json"))
        for child in previous.children { removeSubtree(child.id,directory:directory) }
    }
}

final class DriveEnumerator: NSObject, NSFileProviderEnumerator {
    let container: NSFileProviderItemIdentifier
    let client: DriveClient
    private var task: Task<Void,Never>?
    init(_ container: NSFileProviderItemIdentifier, client: DriveClient) {
        self.container = container
        self.client = client
    }
    func invalidate() { task?.cancel() }

    func enumerateItems(for observer: NSFileProviderEnumerationObserver, startingAt page: NSFileProviderPage) {
        task = Task {
            do {
                let rows = try await DriveIndex.shared.items(container,client:client,refresh:container != .workingSet)
                try Task.checkCancellation()
                observer.didEnumerate(rows.map(DriveItem.init))
                observer.finishEnumerating(upTo:nil)
            } catch { observer.finishEnumeratingWithError(error) }
        }
    }

    private func anchor(_ items:[DriveNode]) -> NSFileProviderSyncAnchor {
        let keys = items.map { $0.id + "|" + $0.stamp + "|" + String($0.size ?? -1) + "|" + $0.name }.sorted()
        return NSFileProviderSyncAnchor(Data(DriveAccess.identifier(keys.joined(separator:"\n")).utf8))
    }
    func currentSyncAnchor(completionHandler: @escaping (NSFileProviderSyncAnchor?) -> Void) {
        Task {
            guard let rows = try? await DriveIndex.shared.items(container,client:client,refresh:false) else {
                completionHandler(nil)
                return
            }
            completionHandler(anchor(rows))
        }
    }
    func enumerateChanges(for observer:NSFileProviderChangeObserver, from syncAnchor:NSFileProviderSyncAnchor) {
        task = Task {
            do {
                let old = try await DriveIndex.shared.items(container,client:client,refresh:false)
                if syncAnchor != anchor(old) { throw NSFileProviderError(.syncAnchorExpired) }
                let rows = try await DriveIndex.shared.items(container,client:client,refresh:true)
                try Task.checkCancellation()
                let previous = Dictionary(uniqueKeysWithValues:old.map { ($0.id,$0) })
                let current = Set(rows.map(\.id))
                let removed = old.filter { container != .workingSet && !current.contains($0.id) }
                let changed = rows.filter { previous[$0.id] != $0 }
                if !removed.isEmpty { observer.didDeleteItems(withIdentifiers:removed.map { .init(rawValue:$0.id) }) }
                if !changed.isEmpty { observer.didUpdate(changed.map(DriveItem.init)) }
                observer.finishEnumeratingChanges(upTo:anchor(rows),moreComing:false)
            } catch { observer.finishEnumeratingWithError(error) }
        }
    }
}

final class LumarisFileProvider: NSObject, NSFileProviderReplicatedExtension {
    private let client: DriveClient
    private let domain: NSFileProviderDomain

    required init(domain: NSFileProviderDomain) {
        self.domain = domain
        client = DriveClient(domain:domain.identifier.rawValue)
        super.init()
    }
    func invalidate() {}
    func enumerator(for containerItemIdentifier:NSFileProviderItemIdentifier,request:NSFileProviderRequest) throws -> NSFileProviderEnumerator {
        guard containerItemIdentifier != .trashContainer else { throw NSFileProviderError(.noSuchItem) }
        return DriveEnumerator(containerItemIdentifier,client:client)
    }
    private func operation(_ work:@escaping () async -> Void) -> Progress {
        let progress = Progress(totalUnitCount:1)
        let task = Task { await work(); progress.completedUnitCount = 1 }
        progress.cancellationHandler = { task.cancel() }
        return progress
    }
    func item(for identifier:NSFileProviderItemIdentifier,request:NSFileProviderRequest,
              completionHandler:@escaping (NSFileProviderItem?,Error?) -> Void) -> Progress {
        operation { [client] in
            do { completionHandler(DriveItem(try await DriveIndex.shared.node(identifier,client:client)),nil) }
            catch { completionHandler(nil,error) }
        }
    }
    func fetchContents(for itemIdentifier:NSFileProviderItemIdentifier,version requestedVersion:NSFileProviderItemVersion?,
                       request:NSFileProviderRequest,completionHandler:@escaping (URL?,NSFileProviderItem?,Error?) -> Void) -> Progress {
        operation { [client,domain] in
            do {
                let node = try await DriveIndex.shared.node(itemIdentifier,client:client)
                let item = DriveItem(node)
                if let requestedVersion, requestedVersion.contentVersion != item.itemVersion.contentVersion {
                    throw CocoaError(.fileReadUnknown)
                }
                guard let manager = NSFileProviderManager(for:domain) else { throw NSFileProviderError(.notAuthenticated) }
                let file = try manager.temporaryDirectoryURL().appendingPathComponent(UUID().uuidString)
                try await client.fetch(node,to:file)
                completionHandler(file,item,nil)
            } catch { completionHandler(nil,nil,error) }
        }
    }
    func createItem(basedOn itemTemplate:NSFileProviderItem,fields:NSFileProviderItemFields,contents url:URL?,
                    options:NSFileProviderCreateItemOptions,request:NSFileProviderRequest,
                    completionHandler:@escaping (NSFileProviderItem?,NSFileProviderItemFields,Bool,Error?) -> Void) -> Progress {
        operation { [client] in
            do {
                let parent = try await DriveIndex.shared.node(itemTemplate.parentItemIdentifier,client:client)
                let created = try await client.create(itemTemplate.filename,parent:parent,contents:url,folder:itemTemplate.contentType == .folder)
                completionHandler(DriveItem(created),[],false,nil)
            } catch { completionHandler(nil,[],false,error) }
        }
    }
    // Editing an existing remote document requires versioned conditional
    // writes. Renaming is an on-device alias only.
    func modifyItem(_ item:NSFileProviderItem,baseVersion version:NSFileProviderItemVersion,
                    changedFields:NSFileProviderItemFields,contents newContents:URL?,options:NSFileProviderModifyItemOptions,
                    request:NSFileProviderRequest,completionHandler:@escaping (NSFileProviderItem?,NSFileProviderItemFields,Bool,Error?) -> Void) -> Progress {
        operation { [client] in
            do {
                guard changedFields == .filename, newContents == nil else { throw CocoaError(.fileWriteNoPermission) }
                let node = try await DriveIndex.shared.rename(item.itemIdentifier,name:item.filename,client:client)
                completionHandler(DriveItem(node),[],false,nil)
            } catch { completionHandler(nil,[],false,error) }
        }
    }
    func deleteItem(identifier:NSFileProviderItemIdentifier,baseVersion version:NSFileProviderItemVersion,
                    options:NSFileProviderDeleteItemOptions,request:NSFileProviderRequest,
                    completionHandler:@escaping (Error?) -> Void) -> Progress {
        completionHandler(CocoaError(.fileWriteNoPermission))
        return Progress(totalUnitCount:0)
    }
}
