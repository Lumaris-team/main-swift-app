import SwiftUI

// MARK: - Link an existing file to a chapter — storage (MEGA) or
// ÉcoleDirecte (cloud élève modifiable, espaces de travail lecture seule).
// Picking an ED file registers its UNC path in the storage `files` table
// (source="ed") so the returned id works everywhere linked_files is used.

struct FileLinkItem: Identifiable {
    let id: String        // files-table id: MEGA node id or ED UNC path
    let name: String
    let size: Int
    let source: String    // "mega" | "ed"
}

struct FileLinkPickerSheet: View {
    @ObservedObject var store: WorkspaceStore
    /// Ids already linked — shown as "Lié ✓" and not pickable.
    var linked: Set<String> = []
    let onPick: (FileLinkItem) -> Void
    @Environment(\.dismiss) private var dismiss

    private enum Tab: String, CaseIterable { case storage, edCloud, edWorkspaces }
    @State private var tab: Tab = .storage
    @State private var search = ""

    // Storage results
    @State private var storageRows: [[String: Any]] = []
    // ED state — same model as FilesView
    @State private var edFolders: [APIClient.EDFileItem] = []
    @State private var edFiles: [APIClient.EDFileItem] = []
    @State private var edWorkspaces: [[String: Any]] = []
    @State private var edTrail: [Crumb] = [Crumb(label: "Cloud", scope: "E", idfolder: "")]
    @State private var edWsBrowse = false
    @State private var revision = 0
    @State private var linking = false
    @State private var loading = false
    @State private var error: String?

    struct Crumb: Identifiable {
        let id = UUID()
        let label: String
        let scope: String
        let idfolder: String
    }

    private var edScope: String { edTrail.last?.scope ?? "E" }
    private var edIdfolder: String { edTrail.last?.idfolder ?? "" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $tab) {
                    Text("Stockage").tag(Tab.storage)
                    Text("Cloud ED").tag(Tab.edCloud)
                    Text("Espaces ED").tag(Tab.edWorkspaces)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .onChange(of: tab) { _, _ in Task { await reload() } }

                if tab == .storage {
                    storageSearch
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                content.disabled(linking)
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Lier un fichier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task { await reload() }
        }
        .frostedSheet()
    }

    private var storageSearch: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Rechercher…", text: $search)
                .textFieldStyle(.plain)
                .onSubmit { Task { await loadStorage() } }
            if !search.isEmpty {
                Button { search = ""; Task { await loadStorage() } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var content: some View {
        if tab == .storage { storageList } else { edContent }
    }

    // MARK: - Storage (registered files: MEGA + previously linked ED)

    @ViewBuilder private var storageList: some View {
        if loading {
            Spacer(); ProgressView(); Spacer()
        } else if storageRows.isEmpty {
            ContentUnavailableView("Aucun fichier", systemImage: "doc",
                                   description: Text(error ?? "Aucun fichier enregistré."))
        } else {
            List {
                ForEach(Array(storageRows.enumerated()), id: \.offset) { _, f in
                    let id = J.str(f, "id")
                    let name = J.str(f, "name")
                    let isEd = J.str(f, "source") == "ed"
                    Button {
                        pick(FileLinkItem(id: id, name: name, size: J.int(f, "size"), source: isEd ? "ed" : "mega"))
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isEd ? "icloud" : "externaldrive")
                                .foregroundStyle(isEd ? AppTheme.uiAccent : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(name.isEmpty ? id : name).font(.subheadline.weight(.medium)).lineLimit(1)
                                    if isEd {
                                        Text("ED").font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(AppTheme.uiAccent.opacity(0.15), in: Capsule())
                                            .foregroundStyle(AppTheme.uiAccent)
                                    }
                                }
                                Text("\(J.str(f, "path"))\(J.int(f, "size") > 0 ? " · \(ByteCountFormatter.string(fromByteCount: Int64(J.int(f, "size")), countStyle: .file))" : "")")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if linked.contains(id) {
                                Text("Lié ✓").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(linked.contains(id))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - ED (cloud + workspaces)

    @ViewBuilder private var edContent: some View {
        VStack(spacing: 0) {
            if !(tab == .edWorkspaces && !edWsBrowse), !edTrail.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if tab == .edWorkspaces && edWsBrowse {
                            Button {
                                edWsBrowse = false
                                edTrail = [Crumb(label: "Cloud", scope: "E", idfolder: "")]
                                Task { await loadEd() }
                            } label: {
                                Text("‹ Espaces")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color(.secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.primary)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                        }
                        ForEach(edTrail.indices, id: \.self) { i in
                            if i > 0 {
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            }
                            Button {
                                edTrail = Array(edTrail.prefix(i + 1))
                                Task { await loadEd() }
                            } label: {
                                Text(edTrail[i].label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color(.secondarySystemFill))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.primary)
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
            }
            edList
        }
    }

    @ViewBuilder private var edList: some View {
        if loading && edFolders.isEmpty && edFiles.isEmpty && edWorkspaces.isEmpty {
            Spacer(); ProgressView(); Spacer()
        } else if tab == .edWorkspaces && !edWsBrowse {
            if edWorkspaces.isEmpty {
                ContentUnavailableView("Aucun espace de travail", systemImage: "person.3",
                                       description: Text(error ?? "Tes classes et groupes apparaîtront ici."))
            } else {
                List {
                    ForEach(Array(edWorkspaces.enumerated()), id: \.offset) { _, ws in
                        let wid = J.int(ws, "id")
                        let titre = J.str(ws, "titre").isEmpty ? "Espace de travail" : J.str(ws, "titre")
                        let hasCloud = (ws["cloud"] as? Bool) ?? false
                        Button {
                            guard hasCloud else { error = "Cet espace n'a pas de cloud."; return }
                            edTrail = [Crumb(label: titre, scope: "W:\(wid)", idfolder: "")]
                            edWsBrowse = true
                            Task { await loadEd() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "person.3.fill").foregroundStyle(AppTheme.uiAccent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(titre).font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text("\(J.str(ws, "creePar"))\(J.int(ws, "nbMembres") > 0 ? " · \(J.int(ws, "nbMembres")) membre(s)" : "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        } else if edFolders.isEmpty && edFiles.isEmpty {
            ContentUnavailableView("Dossier vide", systemImage: "folder",
                                   description: Text(error ?? "Aucun fichier ici."))
        } else {
            List {
                ForEach(edFolders) { f in
                    Button {
                        edTrail.append(Crumb(label: f.name, scope: edScope, idfolder: f.id))
                        Task { await loadEd() }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill").foregroundStyle(AppTheme.uiAccent)
                            Text(f.name).font(.subheadline.weight(.medium)).lineLimit(1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
                ForEach(edFiles) { f in
                    let already = linked.contains(f.id)
                    Button {
                        Task { await pickEd(f) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(f.name).font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text("ED").font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(AppTheme.uiAccent.opacity(0.15), in: Capsule())
                                        .foregroundStyle(AppTheme.uiAccent)
                                    if f.readonly {
                                        Text("RO").font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(Color.secondary.opacity(0.15), in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if already {
                                Text("Lié ✓").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(already)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Loading

    private func reload() async {
        switch tab {
        case .storage: await loadStorage()
        case .edCloud: edWsBrowse = false; edTrail = [Crumb(label: "Cloud", scope: "E", idfolder: "")]; await loadEd()
        case .edWorkspaces: edWsBrowse = false; await loadEd()
        }
    }

    private func loadStorage() async {
        revision += 1
        let request = revision
        loading = true
        error = nil
        defer { if revision == request { loading = false } }
        do {
            let rows = try await store.api.storageFilesList(search:search,limit:200)
            guard request == revision, tab == .storage else { return }
            storageRows = rows
        } catch {
            guard request == revision, !APIClient.isCancellation(error) else { return }
            self.error = error.localizedDescription
        }
    }

    private func loadEd() async {
        edWorkspaces = []; edFiles = []; edFolders = []
        revision += 1
        let request = revision
        loading = true
        error = nil
        defer { if revision == request { loading = false } }
        do {
            if tab == .edWorkspaces && !edWsBrowse {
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
        } catch {
            guard request == revision, !APIClient.isCancellation(error) else { return }
            self.error = error.localizedDescription
            edFolders = []; edFiles = []
        }
    }

    // MARK: - Pick

    private func pick(_ item: FileLinkItem) {
        onPick(item)
        dismiss()
    }

    /// ED pick — register the UNC path in the storage files table first so
    /// lookup/download/linked_files treat it like any other file.
    private func pickEd(_ f: APIClient.EDFileItem) async {
        let unc = f.id
        let path = unc.replacingOccurrences(of: "\\", with: "/")
        guard !linking else { return }
        linking = true
        defer { linking = false }
        do {
            try await store.api.storageFilesRegister([
                "id": unc, "path": path, "name": f.name,
                "size": f.size, "source": "ed", "remote_path": unc,
            ])
        } catch {
            self.error = "Impossible de lier ce fichier. Réessaie dans un instant."
            return
        }
        pick(FileLinkItem(id: unc, name: f.name, size: f.size, source: "ed"))
    }
}
