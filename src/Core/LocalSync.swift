import Foundation
import BackgroundTasks

/// Sync planifiée — BGAppRefreshTask aux alentours de 1h et 7h (iOS décide
/// du moment exact, "si possible"). Chaque passage :
///   1. `WorkspaceStore.loadAll()` → miroir local complet (tasks, matières,
///      chapitres/notes, planning, dump de toutes les tables D1).
///   2. Listes de fichiers (métadonnées seules, jamais le contenu) écrites
///      dans Documents/ — visible dans l'app Fichiers sous l'emplacement
///      « Lumaris » (UIFileSharingEnabled) :
///        Stockage/                ← MEGA
///        Cloud ÉcoleDirecte/      ← cloud élève ED
///        Espaces de travail/<ws>/← workspaces ED (lecture seule)
@MainActor
enum LocalSync {
    static let bgTaskId = "com.danielersen.lumaris.bgrefresh"
    private static let hours = [1, 7]

    private static let lastSyncKey = "lumaris.lastSync"
    private static let minForegroundInterval: TimeInterval = 6 * 3600

    // MARK: - Scheduling

    /// Enregistre le handler BG — à appeler une fois au lancement.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskId, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            var expired = false
            refresh.expirationHandler = {
                Task { @MainActor in expired = true }
            }
            Task { @MainActor in
                await performFullSync()
                refresh.setTaskCompleted(success: !expired)
                schedule()
            }
        }
    }

    /// Prochain créneau 1h ou 7h (heure locale) — iOS peut retarder.
    static func schedule() {
        let now = Date()
        var best: Date?
        for hour in hours {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour; comps.minute = 0; comps.second = 0
            guard var candidate = Calendar.current.date(from: comps) else { continue }
            if candidate <= now { candidate = Calendar.current.date(byAdding: .day, value: 1, to: candidate) ?? candidate }
            if best == nil || candidate < best! { best = candidate }
        }
        guard let target = best else { return }
        let request = BGAppRefreshTaskRequest(identifier: bgTaskId)
        request.earliestBeginDate = target
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Sync complète — données + listes de fichiers. Utilisée par la tâche BG.
    static func performFullSync() async {
        let auth = AuthManager()
        guard auth.isAuthenticated else { return }
        let api = APIClient(auth: auth)
        let store = WorkspaceStore(api: api)
        await store.loadAll()
        await syncFileListings(api: api)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncKey)
    }

    /// Sync des seules listes de fichiers — appelée au lancement si la
    /// dernière sync complète date de plus de 6h.
    static func maybeSyncFiles(api: APIClient) async {
        let last = UserDefaults.standard.double(forKey: lastSyncKey)
        if Date().timeIntervalSince1970 - last < minForegroundInterval { return }
        await syncFileListings(api: api)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncKey)
    }

    // MARK: - File listings → Documents (app Fichiers)

    struct FNode {
        let name: String
        let kind: String          // "file" | "folder" | "link"
        let size: Int
        let modified: String
        var children: [FNode] = []
    }

    static func syncFileListings(api: APIClient) async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let docs else { return }

        // Stockage (MEGA) — parcours borné pour ne pas exploser le quota BG.
        var budget = ListingBudget()
        let mega = await buildMegaTree(api: api, path: "", depth: 0, budget: &budget)
        writeListing(to: docs.appendingPathComponent("Stockage", isDirectory: true), rootName: "Stockage", nodes: mega)

        // Cloud ÉcoleDirecte (scope "E").
        var edBudget = ListingBudget()
        if let cloud = try? await api.edFilesList(scope: "E", idfolder: "") {
            let nodes = await buildEdTree(api: api, scope: "E", dir: cloud, depth: 0, budget: &edBudget)
            writeListing(to: docs.appendingPathComponent("Cloud ÉcoleDirecte", isDirectory: true), rootName: "Cloud ÉcoleDirecte", nodes: nodes)
        }

        // Espaces de travail ED — un sous-dossier par workspace.
        if let workspaces = try? await api.edWorkspaces() {
            let wsRoot = docs.appendingPathComponent("Espaces de travail", isDirectory: true)
            for ws in workspaces where (ws["cloud"] as? Bool) == true {
                let wid = J.int(ws, "id")
                let titre = J.str(ws, "titre").isEmpty ? "Espace \(wid)" : J.str(ws, "titre")
                let safe = titre.replacingOccurrences(of: "[\\/:*?\"<>|]", with: "-", options: .regularExpression)
                let scope = "W:\(wid)"
                var wsBudget = ListingBudget()
                if let dir = try? await api.edFilesList(scope: scope, idfolder: "") {
                    let nodes = await buildEdTree(api: api, scope: scope, dir: dir, depth: 0, budget: &wsBudget)
                    writeListing(to: wsRoot.appendingPathComponent(safe, isDirectory: true), rootName: titre, nodes: nodes)
                }
            }
        }
    }

    /// Garde-fou : profondeur + nombre de dossiers visités par source.
    private final class ListingBudget {
        var dirs = 0
        let maxDirs = 300
        let maxDepth = 4
    }

    private static func buildMegaTree(api: APIClient, path: String, depth: Int, budget: inout ListingBudget) async -> [FNode] {
        guard depth <= budget.maxDepth, budget.dirs < budget.maxDirs else { return [] }
        budget.dirs += 1
        guard let listing = try? await api.filesList(path) else { return [] }
        var nodes: [FNode] = []
        for f in listing.folders {
            let children = await buildMegaTree(api: api, path: f.path, depth: depth + 1, budget: &budget)
            nodes.append(FNode(name: f.name, kind: "folder", size: 0, modified: f.modified, children: children))
        }
        for f in listing.files {
            nodes.append(FNode(name: f.name, kind: "file", size: f.size, modified: f.modified))
        }
        nodes.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return nodes
    }

    private static func buildEdTree(api: APIClient, scope: String, dir: APIClient.EDDir, depth: Int, budget: inout ListingBudget) async -> [FNode] {
        guard depth <= budget.maxDepth, budget.dirs < budget.maxDirs else { return [] }
        budget.dirs += 1
        var nodes: [FNode] = []
        for f in dir.folders {
            // `isLoaded == false` → sous-dossiers non chargés côté ED, on ne descend pas.
            let children: [FNode]
            if edNodeLoaded(f.raw) == false {
                children = []
            } else if let sub = try? await api.edFilesList(scope: scope, idfolder: f.id) {
                children = await buildEdTree(api: api, scope: scope, dir: sub, depth: depth + 1, budget: &budget)
            } else {
                children = []
            }
            nodes.append(FNode(name: f.name, kind: "folder", size: 0, modified: f.date, children: children))
        }
        for f in dir.files {
            nodes.append(FNode(name: f.name, kind: f.link != nil ? "link" : "file", size: f.size, modified: f.date))
        }
        nodes.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return nodes
    }

    /// isLoaded absent → true (comme normalizeNode côté worker : `!== false`).
    private static func edNodeLoaded(_ raw: [String: Any]) -> Bool {
        switch raw["isLoaded"] {
        case let b as Bool: return b
        case let n as Int: return n != 0
        case let s as String: return s != "false" && s != "0"
        default: return true
        }
    }

    // MARK: - Writers

    private static func writeListing(to dir: URL, rootName: String, nodes: [FNode]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // Nettoie les anciens manifests avant réécriture.
        for f in ["arborescence.txt", "fichiers.json"] {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
        let txt = renderTxt(nodes: nodes, rootName: rootName)
        try? txt.write(to: dir.appendingPathComponent("arborescence.txt"), atomically: true, encoding: .utf8)
        if let data = try? JSONSerialization.data(withJSONObject: nodes.map { $0.json }, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("fichiers.json"), options: .atomic)
        }
    }

    private static func renderTxt(nodes: [FNode], rootName: String, indent: String = "") -> String {
        var out = "\(rootName)\n"
        func walk(_ list: [FNode], _ pad: String) {
            for n in list {
                let icon = n.kind == "folder" ? "📁" : (n.kind == "link" ? "🔗" : "📄")
                let size = n.kind == "file" && n.size > 0
                    ? " — \(ByteCountFormatter.string(fromByteCount: Int64(n.size), countStyle: .file))" : ""
                let date = n.modified.isEmpty ? "" : " — \(n.modified)"
                out += "\(pad)\(icon) \(n.name)\(size)\(date)\n"
                if !n.children.isEmpty { walk(n.children, pad + "  ") }
            }
        }
        walk(nodes, "  ")
        return out
    }
}

private extension LocalSync.FNode {
    var json: [String: Any] {
        var d: [String: Any] = ["name": name, "type": kind]
        if size > 0 { d["size"] = size }
        if !modified.isEmpty { d["modified"] = modified }
        if !children.isEmpty { d["children"] = children.map { $0.json } }
        return d
    }
}
