import SwiftUI
import WidgetKit

extension Color {
    static let lagune = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.55, green: 0.92, blue: 1, alpha: 1)
            : UIColor(red: 0.02, green: 0.35, blue: 0.64, alpha: 1)
    })
    static let iris = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.76, green: 0.7, blue: 1, alpha: 1)
            : UIColor(red: 0.36, green: 0.24, blue: 0.74, alpha: 1)
    })
}

struct AuroraBackground: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let night = scheme == .dark
        ZStack {
            LinearGradient(colors: night
                ? [Color(red: 0.045, green: 0.065, blue: 0.15), Color(red: 0.09, green: 0.14, blue: 0.26)]
                : [Color.white, Color(red: 0.92, green: 0.95, blue: 1)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.indigo.opacity(night ? 0.43 : 0.16), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 165)
            RadialGradient(colors: [Color.cyan.opacity(night ? 0.21 : 0.15), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 145)
            GeometryReader { proxy in
                ForEach(0..<3) { index in
                    Ellipse().stroke(.linearGradient(colors: [.clear, .iris.opacity(0.26), .lagune.opacity(0.18), .clear],
                                                     startPoint: .leading, endPoint: .trailing), lineWidth: 0.8)
                        .frame(width: 176, height: CGFloat(87 + index * 14))
                        .rotationEffect(.degrees(-34))
                        .position(x: proxy.size.width - 6, y: 1)
                }
            }
        }
        .clipped()
    }
}

struct Masthead: View {
    let title: String
    let icon: String
    var detail = ""
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(Color.lagune).widgetAccentable()
                .accessibilityHidden(true)
            Text(title).lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 2)
            if !detail.isEmpty {
                Text(detail).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            Image("LumarisMark").renderingMode(.template).resizable().scaledToFit()
                .frame(width: 17, height: 17).foregroundStyle(Color.iris).widgetAccentable().accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
    }
}

struct PairLine: View {
    let label: String
    let detail: String
    var icon: String = "circle"
    var tint = Color.lagune
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.caption.weight(.semibold))
                .frame(width: 15).foregroundStyle(tint).widgetAccentable().accessibilityHidden(true)
            Text(label).font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 3)
            Text(detail).font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Stat: View {
    let number: Int
    let label: String
    let icon: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.subheadline).foregroundStyle(tint).widgetAccentable()
                Text(number.formatted()).font(.title2.bold().monospacedDigit())
            }
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TileContent: View {
    let tile: Tile
    let family: WidgetFamily
    let entry: SnapshotEntry
    @Environment(\.dynamicTypeSize) var textSize
    var now: Date { entry.date }
    var small: Bool { family == .systemSmall }
    var large: Bool { family == .systemLarge }
    var crowded: Bool { textSize >= .xxLarge }
    var cal: Calendar { .current }
    var start: Date { cal.startOfDay(for: now) }

    var body: some View {
        Group {
            if family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular {
                accessory
            } else if tile == .shortcuts {
                shortcuts
            } else if let s = entry.snapshot {
                VStack(alignment: .leading, spacing: 0) {
                    Masthead(title: heading(s), icon: tile.symbol, detail: subtitle(s))
                    content(s)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Masthead(title: tile.title, icon: tile.symbol)
                    hint("Ouvre Lumaris", "Connecte-toi pour afficher tes données.", "person.crop.circle")
                }
            }
        }
        .buttonStyle(.plain)
        .fontDesign(.rounded)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    func heading(_ s: WidgetSnapshot) -> String {
        switch tile {
        case .course: return (s.upcoming(at: now)?.start ?? .distantFuture) <= now ? "En cours" : "À venir"
        case .exam: return "Contrôle"
        case .newGrades: return "Notes"
        case .cancelled: return "Annulations"
        case .dashboard: return "Ma journée"
        default: return tile.title
        }
    }

    func subtitle(_ s: WidgetSnapshot) -> String {
        let sync: Date?
        switch tile {
        case .schedule, .course, .cancelled, .tomorrow: sync = s.scheduleUpdated
        case .grades, .averages, .newGrades: sync = s.gradesUpdated
        case .cards: sync = s.cardsUpdated
        case .homework: sync = s.homeworkUpdated
        default: sync = s.updatedAt
        }
        if let sync, now.timeIntervalSince(sync) > 86400 { return small ? "↻" : "À actualiser" }
        if small { return "" }
        switch tile {
        case .today, .dashboard, .schedule: return now.shortDay
        case .week: return "7 jours"
        case .tomorrow: return now.addingDays(1).shortDay
        case .tasks: return "\(s.tasks?.count ?? s.tasksRemaining) à faire"
        case .homework: return "ÉcoleDirecte"
        default: return ""
        }
    }

    @ViewBuilder func content(_ s: WidgetSnapshot) -> some View {
        switch tile {
        case .course: nextCourse(s)
        case .schedule: schedule(s)
        case .tomorrow: tomorrow(s)
        case .today, .dashboard: dashboard(s)
        case .week: week(s)
        case .tasks, .homework, .overdue: deadlines(s)
        case .cards: cards(s)
        case .exam: exam(s)
        case .cancelled: cancelled(s)
        case .newGrades, .grades, .averages: results(s)
        case .shortcuts: shortcuts
        }
    }

    func hint(_ title: String, _ detail: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Spacer(minLength: 3)
            if !small || !crowded {
                Image(systemName: symbol).font(.title2).foregroundStyle(Color.lagune)
                    .widgetAccentable().accessibilityHidden(true)
            }
            Text(title).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(large ? 3 : 2).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
    }

    var refreshHint: some View { hint("À synchroniser", "Ouvre Lumaris pour actualiser.", "arrow.triangle.2.circlepath") }

    func hero(_ value: String) -> some View {
        Text(value).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(Color.lagune).widgetAccentable()
    }

    func focus(_ text: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            if !sub.isEmpty {
                Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
