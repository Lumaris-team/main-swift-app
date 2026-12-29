import SwiftUI

struct RootView: View {
    @EnvironmentObject var auth: AuthManager
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("lumaris.settings.density") private var displayDensity = "comfortable"
    @AppStorage("lumaris.settings.reduceMotion") private var reduceMotion = false
    /// Actions rapides de l'icône — déposées par AppDelegate, routées
    /// comme les deep-links widget (initial: true couvre le cold start).
    @ObservedObject private var shortcutRouter = ShortcutRouter.shared

    @State private var pending: WidgetDestination?
    @State private var lumaQuizInvite: LumaQuizInvite?

    var body: some View {
        Group {
            if auth.isAuthenticated {
                if auth.isParent {
                    ParentWorkspaceView(auth: auth)
                } else {
                    WorkspaceTabs(pending: $pending)
                }
            } else {
                LoginView()
            }
        }
        .onOpenURL { url in
            if url.scheme == "lumaris", url.host == "luma", url.path == "/stop" {
                LumaActivityManager.shared.stop()
                return
            }
            if let invite = LumaQuizInvite(url: url) {
                lumaQuizInvite = invite
                return
            }
            if let destination = WidgetDestination(url: url) { pending = destination }
        }
        .onChange(of: shortcutRouter.pending, initial: true) { _, dest in
            guard let dest else { return }
            pending = dest
            shortcutRouter.pending = nil
        }
        .sheet(item: $lumaQuizInvite) { invite in
            LumaQuizInviteView(invite: invite)
        }
        // Le site est toujours color-scheme: dark — textes clairs garantis
        // sur le dégradé, quel que soit le mode du téléphone.
        .environment(\.colorScheme, .dark)
        .transaction { transaction in
            if systemReduceMotion || reduceMotion { transaction.disablesAnimations = true }
        }
        .environment(\.controlSize, displayDensity == "compact" ? .small : .regular)
    }
}

/// Workspace tabs — the data store is created once, bound to the live session.
struct WorkspaceTabs: View {
    @EnvironmentObject var auth: AuthManager
    @State private var store: WorkspaceStore?
    @State private var tab = 4
    @Binding var pending: WidgetDestination?
    @State private var widgetSheet: WidgetDestination?
    @State private var planningRequest: Date?
    @State private var tasksRequest: Date?
    /// Login ED silencieux suspendu sur le QCM 2FA — présenté depuis
    /// n'importe quel onglet : l'utilisateur répond sans ressaisir ses
    /// identifiants (déjà validés par le flow de fond).
    @State private var edQCM: EDReconnectModel?

    private func openWidget(_ destination: WidgetDestination?) {
        guard let destination else { return }
        pending = nil
        widgetSheet = nil
        switch destination {
        case .planning, .tomorrow, .week:
            tab = 2
            planningRequest = Calendar.current.date(byAdding: .day, value: destination == .tomorrow ? 1 : 0, to: Date())
        case .tasks:
            tab = 0
            tasksRequest = Date()
        case .subjects: tab = 1
        case .home: tab = 4
        case .shortcuts: tab = 4
        case .pomodoro:
            tab = 3
            widgetSheet = .pomodoro
        case .luma:
            widgetSheet = .luma
        default: widgetSheet = destination
        }
    }

    var body: some View {
        Group {
            if let store {
                TabView(selection: $tab) {
                    HomeView(store: store, tab: $tab)
                        .tabItem { Label("Accueil", systemImage: "house") }
                        .tag(4)
                    TasksView(store: store, widgetRequest: tasksRequest)
                        .tabItem { Label("Tâches", systemImage: "checklist") }
                        .tag(0)
                    SubjectsView(store: store)
                        .tabItem { Label("Matières", systemImage: "book.closed") }
                        .tag(1)
                    TimetableView(store: store, widgetRequest: planningRequest)
                        .tabItem { Label("Planning", systemImage: "calendar") }
                        .tag(2)
                    HubView(store: store)
                        .tabItem { Label("Autres", systemImage: "square.grid.2x2") }
                        .tag(3)
                }
                .onChange(of: pending, initial: true) { _, value in openWidget(value) }
                .onReceive(NotificationCenter.default.publisher(for: .edQCMNeeded)) { _ in
                    guard edQCM == nil, let model = EDSessionKeeper.shared.pendingQCMModel else { return }
                    edQCM = model
                }
                .sheet(item: $edQCM) { model in
                    EDReconnectSheet(model: model)
                }
                .sheet(item: $widgetSheet) { route in
                    switch route {
                    case .newTask:
                        TaskEditorView(store: store, table: "tasks", row: nil) { widgetSheet = nil }
                    case .assistant:
                        AIView(store: store)
                    case .luma:
                        LumaAssistantView(store: store, startListeningOnAppear: true)
                    case .pomodoro:
                        NavigationStack { FocusPane(store: store) }
                    default:
                        WidgetDetail(store: store, destination: route)
                    }
                }
                .tint(store.theme.accent)
                .font(store.theme.font)
                .task {
                    await store.loadAll()
                    // Login ED de fond si la préférence est active et des
                    // identifiants sont enregistrés — throttlé dans le keeper.
                    EDSessionKeeper.shared.maybeLogin(api: store.api)
                    Task { await FilesLocation.connect(store.api) }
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
