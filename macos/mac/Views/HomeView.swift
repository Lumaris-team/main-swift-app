import Combine
import SwiftUI

// MARK: - Accueil — greeting + clock + quick stats + section links

struct HomeView: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject var auth: AuthManager

    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var todayCount: Int {
        store.allRows().filter { row in
            guard !J.rowDone(row.1, row.0), let d = J.rowDate(row.1, row.0) else { return false }
            return Calendar.current.isDateInToday(d)
        }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Hero
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(store.theme.accent).frame(width: 8, height: 8)
                            Text("Espace personnel").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text("Bonjour,\n\(auth.username ?? "vous").")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                        Text("Tout ce dont vous avez besoin pour apprendre, organiser et progresser — réuni dans un seul espace.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .liquidGlass()

                    // Stats
                    HStack(spacing: 12) {
                        statCard("checklist", "\(todayCount)", "aujourd'hui")
                        statCard("book.closed", "\(store.subjects.count)", "matières")
                        statCard("clock", now.formatted(date: .omitted, time: .shortened), "heure")
                    }

                    // Quick links
                    VStack(spacing: 10) {
                        link("Tâches", "checklist", "checklist") { TasksView(store: store) }
                        link("Planning", "calendar", "calendar") { TimetableView(store: store) }
                        link("Matières", "book.fill", "book.closed") { SubjectsView(store: store) }
                        link("Notes", "chart.bar.fill", "chart.bar.fill") { SchoolDataView(store: store, section: .grades) }
                        link("Devoirs", "book.closed.fill", "book.closed.fill") { SchoolDataView(store: store, section: .homework) }
                        link("Intelligence IA", "sparkles", "sparkles") { AIView(store: store) }
                        link("Pomodoro", "timer", "timer") { MacPomodoroView(store: store) }
                        link("Fichiers", "folder.fill", "folder") { FilesView(store: store) }
                        link("Websites", "globe", "globe") { WebsitesView(store: store) }
                        link("Outils", "wrench.and.screwdriver.fill", "wrench") { ToolsView(store: store) }
                        link("Réglages", "gearshape.fill", "gearshape") { SettingsView(store: store) }
                    }
                }
                .padding()
            }
            .navigationTitle("Accueil")
            .onReceive(timer) { now = $0 }
        }
    }

    private func statCard(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(store.theme.accent)
            Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .liquidGlass()
    }

    private func link<V: View>(_ title: String, _ icon: String, _ sysIcon: String,
                               @ViewBuilder _ destination: @escaping () -> V) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 12) {
                Image(systemName: sysIcon)
                    .font(.title3)
                    .foregroundStyle(store.theme.accent)
                    .frame(width: 28)
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .liquidGlass()
        }
        .buttonStyle(.plain)
    }
}
