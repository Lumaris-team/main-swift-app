import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Fichiers — MEGA + ÉcoleDirecte (cloud modifiable, espaces RO)

struct FilesView: View {
    @ObservedObject var store: WorkspaceStore

    // Source picker: mega | edCloud | edWorkspaces
    @State private var revision = 0
    @State private var locationInfo: String?
    @State private var connecting = false
    @State private var source: Source = .mega
    enum Source: String, CaseIterable { case mega, edCloud, edWorkspaces }

    // MEGA state
    @State private var folders: [APIClient.FileItem] = []
    @State private var files: [APIClient.FileItem] = []
    @State private var path: [String] = []

    // ED state
    @State private var edFolders: [APIClient.EDFileItem] = []
    @State private var edFiles: [APIClient.EDFileItem] = []
    @State private var edWorkspaces: [[String: Any]] = []
    @State private var edTrail: [EDCrumb] = [EDCrumb(label: "Cloud", scope: "E", idfolder: "")]
    @State private var edReadonly = false
    /// true once the user drilled into a workspace cloud from the "Espaces ED"
    /// tab — the list then shows that cloud (read-only) instead of the ws list.
    @State private var edWsBrowse = false
    private var edScope: String { edTrail.last?.scope ?? "E" }
    private var edIdfolder: String { edTrail.last?.idfolder ?? "" }

    struct EDCrumb: Identifiable {
        let id = UUID()
        let label: String
        let scope: String   // "E" or "W:{id}"
        let idfolder: String // UNC path, "" = root
    }

    @State private var loading = false
    @State private var error: String?
    @State private var downloading: String?
    @State private var shareURL: URL?
    @State private var query = ""

    /// Filtre de la recherche en barre du haut — insensible à la casse.
    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }
    private func match(_ name: String) -> Bool {
        q.isEmpty || name.lowercased().contains(q)
    }
    private var visibleFolders: [APIClient.FileItem] { folders.filter { match($0.name) } }
    private var visibleFiles: [APIClient.FileItem] { files.filter { match($0.name) } }
    private var visibleEdFolders: [APIClient.EDFileItem] { edFolders.filter { match($0.name) } }
    private var visibleEdFiles: [APIClient.EDFileItem] { edFiles.filter { match($0.name) } }
    private var visibleWorkspaces: [[String: Any]] {
        edWorkspaces.filter { match(J.str($0, "titre").isEmpty ? "Espace de travail" : J.str($0, "titre")) }
    }

    // ED mutations (student cloud only)
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renaming: APIClient.EDFileItem?
    @State private var renameText = ""
    @State private var showFileImporter = false
    @State private var deleting: APIClient.EDFileItem?

    private var currentPath: String { path.joined(separator: "/") }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $source) {
                    Text("MEGA").tag(Source.mega)
                    Text("ÉcoleDirecte").tag(Source.edCloud)
                    Text("Espaces ED").tag(Source.edWorkspaces)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .onChange(of: source) { _, _ in
                    edWsBrowse = false
                    edTrail = [EDCrumb(label:"Cloud",scope:"E",idfolder:"")]
                    query = ""
                    edFolders = []; edFiles = []; edWorkspaces = []
                    edReadonly = true
                    Task { await reload() }
                }

                if let error {
                    Button { Task { await reload() } } label: {
                        Label(error, systemImage:"arrow.clockwise").font(.footnote).multilineTextAlignment(.leading)
                    }.padding(.horizontal)
                }
                content
                    .softTopScrollEdge()
            }
            .background { store.theme.backgroundView() }
            .navigationTitle("Fichiers")
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button {
                        connecting = true
                        Task {
                            locationInfo = await FilesLocation.connect(store.api) ? FilesLocation.instructions : FilesLocation.unavailable
                            connecting = false
                        }
                    } label: { Label("Emplacement dans Fichiers",systemImage:"externaldrive.badge.icloud") }
                    .disabled(connecting)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if source == .mega || (source == .edCloud && !edReadonly && edScope == "E") {
                        Menu {
                            Button { showNewFolder = true } label: { Label("Nouveau dossier", systemImage: "folder.badge.plus") }
                            Button { showFileImporter = true } label: { Label("Importer un fichier", systemImage: "square.and.arrow.up") }
                        } label: { Image(systemName: "plus") }
                    }
                    NavSearchField(text: $query)
                }
            }
            .task { await reload() }
            .overlay {
                if let downloading {
                    VStack {
                        ProgressView(downloading)
                        Text("Téléchargement de \(downloading)…").font(.footnote)
                    }
                    .padding(16)
                    .liquidGlass()
                }
            }
            .alert("Lumaris dans Fichiers", isPresented:Binding(get:{locationInfo != nil},set:{ if !$0 { locationInfo = nil } })) {
                Button("OK") { locationInfo = nil }
            } message: { Text(locationInfo ?? "") }
            .alert("Nouveau dossier", isPresented: $showNewFolder) {
                TextField("Nom du dossier", text: $newFolderName)
                Button("Créer") { Task { await edMkdir() } }
                Button("Annuler", role: .cancel) { newFolderName = "" }
            }
            .alert("Renommer", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nouveau nom", text: $renameText)
                Button("Renommer") {
                    if let item = renaming { Task { await edRename(item) } }
                    renaming = nil
                }
                Button("Annuler", role: .cancel) { renaming = nil }
            }
            .confirmationDialog("Supprimer ce fichier ?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let item = deleting { Task { await edDelete(item) } }
                    deleting = nil
                }
                Button("Annuler", role: .cancel) { deleting = nil }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { Task { await edUpload(urls) } }
            }
            .sheet(item: Binding(get: { shareURL.map { ShareItem(url: $0) } }, set: { _ in shareURL = nil })) { item in
                ActivityView(activityItems: [item.url]).onDisappear { try? FileManager.default.removeItem(at:item.url.deletingLastPathComponent()) }
            }
        }
    }

    private struct ShareItem: Identifiable { let id = UUID(); let url: URL }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch source {
        case .mega: megaContent
        case .edCloud: edContent(editable: true)
        case .edWorkspaces: edContent(editable: false)
        }
    }

    // MARK: - MEGA

    @ViewBuilder private var megaContent: some View {
        VStack(spacing: 0) {
            if !path.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        crumb("racine") { path = []; Task { await load() } }
                        ForEach(path.indices, id: \.self) { i in
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            crumb(path[i]) { path = Array(path.prefix(i + 1)); Task { await load() } }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
            }
            megaList
        }
    }

    @ViewBuilder private var megaList: some View {
        if loading && folders.isEmpty && files.isEmpty {
            Spacer(); ProgressView(); Spacer()
        } else if visibleFolders.isEmpty && visibleFiles.isEmpty {
            ContentUnavailableView("Dossier vide", systemImage: "folder",
                                   description: Text(q.isEmpty ? (error ?? "Aucun fichier ici.") : "Aucun résultat pour « \(query) »."))
        } else {
            List {
                ForEach(visibleFolders) { f in
                    Button { path.append(f.name); Task { await load() } } label: {
                        row(name: f.name, icon: "folder.fill", tint: store.theme.accent,
                            meta: f.modified, isFolder: true)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(visibleFiles) { f in
                    Button { Task { await openMega(f) } } label: {
                        row(name: f.name, icon: iconFor(f.name), tint: .secondary,
                            meta: "\(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))\(f.modified.isEmpty ? "" : " · \(f.modified)")",
                            isFolder: false)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { Task { await deleteMega(f) } } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await load() }
        }
    }

    // MARK: - ED (cloud + workspaces)

    @ViewBuilder private func edContent(editable: Bool) -> some View {
        VStack(spacing: 0) {
            if !(source == .edWorkspaces && !edWsBrowse), !edTrail.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if source == .edWorkspaces && edWsBrowse {
                            crumb("‹ Espaces") {
                                edWsBrowse = false
                                edTrail = [EDCrumb(label: "Cloud", scope: "E", idfolder: "")]
                                Task { await loadEd() }
                            }
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                        }
                        ForEach(edTrail.indices, id: \.self) { i in
                            if i > 0 {
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            }
                            crumb(edTrail[i].label) {
                                edTrail = Array(edTrail.prefix(i + 1))
                                Task { await loadEd() }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
            }
            edList(editable: editable)
        }
    }

    @ViewBuilder private func edList(editable: Bool) -> some View {
        if loading && edFolders.isEmpty && edFiles.isEmpty && edWorkspaces.isEmpty {
            Spacer(); ProgressView(); Spacer()
        } else if source == .edWorkspaces && !edWsBrowse {
            if visibleWorkspaces.isEmpty {
                ContentUnavailableView("Aucun espace de travail", systemImage: "person.3",
                                       description: Text(q.isEmpty ? (error ?? "Tes classes et groupes apparaîtront ici.") : "Aucun résultat pour « \(query) »."))
            } else {
                List {
                    ForEach(Array(visibleWorkspaces.enumerated()), id: \.offset) { _, ws in
                        let wid = J.int(ws, "id")
                        let titre = J.str(ws, "titre").isEmpty ? "Espace de travail" : J.str(ws, "titre")
                        let hasCloud = (ws["cloud"] as? Bool) ?? false
                        Button {
                            guard hasCloud else { error = "Cet espace n'a pas de cloud de fichiers."; return }
                            edTrail = [EDCrumb(label: titre, scope: "W:\(wid)", idfolder: "")]
                            source = .edWorkspaces // stays; content switches on trail
                            edWsBrowse = true
                            Task { await loadEd() }
                        } label: {
                            row(name: titre, icon: "person.3.fill", tint: store.theme.accent,
                                meta: "\(J.str(ws, "creePar"))\(J.int(ws, "nbMembres") > 0 ? " · \(J.int(ws, "nbMembres")) membre(s)" : "")",
                                isFolder: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await loadEd() }
            }
        } else if visibleEdFolders.isEmpty && visibleEdFiles.isEmpty {
            ContentUnavailableView(edReadonly ? "Dossier vide (lecture seule)" : "Dossier vide",
                                   systemImage: "folder",
                                   description: Text(q.isEmpty ? (error ?? (edReadonly ? "Espace de travail ÉcoleDirecte — lecture seule." : "Aucun fichier ici.")) : "Aucun résultat pour « \(query) »."))
        } else {
            List {
                ForEach(visibleEdFolders) { f in
                    Button {
                        edTrail.append(EDCrumb(label: f.name, scope: edScope, idfolder: f.id))
                        Task { await loadEd() }
                    } label: {
                        row(name: f.name, icon: "folder.fill", tint: store.theme.accent,
                            meta: f.readonly ? "lecture seule" : f.date, isFolder: true)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if editable && !edReadonly && !f.readonly {
                            Button { renameText = f.name; renaming = f } label: { Label("Renommer", systemImage: "pencil") }
                            Button(role: .destructive) { deleting = f } label: { Label("Supprimer", systemImage: "trash") }
                        }
                    }
                }
                ForEach(visibleEdFiles) { f in
                    Button { Task { await openEd(f) } } label: {
                        row(name: f.name, icon: iconFor(f.name), tint: .secondary,
                            meta: "\(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))\(f.readonly ? " · lecture seule" : "")",
                            isFolder: false)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        if editable && !edReadonly && !f.readonly {
                            Button(role: .destructive) { deleting = f } label: {
                                Label("Supprimer", systemImage: "trash")
                            }
                        }
                    }
                    .contextMenu {
                        if editable && !edReadonly && !f.readonly {
                            Button { renameText = f.name; renaming = f } label: { Label("Renommer", systemImage: "pencil") }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await loadEd() }
        }
    }

    // MARK: - Shared row

    private func row(name: String, icon: String, tint: Color, meta: String, isFolder: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                if !meta.isEmpty {
                    Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if !isFolder {
                Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func crumb(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(.secondarySystemFill))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private func iconFor(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "heic", "webp": return "photo"
        case "mp4", "mov", "m4v": return "film"
        case "mp3", "wav", "m4a": return "waveform"
        case "zip", "rar", "7z", "tar", "gz": return "doc.zipper"
        case "doc", "docx", "txt", "rtf": return "doc.text"
        case "xls", "xlsx", "csv", "numbers": return "tablecells"
        case "ppt", "pptx", "key": return "rectangle.on.rectangle"
        default: return "doc"
        }
    }

    // MARK: - Loading

    private func reload() async {
        if source == .mega { await load() } else { await loadEd() }
    }

    private func load() async {
        guard source == .mega else { return }
        folders = []; files = []
        revision += 1
        let request = revision
        loading = true
        error = nil
        defer { if request == revision { loading = false } }
        do {
            let result = try await store.api.filesList(currentPath)
            guard request == revision, source == .mega else { return }
            folders = result.folders
            files = result.files
        } catch {
            guard request == revision, source == .mega, !APIClient.isCancellation(error) else { return }
            self.error = error.localizedDescription
        }
    }

    private func loadEd() async {
        guard source != .mega else { return }
        edReadonly = true
        edFiles = []; edFolders = []; edWorkspaces = []
        revision += 1
        let request = revision
        loading = true
        error = nil
        defer { if request == revision { loading = false } }
        do {
            if source == .edWorkspaces && !edWsBrowse {
                let spaces = try await store.api.edWorkspaces()
                guard request == revision else { return }
                edWorkspaces = spaces
                edFolders = []; edFiles = []
                return
            }
            let dir = try await store.api.edFilesList(scope: edScope, idfolder: edIdfolder)
            guard request == revision else { return }
            edFolders = dir.folders
            edFiles = dir.files
            edReadonly = dir.readonly || edScope.hasPrefix("W:")
        } catch {
            if request != revision || APIClient.isCancellation(error) { return }
            self.error = error.localizedDescription
            edFolders = []; edFiles = []
        }
    }

    // MARK: - MEGA actions

    private func openMega(_ f: APIClient.FileItem) async {
        downloading = f.name
        defer { downloading = nil }
        do {
            shareURL = try await store.api.privateFile(f.path,name:f.name,ed:false)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func deleteMega(_ f: APIClient.FileItem) async {
        do {
            try await store.api.fileDelete(f.path)
            FilesLocation.refresh()
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - ED actions

    private func openEd(_ f: APIClient.EDFileItem) async {
        if let link = f.link, let url = URL(string: link), url.scheme?.lowercased() == "https" {
            await MainActor.run { UIApplication.shared.open(url) }
            return
        }
        downloading = f.name
        defer { downloading = nil }
        do {
            shareURL = try await store.api.privateFile(f.id,name:f.name,ed:true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func edMkdir() async {
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        newFolderName = ""
        guard !name.isEmpty, ![".",".."].contains(name), !name.contains("/"), !name.contains("\\") else { return }
        if source == .mega {
            do {
                try await store.api.call("api/files/folder",body:["relativePath":(path+[name]).joined(separator:"/")])
                FilesLocation.refresh()
                await reload()
            } catch { self.error = error.localizedDescription }
            return
        }
        guard source == .edCloud, edScope == "E", !edReadonly else { return }
        do {
            try await store.api.edMkdir(parent: edIdfolder, name: name)
            FilesLocation.refresh()
            await loadEd()
        } catch { self.error = error.localizedDescription }
    }

    private func edRename(_ item: APIClient.EDFileItem) async {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != item.name else { return }
        do {
            try await store.api.edRename(node: item.raw, newLibelle: name)
            FilesLocation.refresh()
            await loadEd()
        } catch { self.error = error.localizedDescription }
    }

    private func edDelete(_ item: APIClient.EDFileItem) async {
        do {
            try await store.api.edDelete(nodes: [item.raw])
            FilesLocation.refresh()
            await loadEd()
        } catch { self.error = error.localizedDescription }
    }

    private func edUpload(_ urls: [URL]) async {
        let mega = source == .mega
        guard mega || (source == .edCloud && edScope == "E" && !edReadonly) else { return }
        let folder = path
        let parent = edIdfolder
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard !isDir else { self.error = "Lecture du fichier impossible."; return }
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            downloading = url.lastPathComponent
            do {
                defer { downloading = nil }
                if mega {
                    try await store.api.fileUpload(fileURL:url,filename:url.lastPathComponent,mimeType:mime,relativePath:(folder+[url.lastPathComponent]).joined(separator:"/"))
                } else {
                    guard let data = try? Data(contentsOf:url,options:.mappedIfSafe) else { self.error = "Lecture du fichier impossible."; return }
                    try await store.api.edFileUpload(data:data,filename:url.lastPathComponent,mimeType:mime,parent:parent)
                }
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        await reload()
    }
}

// MARK: - UIActivityViewController wrapper (shared with attachment opens)

struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
