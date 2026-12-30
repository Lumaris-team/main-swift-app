import SwiftUI

/// Accueil — reprend la structure de la page d'accueil web :
/// hero (date + Bonjour + résumé), bandeau de KPI, charge de la semaine
/// + échéances, panneaux Devoirs ED / Notes / Contrôles, accès rapide.
struct HomeView: View {
    @ObservedObject var store: WorkspaceStore
    @ObservedObject private var edSession = EDSessionKeeper.shared
    @EnvironmentObject private var auth: AuthManager
    @Binding var tab: Int
    @State private var selected: Deadline?
    @State private var guide = false
    /// Prénom du compte (page Compte → /api/settings/account) — affiché
    /// dans la salutation à la place du pseudo.
    @State private var firstName: String?
    /// Données ED pour les KPI/panneaux (devoirs ouverts, notes récentes).
    @State private var homeworkOpen = 0
    @State private var homeworkItems: [(title: String, subject: String, date: String)] = []
    @State private var recentMarks: [(subject: String, title: String, value: String, date: String)] = []
    /// Cours de demain (emploi du temps ED) — début, fin, nombre, heures.
    @State private var tomorrowStats: TomorrowStats?

    private struct TomorrowStats {
        var start: String
        var end: String
        var count: Int
        var minutes: Int
    }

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

    /// Tâches ouvertes (hors événements et corbeille) — KPI « Tâches ».
    private var openTaskCount: Int {
        store.allRows().filter { $0.table.contains("task") && !J.rowDone($0.row, $0.table) }.count
    }

    /// Contrôles à venir — chapitres avec tests_date (comme WidgetSync).
    private var upcomingExams: [(name: String, subject: String, date: Date)] {
        let today = Calendar.current.startOfDay(for: Date())
        return store.chapters.compactMap { c -> (name: String, subject: String, date: Date)? in
            guard let d = J.date(c, "tests_date"), d >= today else { return nil }
            return (J.str(c, "lesson_name"), store.subjectName(J.int(c, "subject_id")), d)
        }.sorted { $0.date < $1.date }
    }

    /// Échéances par jour sur 7 jours (barres « Charge de la semaine »).
    private var weekDays: [(label: String, count: Int, isToday: Bool)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: today)!
            let count = upcoming.filter { cal.isDate($0.date, inSameDayAs: d) }.count
            return (d.formatted(.dateTime.weekday(.narrow)), count, i == 0)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero
                    if let error = store.lastError {
                        Label(error, systemImage: "exclamationmark.triangle").font(.callout)
                        Button("Réessayer") { Task { await store.loadAll() } }
                    }
                    if let error = edSession.lastError {
                        EDLoginErrorNotice(message: error)
                    }
                    kpiStrip
                    tomorrowRow
                    weekPanel
                    panelsGrid
                    quickLinks
                    guideButton
                }
                .padding()
            }
            .softTopScrollEdge()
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
            .task { await fetchED() }
            .sheet(isPresented: $guide) { DiscoveryView() }
            .sheet(item: $selected) { item in
                TaskDetailView(store: store, table: item.table, row: item.row) { selected = nil }
            }
        }
    }

    // MARK: - Hero

    private var hero: some View {
        let days = upcoming
        let overdue = days.filter { $0.date < Calendar.current.startOfDay(for: Date()) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Color.mint).frame(width: 6, height: 6)
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.caption.weight(.semibold))
                Spacer()
                if store.isLoading && days.isEmpty { ProgressView().controlSize(.small) }
            }
            .foregroundStyle(.secondary)
            Text("Bonjour, \(greetingName)")
                .font(.title.bold())
            Text(heroSubtitle(days: days.count, overdue: overdue.count))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color.indigo.opacity(0.78), .black.opacity(0.45)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 20))
    }

    private func heroSubtitle(days: Int, overdue: Int) -> String {
        if store.isLoading && days == 0 { return "Chargement de votre espace…" }
        if days == 0 { return "Aucune échéance datée — ajoutez vos prochaines tâches." }
        var s = "\(days) échéance\(days > 1 ? "s" : "") à venir"
        if overdue > 0 { s += " · \(overdue) en retard" }
        return s
    }

    // MARK: - KPIs

    private var kpiStrip: some View {
        let cal = Calendar.current
        let today = upcoming.filter { cal.isDateInToday($0.date) }.count
        let overdue = upcoming.filter { $0.date < cal.startOfDay(for: Date()) }.count
        return HStack(spacing: 8) {
            kpi("checklist", openTaskCount, "Tâches", .white)
            kpi("clock.arrow.circlepath", overdue, "En retard", .orange)
            kpi("calendar", today, "Aujourd’hui", .mint)
            kpi("book", homeworkOpen, "Devoirs ED", .cyan)
            kpi("star", recentMarks.count, "Notes", .yellow)
        }
    }

    private func kpi(_ icon: String, _ value: Int, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.caption).foregroundStyle(color)
            Text(value.formatted()).font(.headline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .themeCard(padding: 0)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Demain

    /// Bloc carré (heures de cours) + bloc rectangulaire (début → fin,
    /// nombre de cours) pour demain — mêmes `.themeCard` que les autres.
    @ViewBuilder
    private var tomorrowRow: some View {
        if let t = tomorrowStats {
            HStack(spacing: 8) {
                VStack(spacing: 4) {
                    Image(systemName: "clock").font(.caption).foregroundStyle(.blue)
                    Text(t.count > 0 ? Self.fmtHours(t.minutes) : "—")
                        .font(.headline.bold().monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("Demain").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(width: 74, height: 74)
                .themeCard(padding: 0)

                VStack(alignment: .leading, spacing: 4) {
                    Text(t.count > 0 && !t.start.isEmpty ? "\(t.start) → \(t.end)" : "—")
                        .font(.headline.bold().monospacedDigit())
                    Text(t.count > 0 ? "\(t.count) cours" : "Aucun cours")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .themeCard()
            }
        }
    }

    private static func fmtHours(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m)"
    }

    /// Stats « demain » depuis le miroir emploi du temps — `coursesNext3Months`,
    /// repli sur la grille semaineA/B des anciens miroirs.
    private static func tomorrowStats(from resp: [String: Any]?) -> TomorrowStats? {
        guard let resp else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return nil }
        let key = TimetableView.dayKey(tomorrow)
        var rows = J.array(resp["coursesNext3Months"]).filter {
            String(J.str($0, "date").prefix(10)) == key
        }
        if rows.isEmpty {
            // Ancien miroir : grille 2 semaines (semaineA/semaineB × jour).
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
            guard let s = TimetableView.hmToMin(J.str(c, "horaireDebut")),
                  let e = TimetableView.hmToMin(J.str(c, "horaireFin")), e > s else { continue }
            startMin = min(startMin, s)
            endMin = max(endMin, e)
            minutes += e - s
        }
        func fmt(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        return TomorrowStats(start: startMin == Int.max ? "" : fmt(startMin),
                             end: endMin < 0 ? "" : fmt(endMin),
                             count: rows.count, minutes: minutes)
    }

    // MARK: - Charge & échéances

    private var weekPanel: some View {
        let days = upcoming
        let maxCount = max(1, weekDays.map(\.count).max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            panelHeader("Charge de la semaine")
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<weekDays.count, id: \.self) { i in
                    let day = weekDays[i]
                    VStack(spacing: 4) {
                        Text(day.count > 0 ? day.count.formatted() : " ")
                            .font(.caption2.bold().monospacedDigit())
                            .foregroundStyle(day.isToday ? Color.mint : Color.secondary)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(day.isToday ? Color.mint.opacity(0.85) : store.theme.accent.opacity(0.55))
                            .frame(height: max(4, CGFloat(day.count) / CGFloat(maxCount) * 34))
                        Text(day.label).font(.caption2).foregroundStyle(day.isToday ? Color.mint : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 62, alignment: .bottom)
            panelHeader("Prochaines échéances") {
                Button("Tout voir") { tab = 0 }.font(.caption.weight(.semibold))
            }
            if days.isEmpty && !store.isLoading && store.taskLoadError == nil {
                ContentUnavailableView("Aucune échéance datée", systemImage: "calendar.badge.checkmark")
                    .padding(.vertical, 8)
            }
            ForEach(days.prefix(4)) { task in
                deadlineRow(task)
            }
        }
        .themeCard()
    }

    private func deadlineRow(_ task: Deadline) -> some View {
        Button { selected = task } label: {
            HStack(spacing: 12) {
                Image(systemName: task.table.contains("events") ? "calendar" : "circle")
                    .foregroundStyle(store.theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(J.str(task.row, "title")).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(task.date, format: .dateTime.weekday(.abbreviated).day().month())
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(J.fmtDuration(J.int(task.row, "duration"))).font(.caption2).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Panneaux ED / Notes / Contrôles

    private var panelsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            miniPanel("Devoirs ED", count: homeworkOpen) {
                ForEach(0..<homeworkItems.count, id: \.self) { i in
                    let item = homeworkItems[i]
                    miniRow(item.title, "\(item.subject.isEmpty ? "" : item.subject + " · ")\(item.date)")
                }
                if homeworkItems.isEmpty { miniEmpty("Aucun devoir ouvert") }
            }
            miniPanel("Notes", count: recentMarks.count) {
                ForEach(0..<recentMarks.count, id: \.self) { i in
                    let mark = recentMarks[i]
                    miniRow("\(mark.title) · \(mark.value)", "\(mark.subject.isEmpty ? "" : mark.subject + " · ")\(mark.date)")
                }
                if recentMarks.isEmpty { miniEmpty("Aucune note") }
            }
            miniPanel("Contrôles", count: upcomingExams.count) {
                ForEach(0..<min(3, upcomingExams.count), id: \.self) { i in
                    let exam = upcomingExams[i]
                    miniRow(exam.name.isEmpty ? "Contrôle" : exam.name,
                            "\(exam.subject.isEmpty ? "" : exam.subject + " · ")\(exam.date.formatted(.dateTime.day().month()))")
                }
                if upcomingExams.isEmpty { miniEmpty("Aucun contrôle prévu") }
            }
        }
    }

    private func miniPanel<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if count > 0 {
                    Text(count.formatted()).font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(store.theme.accent.opacity(0.8), in: Capsule())
                }
            }
            VStack(alignment: .leading, spacing: 6) { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard()
    }

    private func miniRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.medium)).lineLimit(1)
            if !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func miniEmpty(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).padding(.vertical, 4)
    }

    // MARK: - Accès rapide & guide

    private var quickLinks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Accès rapide").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                quickLink("Tâches", "checklist", 0)
                quickLink("Matières", "book.closed", 1)
                quickLink("Planning", "calendar", 2)
                quickLink("Autres", "square.grid.2x2", 3)
            }
        }
    }

    private func quickLink(_ title: String, _ icon: String, _ target: Int) -> some View {
        Button { tab = target } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .themeCard(padding: 0)
        }
        .buttonStyle(.plain)
    }

    private var guideButton: some View {
        Button { guide = true } label: {
            Label("Guide des fonctionnalités", systemImage: "sparkles")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .themeCard(padding: 0)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func panelHeader(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            trailing()
        }
    }

    /// Devoirs ED + notes récentes — best effort, jamais bloquant.
    private func fetchED() async {
        guard store.api.isCurrentAccount else { return }
        async let hwReq = try? store.api.ed("homeworks", headers: ["filter": "true"])
        async let marksReq = try? store.api.ed("marks")
        async let ttReq = try? store.api.ed("timetable", headers: ["filter": "true"])
        let (hw, marks, tt) = await (hwReq, marksReq, ttReq)
        tomorrowStats = Self.tomorrowStats(from: tt)

        // ----- Devoirs -----
        var items: [(title: String, subject: String, date: String, done: Bool)] = []
        if let byDate = J.dict(hw?["data"]) {
            for (date, listAny) in byDate {
                for d in J.array(listAny) {
                    let done = J.bool(d, "fait") || J.bool(d, "effectue")
                        || J.bool(J.dict(d["aFaire"]) ?? [:], "fait")
                    items.append((hwTitle(d), hwSubject(d), date, done))
                }
            }
        } else {
            // Session froide : miroir D1 (school_data.homeworks, `raw` = devoir).
            let cached = J.dict(hw?["cached"])
            for r in J.array(cached?["homeworks"]) where !J.bool(r, "deleted") {
                var devoir: [String: Any] = [:]
                if let rawStr = J.optStr(r, "raw"), let d = rawStr.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { devoir = parsed }
                let done = J.bool(r, "done") || J.bool(devoir, "fait") || J.bool(devoir, "effectue")
                    || J.bool(J.dict(devoir["aFaire"]) ?? [:], "fait")
                let title = devoir.isEmpty ? J.str(r, "title") : hwTitle(devoir)
                let subject = devoir.isEmpty ? "" : hwSubject(devoir)
                items.append((title, subject, String(J.str(r, "date").prefix(10)), done))
            }
        }
        items.sort { $0.date < $1.date }
        let open = items.filter { !$0.done }
        homeworkOpen = open.count
        homeworkItems = open.prefix(3).map {
            (title: $0.title.isEmpty ? "Devoir" : $0.title, subject: $0.subject, date: $0.date)
        }

        // ----- Notes -----
        var markRows = J.array(marks?["marks"])
        if markRows.isEmpty, let cached = J.dict(marks?["cached"]) {
            markRows = J.array(cached["marks"])
        }
        recentMarks = markRows
            .sorted { J.str($0, "date") > J.str($1, "date") }
            .prefix(3)
            .map { m in
                let note = J.str(m, "note")
                let sur = J.str(m, "note_sur")
                let value = GradeDisplayFormatter.format(raw: note, scale: sur)
                return (subject: J.optStr(m, "matiere") ?? "", title: J.str(m, "titre"),
                        value: value, date: String(J.str(m, "date").prefix(10)))
            }
    }

    private func hwTitle(_ d: [String: Any]) -> String {
        for key in ["titre", "intitule", "devoir", "contenu"] {
            let s = J.str(d, key)
            if !s.isEmpty { return s }
        }
        if let af = J.dict(d["aFaire"]), let s = J.optStr(af, "devoir") ?? J.optStr(af, "intitule") { return s }
        return ""
    }

    private func hwSubject(_ d: [String: Any]) -> String {
        if let m = J.dict(d["matiere"]), let s = J.optStr(m, "libelle") ?? J.optStr(m, "nom") { return s }
        return J.str(d, "matiereEnseignement")
    }
}
