import SwiftUI

@main
struct LumarisMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthManager()

    var body: some Scene {
        WindowGroup {
            MacRootView()
                .environmentObject(auth)
                .tint(Color(red: 0.55, green: 0.92, blue: 1.0))
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nouvelle tâche") {
                    MacActions.shared.newTask?()
                }
                .keyboardShortcut("n")
                .disabled(MacActions.shared.newTask == nil)
            }
            CommandGroup(after: .toolbar) {
                Button("Actualiser") {
                    Task { await MacActions.shared.refresh?() }
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }
        Settings {
            Text("Lumaris — réglez la personnalisation depuis l'espace Réglages.")
                .padding()
        }
    }
}

/// Pont entre les menus (⌘N / ⌘R) et l'écran Tâches / le store.
@MainActor
final class MacActions {
    static let shared = MacActions()
    var store: WorkspaceStore?
    var newTask: (() -> Void)?
    var refresh: (() async -> Void)?
}

/// Porte d'entrée : login ou workspace (sidebar + détail).
struct MacRootView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var lumaQuizInvite: LumaQuizInvite?

    var body: some View {
        Group {
            if auth.isAuthenticated {
                MacWorkspaceView()
            } else {
                LoginView()
            }
        }
        .onOpenURL { url in
            if let invite = LumaQuizInvite(url: url) { lumaQuizInvite = invite }
        }
        .sheet(item: $lumaQuizInvite) { invite in
            LumaQuizInviteView(invite: invite)
        }
    }
}

private enum MacSection: String, CaseIterable, Identifiable {
    case tasks = "Tâches"
    case subjects = "Matières"
    case timetable = "Planning"
    case ai = "Intelligence IA"
    case files = "Fichiers"
    case websites = "Websites"
    case tools = "Outils"
    case settings = "Réglages"
    case home = "Accueil"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .tasks: return "checklist"
        case .subjects: return "book.closed"
        case .timetable: return "calendar"
        case .ai: return "sparkles"
        case .files: return "folder"
        case .websites: return "globe"
        case .tools: return "wrench.and.screwdriver"
        case .settings: return "gearshape"
        case .home: return "house"
        }
    }
}

struct MacWorkspaceView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var store: WorkspaceStore?
    @State private var section: MacSection = .tasks

    var body: some View {
        Group {
            if let store {
                NavigationSplitView {
                    List(MacSection.allCases, selection: $section) { s in
                        Label(s.rawValue, systemImage: s.icon)
                            .tag(s)
                    }
                    .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
                    .listStyle(.sidebar)
                } detail: {
                    detail(for: section, store: store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .tint(store.theme.accent)
                .font(store.theme.font)
                .task {
                    MacActions.shared.store = store
                    MacActions.shared.refresh = { await store.loadAll() }
                    await store.loadAll()
                    Task { await WidgetSync.refresh(store: store, force: true) }
                    PushManager.shared.bind(api: store.api)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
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
            } else {
                ProgressView()
                    .task {
                        store = WorkspaceStore(api: APIClient(auth: auth))
                    }
            }
        }
        // Fond global : couvre toute la fenêtre, y compris l'état de chargement
        // et les zones hors split-view — jamais de rectangle limité.
        .background { (store?.theme ?? .fallback).backgroundView() }
    }

    @ViewBuilder
    private func detail(for section: MacSection, store: WorkspaceStore) -> some View {
        switch section {
        case .tasks: TasksView(store: store)
        case .subjects: SubjectsView(store: store)
        case .timetable: TimetableView(store: store)
        case .ai: AIView(store: store)
        case .files: FilesView(store: store)
        case .websites: WebsitesView(store: store)
        case .tools: ToolsView(store: store)
        case .settings: SettingsView(store: store)
        case .home: HomeView(store: store)
        }
    }
}
