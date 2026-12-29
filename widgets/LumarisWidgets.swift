import WidgetKit
import SwiftUI

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    let tile: Tile
    private var sample: SnapshotEntry {
        let now = Date()
        // Show a full school morning even if the gallery is opened late.
        // The live countdown alone needs to track the system clock.
        let morning = Calendar.current.date(bySettingHour: 9, minute: 15, second: 0, of: now) ?? now
        return .example(now: tile == .course ? now : morning)
    }
    func placeholder(in context: Context) -> SnapshotEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? sample : .init(date: .now, snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        let dates = snapshot?.entryDates(from: now, includeNextCourseVisibilityChanges: tile == .course) ?? [now]
        // Schedule changes locally. A delayed system refresh must not keep
        // yesterday's timetable on screen or show a lesson after it ends.
        completion(Timeline(entries: dates.map { SnapshotEntry(date: $0, snapshot: snapshot) },
                            policy: .after(now.addingTimeInterval(3600))))
    }
}

protocol LumarisTile: Widget { var tile: Tile { get } }

extension LumarisTile {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: tile.rawValue, provider: SnapshotProvider(tile: tile)) { entry in
            WidgetHost(tile: tile, entry: entry)
        }
        .configurationDisplayName(tile.title)
        .description(tile.summary)
        .supportedFamilies(tile.families)
    }
}

struct WidgetHost: View {
    @Environment(\.widgetFamily) private var family
    let tile: Tile
    let entry: SnapshotEntry

    var body: some View {
        let appearance = entry.snapshot?.widgetAppearance ?? WidgetAppearance()
        TileContent(tile: tile, family: family, entry: entry)
            .widgetTypography(appearance)
            .containerBackground(for: .widget) { WidgetAppearanceSurface(appearance: appearance) }
            .widgetURL(tile.destination(entry).url)
            .privacySensitive(tile != .shortcuts)
    }
}

struct TodayWidget: LumarisTile { let tile = Tile.today }
struct CourseWidget: LumarisTile { let tile = Tile.course }
struct ScheduleWidget: LumarisTile { let tile = Tile.schedule }
struct TomorrowWidget: LumarisTile { let tile = Tile.tomorrow }
struct WeekWidget: LumarisTile { let tile = Tile.week }
struct DashboardWidget: LumarisTile { let tile = Tile.dashboard }
struct ShortcutsWidget: LumarisTile { let tile = Tile.shortcuts }
struct TasksWidget: LumarisTile { let tile = Tile.tasks }
struct HomeworkWidget: LumarisTile { let tile = Tile.homework }
struct ExamWidget: LumarisTile { let tile = Tile.exam }
struct CardsWidget: LumarisTile { let tile = Tile.cards }
struct GradesWidget: LumarisTile { let tile = Tile.grades }
struct AveragesWidget: LumarisTile { let tile = Tile.averages }
struct NewGradesWidget: LumarisTile { let tile = Tile.newGrades }
struct OverdueWidget: LumarisTile { let tile = Tile.overdue }
struct CancelledWidget: LumarisTile { let tile = Tile.cancelled }

@main
struct LumarisWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        CourseWidget()
        ScheduleWidget()
        TomorrowWidget()
        WeekWidget()
        DashboardWidget()
        ShortcutsWidget()
        TasksWidget()
        HomeworkWidget()
        ExamWidget()
        CardsWidget()
        GradesWidget()
        AveragesWidget()
        NewGradesWidget()
        OverdueWidget()
        CancelledWidget()
        LumaLaunchWidget()
        LumaLiveActivity()
        CourseLiveActivity()
        PomodoroLiveActivity()
    }
}
