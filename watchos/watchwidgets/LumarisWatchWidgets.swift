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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
    }
}
