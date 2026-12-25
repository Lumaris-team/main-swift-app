import SwiftUI

// MARK: - Hub « Tout » — index of every Lumaris space

struct HubView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var school: WidgetDestination?
    @State private var guide = false
    private let sections: [(String, String, String)] = [
        ("sparkles", "Assistant IA", "ai"),
        ("folder.fill", "Fichiers", "files"),
        ("globe", "Sites favoris", "websites"),
        ("wrench.and.screwdriver.fill", "Outils", "tools"),
        ("gearshape.fill", "Réglages", "settings"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text("ÉcoleDirecte").font(.headline)
                    HStack {
                        Button { school = .grades } label: { Label("Notes",systemImage:"chart.bar.fill").frame(maxWidth:.infinity) }
                        Divider().frame(height:30)
                        Button { school = .homework } label: { Label("Devoirs",systemImage:"book.closed.fill").frame(maxWidth:.infinity) }
                    }.padding().liquidGlass().tint(store.theme.accent)
                }.padding([.top,.horizontal])
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 146))], spacing: 14) {
                    ForEach(sections, id: \.2) { icon, title, key in
                        NavigationLink {
                            destination(for: key)
                        } label: {
                            VStack(spacing: 10) {
                                Image(systemName: icon)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(store.theme.accent)
                                    .frame(height: 44)
                                Text(title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .liquidGlass()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
                Button { guide = true } label: {
                    Label("Guide des fonctionnalités", systemImage: "sparkles")
                        .padding()
                }
                Link("Rejoindre un LumaQuiz", destination: URL(string: Config.siteBase + "/lumaquiz")!)
                    .padding()
            }
            .navigationTitle("Autres espaces")
            .sheet(item:$school) { page in
                WidgetDetail(store:store,destination:page)
                    .task { await WidgetSync.refresh(store:store,force:true) }
            }
            .sheet(isPresented: $guide) { DiscoveryView() }
            .softTopScrollEdge()
            .background { store.theme.backgroundView() }
        }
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
