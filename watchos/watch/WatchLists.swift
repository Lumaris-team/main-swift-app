import SwiftUI
import WidgetKit
import UserNotifications

// MARK: - Tâches

/// Toutes les tâches ouvertes (ou seulement celles dues aujourd'hui).
/// Tap = marquer comme faite / annuler — le geste naturel sur montre.
struct WatchTasksView: View {
    @ObservedObject var store: WorkspaceStore
    let todayOnly: Bool

    private var tasks: [(table: String, row: [String: Any])] {
        var out: [(String, [String: Any])] = []
        for table in ["tasks", "repeat_tasks"] {
            for row in store.tables[table] ?? [] where !J.rowDone(row, table) {
                if todayOnly {
                    guard let d = J.rowDate(row, table), Calendar.current.isDateInToday(d) else { continue }
                }
                out.append((table, row))
            }
        }
        return out.sorted {
            let a = J.rowDate($0.1, $0.0), b = J.rowDate($1.1, $1.0)
            switch (a, b) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return J.str($0.1, "title") < J.str($1.1, "title")
            }
        }
    }

    var body: some View {
        List {
            ForEach(Array(tasks.enumerated()), id: \.offset) { _, item in
                Button {
                    Task { await store.toggleDone(table: item.table, taskId: J.int(item.row, "task_id")) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(J.str(item.row, "title")).lineLimit(2)
                        let sub = [store.subjectName(J.int(item.row, "subject_id")), J.fmtDate(J.rowDate(item.row, item.table)), J.fmtDuration(J.int(item.row, "duration"))]
                            .filter { !$0.isEmpty && $0 != "—" }.joined(separator: " · ")
                        if !sub.isEmpty {
                            Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .tint(.primary)
            }
        }
        .navigationTitle(todayOnly ? "Tâches du jour" : "Tâches")
        .overlay {
            if tasks.isEmpty {
                ContentUnavailableView("Rien à faire", systemImage: "checkmark.circle",
                                       description: Text(todayOnly ? "Aucune tâche due aujourd'hui." : "Aucune tâche restante."))
            }
        }
    }
}

// MARK: - Notes

enum WatchGradesMode { case new, all }

/// Notes ÉcoleDirecte — « nouvelles » (depuis la dernière sync) ou toutes.
struct WatchGradesView: View {
    let mode: WatchGradesMode
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"

    private var items: [[String: Any]] {
        _ = snapshotData
        let key = mode == .new ? "newGrades" : "allGrades"
        return WatchPayloads.items(key, "grades").sorted { left, right in
            let leftDate = notesSort == "addedAt" ? J.str(left, "dateSaisie") : J.str(left, "date")
            let rightDate = notesSort == "addedAt" ? J.str(right, "dateSaisie") : J.str(right, "date")
            return leftDate > rightDate
        }
    }

    var body: some View {
        List {
            ForEach(Array(items.enumerated()), id: \.offset) { _, g in
                NavigationLink {
                    WatchGradeDetailView(grade: g)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(J.str(g, "subject")).font(.headline).lineLimit(1)
                            Spacer()
                            Text(J.str(g, "value20")).font(.headline.monospacedDigit())
                        }
                        Text([J.str(g, "title"), J.str(g, "term"), J.str(g, "date")]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
        .navigationTitle(mode == .new ? "Nouvelles notes" : "Toutes les notes")
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Aucune note", systemImage: "chart.bar",
                                       description: Text(mode == .new ? "Rien de nouveau pour le moment." : "Aucune note synchronisée."))
            }
        }
    }
}

private struct WatchGradeDetailView: View {
    let grade: [String: Any]

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 3) {
                    Text(J.str(grade, "value20")).font(.largeTitle.bold().monospacedDigit())
                    Text(J.str(grade, "subject")).font(.headline)
                    if !J.str(grade, "title").isEmpty { Text(J.str(grade, "title")).font(.caption) }
                }
            }
            detail("Date", J.str(grade, "date"))
            detail("Période", J.str(grade, "term"))
            let raw = [J.str(grade, "note"), J.str(grade, "noteSur")].filter { !$0.isEmpty }.joined(separator: " / ")
            detail("Barème", raw)
            detail("Coefficient", J.str(grade, "coefficient"))
            detail("Moyenne de classe", J.str(grade, "moyenne"))
            detail("Commentaire", J.str(grade, "commentaire"))
        }
        .navigationTitle("Détail de la note")
    }

    @ViewBuilder
    private func detail(_ title: String, _ value: String) -> some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabeledContent(title, value: value)
                .font(.caption)
        }
    }
}

// MARK: - Cours (aujourd'hui + annulés)

/// Cours ÉcoleDirecte — du jour ou annulés, selon `cancelledOnly`.
struct WatchCoursesView: View {
    var cancelledOnly = false
    var upcomingOnly = false
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()

    private var cancelled: [[String: Any]] {
        _ = snapshotData
        return WatchPayloads.items("cancelledCourses", "courses")
    }
    private var today: [[String: Any]] {
        _ = snapshotData
        return WatchPayloads.load("todayCourses")?["courses"] as? [[String: Any]] ?? []
    }
    private var upcoming: [WidgetSnapshot.Course] {
        _ = snapshotData
        return (WidgetSnapshotStore.load()?.courses ?? [])
            .filter { !$0.cancelled && $0.end > .now }
            .sorted { $0.start < $1.start }
    }

    var body: some View {
        List {
            if cancelledOnly {
                ForEach(Array(cancelled.enumerated()), id: \.offset) { _, c in
                    let date = J.str(c, "date")
                    let time = [J.str(c, "start"), J.str(c, "end")].filter { !$0.isEmpty }.joined(separator: "–")
                    let legacy = [J.str(c, "week"), J.str(c, "day").capitalized].filter { !$0.isEmpty }.joined(separator: " · ")
                    courseRow(c, badge: [date.isEmpty ? legacy : date, time].filter { !$0.isEmpty }.joined(separator: " · "))
                }
            } else if upcomingOnly {
                ForEach(Array(upcoming.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(c.subject.isEmpty ? "Cours" : c.subject).font(.headline).lineLimit(1)
                            Spacer()
                            Text(c.start.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !c.room.isEmpty { Text(c.room).font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            } else {
                ForEach(Array(today.enumerated()), id: \.offset) { _, c in
                    courseRow(c, badge: "\(J.str(c, "start"))–\(J.str(c, "end"))")
                }
            }
        }
        .navigationTitle(cancelledOnly ? "Cours annulés" : upcomingOnly ? "Planning" : "Cours du jour")
        .overlay {
            let empty = cancelledOnly ? cancelled.isEmpty : upcomingOnly ? upcoming.isEmpty : today.isEmpty
            if empty {
                ContentUnavailableView(cancelledOnly ? "Aucun cours annulé" : upcomingOnly ? "Planning vide" : "Aucun cours",
                                       systemImage: "calendar",
                                       description: Text(cancelledOnly ? "Aucune annulation sur les trois prochains mois." : upcomingOnly ? "Aucun cours à venir dans les données synchronisées." : "Rien à afficher."))
            }
        }
    }

    private func courseRow(_ c: [String: Any], badge: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text(J.str(c, "subject")).font(.headline).lineLimit(1)
                Spacer()
                Text(badge).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            let extras = [J.str(c, "teacher"), J.str(c, "room")].filter { !$0.isEmpty }.joined(separator: " · ")
            if !extras.isEmpty {
                Text(extras).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: - Devoirs

/// Devoirs ÉcoleDirecte non faits.
struct WatchHomeworksView: View {
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"

    private var items: [[String: Any]] {
        _ = snapshotData
        return WatchPayloads.items("homeworksOpen", "items")
    }

    private var groups: [(String, [[String: Any]])] {
        let grouped = Dictionary(grouping: items) { item -> String in
            switch homeworkGrouping {
            case "subject": return J.str(item, "subject").isEmpty ? "Sans matière" : J.str(item, "subject")
            case "type": return J.str(item, "kind").isEmpty ? "Devoir" : J.str(item, "kind")
            default: return J.str(item, "date").prefix(10).isEmpty ? "Sans date" : String(J.str(item, "date").prefix(10))
            }
        }
        return grouped.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .compactMap { key in grouped[key].map { (key, $0) } }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { group in
                Section(group.0 == "Sans date" ? group.0 : homeworkGrouping == "day" ? watchDayLabel(group.0) : group.0) {
                    ForEach(Array(group.1.enumerated()), id: \.offset) { _, h in
                        NavigationLink {
                            WatchHomeworkDetailView(homework: h)
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(J.str(h, "title").isEmpty ? "Devoir" : J.str(h, "title"))
                                    .font(.headline).lineLimit(2)
                                Text([J.str(h, "subject"), J.str(h, "date")].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Devoirs à rendre")
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Rien à rendre", systemImage: "book.closed",
                                       description: Text("Aucun devoir en attente."))
            }
        }
    }
}

private func watchDayLabel(_ key: String) -> String {
    guard let date = ISO8601DateFormatter().date(from: key + "T12:00:00Z") else { return key }
    return date.formatted(date: .abbreviated, time: .omitted)
}

private struct WatchHomeworkDetailView: View {
    let homework: [String: Any]

    var body: some View {
        List {
            Section {
                Text(J.str(homework, "title").isEmpty ? "Devoir" : J.str(homework, "title"))
                    .font(.headline)
                Text([J.str(homework, "subject"), J.str(homework, "date")]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !J.str(homework, "kind").isEmpty {
                Section("Type") { Text(J.str(homework, "kind")).font(.caption) }
            }
            if !J.str(homework, "content").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section("Contenu") {
                    Text(J.str(homework, "content"))
                        .font(.body).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ContentUnavailableView("Aucun détail", systemImage: "text.alignleft",
                                       description: Text("L’enseignant n’a pas joint de contenu à ce devoir."))
            }
        }
        .navigationTitle("Devoir")
    }
}

struct WatchFlashcardsView: View {
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()
    private var snapshot: WidgetSnapshot? { try? JSONDecoder().decode(WidgetSnapshot.self, from: snapshotData) }

    var body: some View {
        List {
            Section {
                Label("\(snapshot?.cardsDue ?? 0) cartes à revoir", systemImage: "rectangle.on.rectangle.angled")
                    .font(.headline)
                LabeledContent("Dans Lumaris", value: "\(snapshot?.cardsTotal ?? 0) cartes")
            }
            Section {
                Text("La montre affiche le nombre de cartes dues. Ouvre Lumaris sur iPhone pour lancer une session de révision.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Révision")
    }
}

struct WatchTestsView: View {
    @AppStorage(WidgetSnapshotStore.dataKey, store: WidgetSnapshotStore.defaults) private var snapshotData = Data()
    private var test: [String: Any]? {
        _ = snapshotData
        return WatchPayloads.load("nextTest")
    }

    var body: some View {
        List {
            if let test, !J.str(test, "title").isEmpty {
                Section("Prochain contrôle") {
                    Text(J.str(test, "title")).font(.headline)
                    if !J.str(test, "subject").isEmpty { Text(J.str(test, "subject")).font(.caption) }
                    if !J.str(test, "date").isEmpty { LabeledContent("Date", value: J.str(test, "date")) }
                }
            } else {
                ContentUnavailableView("Aucun contrôle prévu", systemImage: "pencil.and.outline",
                                       description: Text("Les prochaines dates apparaîtront après la synchronisation."))
            }
        }
        .navigationTitle("Contrôles")
    }
}

/// Minuteur simple et autonome ; son état est partagé avec les complications de la montre.
struct WatchPomodoroView: View {
    @AppStorage("watch_focus_active", store: WidgetSnapshotStore.defaults) private var isActive = false
    @AppStorage("watch_focus_break", store: WidgetSnapshotStore.defaults) private var isBreak = false
    @AppStorage("watch_focus_has_session", store: WidgetSnapshotStore.defaults) private var hasSession = false
    @AppStorage("watch_focus_finished", store: WidgetSnapshotStore.defaults) private var isFinished = false
    @AppStorage("watch_focus_deadline", store: WidgetSnapshotStore.defaults) private var deadline = 0.0
    @AppStorage("watch_focus_remaining", store: WidgetSnapshotStore.defaults) private var remaining = 1_500.0

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = displayedSeconds(at: context.date)
                    VStack(spacing: 5) {
                        ZStack {
                            Circle().stroke(.white.opacity(0.12), lineWidth: 7)
                            Circle()
                                .trim(from: 0, to: progress(at: context.date))
                                .stroke(isBreak ? .green : .cyan, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 1) {
                                Image(systemName: isBreak ? "cup.and.saucer.fill" : "timer")
                                    .font(.caption).foregroundStyle(isBreak ? .green : .cyan)
                                Text(clock(seconds))
                                    .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                            }
                        }
                        .frame(width: 92, height: 92)
                        Text(isBreak ? "Pause" : "Concentration")
                            .font(.headline).lineLimit(1)
                        if !isActive && hasSession && seconds > 0 {
                            Text("En pause").font(.caption2).foregroundStyle(.secondary)
                        }
                        if isActive && seconds == 0 {
                            Text("Séance terminée").font(.caption2).foregroundStyle(.secondary)
                        }
                        if isFinished {
                            Text("Séance terminée").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: seconds) { _, value in
                        if value == 0 && isActive { finishTimer() }
                    }
                }

                Button {
                    toggleTimer()
                } label: {
                    Label(isActive ? "Pause" : hasSession ? "Reprendre" : "25 min", systemImage: isActive ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    if isActive || hasSession { stopTimer() }
                    else { begin(isBreak: true) }
                } label: {
                    Text(isActive || hasSession ? "Terminer" : "Pause 5 min")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 5)
        }
        .navigationTitle("Pomodoro")
        .onAppear {
            if isActive && deadline <= Date().timeIntervalSince1970 { finishTimer() }
            else { syncSnapshot() }
        }
    }

    private func displayedSeconds(at date: Date) -> Int {
        Int(max(0, ceil(isActive ? deadline - date.timeIntervalSince1970 : remaining)))
    }

    private func progress(at date: Date) -> Double {
        let total = isBreak ? 300.0 : 1_500.0
        return min(1, max(0, 1 - Double(displayedSeconds(at: date)) / total))
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func toggleTimer() {
        if isActive {
            cancelCompletionNotification()
            remaining = max(0, deadline - Date().timeIntervalSince1970)
            isActive = false
            deadline = 0
        } else if hasSession && remaining > 0 {
            deadline = Date().timeIntervalSince1970 + remaining
            isActive = true
            scheduleCompletionNotification()
        } else {
            begin(isBreak: false)
        }
        syncSnapshot()
    }

    private func begin(isBreak: Bool) {
        self.isBreak = isBreak
        isFinished = false
        remaining = isBreak ? 300 : 1_500
        deadline = Date().timeIntervalSince1970 + remaining
        hasSession = true
        isActive = true
        scheduleCompletionNotification()
        syncSnapshot()
    }

    private func stopTimer() {
        cancelCompletionNotification()
        isActive = false
        isBreak = false
        hasSession = false
        isFinished = false
        deadline = 0
        remaining = 1_500
        syncSnapshot()
    }

    private func finishTimer() {
        cancelCompletionNotification()
        isActive = false
        isFinished = true
        hasSession = false
        deadline = 0
        remaining = 0
        syncSnapshot()
    }

    private func scheduleCompletionNotification() {
        let content = UNMutableNotificationContent()
        content.title = isBreak ? "Pause terminée" : "Séance terminée"
        content.body = isBreak ? "Tu peux reprendre une session de concentration." : "Ta session de concentration est terminée."
        content.sound = .default
        let interval = max(1, deadline - Date().timeIntervalSince1970)
        let request = UNNotificationRequest(
            identifier: "lumaris.watch.pomodoro.finished",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        )
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
        center.add(request) { _ in }
    }

    private func cancelCompletionNotification() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["lumaris.watch.pomodoro.finished"])
    }

    private func syncSnapshot() {
        var snapshot = WidgetSnapshotStore.load() ?? WidgetSnapshot()
        snapshot.pomodoroIsActive = isActive
        snapshot.pomodoroIsBreak = isBreak
        snapshot.pomodoroStart = isActive ? Date(timeIntervalSince1970: deadline - remaining) : nil
        snapshot.pomodoroEnd = isActive ? Date(timeIntervalSince1970: deadline) : nil
        snapshot.pomodoroRemaining = isActive ? max(0, deadline - Date().timeIntervalSince1970) : remaining
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
