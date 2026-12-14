import WidgetKit
import SwiftUI

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: WidgetSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        // Re-read the App Group snapshot every 30 min; the app refreshes the
        // data itself whenever it runs.
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

// MARK: - Shared UI

private let accent = Color(red: 0.435, green: 0.831, blue: 0.949)  // #6fd4f2
private let violet = Color(red: 0.486, green: 0.302, blue: 1.0)    // #7c4dff

// Fond « liquid glass » des widgets : verre dépoli iOS 26, matériau frosté
// en dessous — fini le fond sombre uni moche.
private struct WidgetGlassBackground: View {
    var body: some View {
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: ContainerRelativeShape())
        } else {
            ContainerRelativeShape().fill(.regularMaterial)
        }
    }
}

// Ligne de fraîcheur (« Il y a X min ») — toujours en bas à droite du
// widget : le bas n'est plus jamais vide et le header reste épuré.
private struct FreshnessRow: View {
    let snap: WidgetSnapshot?
    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Text(freshnessText(snap)).font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct WidgetCard<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption2.weight(.bold)).foregroundStyle(accent)
                Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BigStat: View {
    let value: String
    let label: String
    var color: Color = accent

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Partage équitable de la largeur dans un HStack — fini les stats
        // qui se marchent dessus et coupent les mots au bord.
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ItemRow: View {
    let item: WidgetSnapshot.Item
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
            if !item.sub.isEmpty {
                Text(item.sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct EmptyHint: View {
    let text: String
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
    }
}

func freshnessText(_ snap: WidgetSnapshot?) -> String {
    guard let d = snap?.updatedAt, d > .distantPast else { return "Ouvrez Lumaris pour synchroniser" }
    let mins = Int(Date().timeIntervalSince(d) / 60)
    if mins < 1 { return "À l'instant" }
    if mins < 60 { return "Il y a \(mins) min" }
    return "Il y a \(mins / 60) h"
}

// MARK: - 1. Aujourd'hui (medium)

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Aujourd'hui")
        .description("Tâches du jour, prochain test et cartes dues en un coup d'œil.")
        .supportedFamilies([.systemMedium])
    }
}

struct TodayWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
                Text("AUJOURD'HUI").font(.caption2.weight(.bold)).foregroundStyle(accent)
                HStack(alignment: .top, spacing: 16) {
                    BigStat(value: "\(snap?.tasksDueToday ?? 0)", label: "tâches")
                    BigStat(value: "\(snap?.cardsDue ?? 0)", label: "cartes dues", color: violet)
                    if let avg = snap?.average {
                        BigStat(value: String(format: "%.1f", avg), label: "moyenne", color: .green)
                    }
                }
                Spacer(minLength: 0)
                if let next = snap?.nextTestTitle, !next.isEmpty {
                    Label("Test \(snap?.nextTestDays ?? 0 > 0 ? "J+\(snap!.nextTestDays)" : "aujourd'hui") : \(next)",
                          systemImage: "calendar.badge.clock")
                        .font(.caption2).foregroundStyle(.orange).lineLimit(1)
                }
                FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - 2. Tâches restantes

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TasksWidget", provider: SnapshotProvider()) { entry in
            TasksWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Tâches restantes")
        .description("Compteur et prochaines tâches à faire.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TasksWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Tâches", systemImage: "checklist").font(.caption2.weight(.semibold)).foregroundStyle(accent)
            BigStat(value: "\(snap?.tasksRemaining ?? 0)", label: "restantes")
            if family != .systemSmall {
                let maxRows = family == .systemLarge ? 7 : 3
                if let items = snap?.taskItems, !items.isEmpty {
                    ForEach(items.prefix(maxRows), id: \.title) { ItemRow(item: $0) }
                } else {
                    EmptyHint(text: "Aucune tâche en cours — bravo.")
                }
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - 3. Notes & moyenne

struct GradesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GradesWidget", provider: SnapshotProvider()) { entry in
            GradesWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Notes & moyenne")
        .description("Dernière note et moyenne générale ÉcoleDirecte.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct GradesWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Notes", systemImage: "chart.bar.fill").font(.caption2.weight(.semibold)).foregroundStyle(accent)
            HStack(alignment: .top, spacing: 16) {
                if let avg = snap?.average {
                    BigStat(value: String(format: "%.2f", avg), label: snap?.averageLabel.isEmpty == false ? snap!.averageLabel : "Moyenne", color: .green)
                } else {
                    BigStat(value: "—", label: "Moyenne")
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let v = snap?.lastGradeValue, !v.isEmpty {
                        Text(v).font(.title3.weight(.bold).monospacedDigit())
                        Text("\(snap?.lastGradeSubject ?? "") — \(snap?.lastGradeTitle ?? "")")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(snap?.lastGradeDate ?? "").font(.caption2).foregroundStyle(.tertiary)
                    } else {
                        EmptyHint(text: "Aucune note synchronisée")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Grand format : les notes récentes en détail.
            if family == .systemLarge {
                let recent = Array(WP.allGrades().prefix(6))
                if !recent.isEmpty {
                    ForEach(Array(recent.enumerated()), id: \.offset) { _, g in
                        HStack(spacing: 6) {
                            Text(WP.str(g, "subject")).font(.caption.weight(.medium)).lineLimit(1)
                            Text(WP.str(g, "title")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(WP.str(g, "value20")).font(.caption.weight(.bold).monospacedDigit()).fixedSize(horizontal: true, vertical: false)
                            Text(WP.str(g, "date")).font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - 4. Flashcards dues

struct FlashcardsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FlashcardsWidget", provider: SnapshotProvider()) { entry in
            FlashcardsWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Flashcards dues")
        .description("Cartes SM-2 à réviser aujourd'hui.")
        .supportedFamilies([.systemSmall])
    }
}

struct FlashcardsWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Flashcards", systemImage: "rectangle.on.rectangle.angled").font(.caption2.weight(.semibold)).foregroundStyle(violet)
            BigStat(value: "\(snap?.cardsDue ?? 0)", label: "à réviser", color: violet)
            Text("\(snap?.cardsTotal ?? 0) au total")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - 5. Devoirs ÉcoleDirecte

struct HomeworkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomeworkWidget", provider: SnapshotProvider()) { entry in
            HomeworkWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Devoirs à rendre")
        .description("Devoirs ÉcoleDirecte non faits et prochaine échéance.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HomeworkWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Devoirs", systemImage: "book.fill").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
            BigStat(value: "\(snap?.homeworkOpen ?? 0)", label: "à rendre", color: .orange)
            if family != .systemSmall {
                let maxRows = family == .systemLarge ? 8 : 4
                if let items = snap?.homeworkItems, !items.isEmpty {
                    ForEach(items.prefix(maxRows), id: \.title) { ItemRow(item: $0) }
                } else {
                    EmptyHint(text: "Aucun devoir en attente.")
                }
            } else if let first = snap?.homeworkItems.first {
                ItemRow(item: first)
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - 6. Prochain test

struct NextTestWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextTestWidget", provider: SnapshotProvider()) { entry in
            NextTestWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Prochain test")
        .description("Le chapitre dont le prochain contrôle arrive le plus tôt.")
        .supportedFamilies([.systemSmall])
    }
}

struct NextTestWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Prochain test", systemImage: "flag.checkered").font(.caption2.weight(.semibold)).foregroundStyle(.pink)
            if let title = snap?.nextTestTitle, !title.isEmpty {
                Text(title).font(.headline).lineLimit(3)
                Text(snap?.nextTestSubject ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                HStack {
                    Text(snap?.nextTestDate ?? "").font(.caption2).foregroundStyle(.tertiary)
                    Spacer()
                    if (snap?.nextTestDays ?? -1) >= 0 {
                        Text("J+\(snap!.nextTestDays)").font(.caption.weight(.bold)).foregroundStyle(.pink)
                    }
                }
            } else {
                EmptyHint(text: "Aucun test planifié")
                Spacer(minLength: 0)
            }
            FreshnessRow(snap: snap)
        }
        .padding(14)
    }
}

// MARK: - Payload helpers (JSON strings from ShortcutJSONStore)

/// Small readers for the Shortcut JSON payloads — same data the App Intents
/// use, so widgets can show schedule/grades/cancelled detail too.
enum WP {
    static func load(_ key: String) -> [String: Any]? {
        guard let raw = ShortcutJSONStore.load(key),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }
    static func str(_ d: [String: Any], _ k: String) -> String {
        if let s = d[k] as? String { return s }
        if let n = d[k] as? NSNumber { return n.stringValue }
        return ""
    }
    static func int(_ d: [String: Any], _ k: String) -> Int {
        (d[k] as? NSNumber)?.intValue ?? Int(str(d, k)) ?? 0
    }
    static func array(_ d: [String: Any]?, _ k: String) -> [[String: Any]] {
        (d?[k] as? [[String: Any]]) ?? []
    }
    static func todayCourses() -> [[String: Any]] { array(load("todayCourses"), "courses") }
    static func cancelledCourses() -> [[String: Any]] { array(load("cancelledCourses"), "courses") }
    static func newGrades() -> [[String: Any]] { array(load("newGrades"), "grades") }
    static func allGrades() -> [[String: Any]] { array(load("allGrades"), "grades") }
    static func averages() -> [String: Double] {
        guard let a = load("averages") else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in a {
            if let n = v as? NSNumber { out[k] = n.doubleValue }
        }
        return out
    }
    static func openTasks() -> [[String: Any]] { array(load("tasksOpen"), "tasks") }

    /// "HH:mm"/"HH:mm:ss" → minutes since midnight (nil if unparsable).
    static func minutes(_ s: String) -> Int? {
        let parts = s.prefix(5).split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    static func nowMinutes(_ date: Date = Date()) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// First course still ongoing or next to start today.
    static func nextCourse(_ courses: [[String: Any]], now: Int) -> (course: [String: Any], state: String, delta: Int)? {
        var best: ([String: Any], String, Int)?
        for c in courses {
            guard let s = minutes(str(c, "start")), let e = minutes(str(c, "end")) else { continue }
            if now >= s && now < e {
                return (c, "En cours", e - now)
            }
            if s > now {
                let d = s - now
                if best == nil || d < best!.2 { best = (c, "Prochain", d) }
            }
        }
        return best
    }
}

private func courseLine(_ c: [String: Any]) -> String {
    let subj = WP.str(c, "subject")
    let hours = "\(WP.str(c, "start"))–\(WP.str(c, "end"))"
    return "\(subj) \(hours)"
}

// MARK: - 7. Emploi du temps aujourd'hui

struct ScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScheduleWidget", provider: SnapshotProvider()) { entry in
            ScheduleWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Emploi du temps")
        .description("Les cours d'aujourd'hui, le cours en cours mis en avant.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct ScheduleWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) var family

    private var courses: [[String: Any]] { WP.todayCourses() }
    private var now: Int { WP.nowMinutes(entry.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Emploi du temps", systemImage: "calendar").font(.caption2.weight(.semibold)).foregroundStyle(accent)
            let featured = WP.nextCourse(courses, now: now)
            if let next = featured {
                HStack(spacing: 6) {
                    Circle().fill(next.state == "En cours" ? .green : accent).frame(width: 7, height: 7)
                    Text(next.state == "En cours" ? "EN COURS" : "PROCHAIN")
                        .font(.caption2.weight(.bold)).foregroundStyle(next.state == "En cours" ? .green : accent)
                    Text(courseLine(next.course)).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
            }
            // Le cours mis en avant n'est pas répété dans la liste en dessous.
            let featuredKey = featured.map {
                "\(WP.str($0.course, "start"))|\(WP.str($0.course, "subject"))|\(WP.str($0.course, "end"))"
            } ?? ""
            let list = courses.filter {
                "\(WP.str($0, "start"))|\(WP.str($0, "subject"))|\(WP.str($0, "end"))" != featuredKey
            }.prefix(family == .systemExtraLarge ? 12 : (family == .systemLarge ? 8 : 4))
            ForEach(Array(list.enumerated()), id: \.offset) { _, c in
                let s = WP.minutes(WP.str(c, "start")) ?? 0
                let ongoing = now >= s && now < (WP.minutes(WP.str(c, "end")) ?? 0)
                HStack(spacing: 6) {
                    Text(WP.str(c, "start")).font(.caption2.monospacedDigit()).foregroundStyle(ongoing ? .green : .secondary).frame(width: 38, alignment: .leading)
                    Text(WP.str(c, "subject")).font(.caption.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    let room = WP.str(c, "room")
                    if !room.isEmpty { Text(room).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).fixedSize(horizontal: true, vertical: false) }
                }
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(ongoing ? Color.green.opacity(0.15) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            if courses.isEmpty {
                EmptyHint(text: "Aucun cours aujourd'hui")
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 8. Prochain cours (small)

struct NextCourseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextCourseWidget", provider: SnapshotProvider()) { entry in
            NextCourseWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Prochain cours")
        .description("Le prochain cours d'aujourd'hui avec compte à rebours.")
        .supportedFamilies([.systemSmall])
    }
}

struct NextCourseWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        let courses = WP.todayCourses()
        let now = WP.nowMinutes(entry.date)
        VStack(alignment: .leading, spacing: 6) {
            Label("Prochain cours", systemImage: "clock").font(.caption2.weight(.semibold)).foregroundStyle(accent)
            if let next = WP.nextCourse(courses, now: now) {
                let mins = next.delta
                Text(next.state == "En cours" ? "En cours" : "Dans \(mins) min")
                    .font(.title3.weight(.bold)).foregroundStyle(next.state == "En cours" ? .green : accent)
                Text(WP.str(next.course, "subject")).font(.headline).lineLimit(2)
                Text("\(WP.str(next.course, "start"))–\(WP.str(next.course, "end"))")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(courses.isEmpty ? "Aucun cours" : "Journée terminée")
                    .font(.headline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 9. Cours annulés

struct CancelledWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CancelledWidget", provider: SnapshotProvider()) { entry in
            CancelledWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Cours annulés")
        .description("Les cours annulés des semaines A et B.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct CancelledWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) var family

    private var courses: [[String: Any]] { WP.cancelledCourses() }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Annulés", systemImage: "xmark.circle.fill").font(.caption2.weight(.semibold)).foregroundStyle(.red)
            BigStat(value: "\(courses.count)", label: "au total", color: .red)
            if family != .systemSmall {
                let maxRows = family == .systemLarge ? 6 : 3
                ForEach(Array(courses.prefix(maxRows).enumerated()), id: \.offset) { _, c in
                    HStack(spacing: 6) {
                        Text("\(WP.str(c, "week"))·\(WP.str(c, "day").capitalized)")
                            .font(.caption2.weight(.bold)).foregroundStyle(.secondary).frame(width: 74, alignment: .leading).lineLimit(1)
                        Text(WP.str(c, "subject")).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(WP.str(c, "start"))–\(WP.str(c, "end"))").font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: true, vertical: false)
                    }
                }
            } else if let first = courses.first {
                Text("\(WP.str(first, "day").capitalized) \(WP.str(first, "week")) : \(WP.str(first, "subject"))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 10. Nouvelles notes

struct NewGradesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NewGradesWidget", provider: SnapshotProvider()) { entry in
            NewGradesWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Nouvelles notes")
        .description("Les notes apparues depuis la dernière synchronisation.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct NewGradesWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) var family

    private var grades: [[String: Any]] { WP.newGrades() }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Nouvelles notes", systemImage: "star.fill").font(.caption2.weight(.semibold)).foregroundStyle(.yellow)
            BigStat(value: "\(grades.count)", label: "récentes", color: .yellow)
            if family != .systemSmall {
                let maxRows = family == .systemLarge ? 6 : 3
                ForEach(Array(grades.prefix(maxRows).enumerated()), id: \.offset) { _, g in
                    HStack(spacing: 6) {
                        Text(WP.str(g, "subject")).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(WP.str(g, "value20")).font(.caption.weight(.bold).monospacedDigit()).fixedSize(horizontal: true, vertical: false)
                    }
                }
            } else if let g = grades.first {
                Text("\(WP.str(g, "subject")) — \(WP.str(g, "value20"))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 11. Moyennes par période

struct AveragesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AveragesWidget", provider: SnapshotProvider()) { entry in
            AveragesWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Moyennes")
        .description("Moyennes par période : trimestres, examen blanc, année.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct AveragesWidgetView: View {
    let entry: SnapshotEntry
    private let order = ["trimestre1", "trimestre2", "trimestre3", "examen_blanc", "annee"]
    private let labels = ["trimestre1": "T1", "trimestre2": "T2", "trimestre3": "T3", "examen_blanc": "EB", "annee": "Année"]

    var body: some View {
        let avgs = WP.averages()
        VStack(alignment: .leading, spacing: 6) {
            Label("Moyennes", systemImage: "chart.bar.fill").font(.caption2.weight(.semibold)).foregroundStyle(.green)
            let shown = order.filter { (avgs[$0] ?? 0) > 0 }
            if shown.isEmpty {
                EmptyHint(text: "Aucune moyenne")
            } else {
                ForEach(shown, id: \.self) { k in
                    let v = avgs[k] ?? 0
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(labels[k] ?? k).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.2f", v)).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(.green)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.12)).frame(height: 5)
                                RoundedRectangle(cornerRadius: 3).fill(Color.green)
                                    .frame(width: geo.size.width * min(v / 20, 1), height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 12. Tâches en retard

struct OverdueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OverdueWidget", provider: SnapshotProvider()) { entry in
            OverdueWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Tâches en retard")
        .description("Les tâches dont l'échéance est dépassée.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct OverdueWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) var family

    /// Tasks whose remind_date is strictly before today.
    private var overdue: [[String: Any]] {
        let today = Calendar.current.startOfDay(for: entry.date)
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.timeZone = .current
        let todayStr = df.string(from: today)
        return WP.openTasks().filter { WP.str($0, "date") < todayStr }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("En retard", systemImage: "exclamationmark.triangle.fill").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
            BigStat(value: "\(overdue.count)", label: "à faire", color: .orange)
            if family != .systemSmall {
                let maxRows = family == .systemLarge ? 6 : 3
                ForEach(Array(overdue.prefix(maxRows).enumerated()), id: \.offset) { _, t in
                    HStack(spacing: 6) {
                        Text(WP.str(t, "date")).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 60, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                        Text(WP.str(t, "title")).font(.caption.weight(.medium)).lineLimit(1)
                    }
                }
            } else if let t = overdue.first {
                Text(WP.str(t, "title")).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: entry.snapshot)
        }
        .padding(14)
    }
}

// MARK: - 13. Tableau de bord (large / extraLarge)

struct DashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DashboardWidget", provider: SnapshotProvider()) { entry in
            DashboardWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetGlassBackground() }
        }
        .configurationDisplayName("Tableau de bord")
        .description("Vue d'ensemble : tâches, cours, notes, devoirs et prochain test.")
        .supportedFamilies([.systemLarge, .systemExtraLarge])
    }
}

struct DashboardWidgetView: View {
    let entry: SnapshotEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    private var courses: [[String: Any]] { WP.todayCourses() }
    private var newGrades: [[String: Any]] { WP.newGrades() }

    var body: some View {
        let now = WP.nowMinutes(entry.date)
        VStack(alignment: .leading, spacing: 10) {
            Label("Tableau de bord", systemImage: "square.grid.2x2.fill").font(.caption2.weight(.bold)).foregroundStyle(accent)
            HStack(alignment: .top, spacing: 18) {
                BigStat(value: "\(snap?.tasksDueToday ?? 0)", label: "tâches aujourd'hui")
                BigStat(value: "\(courses.count)", label: "cours aujourd'hui", color: .orange)
                BigStat(value: "\(newGrades.count)", label: "nouvelles notes", color: .yellow)
                BigStat(value: "\(snap?.cardsDue ?? 0)", label: "cartes dues", color: violet)
                if let avg = snap?.average {
                    BigStat(value: String(format: "%.1f", avg), label: "moyenne", color: .green)
                }
                // Extra-large seulement : les 5 stats remplissent déjà le large.
                if family == .systemExtraLarge {
                    BigStat(value: "\(snap?.homeworkOpen ?? 0)", label: "devoirs", color: .orange)
                }
            }
            if let next = WP.nextCourse(courses, now: now) {
                Label("\(next.state == "En cours" ? "En cours" : "Prochain") : \(WP.str(next.course, "subject")) \(WP.str(next.course, "start"))–\(WP.str(next.course, "end"))",
                      systemImage: "clock.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange).lineLimit(1)
            }
            if let t = snap?.nextTestTitle, !t.isEmpty {
                Label("Test J+\(snap?.nextTestDays ?? 0) : \(t)", systemImage: "flag.checkered")
                    .font(.caption2).foregroundStyle(.pink).lineLimit(1)
            }
            if let items = snap?.taskItems, !items.isEmpty {
                ForEach(items.prefix(4), id: \.title) { ItemRow(item: $0) }
            }
            Spacer(minLength: 0)
            FreshnessRow(snap: snap)
        }
        .padding(16)
    }
}

// MARK: - Bundle

@main
struct LumarisWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TasksWidget()
        GradesWidget()
        FlashcardsWidget()
        HomeworkWidget()
        NextTestWidget()
        ScheduleWidget()
        NextCourseWidget()
        CancelledWidget()
        NewGradesWidget()
        AveragesWidget()
        OverdueWidget()
        DashboardWidget()
        CourseLiveActivity()
    }
}
