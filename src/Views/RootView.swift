import SwiftUI

struct RootView: View {
    @EnvironmentObject var auth: AuthManager

    var body: some View {
        Group {
            if auth.isAuthenticated {
                WorkspaceTabs()
            } else {
                LoginView()
            }
        }
        // Le site est toujours color-scheme: dark — textes clairs garantis
        // sur le dégradé, quel que soit le mode du téléphone.
        .environment(\.colorScheme, .dark)
    }
}

/// Workspace tabs — the data store is created once, bound to the live session.
struct WorkspaceTabs: View {
    @EnvironmentObject var auth: AuthManager
    @State private var store: WorkspaceStore?
    @State private var tab = 4

    var body: some View {
        Group {
            if let store {
                TabView(selection: $tab) {
                    HomeView(store: store, tab: $tab)
                        .tabItem { Label("Accueil", systemImage: "house") }
                        .tag(4)
                    TasksView(store: store)
                        .tabItem { Label("Tâches", systemImage: "checklist") }
                        .tag(0)
                    SubjectsView(store: store)
                        .tabItem { Label("Matières", systemImage: "book.closed") }
                        .tag(1)
                    TimetableView(store: store)
                        .tabItem { Label("Planning", systemImage: "calendar") }
                        .tag(2)
                    HubView(store: store)
                        .tabItem { Label("Autres", systemImage: "square.grid.2x2") }
                        .tag(3)
                }
                .tint(store.theme.accent)
                .font(store.theme.font)
                .task {
                    await store.loadAll()
                    // Login ED de fond si la préférence est active et des
                    // identifiants sont enregistrés — throttlé dans le keeper.
                    EDSessionKeeper.shared.maybeLogin(api: store.api)
                    // Force a fresh widget snapshot on every app launch.
                    Task { await WidgetSync.refresh(store: store, force: true) }
                    // Listes de fichiers → dossier Lumaris dans l'app Fichiers
                    // (throttlé : au plus une fois toutes les 6h).
                    Task { await LocalSync.maybeSyncFiles(api: store.api) }
                    // Keep the BG refresh request alive + schedule next slot.
                    LocalSync.schedule()
                    EDRefresh.schedule()
                    // APNs push requires the paid Apple Developer Program
                    // (aps-environment). Disabled until the account is enrolled —
                    // re-enable PushManager.shared.bind(api:) in PushManager.swift.
                }
            } else {
                ProgressView()
                    .task {
                        store = WorkspaceStore(api: APIClient(auth: auth))
                    }
            }
        }
        // Fond thème au niveau window — identique au fond global du site
        // (documentElement). Sur TabView, iOS 26 repeint un fond opaque
        // par-dessus → tout noir. Ici il couvre toute la fenêtre.
        .background { (store?.theme ?? AppTheme.fallback).backgroundView() }
        // Le site est toujours color-scheme: dark — .primary/.secondary
        // restent donc des textes clairs lisibles sur le dégradé, quelle
        // que soit le mode clair/sombre du téléphone.
        .environment(\.colorScheme, .dark)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        auth.signOut()
                    } label: {
                        Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "person.crop.circle")
                }
            }
        }
    }
}
