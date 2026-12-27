import SwiftUI

// MARK: - Hub « Tout » — index of every Lumaris space

struct HubView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var school: WidgetDestination?
    @State private var guide = false
    private let sections: [(icon: String, title: String, key: String, tint: Color)] = [
        ("sparkles", "Assistant IA", "ai", AppTheme.uiAccent),
        ("folder.fill", "Fichiers", "files", .orange),
        ("globe", "Sites favoris", "websites", .blue),
        ("wrench.and.screwdriver.fill", "Outils", "tools", .purple),
        ("gearshape.fill", "Réglages", "settings", Color(.systemGray)),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // ÉcoleDirecte — accès rapides aux données synchronisées
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ÉcoleDirecte")
                            .font(.headline)
                        HStack(spacing: 12) {
                            hubCard(icon: "chart.bar.fill", title: "Notes", tint: .mint) {
                                school = .grades
                            }
                            hubCard(icon: "book.closed.fill", title: "Devoirs", tint: .orange) {
                                school = .homework
                            }
                        }
                    }
                    .padding([.top, .horizontal])

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(sections, id: \.key) { section in
                            NavigationLink {
                                destination(for: section.key)
                            } label: {
                                hubCard(icon: section.icon, title: section.title, tint: section.tint) {}
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)

                    VStack(spacing: 0) {
                        Button { guide = true } label: {
                            hubRow(icon: "sparkles", title: "Guide des fonctionnalités", tint: AppTheme.uiAccent)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(AppTheme.uiLine).padding(.leading, 56)
                        LumaQuizJoinButton {
                            hubRow(icon: "gamecontroller.fill", title: "Rejoindre un LumaQuiz", tint: .pink)
                        }
                    }
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AppTheme.uiLine, lineWidth: 1)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Autres espaces")
            .sheet(item: $school) { page in
                WidgetDetail(store: store, destination: page)
                    .task { await WidgetSync.refresh(store: store, force: true) }
            }
            .sheet(isPresented: $guide) { DiscoveryView() }
            .softTopScrollEdge()
            .background { store.theme.backgroundView() }
        }
    }

    /// Tuile du hub : icône dans un squircle teinté + libellé, sur carte
    /// discrète arrondie — même langage visuel que les panneaux du site.
    private func hubCard(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 50, height: 50)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(tint.opacity(0.3), lineWidth: 1)
                    }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 8)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(AppTheme.uiLine, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    /// Ligne d'action dans la carte basse (guide, LumaQuiz).
    private func hubRow(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func destination(for key: String) -> some View {
        switch key {
        case "ai": AIView(store: store)
        case "files": FilesView(store: store)
        case "websites": WebsitesView(store: store)
        case "tools": ToolsView(store: store)
        default: SettingsView(store: store)
        }
    }
}
