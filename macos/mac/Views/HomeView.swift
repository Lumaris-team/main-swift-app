import Combine
import SwiftUI

// MARK: - Accueil — greeting + clock + quick stats + section links

struct HomeView: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject var auth: AuthManager

    @State private var now = Date()
    /// Cours de demain (emploi du temps ED) — début, fin, nombre, heures.
    @State private var tomorrowStats: TomorrowStats?

    private struct TomorrowStats {
        var start: String
        var end: String
        var count: Int
        var minutes: Int
    }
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

                    // Demain — cours ED (bloc carré heures + rectangle horaires)
                    if let t = tomorrowStats {
                        HStack(spacing: 12) {
                            VStack(spacing: 6) {
                                Image(systemName: "clock").font(.title3).foregroundStyle(.blue)
                                Text(t.count > 0 ? Self.fmtHours(t.minutes) : "—")
                                    .font(.headline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                                Text("demain").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 110, height: 110)
                            .liquidGlass()

                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.count > 0 && !t.start.isEmpty ? "\(t.start) → \(t.end)" : "—")
                                    .font(.title3.bold().monospacedDigit())
                                Text(t.count > 0 ? "\(t.count) cours" : "Aucun cours")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .liquidGlass()
                        }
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
            .task { await fetchTomorrow() }
        }
    }

    // MARK: - Demain (emploi du temps ED)

    private static func fmtHours(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m)"
    }

    private static func hmToMin(_ s: String) -> Int? {
        let bits = s.prefix(5).split(separator: ":")
        guard bits.count == 2, let h = Int(bits[0]), let m = Int(bits[1]) else { return nil }
        return h * 60 + m
    }

    private static func dayKey(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    /// Stats « demain » depuis le miroir emploi du temps — `coursesNext3Months`,
    /// repli sur la grille semaineA/B des anciens miroirs.
    private static func tomorrowStats(from resp: [String: Any]?) -> TomorrowStats? {
        guard let resp else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return nil }
        let key = dayKey(tomorrow)
        var rows = J.array(resp["coursesNext3Months"]).filter {
            String(J.str($0, "date").prefix(10)) == key
        }
        if rows.isEmpty {
            let weekday = cal.component(.weekday, from: today)
            let monday = cal.date(byAdding: .day, value: -(weekday == 1 ? 6 : weekday - 2), to: today) ?? today
            let delta = cal.dateComponents([.day], from: monday, to: cal.startOfDay(for: tomorrow)).day ?? -1
            guard (0..<14).contains(delta) else {
                return TomorrowStats(start: "", end: "", count: 0, minutes: 0)
            }
            let days = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
            rows = J.array(J.dict(resp[delta < 7 ? "semaineA" : "semaineB"])?[days[delta % 7]])
        }
        rows = rows.filter { !(J.bool($0, "isAnnule") || J.str($0, "isAnnule") == "true") }
        var startMin = Int.max, endMin = -1, minutes = 0
        for c in rows {
            guard let s = hmToMin(J.str(c, "horaireDebut")),
                  let e = hmToMin(J.str(c, "horaireFin")), e > s else { continue }
            startMin = min(startMin, s)
            endMin = max(endMin, e)
            minutes += e - s
        }
        func fmt(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        return TomorrowStats(start: startMin == Int.max ? "" : fmt(startMin),
                             end: endMin < 0 ? "" : fmt(endMin),
                             count: rows.count, minutes: minutes)
    }

    private func fetchTomorrow() async {
        guard store.api.isCurrentAccount else { return }
        let resp = try? await store.api.ed("timetable", headers: ["filter": "true"])
        tomorrowStats = Self.tomorrowStats(from: resp)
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
