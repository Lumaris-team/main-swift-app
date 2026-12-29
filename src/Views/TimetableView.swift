import SwiftUI

/// Emploi du temps tab — sanitized timetable mirror synced by the device.
/// iPhone layout: week picker → day chips → course cards.
struct TimetableView: View {
    @ObservedObject var store: WorkspaceStore
    @ObservedObject private var edSession = EDSessionKeeper.shared
    var widgetRequest: Date? = nil

    @State private var data: [String: Any]?
    @State private var loading = false
    @State private var error: String?
    @AppStorage("lumaris.planning.displayMode") private var displayMode = 0 // 0 = 2 semaines, 1 = semaine, 2 = jour
    @State private var week = 0 // offset from the current week, within the 3-month mirror
    @State private var dayIndex = -1 // -1 = aujourd'hui si possible
    @State private var reconnect: EDReconnectModel?
    @State private var staleAt: String?
    /// Message non bloquant post-refresh, affiché sous les barres.
    @State private var notice: String?
    @State private var userItems: [String: [[String: Any]]] = [:]
    @State private var showSlotEditor = false
    @State private var editingDate = Date()
    @State private var showWakeUps = false
    /// Après une reconnexion réussie, ne pas ouvrir une seconde sheet si
    /// un chargement a démarré avant la fin de l'import.
    @State private var suppressReconnectPrompt = false
    /// true quand un login ED silencieux a été lancé depuis cette vue —
    /// la sheet de reconnexion ne s'ouvrira que si ce login échoue.
    @State private var expectingSilentLogin = false
    private let days = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    private let dayLabels = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"]
    private var selectedDay: Int {
        let available = availableDayIndices
        if available.contains(dayIndex) { return dayIndex }
        // default to today in the current week and Monday in another week
        if week == 0 {
            let wd = Calendar.current.component(.weekday, from: Date()) // 1 = dimanche
            let today = [1: 6, 2: 0, 3: 1, 4: 2, 5: 3, 6: 4, 7: 5][wd] ?? 0
            if available.contains(today) { return today }
        }
        return available.first ?? 0
    }

    private var currentWeekStart: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        return calendar.date(byAdding: .day, value: -(weekday == 1 ? 6 : weekday - 2), to: today) ?? today
    }

    private var selectedWeekStart: Date {
        Calendar.current.date(byAdding: .day, value: week * 7, to: currentWeekStart) ?? currentWeekStart
    }

    private var selectedDate: Date {
        if displayMode == 2 {
            return Calendar.current.date(byAdding: .day, value: selectedDay, to: selectedWeekStart) ?? selectedWeekStart
        }
        return selectedWeekStart
    }

    private var visibleDates: [Date] {
        let count = displayMode == 0 ? 14 : displayMode == 1 ? 7 : 1
        return (0..<count).compactMap { Calendar.current.date(byAdding: .day, value: displayMode == 2 ? selectedDay : $0, to: selectedWeekStart) }
    }

    private func courses(on date: Date) -> [[String: Any]] {
        let key = Self.dayKey(date)
        let rangeRows = J.array(data?["coursesNext3Months"]).filter { String(J.str($0, "date").prefix(10)) == key }
        if !rangeRows.isEmpty {
            return rangeRows.map { source in
                var course = source
                if J.str(course, "matiereEnseignee").isEmpty {
                    course["matiereEnseignee"] = J.str(source, "subject").isEmpty ? J.str(source, "libelle") : J.str(source, "subject")
                }
                return course
            }.sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
        }

        // Older mirrors may contain only the two-week grid. Preserve those
        // rows for dates in that window while the 3-month course summary is absent.
        let dayDelta = Calendar.current.dateComponents([.day], from: currentWeekStart, to: date).day ?? -1
        guard (0..<14).contains(dayDelta) else { return [] }
        let weekKey = dayDelta < 7 ? "semaineA" : "semaineB"
        let dayName = days[dayDelta % 7]
        return J.array(J.dict(data?[weekKey])?[dayName])
            .sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
    }

    private var cancelledCourses: [[String: Any]] {
        J.array(data?["cancelledNext3Months"])
    }

    private var modifiedCourses: [[String: Any]] {
        J.array(data?["modifiedNext3Months"])
    }

    // MARK: - Items utilisateur (tâches/événements) sur la grille

    /// Une ligne de la liste du jour : cours ED ou item planifié.
    private enum TTKind {
        case course([String: Any])
        case item(table: String, row: [String: Any], dayKey: String, done: Bool)
    }
    private struct TTEntry: Identifiable {
        let id: String
        let kind: TTKind
        let sortMin: Int
    }

    private func dayEntries(on date: Date) -> [TTEntry] {
        let dayKey = Self.dayKey(date)
        let dayCourses = courses(on: date)
        var timed: [TTEntry] = []
        var untimed: [TTEntry] = []
        for it in itemsOn(dayKey) {
            let entry = TTEntry(id: "i-\(it.table)-\(J.int(it.row, "task_id"))", kind: .item(table: it.table, row: it.row, dayKey: dayKey, done: it.done),
                                sortMin: Self.slotParts(J.str(it.row, "slot")).startMin ?? 9999)
            if Self.slotParts(J.str(it.row, "slot")).startMin != nil { timed.append(entry) } else { untimed.append(entry) }
        }
        var entries: [TTEntry] = dayCourses.enumerated().map { index, course in
            let courseKey = J.optStr(course, "key") ?? "\(J.int(course, "id"))-\(J.str(course, "horaireDebut"))-\(index)"
            return TTEntry(id: "c-\(dayKey)-\(courseKey)", kind: .course(course), sortMin: Self.hmToMin(J.str(course, "horaireDebut")) ?? 9999)
        }
        entries += timed
        entries += untimed
        return entries.sorted { $0.sortMin < $1.sortMin }
    }

    /// Sections de la liste : flux horaire (cours, items planifiés, créneaux
    /// libres) puis les items sans horaire — « Après les cours » quand la
    /// journée a des cours ED, « Non planifié » sinon.
    private struct TTSection: Identifiable {
        let id: String
        let title: String?
        let entries: [TTEntry]
    }

    private func daySections(on date: Date) -> [TTSection] {
        let dayCourses = courses(on: date)
        var timed: [TTEntry] = []
        var unscheduled: [TTEntry] = []
        for entry in dayEntries(on: date) {
            var isUnscheduledItem = false
            if case .item(_, let row, _, _) = entry.kind {
                isUnscheduledItem = Self.slotParts(J.str(row, "slot")).startMin == nil
            }
            if isUnscheduledItem { unscheduled.append(entry) } else { timed.append(entry) }
        }
        var sections: [TTSection] = []
        if !timed.isEmpty { sections.append(TTSection(id: "timed", title: nil, entries: timed)) }
        if !unscheduled.isEmpty {
            sections.append(TTSection(id: "unscheduled",
                                      title: dayCourses.isEmpty ? "Non planifié" : "Après les cours",
                                      entries: unscheduled))
        }
        return sections
    }

    private struct DayItem { let table: String; let row: [String: Any]; let done: Bool }

    /// Occurrences du jour pour toutes les tables de tâches/événements.
    private func itemsOn(_ dayKey: String) -> [DayItem] {
        let cal = Calendar.current
        guard let day = Self.dayDate(dayKey) else { return [] }
        var out: [DayItem] = []
        for (table, rows) in userItems {
            for row in rows {
                if table.contains("repeat") {
                    guard let anchor = J.date(row, "remind_date") else { continue }
                    let parts = Self.recurrenceParts(row)
                    guard Self.occursOn(rec: parts.rec, freq: parts.freq, anchor: anchor, day: day, cal: cal) else { continue }
                    let done = Self.doneDates(row).contains(dayKey)
                    out.append(DayItem(table: table, row: row, done: done))
                } else {
                    guard String(J.str(row, "remind_date").prefix(10)) == dayKey else { continue }
                    out.append(DayItem(table: table, row: row, done: J.bool(row, "is_done")))
                }
            }
        }
        return out
    }

    @ViewBuilder
    private func ttRow(_ entry: TTEntry) -> some View {
        switch entry.kind {
        case .course(let c):
            CourseCard(course: c, accent: store.theme.accent)
        case .item(let table, let row, _, let done):
            TTItemRow(table: table, row: row, done: done, accent: store.theme.accent)
        }
    }

    private var horizonEnd: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .month, value: 3, to: today) ?? today
    }

    /// Limit selectable periods to the exact three-month mirror horizon.
    private var maxWeekOffset: Int {
        let periodDays = displayMode == 0 ? 14 : displayMode == 1 ? 7 : 1
        let lastStart = Calendar.current.date(byAdding: .day, value: -(periodDays - 1), to: horizonEnd) ?? horizonEnd
        let days = Calendar.current.dateComponents([.day], from: currentWeekStart, to: lastStart).day ?? 0
        return max(0, days / 7)
    }

    private var availableDayIndices: [Int] {
        (0..<days.count).filter { index in
            guard let date = Calendar.current.date(byAdding: .day, value: index, to: selectedWeekStart) else { return false }
            return date <= horizonEnd
        }
    }

    private func weekLabel(_ offset: Int) -> String {
        let start = Calendar.current.date(byAdding: .day, value: offset * 7, to: currentWeekStart) ?? currentWeekStart
        let end = Calendar.current.date(byAdding: .day, value: 13, to: start) ?? start
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMM"
        if displayMode == 0 { return "\(formatter.string(from: start)) – \(formatter.string(from: end))" }
        formatter.dateFormat = "d MMM yyyy"
        return "Semaine du \(formatter.string(from: start))"
    }

    private func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date).capitalized
    }

    /// Barres supérieures (mode, semaine choisie, jour choisi et état ÉD).
    private var topBars: some View {
        VStack(spacing: 0) {
            GlassPicker(items: [
                (icon: "rectangle.split.2x1", title: "2 semaines"),
                (icon: "calendar", title: "1 semaine"),
                (icon: "calendar.day.timeline.left", title: "1 jour"),
            ], selection: $displayMode, accent: store.theme.accent)
            .padding(.horizontal).padding(.top, -4)

            Menu {
                ForEach(0...maxWeekOffset, id: \.self) { offset in
                    Button {
                        week = offset
                    } label: {
                        if offset == 0 { Label(weekLabel(offset), systemImage: "calendar") }
                        else { Text(weekLabel(offset)) }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                    Text(weekLabel(week)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(store.theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .liquidGlass()
            }
            .padding(.horizontal).padding(.top, 6)

            if displayMode == 2 {
                HStack(spacing: 4) {
                            ForEach(availableDayIndices, id: \.self) { i in
                        Button {
                            dayIndex = i
                        } label: {
                            Text("\(dayLabels[i]) \(Calendar.current.date(byAdding: .day, value: i, to: selectedWeekStart)?.formatted(.dateTime.day()) ?? "")")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                                .foregroundStyle(i == selectedDay ? store.theme.accent : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .liquidGlass()
                .padding(.horizontal).padding(.top, 6).padding(.bottom, 4)
            }

            if let staleAt {
                Label("Données ÉcoleDirecte du \(staleAt) — session expirée, reconnecte-toi pour actualiser.",
                      systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            if let error = edSession.lastError {
                EDLoginErrorNotice(message: error)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            if let notice {
                Label(notice, systemImage: "exclamationmark.bubble")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            if data != nil, edSession.lastError == nil, let error {
                Label("Actualisation impossible · \(error)", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if data == nil {
                    topBars
                    if loading || error == nil {
                        ProgressView(loading ? "Connexion à ÉcoleDirecte…" : "Chargement du planning…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error {
                        ContentUnavailableView {
                            Label("ÉcoleDirecte indisponible", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Reconnecter ÉcoleDirecte") { openReconnect() }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    List {
                        if displayMode == 2 {
                            ForEach(daySections(on: selectedDate)) { section in
                                Section {
                                    ForEach(section.entries) { entry in
                                        ttRow(entry)
                                            .listRowBackground(Color.clear)
                                            .listRowSeparator(.hidden)
                                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    }
                                } header: {
                                    if let title = section.title {
                                        SectionChip(title: title, count: section.entries.count,
                                                    accent: store.theme.accent)
                                            .padding(.top, 4)
                                    }
                                }
                            }
                        } else {
                            ForEach(visibleDates, id: \.self) { date in
                                let entries = dayEntries(on: date)
                                Section {
                                    if entries.isEmpty {
                                        Text("Aucun cours ni tâche")
                                            .font(.subheadline)
                                            .foregroundStyle(.tertiary)
                                            .listRowBackground(Color.clear)
                                            .listRowSeparator(.hidden)
                                    } else {
                                        ForEach(entries) { entry in
                                            ttRow(entry)
                                                .listRowBackground(Color.clear)
                                                .listRowSeparator(.hidden)
                                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                        }
                                    }
                                } header: {
                                    HStack {
                                        Text(dayLabel(date))
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(date == Calendar.current.startOfDay(for: Date()) ? store.theme.accent : .primary)
                                        Spacer()
                                        Button {
                                            editingDate = date
                                            showSlotEditor = true
                                        } label: {
                                            Image(systemName: "plus.circle.fill")
                                                .font(.body)
                                                .foregroundStyle(store.theme.accent)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Ajouter au \(dayLabel(date))")
                                    }
                                    .padding(.top, 8)
                                }
                            }
                        }
                        if !cancelledCourses.isEmpty {
                            Section {
                                ForEach(Array(cancelledCourses.enumerated()), id: \.offset) { _, course in
                                    CancellationCourseRow(course: course)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                }
                            } header: {
                                SectionChip(title: "Cours annulés · 3 prochains mois", count: cancelledCourses.count,
                                            accent: store.theme.accent)
                                    .padding(.top, 8)
                            }
                        }
                        if !modifiedCourses.isEmpty {
                            Section {
                                ForEach(Array(modifiedCourses.enumerated()), id: \.offset) { _, course in
                                    ModifiedCourseRow(course: course)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                }
                            } header: {
                                SectionChip(title: "Cours modifiés · 3 prochains mois", count: modifiedCourses.count,
                                            accent: store.theme.accent)
                                    .padding(.top, 8)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .contentMargins(.top, 0)
                    .softTopScrollEdge()
                    .safeAreaInset(edge: .top, spacing: 0) {
                        topBars
                    }
                    .overlay {
                        if visibleDates.allSatisfy({ dayEntries(on: $0).isEmpty }) && cancelledCourses.isEmpty && modifiedCourses.isEmpty && displayMode == 2 {
                            ContentUnavailableView("Journée libre", systemImage: "calendar",
                                                   description: Text("Aucun cours ni tâche — ajoute quelque chose avec ＋."))
                        }
                    }
                }
            }
            .background { store.theme.backgroundView() }
            .toolbar {
                NavActionsToolbarItem(accent: store.theme.accent) {
                    Button {
                        showWakeUps = true
                    } label: {
                        NavActionLabel(icon: "alarm", accent: store.theme.accent)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Réveils")
                    Button {
                        editingDate = selectedDate
                        showSlotEditor = true
                    } label: {
                        NavActionLabel(icon: "plus", accent: store.theme.accent)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Ajouter une tâche ou un événement")
                }
            }
            .refreshable { await refreshAll() }
            .onChange(of: widgetRequest, initial: true) { _, date in
                guard let date else { return }
                let calendar = Calendar.current
                dayIndex = (calendar.component(.weekday, from: date) + 5) % 7
                let target = calendar.startOfDay(for: date)
                let dayDelta = calendar.dateComponents([.day], from: currentWeekStart, to: target).day ?? 0
                week = min(max(0, dayDelta / 7), maxWeekOffset)
            }
            .onChange(of: displayMode) { _, mode in
                week = min(week, mode == 0 ? 11 : 12)
            }
            .task { if data == nil { await load() }; await loadItems() }
            // Login ED silencieux réussi au lancement → recharger le miroir.
            .onReceive(NotificationCenter.default.publisher(for: .edSessionRefreshed)) { _ in
                expectingSilentLogin = false
                suppressReconnectPrompt = true
                Task {
                    await load()
                    if CalendarSyncManager.shared.enabled {
                        await CalendarSyncManager.shared.syncFromStore(store)
                    }
                }
            }
            // Échec du login en arrière-plan → proposer une reconnexion.
            .onReceive(NotificationCenter.default.publisher(for: .edAutoLoginFailed)) { _ in
                if expectingSilentLogin {
                    expectingSilentLogin = false
                    openReconnect()
                }
            }
            .sheet(isPresented: $showSlotEditor) {
                SlotEditorView(store: store, day: editingDate, preset: nil) {
                    Task { await loadItems() }
                }
            }
            .sheet(item: $reconnect) { model in
                EDReconnectSheet(model: model)
            }
            .sheet(isPresented: $showWakeUps) {
                WakeUpsView(store: store)
                    .onDisappear {
                        // Resynchronise le calendrier même si la synchro
                        // automatique est encore dans sa fenêtre de throttle.
                        if CalendarSyncManager.shared.enabled {
                            Task { await CalendarSyncManager.shared.syncFromStore(store) }
                        }
                    }
            }
        }
    }

    /// Pull-to-refresh : l'appareil récupère directement les flux ED,
    /// importe les données filtrées puis recharge le miroir. La liste reste
    /// montée pendant cette opération ; le contrôle natif indique l'activité.
    private func refreshAll() async {
        let keeper = EDSessionKeeper.shared
        let outcome = await keeper.refreshNow(api: store.api)
        // Après l'import, le load() qui suit ne doit pas rouvrir la sheet.
        switch outcome {
        case .done:
            suppressReconnectPrompt = true
            notice = keeper.lastWarning
        case .needsQCM:
            // Identifiants validés, QCM en attente — RootView présente la
            // sheet via .edQCMNeeded ; le load() ci-dessous attendra le
            // résultat via les notifications du keeper.
            notice = nil
            suppressReconnectPrompt = true
        case .skipped, .failed:
            notice = nil
            if !keeper.credentialsSaved {
                // Sans identifiants enregistrés le refresh silencieux est un
                // no-op — la reconnexion manuelle est la seule voie (et elle
                // proposera d'enregistrer les identifiants pour la suite).
                openReconnect()
            } else {
                // Identifiants présents mais login impossible : dire pourquoi
                // via l'état partagé affiché dans Planning, Notes et Devoirs.
                notice = nil
            }
        }
        await load()
        await loadItems()
        if outcome == .done {
            Task { await WidgetSync.refresh(store: store, force: true) }
            if CalendarSyncManager.shared.enabled {
                await CalendarSyncManager.shared.syncFromStore(store)
            }
        }
    }

    private func load() async {
        // .task / .refreshable / onDone peuvent appeler load() en
        // concurrence — un second fetchsuperposerait le refresh control
        // (« change the refresh control while it is not idle ») et
        // doublerait la requête /api/ed/timetable.
        guard !loading else { return }
        loading = true
        if data == nil { error = nil }
        defer { loading = false }
        // One-shot : ne concerne que CE load() — pas de fuite vers un cold
        // session rencontré plus tard.
        let suppressPrompt = suppressReconnectPrompt
        suppressReconnectPrompt = false
        do {
            let resp = try await store.api.ed("timetable", headers: ["filter": "true"])
            if let tt = J.dict(resp["timetable"]), tt["json"] != nil || tt["ok"] as? Bool == false {
                throw APIClient.APIError.workerError(J.str(resp, "error"))
            }
            guard resp["semaineA"] != nil, resp["semaineB"] != nil else { throw APIClient.APIError.badResponse }
            data = resp
            error = nil
            staleAt = J.bool(resp,"_mirror") ? Self.fmtDate(J.str(resp,"timetable_at")) : nil
            // Sonde ED en échec sans snapshot : grille vide, mais à signaler.
            if J.bool(resp, "ed_unreachable") { error = J.str(resp, "error") }
            updateAdjacentState()
        } catch {
            // Requête avortée (refresh interrompu, vue disparue) — pas une
            // erreur à afficher : « cancelled » spamait l'écran.
            if APIClient.isCancellation(error) { return }
            self.error = error.localizedDescription
            if !suppressPrompt,
               let apiError = error as? APIClient.APIError,
               case .workerError(let message) = apiError,
               message.localizedCaseInsensitiveContains("synchronisé depuis un appareil") {
                if EDSessionKeeper.shared.isRunning {
                    expectingSilentLogin = true
                } else {
                    openReconnect()
                }
            }
        }
    }

    private func openReconnect() {
        guard reconnect == nil else { return }
        let model = EDReconnectModel(api: store.api)
        model.onDone = {
            Task { @MainActor in
                self.reconnect = nil
                self.suppressReconnectPrompt = true
                await self.load()
                if CalendarSyncManager.shared.enabled {
                    await CalendarSyncManager.shared.syncFromStore(self.store)
                }
            }
        }
        reconnect = model
    }

    /// Compatibility reader for older cached API responses used by calendar
    /// views. Current reads return the normalized timetable mirror directly.
    static func cachedTimetable(_ cached: [String: Any]?) -> ([String: Any], String)? {
        guard let cached else { return nil }
        let at = (J.optStr(cached, "timetable_at") ?? "").isEmpty
            ? (J.optStr(cached, "snapshot_at") ?? "")
            : (J.optStr(cached, "timetable_at") ?? "")
        let stale = at.isEmpty ? nil : Self.fmtDate(at)

        let direct = J.dict(cached["timetable"]) ?? [:]
        if direct["semaineA"] != nil, direct["semaineB"] != nil {
            guard let date = J.date(direct,"weekStart") ?? J.date(["at":at],"at") else { return nil }
            var calendar = Calendar(identifier:.iso8601)
            calendar.timeZone = TimeZone(identifier:"Europe/Paris") ?? .current
            guard let start = calendar.dateInterval(of:.weekOfYear,for:date)?.start,
                  let current = calendar.dateInterval(of:.weekOfYear,for:Date())?.start else { return nil }
            switch calendar.dateComponents([.day],from:start,to:current).day {
            case 0: return (direct, stale ?? "")
            case 7: return (["semaineA":direct["semaineB"] ?? [:], "semaineB":[String:Any]()],stale ?? "")
            default: return nil
            }
        }

        // Raw course array candidates, in priority order.
        var courses: [[String: Any]] = []
        if let raw = direct["raw"] as? [Any], !raw.isEmpty { courses = raw.compactMap { $0 as? [String: Any] } }
        if courses.isEmpty, let arr = direct["data"] as? [Any], !arr.isEmpty { courses = arr.compactMap { $0 as? [String: Any] } }
        if courses.isEmpty { courses = J.array(J.dict(direct["data"])?["cours"]) }
        if courses.isEmpty, let payload = J.dict(J.dict(cached["payloads"])?["timetable"]) {
            let data = payload["data"] ?? J.dict(payload["json"])?["data"]
            if let arr = data as? [Any], !arr.isEmpty { courses = arr.compactMap { $0 as? [String: Any] } }
            else { courses = J.array(J.dict(data)?["cours"]) }
        }
        guard !courses.isEmpty else { return nil }

        let dayNames = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        var weeks: [String: [String: [[String: Any]]]] = ["semaineA": [:], "semaineB": [:]]
        for w in weeks.keys {
            for d in dayNames { weeks[w]?[d] = [] }
        }
        let cal = Calendar.current
        let now = Date()
        let weekday = cal.component(.weekday, from: now) // 1 = dimanche
        let monday = cal.date(byAdding: .day, value: -(weekday == 1 ? 6 : weekday - 2), to: cal.startOfDay(for: now))!
        let nextMonday = cal.date(byAdding: .day, value: 7, to: monday)!

        let end = cal.date(byAdding:.day,value:14,to:monday)!
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        for var c in courses {
            let startStr = J.str(c, "horaireDebut").isEmpty ? J.str(c, "start") : J.str(c, "horaireDebut")
            guard !startStr.isEmpty else { continue }
            guard let date = J.date(c,"date") ?? J.date(c,"start") ?? J.date(c,"horaireDebut"), date < end else { continue }
            for (key,alias) in [("horaireDebut","start"),("horaireFin","end")] {
                let value = J.optStr(c,key) ?? J.str(c,alias)
                if let absolute = ISO8601DateFormatter().date(from:value) {
                    c[key] = clock.string(from:absolute)
                } else {
                    let time = value.split(whereSeparator:{ $0 == "T" || $0 == " " }).last ?? ""
                    c[key] = time.split(separator:":").prefix(2).joined(separator:":")
                }
            }
            // weekday: 1=dimanche…7=samedi → map to day name
            let wd = cal.component(.weekday, from: date)
            guard let dayName = [1: "dimanche", 2: "lundi", 3: "mardi", 4: "mercredi", 5: "jeudi", 6: "vendredi", 7: "samedi"][wd] else { continue }
            let weekKey = date >= nextMonday ? "semaineB" : (date >= monday ? "semaineA" : nil)
            guard let weekKey else { continue }
            weeks[weekKey]?[dayName]?.append(c)
        }
        let out: [String: Any] = [
            "semaineA": weeks["semaineA"] ?? [:],
            "semaineB": weeks["semaineB"] ?? [:],
        ]
        return (out, stale ?? "")
    }

    private static func fmtDate(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date = d else { return iso }
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: date)
    }

    /// « Cours adj » = deux cours consécutifs sans trou (fin = début).
    /// Si le planning avait des cours adjacents et qu'il n'y en a plus à
    /// l'actualisation, on mémorise le déclencheur : la barre des tâches
    /// fait alors fondre « Aujourd'hui » en « Après-cours ».
    private func updateAdjacentState() {
        let wd = Calendar.current.component(.weekday, from: Date()) // 1 = dimanche
        let names = ["", "dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
        let day = J.array(J.dict(data?["semaineA"])?[names[wd]])
            .filter { !J.bool($0, "isAnnule") }
            .sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
        guard !day.isEmpty else { return }
        func hm(_ c: [String: Any], _ k: String) -> String { String(J.str(c, k).prefix(5)) }
        let hasAdjacent = (0..<(day.count - 1)).contains { i in
            hm(day[i], "horaireFin") == hm(day[i + 1], "horaireDebut")
        }
        let d = UserDefaults.standard
        if hasAdjacent {
            d.set(false, forKey: "edAfterClassMorph")
        } else if d.bool(forKey: "edHadAdjacentCourses") {
            d.set(true, forKey: "edAfterClassMorph")
        }
        d.set(hasAdjacent, forKey: "edHadAdjacentCourses")
    }

    // MARK: - Helpers statiques (miroir web timetable.js)

    struct SlotInfo {
        let kind: String // "none" | "daypart" | "time"
        let label: String
        let startMin: Int?
        let endMin: Int?
    }
    private static let slotLabels = ["morning": "Matin", "afternoon": "Après-midi", "evening": "Soir", "allday": "Journée"]

    static func slotParts(_ s: String) -> SlotInfo {
        let v = s.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return SlotInfo(kind: "none", label: "", startMin: nil, endMin: nil) }
        if let label = slotLabels[v] { return SlotInfo(kind: "daypart", label: label, startMin: nil, endMin: nil) }
        // "HH:MM" ou "HH:MM-HH:MM"
        let parts = v.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        func parseHM(_ str: String) -> (Int, Int)? {
            let bits = str.split(separator: ":")
            guard bits.count == 2, let h = Int(bits[0]), let m = Int(bits[1]), h < 24, m < 60 else { return nil }
            return (h, m)
        }
        // "-" ou "--" donnent zéro segment : ne jamais indexer parts[0] sans garde.
        if let first = parts.first, let (h, m) = parseHM(first) {
            let startMin = h * 60 + m
            var endMin: Int? = nil
            var label = String(format: "%02d:%02d", h, m)
            if parts.count > 1, let (h2, m2) = parseHM(parts[1]) {
                endMin = h2 * 60 + m2
                label += String(format: "–%02d:%02d", h2, m2)
            }
            return SlotInfo(kind: "time", label: label, startMin: startMin, endMin: endMin)
        }
        return SlotInfo(kind: "none", label: "", startMin: nil, endMin: nil)
    }

    static func hmToMin(_ s: String) -> Int? {
        let bits = s.prefix(5).split(separator: ":")
        guard bits.count == 2, let h = Int(bits[0]), let m = Int(bits[1]) else { return nil }
        return h * 60 + m
    }

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    static func dayDate(_ key: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: key)
    }

    // MARK: - Récurrence (miroir occursOnDate du web)

    private static func adDict(_ row: [String: Any]) -> [String: Any] {
        if let d = J.dict(row["additional_data"]) { return d }
        guard let s = row["additional_data"] as? String,
              let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        return J.dict(obj) ?? [:]
    }

    static func recurrenceParts(_ row: [String: Any]) -> (rec: [String: Any], freq: String) {
        let ad = adDict(row)
        let rec = J.dict(ad["recurrence"]) ?? [:]
        let freq = J.optStr(rec, "freq") ?? J.optStr(row, "frequency") ?? "custom"
        return (rec, freq)
    }

    private static func intList(_ v: Any?) -> [Int] {
        (v as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? Int("\($0)") } ?? []
    }

    // Jours fériés français — calculés (miroir web/cron).
    private static func easterSunday(_ y: Int) -> (month: Int, day: Int) {
        let a = y % 19, b = y / 100, c = y % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return (month, day)
    }
    private static let frHolidayFixed: Set<String> = ["1-1", "5-1", "5-8", "7-14", "8-15", "11-1", "11-11", "12-25"]
    static func isFrenchHoliday(_ date: Date, cal: Calendar) -> Bool {
        let y = cal.component(.year, from: date)
        let m = cal.component(.month, from: date)
        let d = cal.component(.day, from: date)
        if frHolidayFixed.contains("\(m)-\(d)") { return true }
        let e = easterSunday(y)
        var comps = DateComponents(); comps.year = y; comps.month = e.month; comps.day = e.day
        guard let easter = cal.date(from: comps) else { return false }
        for off in [0, 1, 39, 50] { // Pâques, Lundi de Pâques, Ascension, Lundi de Pentecôte
            guard let t = cal.date(byAdding: .day, value: off, to: easter) else { continue }
            if cal.component(.month, from: t) == m && cal.component(.day, from: t) == d { return true }
        }
        return false
    }

    // Exclusions additional_data.recurrence.skip — week-end / fériés /
    // course_days (weekdays « JS » 0=dim…6=sam).
    static func recurrenceExcluded(rec: [String: Any], day: Date, cal: Calendar) -> Bool {
        guard let skip = J.dict(rec["skip"]) else { return false }
        let dayKey = Self.dayKey(day)
        let breakDates = (skip["ed_break_dates"] as? [Any])?.map { "\($0)" } ?? []
        if breakDates.contains(dayKey) { return true }
        let jsDay = cal.component(.weekday, from: day) - 1 // Calendar 1=dim…7=sam → JS 0=dim…6=sam
        if J.bool(skip, "weekend") && (jsDay == 0 || jsDay == 6) { return true }
        if J.bool(skip, "holidays") && isFrenchHoliday(day, cal: cal) { return true }
        let cd = (skip["course_days"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? Int("\($0)") } ?? []
        return cd.contains(jsDay)
    }

    static func occursOn(rec: [String: Any], freq: String, anchor: Date, day: Date, cal: Calendar) -> Bool {
        let dayKey = Self.dayKey(day), anchorKey = Self.dayKey(anchor)
        if dayKey < anchorKey { return false }
        let match: Bool
        switch freq {
        case "daily": match = true
        case "weekly":
            let days = intList(rec["days"])
            // rec.days contient des jours « JS » (0=dimanche…6=samedi) ;
            // Calendar.weekday 1=dimanche…7=samedi → weekday-1 = jour JS.
            let list = days.isEmpty ? [cal.component(.weekday, from: anchor) - 1] : days
            match = list.contains(cal.component(.weekday, from: day) - 1)
        case "monthly":
            let doms = intList(rec["doms"])
            let dom: [Int] = doms.isEmpty ? [intList([rec["dom"]]).first ?? cal.component(.day, from: anchor)] : doms
            let dim = cal.range(of: .day, in: .month, for: day)!.count
            match = dom.contains { min($0, dim) == cal.component(.day, from: day) }
        case "yearly":
            let mo = intList([rec["month"]]).first ?? cal.component(.month, from: anchor)
            let dy = intList([rec["day"]]).first ?? cal.component(.day, from: anchor)
            let dim = cal.range(of: .day, in: .month, for: day)!.count
            match = cal.component(.month, from: day) == mo && min(dy, dim) == cal.component(.day, from: day)
        default:
            match = dayKey == anchorKey
        }
        return match && !recurrenceExcluded(rec: rec, day: day, cal: cal)
    }

    static func doneDates(_ row: [String: Any]) -> Set<String> {
        guard let s = row["done_dates"] as? String,
              let data = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return Set(arr.map { "\($0)" })
    }

    // MARK: - Chargement des items

    private func loadItems() async {
        do {
            let resp = try await store.api.tasks("list", ["tables": ["tasks", "events", "repeat_tasks", "repeat_events"]])
            let tables = J.dict(resp["tables"]) ?? [:]
            var out: [String: [[String: Any]]] = [:]
            for (k, v) in tables { out[k] = J.array(v) }
            userItems = out
        } catch { /* snapshot précédent conservé */ }
    }

}

private struct CourseCard: View {
    let course: [String: Any]
    let accent: Color
    private var cancelled: Bool { J.bool(course, "isAnnule") }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(J.str(course, "horaireDebut")) – \(J.str(course, "horaireFin"))")
                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
                Text(J.str(course, "matiereEnseignee").isEmpty ? J.str(course, "libelle") : J.str(course, "matiereEnseignee"))
                    .font(.body.weight(.medium))
                if !J.str(course, "enseignant").isEmpty {
                    Text(J.str(course, "enseignant")).font(.caption).foregroundStyle(.secondary)
                }
                if !J.str(course, "salle").isEmpty {
                    Label(J.str(course, "salle"), systemImage: "mappin")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if cancelled {
                Text("Annulé").font(.caption2).foregroundStyle(.red)
            }
        }
        .themeCard()
        .opacity(cancelled ? 0.5 : 1)
    }
}

private struct CancellationCourseRow: View {
    let course: [String: Any]

    private var dateLabel: String {
        let value = J.str(course, "date")
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "fr_FR")
        parser.timeZone = TimeZone(identifier: "Europe/Paris")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value.isEmpty ? "Date à confirmer" : value }
        let output = DateFormatter()
        output.locale = Locale(identifier: "fr_FR")
        output.timeZone = parser.timeZone
        output.dateFormat = "EEEE d MMMM"
        return output.string(from: date).capitalized
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(.red)
                .frame(width: 34, height: 34)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(J.str(course, "subject").isEmpty ? "Cours" : J.str(course, "subject"))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(dateLabel)
                    let start = J.str(course, "horaireDebut")
                    let end = J.str(course, "horaireFin")
                    if !start.isEmpty || !end.isEmpty {
                        Text("·")
                        Text("\(start)\(end.isEmpty ? "" : "–\(end)")")
                            .monospacedDigit()
                    }
                    if !J.str(course, "salle").isEmpty {
                        Text("·")
                        Text(J.str(course, "salle")).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text("Annulé")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.red.opacity(0.1), in: Capsule())
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.red.opacity(0.15), lineWidth: 1)
        }
    }
}

private struct ModifiedCourseRow: View {
    let course: [String: Any]

    private var before: [String: Any]? { J.dict(course["before"]) }
    private var after: [String: Any] { J.dict(course["after"]) ?? course }
    private var changedFields: Set<String> {
        Set(course["changedFields"] as? [String] ?? [])
    }

    private func dateLabel(_ value: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "fr_FR")
        parser.timeZone = TimeZone(identifier: "Europe/Paris")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value.isEmpty ? "Date à confirmer" : value }
        let output = DateFormatter()
        output.locale = parser.locale
        output.timeZone = parser.timeZone
        output.dateFormat = "EEEE d MMMM"
        return output.string(from: date).capitalized
    }

    private func scheduleLabel(_ value: [String: Any]) -> String {
        let date = dateLabel(J.str(value, "date"))
        let start = J.str(value, "horaireDebut")
        let end = J.str(value, "horaireFin")
        let time = start.isEmpty ? "" : " · \(start)\(end.isEmpty ? "" : "–\(end)")"
        return "\(date)\(time)"
    }

    private var changeLines: [String] {
        guard let before else { return ["Modification signalée par ÉcoleDirecte · \(scheduleLabel(after))"] }
        var lines: [String] = []
        if changedFields.contains("date") || changedFields.contains("horaireDebut") || changedFields.contains("horaireFin") {
            lines.append("Horaire · \(scheduleLabel(before)) → \(scheduleLabel(after))")
        }
        if changedFields.contains("subject") {
            lines.append("Matière · \(J.str(before, "subject").isEmpty ? "Cours" : J.str(before, "subject")) → \(J.str(after, "subject").isEmpty ? "Cours" : J.str(after, "subject"))")
        }
        if changedFields.contains("salle") {
            lines.append("Salle · \(J.str(before, "salle").isEmpty ? "Non précisée" : J.str(before, "salle")) → \(J.str(after, "salle").isEmpty ? "Non précisée" : J.str(after, "salle"))")
        }
        if changedFields.contains("isAnnule") { lines.append("Le statut du cours a changé.") }
        if lines.isEmpty { lines.append("Modification signalée par ÉcoleDirecte · \(scheduleLabel(after))") }
        return lines
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .font(.body.weight(.semibold))
                .foregroundStyle(.blue)
                .frame(width: 34, height: 34)
                .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 5) {
                Text(J.str(course, "subject").isEmpty ? "Cours" : J.str(course, "subject"))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                ForEach(changeLines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Text("Modifié")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.blue.opacity(0.1), in: Capsule())
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.blue.opacity(0.15), lineWidth: 1)
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    var courseId: Int { J.int(self, "id") }
}

/// Item utilisateur (tâche/événement) affiché dans la journée — lecture
/// seule : le planning ne permet ni de cocher ni d'éditer, un item
/// complété se signale par une coche + texte barré estompé.
private struct TTItemRow: View {
    let table: String
    let row: [String: Any]
    let done: Bool
    let accent: Color

    private var isEvent: Bool { table.contains("event") }
    private var slot: TimetableView.SlotInfo { TimetableView.slotParts(J.str(row, "slot")) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : (isEvent ? "calendar" : "checklist"))
                .font(.body)
                .foregroundStyle(done ? accent : .secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if !slot.label.isEmpty {
                    Text(slot.label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(J.str(row, "title").isEmpty ? "Sans titre" : J.str(row, "title"))
                    .font(.subheadline.weight(.medium))
                    .strikethrough(done)
                    .foregroundStyle(done ? .secondary : .primary)
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .themeCard()
        .opacity(done ? 0.6 : 1)
    }
}

// MARK: - Éditeur « ajouter au créneau »

private struct SlotEditorView: View {
    @ObservedObject var store: WorkspaceStore
    let day: Date
    let preset: (start: String, end: String)?
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var isEvent = false
    @State private var freq = "none" // none | daily | weekly | monthly
    @State private var slotKind = "allday" // allday | morning | afternoon | evening | time | range
    @State private var timeStart = Date()
    @State private var rangeStart = Date()
    @State private var rangeEnd = Date()
    @State private var daysSel: Set<Int> = []
    @State private var dom = 1
    @State private var busy = false
    @State private var error: String?

    private static let slotDaypartStart: [String: Int] = ["morning": 9 * 60, "afternoon": 14 * 60, "evening": 20 * 60, "allday": 12 * 60]

    var body: some View {
        NavigationStack {
            Form {
                Section("Détails") {
                    TextField("Titre", text: $title)
                    Picker("Type", selection: $isEvent) {
                        Text("Tâche").tag(false)
                        Text("Événement").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Récurrence") {
                    Picker("Fréquence", selection: $freq) {
                        Text("Une fois").tag("none")
                        Text("Tous les jours").tag("daily")
                        Text("Toutes les semaines").tag("weekly")
                        Text("Tous les mois").tag("monthly")
                    }
                    if freq == "weekly" {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach([("L", 1), ("M", 2), ("M", 3), ("J", 4), ("V", 5), ("S", 6), ("D", 0)], id: \.1) { label, wd in
                                    let sel = daysSel.contains(wd)
                                    Button(label) {
                                        if sel { if daysSel.count > 1 { daysSel.remove(wd) } }
                                        else { daysSel.insert(wd) }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 34, height: 30)
                                    .background(sel ? store.theme.accent.opacity(0.18) : Color(.secondarySystemFill))
                                    .foregroundStyle(sel ? store.theme.accent : .secondary)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    if freq == "monthly" {
                        Stepper("Jour du mois : \(dom)", value: $dom, in: 1...31)
                    }
                }
                Section("Créneau") {
                    Picker("Moment", selection: $slotKind) {
                        Text("Journée").tag("allday")
                        Text("Matin").tag("morning")
                        Text("Après-midi").tag("afternoon")
                        Text("Soir").tag("evening")
                        Text("Heure").tag("time")
                        Text("Créneau").tag("range")
                    }
                    .pickerStyle(.segmented)
                    if slotKind == "time" {
                        DatePicker("Heure", selection: $timeStart, displayedComponents: .hourAndMinute)
                    }
                    if slotKind == "range" {
                        DatePicker("Début", selection: $rangeStart, displayedComponents: .hourAndMinute)
                        DatePicker("Fin", selection: $rangeEnd, displayedComponents: .hourAndMinute)
                    }
                }
                if let error {
                    Section { Text(error).font(.caption).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Ajouter — \(TimetableView.dayKey(day))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") { Task { await save() } }.disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                let cal = Calendar.current
                let wd = cal.component(.weekday, from: day) - 1 // JS getDay : 0=dimanche
                daysSel = [wd]
                dom = cal.component(.day, from: day)
                if let preset {
                    slotKind = "range"
                    if let d = Self.hmDate(preset.start, on: day) { rangeStart = d }
                    if let d = Self.hmDate(preset.end, on: day) { rangeEnd = d }
                }
            }
        }
    }

    private static func hmDate(_ hm: String, on day: Date) -> Date? {
        let parts = hm.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: day)
        comps.hour = h; comps.minute = m
        return Calendar.current.date(from: comps)
    }

    private func hmString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let cal = Calendar.current
        let isRep = freq != "none"
        let table = isRep ? (isEvent ? "repeat_events" : "repeat_tasks") : (isEvent ? "events" : "tasks")

        var slotVal: String? = nil
        var startHM: String? = nil
        switch slotKind {
        case "time":
            startHM = hmString(timeStart); slotVal = startHM
        case "range":
            let s = hmString(rangeStart), e = hmString(rangeEnd)
            slotVal = "\(s)-\(e)"; startHM = s
        case "allday": slotVal = "allday"
        default: slotVal = slotKind // morning | afternoon | evening
        }
        let effStart = startHM ?? {
            if let mins = Self.slotDaypartStart[slotKind] {
                return String(format: "%02d:%02d", mins / 60, mins % 60)
            }
            return "12:00"
        }()
        let parts = effStart.split(separator: ":").compactMap { Int($0) }
        var comps = cal.dateComponents([.year, .month, .day], from: day)
        comps.hour = parts.count > 0 ? parts[0] : 12
        comps.minute = parts.count > 1 ? parts[1] : 0
        let remindDate = cal.date(from: comps) ?? day

        var fields: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "remind_date": ISO8601DateFormatter().string(from: remindDate),
            "slot": slotVal as Any,
        ]
        if ["morning", "afternoon", "allday"].contains(slotKind) { fields["daypart"] = slotKind }
        if isRep {
            fields["frequency"] = freq
            var rec: [String: Any] = ["freq": freq]
            if freq == "weekly" { rec["days"] = daysSel.sorted() }
            if freq == "monthly" { rec["dom"] = dom }
            if let startHM { rec["time"] = startHM }
            fields["additional_data"] = (try? JSONSerialization.data(withJSONObject: ["recurrence": rec])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
        do {
            try await store.createTask(table: table, fields: fields)
            onDone()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - QCM sheet

private struct QCMSheet: View {
    let question: String
    let propositions: [String]
    let accent: Color
    let onAnswer: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("ÉcoleDirecte demande une vérification.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(question)
                    .font(.headline)
                ForEach(propositions.indices, id: \.self) { i in
                    Button {
                        busy = true
                        onAnswer(i)
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(UnicodeScalar(65 + i)!))
                                .font(.caption.weight(.bold))
                                .frame(width: 26, height: 26)
                                .background(accent.opacity(0.2))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(propositions[i])
                                .font(.body)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color(.secondarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Vérification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Plus tard") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
