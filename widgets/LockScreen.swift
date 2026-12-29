import SwiftUI
import WidgetKit

extension TileContent {
    private var shouldHideNextCourse: Bool {
        guard tile == .course, let snapshot = entry.snapshot,
              (snapshot.scheduleUntil ?? .distantPast) > now else { return false }
        return snapshot.upcomingWithinTwoHours(at: now) == nil
    }

    private var lockText: (title: String, detail: String) {
        guard let s = entry.snapshot else { return ("Lumaris","Ouvre l’app") }
        if (tile == .cards && s.cardsUpdated == nil) || (tile == .tasks && s.tasks == nil) ||
            (tile == .course && (s.scheduleUntil ?? .distantPast) <= now) {
            return ("Lumaris","À synchroniser")
        }
        switch tile {
        case .course:
            guard let c = s.upcoming(at: now) else { return ("Planning", "Aucun cours à venir") }
            let day = cal.isDate(c.start, inSameDayAs: now) ? "" : c.start.dayLabel(since: now)
            let when = c.start <= now ? "Fin " + c.end.clock : c.start.clock
            return (c.subject, [day,when,c.room].filter { !$0.isEmpty }.joined(separator:" · "))
        case .exam:
            guard let item = s.nextExam(at: now), let date = item.date else { return ("Contrôles","Aucun à venir") }
            return (item.subject.nonEmpty ?? item.title, date.dayLabel(since: now))
        case .tasks: return ("\(s.tasksRemaining) à faire",s.tasks?.first?.title ?? "À jour")
        default: return ("\(s.cardsDue) à revoir", "Sur \(s.cardsTotal) cartes")
        }
    }

    @ViewBuilder var accessory: some View {
        if shouldHideNextCourse {
            EmptyView()
        } else {
            let value = lockText
            switch family {
            case .accessoryInline:
                Label(value.title + " · " + value.detail, systemImage: tile.symbol)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName:tile.symbol).font(.caption).widgetAccentable()
                        if let s = entry.snapshot, tile != .cards || s.cardsUpdated != nil {
                            Text("\(tile == .cards ? s.cardsDue : s.tasksRemaining)").font(.headline.bold())
                        } else { Text("–") }
                    }
                }
                .accessibilityElement(children:.ignore).accessibilityLabel(value.title)
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Label(value.title,systemImage:tile.symbol).font(.headline).widgetAccentable()
                    Text(value.detail).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.75)
            }
        }
    }
}
