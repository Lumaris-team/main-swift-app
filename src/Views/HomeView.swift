import SwiftUI

struct HomeView: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject private var auth: AuthManager
    @Binding var tab: Int
    @State private var selected: Deadline?
    @State private var guide = false
    /// Prénom du compte (page Compte → /api/settings/account) — affiché
    /// dans la salutation à la place du pseudo.
    @State private var firstName: String?

    private var greetingName: String {
        guard let name = firstName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return "vous" }
        return name
    }

    private struct Deadline: Identifiable {
        let table: String
        let row: [String: Any]
        let date: Date
        var id: String { table + "-" + String(J.int(row, "task_id")) }
    }

    private var upcoming: [Deadline] {
        store.allRows().compactMap { table, row -> Deadline? in
            guard !J.rowDone(row, table), let date = J.rowDate(row, table) else { return nil }
            return Deadline(table: table, row: row, date: date)
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    let days = upcoming
                    let today = days.filter { Calendar.current.isDateInToday($0.date) }
                    let overdue = days.filter { $0.date < Calendar.current.startOfDay(for: Date()) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                            .textCase(.uppercase).font(.caption.weight(.bold)).foregroundStyle(.mint)
                        Text("Bonjour, \(greetingName)")
                            .font(.largeTitle.bold())
                        if store.isLoading && days.isEmpty {
                            ProgressView("Chargement…")
                        } else {
                            HStack(spacing: 18) {
                                metric(today.count, "Aujourd’hui", .white)
                                metric(overdue.count, "En retard", .orange)
                                metric(store.subjects.count, "Matières", .mint)
                            }
                        }
                    }
                    .padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [Color.indigo.opacity(0.78), .black.opacity(0.45)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 24))
                    if let error = store.lastError {
                        Label(error, systemImage: "exclamationmark.triangle").font(.callout)
                        Button("Réessayer") { Task { await store.loadAll() } }
                    }
                    HStack {
                        Text("Prochaines échéances").font(.title3.bold())
                        Spacer()
                        Button("Tout voir") { tab = 0 }
                    }
                    if days.isEmpty && !store.isLoading && store.taskLoadError == nil {
                        ContentUnavailableView("Aucune échéance datée", systemImage: "calendar.badge.checkmark")
                    }
                    ForEach(days.prefix(5)) { task in
                        Button { selected = task } label: {
                            HStack(spacing: 14) {
                                Image(systemName: task.table.contains("events") ? "calendar" : "circle")
                                    .foregroundStyle(store.theme.accent)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(J.str(task.row, "title")).font(.headline).multilineTextAlignment(.leading)
                                    Text(task.date, format: .dateTime.weekday(.wide).day().month())
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(J.fmtDuration(J.int(task.row, "duration"))).font(.caption)
                                Image(systemName: "chevron.right").font(.caption)
                            }.padding(16).liquidGlass()
                        }.buttonStyle(.plain)
                    }
                    Button { guide = true } label: {
                        Label("Guide des fonctionnalités", systemImage: "sparkles").padding(.vertical, 10)
                    }
                }.padding()
            }
            .refreshable { await store.loadAll() }
            .background { store.theme.backgroundView() }
            .navigationTitle("Accueil")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard firstName == nil,
                      let data = try? await store.api.call("api/settings/account", method: "GET"),
                      let profile = J.dict(J.dict(data)?["profile"]) else { return }
                firstName = J.str(profile, "first_name")
            }
            .sheet(isPresented: $guide) { DiscoveryView() }
            .sheet(item: $selected) { item in
                TaskDetailView(store: store, table: item.table, row: item.row) { selected = nil }
            }
        }
    }

    private func metric(_ value: Int, _ title: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.formatted()).font(.title2.bold().monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
