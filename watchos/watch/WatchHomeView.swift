import SwiftUI

/// Navigation, synchronisation et liens profonds des complications.
struct WatchHomeView: View {
    @EnvironmentObject var auth: AuthManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: WorkspaceStore?
    @State private var didInitialLoad = false
    @State private var path: [WidgetDestination] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let store {
                    WatchHomeList(store: store)
                } else {
                    ProgressView("Lumaris")
                }
            }
            .navigationDestination(for: WidgetDestination.self) { destination in
                if let store {
                    destinationView(destination, store: store)
                } else {
                    ProgressView()
                }
            }
        }
        .task {
            guard store == nil else { return }
            let workspace = WorkspaceStore(api: APIClient(auth: auth))
            store = workspace
            PushManager.shared.bind(api: workspace.api)
            await workspace.loadAll()
            didInitialLoad = true
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, didInitialLoad, let store else { return }
            Task { await store.loadAll() }
        }
        .onOpenURL { url in
            guard let destination = WidgetDestination(url: url) else { return }
            path = destination == .home ? [] : [destination]
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: WidgetDestination, store: WorkspaceStore) -> some View {
        switch destination {
        case .home:
            WatchHomeList(store: store)
        case .tasks:
            WatchTasksView(store: store, todayOnly: false)
        case .newTask:
            WatchUnavailableView(destination: destination)
        case .planning, .tomorrow, .week:
            WatchCoursesView(upcomingOnly: true)
        case .grades:
            WatchGradesView(mode: .all)
        case .homework:
            WatchHomeworksView()
        case .review:
            WatchFlashcardsView()
        case .exams:
            WatchTestsView()
        case .pomodoro:
            WatchPomodoroView()
        case .shortcuts, .subjects, .assistant, .luma:
            WatchUnavailableView(destination: destination)
        }
    }
}

/// Tableau de bord volontairement court : cours suivant, urgences, révisions et suivi.
struct WatchHomeList: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject private var auth: AuthManager
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()

    private var snapshot: WidgetSnapshot? { try? JSONDecoder().decode(WidgetSnapshot.self, from: snapshotData) }
    private var todayCourses: [String: Any]? { WatchPayloads.load("todayCourses") }
    private var homeworks: [String: Any]? { WatchPayloads.load("homeworksOpen") }
    private var cancelled: [String: Any]? { WatchPayloads.load("cancelledCourses") }
    private var nextTest: [String: Any]? { WatchPayloads.load("nextTest") }

    var body: some View {
        List {
            if let next = snapshot?.upcoming(at: Date()) {
                Section("Prochain cours") {
                    NavigationLink(value: WidgetDestination.planning) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(next.subject.isEmpty ? "Cours" : next.subject)
                                .font(.headline).lineLimit(1)
                            HStack(spacing: 5) {
                                Text(Date.now >= next.start ? "En cours" : next.start.formatted(date: .omitted, time: .shortened))
                                if !next.room.isEmpty { Text("· \(next.room)") }
                            }
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }

            Section("Aujourd’hui") {
                NavigationLink {
                    WatchTasksView(store: store, todayOnly: true)
                } label: {
                    metricLabel("Tâches dues", value: "\(snapshot?.tasksDueToday ?? 0)", icon: "checklist")
                }
                destinationLink("Devoirs ouverts", value: "\(J.int(homeworks ?? [:], "count"))",
                                icon: "book", destination: .homework)
                if snapshot?.upcoming(at: Date()) == nil {
                    destinationLink("Cours du jour", value: "\(J.int(todayCourses ?? [:], "count"))",
                                    icon: "calendar", destination: .planning)
                }
            }

            Section("Révision") {
                destinationLink("Cartes à revoir", value: "\(snapshot?.cardsDue ?? 0)",
                                icon: "rectangle.on.rectangle.angled", destination: .review)
                if let test = nextTest, !J.str(test, "title").isEmpty {
                    NavigationLink(value: WidgetDestination.exams) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Prochain contrôle", systemImage: "pencil.and.outline")
                                .font(.subheadline)
                            Text([J.str(test, "title"), J.str(test, "date")]
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }

            Section("Suivi") {
                destinationLink("Dernière note", value: latestGradeLabel,
                                icon: "chart.bar.fill", destination: .grades)
                if let average = snapshot?.average {
                    LabeledContent("Moyenne", value: String(format: "%.2f / 20", average))
                }
            }

            Section("À portée de main") {
                destinationLink("Planning à venir", value: upcomingCourseCount,
                                icon: "calendar.badge.clock", destination: .planning)
                NavigationLink {
                    WatchCoursesView(cancelledOnly: true)
                } label: {
                    metricLabel("Cours annulés", value: "\(J.int(cancelled ?? [:], "count"))",
                                icon: "calendar.badge.exclamationmark")
                }
                destinationLink("Pomodoro", value: "Focus", icon: "timer", destination: .pomodoro)
            }

            Section("Compte") {
                Label(auth.username ?? "Compte Lumaris", systemImage: "person.crop.circle")
                    .font(.caption)
                NavigationLink {
                    WatchSettingsView(api: store.api)
                } label: {
                    Label("Réglages", systemImage: "gearshape")
                }
                Button("Se déconnecter", role: .destructive) {
                    auth.signOut()
                }
            }

            if store.lastError != nil {
                Section {
                    Label("Certaines données n’ont pas pu être actualisées.", systemImage: "wifi.exclamationmark")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Lumaris")
        .refreshable { await store.loadAll() }
    }

    private var upcomingCourseCount: String {
        let count = (snapshot?.courses ?? []).filter { !$0.cancelled && $0.end > .now }.count
        return "\(count)"
    }

    private var latestGradeLabel: String {
        guard let value = snapshot?.lastGradeValue, !value.isEmpty else { return "—" }
        return value
    }

    private func destinationLink(_ title: String, value: String, icon: String,
                                 destination: WidgetDestination) -> some View {
        NavigationLink(value: destination) {
            metricLabel(title, value: value, icon: icon)
        }
    }

    private func metricLabel(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Label(title, systemImage: icon).lineLimit(1)
            Spacer(minLength: 4)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

/// Réglages rapides conçus pour l’écran de la montre; les choix utiles aux
/// notes et devoirs sont synchronisés avec les autres clients Lumaris.
private struct WatchSettingsView: View {
    let api: APIClient
    @AppStorage("lumaris.settings.density") private var displayDensity = "comfortable"
    @AppStorage("lumaris.settings.reduceMotion") private var reduceMotion = false
    @AppStorage("lumaris.notes.layout") private var notesLayout = "list"
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"
    @State private var loaded = false
    @State private var status: String?
    @State private var activePart = "accessibility"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section("Accessibilité") {
                    Toggle("Réduire les animations", isOn: $reduceMotion)
                }
                .id("accessibility")
                Section("Notes") {
                    Picker("Trier par", selection: $notesSort) {
                        Text("Date de la note").tag("noteDate")
                        Text("Date d’ajout").tag("addedAt")
                    }
                }
                .id("notes")
                Section("Devoirs") {
                    Picker("Grouper par", selection: $homeworkGrouping) {
                        Text("Jour").tag("day")
                        Text("Matière").tag("subject")
                        Text("Type").tag("type")
                    }
                }
                .id("homework")
                if let status {
                    Section { Text(status).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Réglages")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(["accessibility", "notes", "homework"], id: \.self) { part in
                            let title = part == "accessibility" ? "Accessibilité" : part == "notes" ? "Notes" : "Devoirs"
                            Button {
                                activePart = part
                                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(part, anchor: .top) }
                            } label: {
                                Label(title, systemImage: activePart == part ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    } label: { Image(systemName: "list.bullet") }
                    .accessibilityLabel("Sous-partie actuelle : \(activePart)")
                }
            }
        }
        .task { await load() }
        .onChange(of: reduceMotion) { _, _ in save() }
        .onChange(of: notesSort) { _, _ in save() }
        .onChange(of: homeworkGrouping) { _, _ in save() }
    }

    private func load() async {
        do {
            let prefs = try await api.workspacePrefs()
            if let entry = J.dict(prefs["app.settings.display"]),
               let value = J.dict(entry["value"]) {
                reduceMotion = (value["reduceMotion"] as? Bool) ?? false
                displayDensity = J.str(value, "density") == "compact" ? "compact" : "comfortable"
                notesLayout = J.str(value, "notesLayout") == "subject" ? "table" : "list"
                notesSort = J.str(value, "notesSort") == "addedAt" ? "addedAt" : "noteDate"
                let grouping = J.str(value, "homeworkGrouping")
                homeworkGrouping = ["subject", "type"].contains(grouping) ? grouping : "day"
            }
        } catch {
            status = "Préférences hors ligne"
            return
        }
        loaded = true
    }

    private func save() {
        guard loaded else { return }
        status = "Synchronisation…"
        let value: [String: Any] = [
            "density": displayDensity,
            "reduceMotion": reduceMotion,
            "notesLayout": notesLayout == "table" ? "subject" : "list",
            "notesSort": notesSort == "addedAt" ? "addedAt" : "gradeDate",
            "homeworkGrouping": homeworkGrouping,
        ]
        Task {
            do {
                try await api.workspacePrefPut(setting: "app.settings.display", value: value)
                status = "Synchronisé"
            } catch { status = "Enregistrement impossible" }
        }
    }
}

struct WatchUnavailableView: View {
    let destination: WidgetDestination

    var body: some View {
        ContentUnavailableView("Sur iPhone ou Mac", systemImage: "iphone.and.arrow.forward",
                               description: Text("\(destination.rawValue.capitalized) reste accessible dans l’app Lumaris complète."))
            .navigationTitle("Lumaris")
    }
}
