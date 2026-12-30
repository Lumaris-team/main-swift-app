import SwiftUI

/// Read-only parent workspace: three destinations and a settings sheet with
/// refresh, sign out and two notification choices kept on this device. No
/// account setting is exposed to a parent JWT.
struct ParentWorkspaceView: View {
    @ObservedObject var auth: AuthManager
    @State private var store: WorkspaceStore?

    var body: some View {
        Group {
            if let store {
                ParentWorkspaceContent(store: store, auth: auth)
            } else {
                ProgressView("Préparation de l’espace parents…")
            }
        }
        .background { (store?.theme ?? .fallback).backgroundView() }
        .environment(\.colorScheme, .dark)
        .task {
            if store == nil { store = WorkspaceStore(api: APIClient(auth: auth)) }
        }
    }
}

private struct ParentWorkspaceContent: View {
    @ObservedObject var store: WorkspaceStore
    @ObservedObject var auth: AuthManager
    @State private var tab = 0
    @State private var timetable: [String: Any]?
    @State private var marks: [[String: Any]] = []
    @State private var loading = false
    @State private var error: String?
    @State private var weekOffset = 0
    @State private var showSettings = false

    private let days = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $tab) {
                    Text("Accueil").tag(0)
                    Text("Planning").tag(1)
                    Text("Notes").tag(2)
                    Text("Luma").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                if tab == 3 {
                    LumaAssistantView(store: store, parentReadOnly: true)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if let error { Text(error).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                            switch tab {
                            case 1: planning
                            case 2: notes
                            default: dashboard
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Espace parents")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Réglages")
                }
            }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .task {
            PushManager.shared.bind(api: store.api)
            if timetable == nil { await load() }
        }
        .tint(store.theme.accent)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Données") {
                    Button { Task { await load(force: true) } } label: {
                        Label(loading ? "Actualisation…" : "Actualiser", systemImage: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
                ParentNotificationSection(api: store.api)
                Section {
                    Button(role: .destructive) {
                        showSettings = false
                        auth.signOut()
                    } label: {
                        Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Terminé") { showSettings = false } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var courseRows: [[String: Any]] { J.array(timetable?["coursesNext3Months"]) }
    private var cancellations: [[String: Any]] { J.array(timetable?["cancelledNext3Months"]) }
    private var modifications: [[String: Any]] { J.array(timetable?["modifiedNext3Months"]) }

    private var tomorrowCourses: [[String: Any]] {
        let key = dayKey(Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        return courseRows.filter { String(J.str($0, "date").prefix(10)) == key }.sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                metric("Début demain", value: time(tomorrowCourses.first?["horaireDebut"]), detail: tomorrowCourses.isEmpty ? "Aucun cours" : "premier cours")
                metric("Fin demain", value: time(tomorrowCourses.last?["horaireFin"]), detail: "dernier cours")
            }
            HStack(spacing: 10) {
                metric("Cours demain", value: "\(tomorrowCourses.count)", detail: "heures : \(String(format: "%.1f", spanHours(tomorrowCourses)))")
                metric("Cours modifiés", value: "\(cancellations.count + modifications.count)", detail: "sur les 3 prochains mois")
            }
            panel("Prochains changements", icon: "exclamationmark.triangle") {
                let rows = (cancellations.map { (false, $0) } + modifications.map { (true, $0) }).prefix(5)
                if rows.isEmpty { empty("Aucun cours annulé ou modifié.") }
                else { ForEach(Array(rows.enumerated()), id: \.offset) { _, item in changeRow(item.1, modified: item.0) } }
            }
            panel("Notes récentes", icon: "chart.bar.fill") {
                if marks.isEmpty { empty("Aucune note synchronisée.") }
                else { ForEach(Array(marks.sorted { noteDate($0) > noteDate($1) }.prefix(5).enumerated()), id: \.offset) { _, mark in markRow(mark) } }
            }
            panel("Jours les plus chargés", icon: "calendar") {
                let grouped = Dictionary(grouping: courseRows) { weekdayName($0) }
                let rows = grouped.map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(4)
                if rows.isEmpty { empty("Le planning n’est pas encore synchronisé.") }
                else { ForEach(Array(rows.enumerated()), id: \.offset) { _, row in HStack { Text(row.0.capitalized); Spacer(); Text("\(row.1) cours").foregroundStyle(.secondary) } } }
            }
        }
    }

    private var planning: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Button { weekOffset = max(0, weekOffset - 1) } label: { Image(systemName: "chevron.left") }; Spacer(); Text(weekTitle).font(.headline); Spacer(); Button { weekOffset = min(11, weekOffset + 1) } label: { Image(systemName: "chevron.right") } }
            ForEach(weekDates, id: \.self) { date in
                let rows = courses(on: date)
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline); if Calendar.current.isDateInToday(date) { Text("Aujourd’hui").font(.caption).foregroundStyle(store.theme.accent) } }
                    if rows.isEmpty { Text("Pas de cours").font(.footnote).foregroundStyle(.secondary) }
                    else { ForEach(Array(rows.enumerated()), id: \.offset) { _, row in courseRow(row) } }
                }
                .padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
            HStack { Text("Annulés").font(.headline); Spacer(); Text("\(cancellations.count)").foregroundStyle(.secondary) }
            ForEach(Array(cancellations.prefix(8).enumerated()), id: \.offset) { _, row in changeRow(row, modified: false) }
            HStack { Text("Modifiés").font(.headline); Spacer(); Text("\(modifications.count)").foregroundStyle(.secondary) }
            ForEach(Array(modifications.prefix(8).enumerated()), id: \.offset) { _, row in changeRow(row, modified: true) }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 12) {
            let grouped = Dictionary(grouping: marks) { J.str($0, "matiere").isEmpty ? (J.str($0, "subject").isEmpty ? "Matière inconnue" : J.str($0, "subject")) : J.str($0, "matiere") }
            if grouped.isEmpty { empty("Aucune note synchronisée.") }
            ForEach(grouped.keys.sorted(), id: \.self) { subject in
                panel(subject, icon: "book.closed") { ForEach(Array((grouped[subject] ?? []).sorted { noteDate($0) > noteDate($1) }.enumerated()), id: \.offset) { _, mark in markRow(mark) } }
            }
        }
    }

    private func metric(_ title: String, value: String, detail: String) -> some View { VStack(alignment: .leading, spacing: 5) { Text(title.uppercased()).font(.caption2).foregroundStyle(.secondary); Text(value).font(.title2.bold()); Text(detail).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15)) }
    private func panel<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View { VStack(alignment: .leading, spacing: 10) { Label(title, systemImage: icon).font(.headline); content() }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17)) }
    private func empty(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(.secondary) }
    private func changeRow(_ row: [String: Any], modified: Bool) -> some View { HStack { Image(systemName: modified ? "arrow.triangle.2.circlepath" : "xmark.circle").foregroundStyle(modified ? .orange : .red); VStack(alignment: .leading) { Text(subject(row)).font(.subheadline.weight(.semibold)); Text("\(J.str(row, "date")) · \(time(row["horaireDebut"]))").font(.caption).foregroundStyle(.secondary) }; Spacer() }.padding(8).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10)) }
    private func courseRow(_ row: [String: Any]) -> some View { HStack { Text("\(time(row["horaireDebut"]))–\(time(row["horaireFin"]))").font(.caption.monospaced()).foregroundStyle(store.theme.accent).frame(width: 92, alignment: .leading); Text(subject(row).isEmpty ? "Cours" : subject(row)).font(.subheadline.weight(.medium)); Spacer(); if !J.str(row, "salle").isEmpty { Text(J.str(row, "salle")).font(.caption).foregroundStyle(.secondary) } } }
    private func markRow(_ row: [String: Any]) -> some View { HStack { VStack(alignment: .leading) { Text(J.str(row, "titre").isEmpty ? "Évaluation" : J.str(row, "titre")).font(.subheadline.weight(.medium)); Text("\(subject(row)) · \(J.str(row, "date"))").font(.caption).foregroundStyle(.secondary) }; Spacer(); Text(grade(row)).font(.headline).foregroundStyle(store.theme.accent) }.padding(8) }
    private func grade(_ row: [String: Any]) -> String { let value = J.str(row, "note"), max = J.str(row, "note_sur"); return max.isEmpty ? value : "\(value)/\(max)" }
    private func noteDate(_ row: [String: Any]) -> Date { J.date(row, "date") ?? J.date(row, "date_saisie") ?? .distantPast }
    private func time(_ value: Any?) -> String { let raw = value as? String ?? "—"; return raw.count > 1 && raw.first == "0" && raw.dropFirst().first != ":" ? String(raw.dropFirst()) : raw }
    private func spanHours(_ rows: [[String: Any]]) -> Double { rows.reduce(0) { total, row in guard let start = hm(row["horaireDebut"]), let end = hm(row["horaireFin"]), end >= start else { return total }; return total + Double(end - start) / 60 } }
    private func hm(_ value: Any?) -> Int? { let raw = value as? String ?? ""; let p = raw.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? p[0] * 60 + p[1] : nil }
    private func subject(_ row: [String: Any]) -> String { J.str(row, "matiere").isEmpty ? (J.str(row, "subject").isEmpty ? (J.str(row, "matiereEnseignee").isEmpty ? J.str(row, "libelle") : J.str(row, "matiereEnseignee")) : J.str(row, "subject")) : J.str(row, "matiere") }
    private func dayKey(_ date: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
    private func weekdayName(_ row: [String: Any]) -> String { guard let d = J.date(row, "date") else { return "autre" }; return days[max(0, min(6, Calendar.current.component(.weekday, from: d) - 2))] }
    private var weekDates: [Date] { let now = Calendar.current.startOfDay(for: Date()); let wd = Calendar.current.component(.weekday, from: now); let monday = Calendar.current.date(byAdding: .day, value: -(wd == 1 ? 6 : wd - 2) + weekOffset * 7, to: now) ?? now; return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: monday) } }
    private var weekTitle: String { guard let first = weekDates.first, let last = weekDates.last else { return "Planning" }; return "\(first.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))" }
    private func courses(on date: Date) -> [[String: Any]] { courseRows.filter { String(J.str($0, "date").prefix(10)) == dayKey(date) }.sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") } }

    private func load(force: Bool = false) async {
        if loading && !force { return }; loading = true; defer { loading = false }
        do {
            async let timetableRequest = try? store.api.ed("timetable", headers: ["filter": "true"])
            async let marksRequest = try? store.api.ed("marks")
            let (tt, mm) = await (timetableRequest, marksRequest)
            if let tt, !tt.isEmpty { timetable = tt }
            if let mm { marks = J.array(mm["marks"]) }
            error = timetable == nil && marks.isEmpty ? "ÉcoleDirecte sera disponible après la prochaine synchronisation de l’iPhone." : nil
        }
    }
}
