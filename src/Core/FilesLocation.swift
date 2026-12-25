import Foundation
import FileProvider

@MainActor
enum FilesLocation {
    static let instructions = "Dans Fichiers, ouvre Explorer, touche ••• puis Modifier et active Lumaris dans Emplacements."
    static let unavailable = "Impossible de connecter Fichiers. Vérifie ta connexion et la mise à jour de ton instance Lumaris."
    private static var pending: Task<Bool,Never>?
    private static func clean(_ domain:NSFileProviderDomain) {
        if let url = DriveAccess.directory(domain.identifier.rawValue) { try? FileManager.default.removeItem(at:url) }
    }
    private static var generation = 0

    @discardableResult
    static func connect(_ api: APIClient) async -> Bool {
        if let pending { return await pending.value }
        let epoch = generation
        let request = Task { await register(api) }
        pending = request
        let result = await request.value
        if epoch == generation { pending = nil }
        return result
    }

    private static func register(_ api:APIClient) async -> Bool {
        guard !Task.isCancelled, api.isCurrentAccount, let base = api.auth.workerBase else { return false }
        let epoch = generation
        let old = DriveAccess.read()
        do {
            let previous = old?.base == base ? old?.grant ?? "" : ""
            let result = try await api.call("api/files/grant",body:["previous":previous])
            guard api.isCurrentAccount, epoch == generation, let payload = J.dict(result),
                  let grant = payload["grant"] as? String, !grant.isEmpty,
                  let expires = payload["expires"] as? Double else { return false }
            let access = DriveAccess(base:base, grant:grant, expires:Date(timeIntervalSince1970:expires/1000))
            guard access.expires > Date() else { return false }
            let domain = NSFileProviderDomain(identifier:.init(rawValue:access.domain),displayName:"Lumaris")
            let existing = try await NSFileProviderManager.domains()
            guard api.isCurrentAccount, epoch == generation else { return false }
            for item in existing where item.identifier != domain.identifier && item.identifier.rawValue.hasPrefix("lumaris-") {
                try await NSFileProviderManager.remove(item)
                clean(item)
            }
            guard api.isCurrentAccount, epoch == generation else { return false }
            try access.save()
            if !existing.contains(where: { $0.identifier == domain.identifier }) {
                try await NSFileProviderManager.add(domain)
            }
            guard api.isCurrentAccount, epoch == generation else { return false }
            if let manager = NSFileProviderManager(for:domain) {
                try? await manager.signalEnumerator(for:.rootContainer)
                try? await manager.signalEnumerator(for:.workingSet)
            }
            return true
        } catch { return false }
    }

    static func refresh() {
        guard let access = DriveAccess.read() else { return }
        let domain = NSFileProviderDomain(identifier:.init(rawValue:access.domain),displayName:"Lumaris")
        Task { try? await NSFileProviderManager(for:domain)?.signalEnumerator(for:.workingSet) }
    }

    static func disconnect() {
        generation += 1
        pending?.cancel()
        pending = nil
        DriveAccess.clear()
        Task {
            let list = (try? await NSFileProviderManager.domains()) ?? []
            for item in list where item.identifier.rawValue.hasPrefix("lumaris-") && item.identifier.rawValue != DriveAccess.read()?.domain {
                try? await NSFileProviderManager.remove(item)
                if DriveAccess.read()?.domain != item.identifier.rawValue { clean(item) }
            }
        }
    }
}
