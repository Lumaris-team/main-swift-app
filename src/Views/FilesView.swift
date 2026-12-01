import SwiftUI
import UIKit

// MARK: - Fichiers — MEGA browser via /api/files/*

struct FilesView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var folders: [APIClient.FileItem] = []
    @State private var files: [APIClient.FileItem] = []
    @State private var path: [String] = []          // breadcrumb components
    @State private var loading = false
    @State private var error: String?
    @State private var downloading: String?

    private var currentPath: String { path.joined(separator: "/") }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Breadcrumb
                if !path.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            crumb("racine") { path = [] }
                            ForEach(path.indices, id: \.self) { i in
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                                crumb(path[i]) { path = Array(path.prefix(i + 1)) }
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical, 8)
                }

                if loading && folders.isEmpty && files.isEmpty {
                    Spacer(); ProgressView(); Spacer()
                } else if folders.isEmpty && files.isEmpty {
                    ContentUnavailableView("Dossier vide", systemImage: "folder",
                                           description: Text(error ?? "Aucun fichier ici."))
                } else {
                    List {
                        ForEach(folders) { f in
                            Button { path.append(f.name); Task { await load() } } label: {
                                row(f, icon: "folder.fill", tint: store.theme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(files) { f in
                            Button { Task { await open(f) } } label: {
                                row(f, icon: iconFor(f.name), tint: .secondary)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { Task { await delete(f) } } label: {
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
                        .background { store.theme.backgroundView() }
            .navigationTitle("Fichiers")
            .toolbarBackground(.hidden, for: .navigationBar)
            .task { await load() }
            .overlay {
                if let downloading {
                    VStack {
                        ProgressView(downloading)
                        Text("Ouverture de \(downloading)…").font(.footnote)
                    }
                    .padding(16)
                    .liquidGlass()
                }
            }
        }
    }

    private func row(_ f: APIClient.FileItem, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.subheadline.weight(.medium)).lineLimit(1)
                HStack(spacing: 8) {
                    if !f.isFolder {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))
                    }
                    if !f.modified.isEmpty {
                        Text(f.modified).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if !f.isFolder {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.secondary)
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

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await store.api.filesList(currentPath)
            folders = result.folders
            files = result.files
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Resolve the public MEGA URL then hand it to the system (Safari/share sheet).
    private func open(_ f: APIClient.FileItem) async {
        downloading = f.name
        defer { downloading = nil }
        do {
            let url = try await store.api.fileDownloadURL(f.path)
            await MainActor.run {
                UIApplication.shared.open(url)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ f: APIClient.FileItem) async {
        do {
            try await store.api.fileDelete(f.path)
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
