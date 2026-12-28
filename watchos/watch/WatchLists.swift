import SwiftUI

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
                if todayOnly, let d = J.rowDate(row, table), !Calendar.current.isDateInToday(d) { continue }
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

    private var items: [[String: Any]] {
        let key = mode == .new ? "newGrades" : "allGrades"
        return WatchPayloads.items(key, "grades")
    }

    var body: some View {
        List {
            ForEach(Array(items.enumerated()), id: \.offset) { _, g in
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
        .navigationTitle(mode == .new ? "Nouvelles notes" : "Toutes les notes")
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Aucune note", systemImage: "chart.bar",
                                       description: Text(mode == .new ? "Rien de nouveau pour le moment." : "Aucune note synchronisée."))
            }
        }
    }
}

// MARK: - Cours (aujourd'hui + annulés)

/// Cours ÉcoleDirecte — du jour ou annulés, selon `cancelledOnly`.
struct WatchCoursesView: View {
    var cancelledOnly = false

    private var cancelled: [[String: Any]] { WatchPayloads.items("cancelledCourses", "courses") }
    private var today: [[String: Any]] {
        WatchPayloads.load("todayCourses")?["courses"] as? [[String: Any]] ?? []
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
            } else {
                ForEach(Array(today.enumerated()), id: \.offset) { _, c in
                    courseRow(c, badge: "\(J.str(c, "start"))–\(J.str(c, "end"))")
                }
            }
        }
        .navigationTitle(cancelledOnly ? "Cours annulés" : "Cours du jour")
        .overlay {
            let empty = cancelledOnly ? cancelled.isEmpty : today.isEmpty
            if empty {
                ContentUnavailableView(cancelledOnly ? "Aucun cours annulé" : "Aucun cours",
                                       systemImage: "calendar",
                                       description: Text(cancelledOnly ? "Aucune annulation sur les trois prochains mois." : "Rien à afficher."))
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
    private var items: [[String: Any]] { WatchPayloads.items("homeworksOpen", "items") }

    var body: some View {
        List {
            ForEach(Array(items.enumerated()), id: \.offset) { _, h in
                VStack(alignment: .leading, spacing: 1) {
                    Text(J.str(h, "title")).font(.headline).lineLimit(2)
                    Text([J.str(h, "subject"), J.str(h, "date")].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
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
