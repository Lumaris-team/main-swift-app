import WidgetKit
import SwiftUI

// MARK: - Timeline

struct WatchEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry {
        WatchEntry(date: Date(), snapshot: WidgetSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        completion(WatchEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let entry = WatchEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

// MARK: - Shared UI

private let accent = Color(red: 0.435, green: 0.831, blue: 0.949)

// MARK: - 1. Aujourd'hui (tâches dues + prochain test + devoirs)

struct TodayWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWatchWidget", provider: WatchProvider()) { entry in
            TodayWatchView(entry: entry)
        }
        .configurationDisplayName("Aujourd'hui")
        .description("Tâches dues, prochain test et devoirs en un coup d'œil.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.home.url)
    }
}

struct TodayWatchView: View {
    let entry: WatchEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(min(snap?.tasksDueToday ?? 0, 10)), in: 0...10) {
                Image(systemName: "checklist").font(.caption2)
            } currentValueLabel: {
                Text("\(snap?.tasksDueToday ?? 0)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryCorner:
            Gauge(value: Double(min(snap?.tasksDueToday ?? 0, 10)), in: 0...10) {
                Label("Aujourd’hui", systemImage: "checklist")
            } currentValueLabel: {
                Text("\(snap?.tasksDueToday ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("AUJOURD'HUI", systemImage: "sun.max.fill")
                    .font(.caption2.weight(.bold)).foregroundStyle(accent)
                Text("\(snap?.tasksDueToday ?? 0) tâche\( (snap?.tasksDueToday ?? 0) > 1 ? "s" : "") · \(snap?.homeworkOpen ?? 0) devoir\( (snap?.homeworkOpen ?? 0) > 1 ? "s" : "")")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                if let t = snap?.nextTestTitle, !t.isEmpty {
                    Text("Test J+\(snap?.nextTestDays ?? 0) : \(t)")
                        .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        default: // inline
            Text("\(snap?.tasksDueToday ?? 0) tâches · \(snap?.homeworkOpen ?? 0) devoirs")
        }
    }
}

// MARK: - 2. Tâches restantes

struct TasksWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TasksWatchWidget", provider: WatchProvider()) { entry in
            TasksWatchView(entry: entry)
        }
        .configurationDisplayName("Tâches")
        .description("Compteur de tâches restantes et prochaines échéances.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.tasks.url)
    }
}

struct TasksWatchView: View {
    let entry: WatchEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(min(snap?.tasksRemaining ?? 0, 20)), in: 0...20) {
                Image(systemName: "checkmark.circle").font(.caption2)
            } currentValueLabel: {
                Text("\(snap?.tasksRemaining ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryCorner:
            Gauge(value: Double(min(snap?.tasksRemaining ?? 0, 20)), in: 0...20) {
                Label("Tâches", systemImage: "checklist")
            } currentValueLabel: {
                Text("\(snap?.tasksRemaining ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("TÂCHES", systemImage: "checklist").font(.caption2.weight(.bold)).foregroundStyle(accent)
                Text("\(snap?.tasksRemaining ?? 0) restante\( (snap?.tasksRemaining ?? 0) > 1 ? "s" : "")")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                ForEach((snap?.taskItems ?? []).prefix(2), id: \.title) { item in
                    Text(item.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        default:
            Text("\(snap?.tasksRemaining ?? 0) tâches restantes")
        }
    }
}

// MARK: - 3. Notes & moyenne

struct GradesWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GradesWatchWidget", provider: WatchProvider()) { entry in
            GradesWatchView(entry: entry)
        }
        .configurationDisplayName("Notes")
        .description("Dernière note et moyenne ÉcoleDirecte.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.grades.url)
    }
}

struct GradesWatchView: View {
    let entry: WatchEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: min((snap?.average ?? 0) / 20, 1), in: 0...1) {
                Image(systemName: "chart.bar.fill").font(.caption2)
            } currentValueLabel: {
                if let avg = snap?.average {
                    Text(String(format: "%.1f", avg))
                } else {
                    Text("—")
                }
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryCorner:
            Gauge(value: min((snap?.average ?? 0) / 20, 1), in: 0...1) {
                Label("Moyenne", systemImage: "chart.bar.fill")
            } currentValueLabel: {
                Text(snap?.average.map { String(format: "%.1f", $0) } ?? "—")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("NOTES", systemImage: "chart.bar.fill").font(.caption2.weight(.bold)).foregroundStyle(.green)
                if let v = snap?.lastGradeValue, !v.isEmpty {
                    Text("\(v) — \(snap?.lastGradeSubject ?? "")")
                        .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    Text("Aucune note").font(.caption2)
                }
                if let avg = snap?.average {
                    Text("Moyenne \(String(format: "%.2f", avg))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        default:
            if let v = snap?.lastGradeValue, !v.isEmpty {
                Text("\(v) · \(snap?.lastGradeSubject ?? "")")
            } else {
                Text("Aucune note")
            }
        }
    }
}

// MARK: - 4. Flashcards dues

struct FlashcardsWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FlashcardsWatchWidget", provider: WatchProvider()) { entry in
            FlashcardsWatchView(entry: entry)
        }
        .configurationDisplayName("Flashcards")
        .description("Cartes SM-2 à réviser aujourd'hui.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.review.url)
    }
}

struct FlashcardsWatchView: View {
    let entry: WatchEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(min(snap?.cardsDue ?? 0, 50)), in: 0...50) {
                Image(systemName: "rectangle.on.rectangle.angled").font(.caption2)
            } currentValueLabel: {
                Text("\(snap?.cardsDue ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryCorner:
            Gauge(value: Double(min(snap?.cardsDue ?? 0, 50)), in: 0...50) {
                Label("Révision", systemImage: "rectangle.on.rectangle.angled")
            } currentValueLabel: {
                Text("\(snap?.cardsDue ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("FLASHCARDS", systemImage: "rectangle.on.rectangle.angled")
                    .font(.caption2.weight(.bold)).foregroundStyle(.purple)
                Text("\(snap?.cardsDue ?? 0) à réviser")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                Text("\(snap?.cardsTotal ?? 0) cartes au total")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        default:
            Text("\(snap?.cardsDue ?? 0) cartes dues")
        }
    }
}

// MARK: - 5. Devoirs à rendre

struct HomeworkWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomeworkWatchWidget", provider: WatchProvider()) { entry in
            HomeworkWatchView(entry: entry)
        }
        .configurationDisplayName("Devoirs")
        .description("Devoirs ÉcoleDirecte non faits et prochaine échéance.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.homework.url)
    }
}

struct HomeworkWatchView: View {
    let entry: WatchEntry
    var snap: WidgetSnapshot? { entry.snapshot }
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(min(snap?.homeworkOpen ?? 0, 10)), in: 0...10) {
                Image(systemName: "book.fill").font(.caption2)
            } currentValueLabel: {
                Text("\(snap?.homeworkOpen ?? 0)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryCorner:
            Gauge(value: Double(min(snap?.homeworkOpen ?? 0, 10)), in: 0...10) {
                Label("Devoirs", systemImage: "book.fill")
            } currentValueLabel: {
                Text("\(snap?.homeworkOpen ?? 0)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("DEVOIRS", systemImage: "book.fill").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                Text("\(snap?.homeworkOpen ?? 0) à rendre")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                if let first = snap?.homeworkItems.first {
                    Text(first.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        default:
            Text("\(snap?.homeworkOpen ?? 0) devoirs à rendre")
        }
    }
}

// MARK: - 6. Cours du jour (payload todayCourses)

struct CoursesWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CoursesWatchWidget", provider: WatchProvider()) { entry in
            CoursesWatchView(entry: entry)
        }
        .configurationDisplayName("Cours du jour")
        .description("Les cours d'aujourd'hui et le prochain horaire.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.planning.url)
    }
}

struct CoursesWatchView: View {
    let entry: WatchEntry
    @Environment(\.widgetFamily) var family

    /// Courses from the todayCourses Shortcut payload.
    private var courses: [[String: Any]] {
        guard let raw = ShortcutJSONStore.load("todayCourses"),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["courses"] as? [[String: Any]] else { return [] }
        return arr
    }

    private func str(_ c: [String: Any], _ k: String) -> String {
        (c[k] as? String) ?? (c[k] as? NSNumber)?.stringValue ?? ""
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(min(courses.count, 8)), in: 0...8) {
                Image(systemName: "calendar").font(.caption2)
            } currentValueLabel: {
                Text("\(courses.count)")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryCorner:
            let count = courses.count
            Gauge(value: Double(min(count, 8)), in: 0...8) {
                Label("Cours", systemImage: "calendar")
            } currentValueLabel: {
                Text("\(count)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("COURS", systemImage: "calendar").font(.caption2.weight(.bold)).foregroundStyle(accent)
                Text("\(courses.count) cours aujourd'hui")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                if let c = courses.first {
                    Text("\(str(c, "start")) \(str(c, "subject"))")
                        .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        default:
            Text(courses.isEmpty ? "Aucun cours" : "\(courses.count) cours aujourd'hui")
        }
    }
}

// MARK: - 7. Prochain cours

struct NextCourseWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextCourseWatchWidget", provider: WatchProvider()) { entry in
            NextCourseWatchView(entry: entry)
        }
        .configurationDisplayName("Prochain cours")
        .description("Matière, salle et temps avant le prochain cours.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.planning.url)
    }
}

struct NextCourseWatchView: View {
    let entry: WatchEntry
    @Environment(\.widgetFamily) private var family

    private var course: WidgetSnapshot.Course? { entry.snapshot?.upcoming(at: entry.date) }

    var body: some View {
        switch family {
        case .accessoryCircular:
            if let course {
                Gauge(value: courseProgress(course), in: 0...1) {
                    Image(systemName: "calendar").font(.caption2)
                } currentValueLabel: {
                    Text(courseTimerTarget(course), style: .timer)
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Image(systemName: "calendar.badge.checkmark")
            }
        case .accessoryCorner:
            Gauge(value: course.map(courseProgress) ?? 0, in: 0...1) {
                Label("Prochain cours", systemImage: "calendar")
            } currentValueLabel: {
                if let course { Text(courseTimerTarget(course), style: .timer) } else { Text("—") }
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("PROCHAIN COURS", systemImage: "calendar")
                    .font(.caption2.weight(.bold)).foregroundStyle(accent)
                if let course {
                    Text(course.subject.isEmpty ? "Cours" : course.subject)
                        .font(.caption.weight(.semibold)).lineLimit(1)
                    HStack(spacing: 4) {
                        if entry.date >= course.start {
                            Text("En cours")
                            Text(course.end, style: .timer)
                        } else {
                            Text(course.start.formatted(date: .omitted, time: .shortened))
                        }
                        if !course.room.isEmpty { Text("· \(course.room)") }
                    }
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("Aucun cours à venir").font(.caption)
                }
            }
        default:
            if let course {
                if entry.date >= course.start {
                    Text("En cours · \(course.subject) ") + Text(course.end, style: .timer)
                } else {
                    Text("\(course.subject) · \(course.start.formatted(date: .omitted, time: .shortened))")
                }
            } else {
                Text("Aucun cours à venir")
            }
        }
    }

    private func courseProgress(_ course: WidgetSnapshot.Course) -> Double {
        guard entry.date >= course.start else {
            let leadTime = 45 * 60.0
            return min(1, max(0, 1 - course.start.timeIntervalSince(entry.date) / leadTime))
        }
        let duration = max(1, course.end.timeIntervalSince(course.start))
        return min(1, max(0, entry.date.timeIntervalSince(course.start) / duration))
    }

    private func courseTimerTarget(_ course: WidgetSnapshot.Course) -> Date {
        entry.date >= course.start ? course.end : course.start
    }
}

// MARK: - 8. Pomodoro

struct PomodoroWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PomodoroWatchWidget", provider: WatchProvider()) { entry in
            PomodoroWatchView(entry: entry)
        }
        .configurationDisplayName("Pomodoro")
        .description("Compte à rebours du minuteur de concentration de la montre.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
        .widgetURL(WidgetDestination.pomodoro.url)
    }
}

struct PomodoroWatchView: View {
    let entry: WatchEntry
    @Environment(\.widgetFamily) private var family

    private var snapshot: WidgetSnapshot? { entry.snapshot }
    private var active: Bool { snapshot?.pomodoroIsActive == true }
    private var title: String { snapshot?.pomodoroIsBreak == true ? "Pause" : "Concentration" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            if active, let end = snapshot?.pomodoroEnd {
                Gauge(value: pomodoroProgress, in: 0...1) {
                    Image(systemName: snapshot?.pomodoroIsBreak == true ? "cup.and.saucer.fill" : "timer")
                } currentValueLabel: {
                    Text(end, style: .timer)
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Image(systemName: "timer")
            }
        case .accessoryCorner:
            Gauge(value: pomodoroProgress, in: 0...1) {
                Label(title, systemImage: "timer")
            } currentValueLabel: {
                if active, let end = snapshot?.pomodoroEnd { Text(end, style: .timer) }
                else { Text("Focus") }
            }
            .gaugeStyle(.accessoryCircular)
            .accessoryWidgetBackground()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(title.uppercased(), systemImage: "timer")
                    .font(.caption2.weight(.bold)).foregroundStyle(.pink)
                if active, let end = snapshot?.pomodoroEnd {
                    Text(end, style: .timer).font(.title3.monospacedDigit().weight(.semibold))
                } else {
                    Text("Prêt pour une session ?").font(.caption.weight(.semibold)).lineLimit(1)
                    if let seconds = snapshot?.pomodoroRemaining, seconds > 0 {
                        Text("En pause · \(Int(ceil(seconds / 60))) min restantes")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        default:
            if active, let end = snapshot?.pomodoroEnd {
                Text("\(title) · \(end, style: .timer)")
            } else {
                Text("Pomodoro prêt")
            }
        }
    }

    private var pomodoroProgress: Double {
        guard active, let start = snapshot?.pomodoroStart, let end = snapshot?.pomodoroEnd else { return 0 }
        let duration = max(1, end.timeIntervalSince(start))
        return min(1, max(0, entry.date.timeIntervalSince(start) / duration))
    }
}

// MARK: - Bundle

@main
struct LumarisWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWatchWidget()
        TasksWatchWidget()
        GradesWatchWidget()
        FlashcardsWatchWidget()
        HomeworkWatchWidget()
        CoursesWatchWidget()
        NextCourseWatchWidget()
        PomodoroWatchWidget()
    }
}
