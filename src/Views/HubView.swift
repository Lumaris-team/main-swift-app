import SwiftUI

// MARK: - Hub « Tout » — index of every Lumaris space

struct HubView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var school: WidgetDestination?
    @State private var guide = false
    private let sections: [(icon: String, title: String, subtitle: String, key: String, tint: Color)] = [
        ("chart.bar.fill", "Notes", "Résultats et moyennes", "grades", .mint),
        ("book.closed.fill", "Devoirs", "Contenu, matière et échéance", "homework", .orange),
        ("waveform", "Luma", "Ton assistante vocale Lumaris", "luma", Color(red: 0.53, green: 0.52, blue: 1)),
        ("sparkles", "Assistant IA", "Pose une question ou révise", "ai", AppTheme.uiAccent),
        ("folder.fill", "Fichiers", "MEGA, ÉcoleDirecte et espace", "files", .orange),
        ("globe", "Sites favoris", "Tes liens enregistrés", "websites", .blue),
        ("wrench.and.screwdriver.fill", "Outils", "Calcul, traduction et Pomodoro", "tools", .purple),
        ("gearshape.fill", "Réglages", "Compte et préférences", "settings", Color(.systemGray)),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                        ForEach(sections, id: \.key) { section in
                            if section.key == "grades" {
                                Button { school = .grades } label: {
                                    hubCard(icon: section.icon, title: section.title,
                                            subtitle: section.subtitle, tint: section.tint)
                                }
                                .buttonStyle(.plain)
                            } else if section.key == "homework" {
                                Button { school = .homework } label: {
                                    hubCard(icon: section.icon, title: section.title,
                                            subtitle: section.subtitle, tint: section.tint)
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    destination(for: section.key)
                                } label: {
                                    hubCard(icon: section.icon, title: section.title,
                                            subtitle: section.subtitle, tint: section.tint)
                                }
                                .buttonStyle(.plain)
                            }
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

    /// Tuile partagée par toutes les pages du hub : icône, explication courte
    /// et chevron, avec une surface de navigation cohérente.
    private func hubCard(icon: String, title: String, subtitle: String, tint: Color) -> some View {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 46, height: 46)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(tint.opacity(0.3), lineWidth: 1)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [tint.opacity(0.32), AppTheme.uiLine],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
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
        case "luma": LumaAssistantView(store: store)
        case "ai": AIView(store: store)
        case "files": FilesView(store: store)
        case "websites": WebsitesView(store: store)
        case "tools": ToolsView(store: store)
        default: SettingsView(store: store)
        }
    }
}
