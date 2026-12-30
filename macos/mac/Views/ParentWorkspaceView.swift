import SwiftUI

/// macOS parent workspace: a compact read-only dashboard, planning and notes.
/// The sidebar used by the student workspace is intentionally not reused so
/// settings/account controls cannot leak into a parent session.
struct MacParentWorkspaceView: View {
    @ObservedObject var auth: AuthManager
    @State private var store: WorkspaceStore?

    var body: some View {
        Group {
            if let store { MacParentContent(store: store, auth: auth) }
            else { ProgressView("Préparation de l’espace parents…") }
        }
        .background { (store?.theme ?? .fallback).backgroundView() }
        .task { if store == nil { store = WorkspaceStore(api: APIClient(auth: auth)) } }
    }
}

private struct MacParentContent: View {
    @ObservedObject var store: WorkspaceStore
    @ObservedObject var auth: AuthManager
    @State private var tab = 0
    @State private var timetable: [String: Any]?
    @State private var marks: [[String: Any]] = []
    @State private var loading = false
    @State private var error: String?
    @State private var weekOffset = 0
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    tabButton("Accueil", 0, "house")
                    tabButton("Planning", 1, "calendar")
                    tabButton("Notes", 2, "chart.bar.fill")
                    tabButton("Luma", 3, "waveform.circle.fill")
                    Spacer()
                    Button { showSettings = true } label: { Label("Réglages", systemImage: "gearshape") }
                        .popover(isPresented: $showSettings, arrowEdge: .bottom) { settingsPanel }
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                Divider().opacity(0.35)
                if tab == 3 {
                    MacLumaView(store: store, parentReadOnly: true)
                } else {
                    ScrollView { VStack(alignment: .leading, spacing: 16) { if let error { Text(error).foregroundStyle(.orange).font(.callout) }; if tab == 1 { planning } else if tab == 2 { notes } else { dashboard } }.padding(24).frame(maxWidth: 1120, alignment: .leading) }
                }
            }
            .navigationTitle("Espace parents")
        }
        .task {
            PushManager.shared.bind(api: store.api)
            if timetable == nil { await load() }
        }
        .tint(store.theme.accent)
    }

    private var settingsPanel: some View {
        Form {
            Section("Données") {
                Button { Task { await load(force: true) } } label: { Label(loading ? "Actualisation…" : "Actualiser", systemImage: "arrow.clockwise") }.disabled(loading)
            }
            ParentNotificationSection(api: store.api)
            Section {
                Button(role: .destructive) { showSettings = false; auth.signOut() } label: { Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right") }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360, height: 340)
    }

    private func tabButton(_ title: String, _ value: Int, _ icon: String) -> some View { Button { tab = value } label: { Label(title, systemImage: icon).padding(.horizontal, 10).padding(.vertical, 6).background(tab == value ? store.theme.accent.opacity(0.18) : .clear, in: Capsule()) }.buttonStyle(.plain).foregroundStyle(tab == value ? store.theme.accent : .primary) }
    private var courses: [[String: Any]] { J.array(timetable?["coursesNext3Months"]) }
    private var cancelled: [[String: Any]] { J.array(timetable?["cancelledNext3Months"]) }
    private var modified: [[String: Any]] { J.array(timetable?["modifiedNext3Months"]) }
    private func dayKey(_ d: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
    private func courses(on d: Date) -> [[String: Any]] { courses.filter { String(J.str($0, "date").prefix(10)) == dayKey(d) }.sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") } }
    private func subject(_ r: [String: Any]) -> String { ["matiereEnseignee", "subject", "matiere", "libelle"].compactMap { J.optStr(r, $0) }.first ?? "Cours" }
    private func time(_ v: Any?) -> String { let raw = v as? String ?? "—"; return raw.count > 1 && raw.first == "0" && raw.dropFirst().first != ":" ? String(raw.dropFirst()) : raw }
    private func panel<Content: View>(_ title: String, @ViewBuilder _ body: () -> Content) -> some View { VStack(alignment: .leading, spacing: 10) { Text(title).font(.title3.bold()); body() }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) }
    private func empty(_ text: String) -> some View { Text(text).foregroundStyle(.secondary).font(.callout) }
    private func change(_ row: [String: Any], modified: Bool) -> some View { HStack { Image(systemName: modified ? "arrow.triangle.2.circlepath" : "xmark.circle").foregroundStyle(modified ? .orange : .red); VStack(alignment: .leading) { Text(subject(row)).fontWeight(.semibold); Text("\(J.str(row, "date")) · \(time(row["horaireDebut"]))").foregroundStyle(.secondary).font(.caption) }; Spacer() }.padding(8) }
    private func mark(_ row: [String: Any]) -> some View { HStack { VStack(alignment: .leading) { Text(J.str(row, "titre").isEmpty ? "Évaluation" : J.str(row, "titre")).fontWeight(.semibold); Text("\(subject(row)) · \(J.str(row, "date"))").foregroundStyle(.secondary).font(.caption) }; Spacer(); Text(J.str(row, "note_sur").isEmpty ? J.str(row, "note") : "\(J.str(row, "note"))/\(J.str(row, "note_sur"))").font(.title3.bold()).foregroundStyle(store.theme.accent) }.padding(8) }

    private var dashboard: some View {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(), rows = courses(on: tomorrow)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) { stat("Début demain", rows.first.map { time($0["horaireDebut"]) } ?? "—", rows.isEmpty ? "Aucun cours" : "premier cours"); stat("Fin demain", rows.last.map { time($0["horaireFin"]) } ?? "—", "dernier cours"); stat("Cours demain", "\(rows.count)", "\(String(format: "%.1f", spanHours(rows))) h de cours") }
            HStack(spacing: 16) { panel("Prochains changements") { let all = (cancelled.map { (false, $0) } + modified.map { (true, $0) }).prefix(6); if all.isEmpty { empty("Aucun changement sur les trois prochains mois.") } else { ForEach(Array(all.enumerated()), id: \.offset) { _, item in change(item.1, modified: item.0) } } }; panel("Notes récentes") { if marks.isEmpty { empty("Aucune note synchronisée.") } else { ForEach(Array(marks.prefix(6).enumerated()), id: \.offset) { _, row in mark(row) } } } }
            panel("Jours les plus chargés") {
                let grouped = Dictionary(grouping: courses, by: weekdayName)
                let busiest = grouped.map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(4)
                if busiest.isEmpty { empty("Le planning n’est pas encore synchronisé.") }
                else { ForEach(Array(busiest.enumerated()), id: \.offset) { _, row in HStack { Text(row.0); Spacer(); Text("\(row.1) cours").foregroundStyle(.secondary) } } }
            }
        }
    }
    private func stat(_ title: String, _ value: String, _ detail: String) -> some View { VStack(alignment: .leading) { Text(title.uppercased()).font(.caption2).foregroundStyle(.secondary); Text(value).font(.title2.bold()); Text(detail).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16)) }
    private func spanHours(_ rows: [[String: Any]]) -> Double { rows.reduce(0) { total, row in guard let start = hm(row["horaireDebut"]), let end = hm(row["horaireFin"]), end >= start else { return total }; return total + Double(end - start) / 60 } }
    private func hm(_ value: Any?) -> Int? { let parts = (value as? String ?? "").split(separator: ":").compactMap { Int($0) }; return parts.count == 2 ? parts[0] * 60 + parts[1] : nil }
    private func weekdayName(_ row: [String: Any]) -> String { guard let date = J.date(row, "date") else { return "Autre" }; return date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "fr_FR"))).capitalized }
    private var planning: some View { VStack(alignment: .leading, spacing: 12) { HStack { Button { weekOffset = max(0, weekOffset - 1) } label: { Image(systemName: "chevron.left") }; Spacer(); Text("Semaine \(weekOffset + 1)").font(.headline); Spacer(); Button { weekOffset = min(11, weekOffset + 1) } label: { Image(systemName: "chevron.right") } }; ForEach(weekDates, id: \.self) { date in VStack(alignment: .leading, spacing: 8) { Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline); let rows = courses(on: date); if rows.isEmpty { empty("Pas de cours") } else { ForEach(Array(rows.enumerated()), id: \.offset) { _, row in HStack { Text("\(time(row["horaireDebut"]))–\(time(row["horaireFin"]))").font(.caption.monospaced()).foregroundStyle(store.theme.accent).frame(width: 100, alignment: .leading); Text(subject(row)); Spacer(); Text(J.str(row, "salle")).font(.caption).foregroundStyle(.secondary) } } } }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)) }; HStack { panel("Cours annulés") { if cancelled.isEmpty { empty("Aucun cours annulé.") } else { ForEach(Array(cancelled.prefix(12).enumerated()), id: \.offset) { _, row in change(row, modified: false) } } }; panel("Cours modifiés") { if modified.isEmpty { empty("Aucun cours modifié.") } else { ForEach(Array(modified.prefix(12).enumerated()), id: \.offset) { _, row in change(row, modified: true) } } } } } }
    private var notes: some View { let grouped = Dictionary(grouping: marks) { subject($0) }; return VStack(alignment: .leading, spacing: 12) { if grouped.isEmpty { empty("Aucune note synchronisée.") }; ForEach(grouped.keys.sorted(), id: \.self) { key in panel(key) { ForEach(Array((grouped[key] ?? []).enumerated()), id: \.offset) { _, row in mark(row) } } } } }
    private var weekDates: [Date] { let now = Calendar.current.startOfDay(for: Date()), wd = Calendar.current.component(.weekday, from: now), monday = Calendar.current.date(byAdding: .day, value: -(wd == 1 ? 6 : wd - 2) + weekOffset * 7, to: now) ?? now; return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: monday) } }
    private func load(force: Bool = false) async { if loading && !force { return }; loading = true; defer { loading = false }; async let t = try? store.api.ed("timetable", headers: ["filter": "true"]); async let m = try? store.api.ed("marks"); let (tt, mm) = await (t, m); timetable = tt; marks = J.array(mm?["marks"]); error = timetable == nil && marks.isEmpty ? "ÉcoleDirecte sera disponible après la prochaine synchronisation." : nil }
}
