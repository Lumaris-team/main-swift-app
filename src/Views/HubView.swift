import SwiftUI

// MARK: - Hub « Tout » — index of every Lumaris space

struct HubView: View {
    @ObservedObject var store: WorkspaceStore
    /// Distance de scroll vers le bas — pilote le flou du haut.
    @State private var scrollDistance: CGFloat = 0

    // Tâches / Matières / Planning / Accueil sont déjà dans la barre du bas
    // ou masqués — ce hub ne liste que les espaces « autres ».
    private let sections: [(String, String, String)] = [
        ("sparkles", "Intelligence IA", "ai"),
        ("folder.fill", "Fichiers", "files"),
        ("globe", "Websites", "websites"),
        ("wrench.and.screwdriver.fill", "Outils", "tools"),
        ("gearshape.fill", "Réglages", "settings"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ScrollOffsetProbe()
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(sections, id: \.1) { icon, title, _ in
                        NavigationLink {
                            destination(for: title)
                        } label: {
                            VStack(spacing: 10) {
                                Image(systemName: icon)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(store.theme.accent)
                                    .frame(height: 44)
                                Text(title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .liquidGlass()
                        }
                        .buttonStyle(.plain)
                    }
                    }
                }
                .padding()
            }
            .trackScrollDistance($scrollDistance)
            .overlay(alignment: .top) { TopScrollFade(opacity: min(1, scrollDistance / 24)) }
            .background { store.theme.backgroundView() }
        }
    }

    @ViewBuilder
    private func destination(for title: String) -> some View {
        switch title {
        case "Intelligence IA": AIView(store: store)
        case "Fichiers": FilesView(store: store)
        case "Websites": WebsitesView(store: store)
        case "Outils": ToolsView(store: store)
        default: SettingsView(store: store)
        }
    }
}
