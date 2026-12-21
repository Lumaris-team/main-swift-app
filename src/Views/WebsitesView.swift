import SwiftUI
import UIKit

// MARK: - Websites — mirrors account-pages/websites

struct WebsitesView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var websites: [[String: Any]] = []
    @State private var loading = false
    @State private var error: String?
    @State private var showAdd = false
    @State private var editing: [String: Any]?
    @State private var query = ""
    /// Distance de scroll vers le bas — pilote le flou du haut.
    @State private var scrollDistance: CGFloat = 0

    /// Sites filtrés par la recherche de la barre du haut.
    private var visibleWebsites: [[String: Any]] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return websites }
        return websites.filter {
            J.str($0, "name").lowercased().contains(q) || J.str($0, "url").lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScrollOffsetProbe()
                if visibleWebsites.isEmpty && !loading {
                    ContentUnavailableView("Aucun website",
                                           systemImage: "globe",
                                           description: Text(query.isEmpty ? "Ajoute tes sites préférés." : "Aucun résultat pour « \(query) »."))
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(visibleWebsites.indices, id: \.self) { i in
                            let w = visibleWebsites[i]
                            let name = J.str(w, "name")
                            let url = J.str(w, "url")
                            Button {
                                if let u = URL(string: url.hasPrefix("http") ? url : "https://\(url)") {
                                    UIApplication.shared.open(u)
                                }
                            } label: {
                                VStack(spacing: 10) {
                                    AsyncImage(url: faviconURL(url)) { img in
                                        img.resizable().scaledToFit()
                                    } placeholder: {
                                        Image(systemName: "globe").foregroundStyle(store.theme.accent)
                                    }
                                    .frame(width: 40, height: 40)
                                    Text(name.isEmpty ? url : name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                                .liquidGlass()
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { editing = w } label: { Label("Modifier", systemImage: "pencil") }
                                Button(role: .destructive) { Task { await remove(name) } } label: {
                                    Label("Supprimer", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding()
                    }
                }
            }
            .trackScrollDistance($scrollDistance)
            .overlay(alignment: .top) { TopScrollFade(opacity: min(1, scrollDistance / 24)) }
                        .background { store.theme.backgroundView() }
            .navigationTitle("Websites")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                    NavSearchField(text: $query)
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(isPresented: $showAdd) {
                WebsiteForm(title: "Ajouter un website") { name, url in
                    await add(name: name, url: url)
                }
            }
            .sheet(item: $editing) { w in
                WebsiteForm(title: "Modifier \(J.str(w, "name"))", initialName: J.str(w, "name"),
                            initialURL: J.str(w, "url")) { name, url in
                    await update(oldName: J.str(w, "name"), newName: name, newUrl: url)
                }
            }
        }
    }

    private func faviconURL(_ url: String) -> URL? {
        var host = url
        if let c = URLComponents(string: url.hasPrefix("http") ? url : "https://\(url)") {
            host = c.host ?? host
        }
        return URL(string: "https://www.google.com/s2/favicons?domain=\(host)&sz=64")
    }

    private func load() async {
        loading = true
        defer { loading = false }
        websites = (try? await store.api.websites()) ?? []
    }

    private func add(name: String, url: String) async {
        websites = (try? await store.api.websiteAdd(name: name, url: url)) ?? websites
        showAdd = false
    }

    private func update(oldName: String, newName: String, newUrl: String) async {
        websites = (try? await store.api.websiteUpdate(oldName: oldName, newName: newName, newUrl: newUrl)) ?? websites
        editing = nil
    }

    private func remove(_ name: String) async {
        try? await store.api.websiteDelete(name: name)
        websites = (try? await store.api.websites()) ?? []
    }
}

// MARK: - Add/edit form

private struct WebsiteForm: View {
    let title: String
    var initialName = ""
    var initialURL = ""
    let onSave: (String, String) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nom", text: $name)
                TextField("URL (ex. https://exemple.com)", text: $url)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
            }
            .frostedScrollSurface()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        saving = true
                        Task {
                            await onSave(name.trimmingCharacters(in: .whitespaces),
                                         url.trimmingCharacters(in: .whitespaces))
                            saving = false
                            dismiss()
                        }
                    }
                    .disabled(saving || name.isEmpty || url.isEmpty)
                }
            }
            .onAppear {
                name = initialName
                url = initialURL
            }
        }
        .frostedSheet()
        .presentationDetents([.medium, .large])
    }
}

extension [String: Any]: @retroactive Identifiable {
    public var id: String { "\(J.str(self, "name"))|\(J.str(self, "url"))" }
}
