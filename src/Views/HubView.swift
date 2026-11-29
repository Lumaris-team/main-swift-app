import SwiftUI

// MARK: - Hub « Tout » — index of every Lumaris space

struct HubView: View {
    @ObservedObject var store: WorkspaceStore

    private let sections: [(String, String, String)] = [
        ("house.fill", "Accueil", "home"),
        ("checklist", "Tâches", "tasks"),
        ("calendar", "Planning", "timetable"),
        ("book.fill", "Matières", "subjects"),
        ("sparkles", "Intelligence IA", "ai"),
        ("folder.fill", "Fichiers", "files"),
        ("globe", "Websites", "websites"),
        ("wrench.and.screwdriver.fill", "Outils", "tools"),
        ("gearshape.fill", "Réglages", "settings"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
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
                .padding()
            }
            .navigationTitle("Tout")
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder
    private func destination(for title: String) -> some View {
        switch title {
        case "Accueil": HomeView(store: store)
        case "Tâches": TasksView(store: store)
        case "Planning": TimetableView(store: store)
        case "Matières": SubjectsView(store: store)
        case "Intelligence IA": AIView(store: store)
        case "Fichiers": FilesView(store: store)
        case "Websites": WebsitesView(store: store)
        case "Outils": ToolsView(store: store)
        default: SettingsView(store: store)
        }
    }
}
