import SwiftUI

/// Écran d'accueil watch — version très simplifiée : que l'essentiel,
/// chaque section mène à une liste détaillée.
struct WatchHomeView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var store: WorkspaceStore?

    var body: some View {
        Group {
            if let store {
                WatchHomeList(store: store)
            } else {
                ProgressView()
                    .task {
                        let s = WorkspaceStore(api: APIClient(auth: auth))
                        store = s
                        PushManager.shared.bind(api: s.api)
                        await s.loadAll()
                    }
            }
        }
    }
}

struct WatchHomeList: View {
    @ObservedObject var store: WorkspaceStore

    // Payloads (recomputed by WidgetSync during loadAll)
    private var tasksOpen: [String: Any]? { WatchPayloads.load("tasksOpen") }
    private var newGrades: [String: Any]? { WatchPayloads.load("newGrades") }
    private var averages: [String: Any]? { WatchPayloads.load("averages") }
    private var cancelled: [String: Any]? { WatchPayloads.load("cancelledCourses") }
    private var todayCourses: [String: Any]? { WatchPayloads.load("todayCourses") }
    private var homeworks: [String: Any]? { WatchPayloads.load("homeworksOpen") }
    private var flashcards: [String: Any]? { WatchPayloads.load("flashcards") }
    private var nextTest: [String: Any]? { WatchPayloads.load("nextTest") }

    private var snapshot: WidgetSnapshot? { WidgetSnapshotStore.load() }

    var body: some View {
        List {
            // MARK: Aujourd'hui
            Section("Aujourd'hui") {
                StatLink(title: "Tâches dues", value: "\(snapshot?.tasksDueToday ?? 0)", icon: "checklist") {
                    WatchTasksView(store: store, todayOnly: true)
                }
                StatLink(title: "Cours", value: "\(J.int(todayCourses ?? [:], "count"))", icon: "calendar") {
                    WatchCoursesView()
                }
                StatLink(title: "Devoirs à rendre", value: "\(J.int(homeworks ?? [:], "count"))", icon: "book") {
                    WatchHomeworksView()
                }
            }

            // MARK: Tâches
            Section("Tâches") {
                StatLink(title: "Restantes", value: "\(J.int(tasksOpen ?? [:], "count"))", icon: "checklist.checked") {
                    WatchTasksView(store: store, todayOnly: false)
                }
            }

            // MARK: Notes
            Section("Notes") {
                StatLink(title: "Nouvelles", value: "\(J.int(newGrades ?? [:], "count"))", icon: "star.fill") {
                    WatchGradesView(mode: .new)
                }
                StatLink(title: "Toutes", value: "\(WatchPayloads.count("allGrades"))", icon: "chart.bar.fill") {
                    WatchGradesView(mode: .all)
                }
                if let avg = snapshot?.average {
                    LabeledContent("Moyenne", value: String(format: "%.2f", avg))
                }
            }

            // MARK: Révision
            Section("Révision") {
                LabeledContent("Flashcards dues", value: "\(J.int(flashcards ?? [:], "due"))")
                LabeledContent("Cartes au total", value: "\(J.int(flashcards ?? [:], "total"))")
            }

            // MARK: Test
            if let t = nextTest, !J.str(t, "title").isEmpty {
                Section("Prochain test") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(J.str(t, "title")).font(.headline)
                        Text([J.str(t, "subject"), J.str(t, "date")].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            // MARK: Planning
            Section("Planning") {
                StatLink(title: "Cours annulés", value: "\(J.int(cancelled ?? [:], "count"))", icon: "xmark.circle") {
                    WatchCoursesView(cancelledOnly: true)
                }
            }
        }
        .navigationTitle("Lumaris")
        .refreshable { await store.loadAll() }
    }
}

/// Ligne « statistique » qui navigue vers le détail.
struct StatLink<Destination: View>: View {
    let title: String
    let value: String
    let icon: String
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(value).font(.headline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
