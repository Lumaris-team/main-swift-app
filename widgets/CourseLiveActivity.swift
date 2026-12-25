import ActivityKit
import WidgetKit
import SwiftUI

/// Live Activity « prochain cours » — écran verrouillé + Dynamic Island.
/// Démarrée par l'app (LiveActivityManager), jamais ajoutée à la main.
struct CourseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CourseActivityAttributes.self) { context in
            CourseLiveActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.4))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(WidgetDestination.planning.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.subject, systemImage: "book.fill")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.room.isEmpty {
                        Label(context.state.room, systemImage: "mappin")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.startDate, style: .time)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("–")
                            .font(.caption).foregroundStyle(.tertiary)
                        Text(context.state.endDate, style: .time)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(context.state.ongoing ? "EN COURS" : "À VENIR")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(context.state.ongoing ? .green : Color(red: 0.55, green: 0.92, blue: 1.0))
                    }
                }
            } compactLeading: {
                Image(systemName: "book.fill")
                    .foregroundStyle(Color(red: 0.55, green: 0.92, blue: 1.0))
            } compactTrailing: {
                if !context.state.room.isEmpty {
                    Text(context.state.room)
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                } else {
                    Text(context.state.startDate, style: .timer)
                        .font(.caption2.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
            } minimal: {
                Image(systemName: "book.fill")
                    .foregroundStyle(Color(red: 0.55, green: 0.92, blue: 1.0))
            }
            .widgetURL(WidgetDestination.planning.url)
        }
    }
}

/// Vue de la bannière écran verrouillé — la salle est la star.
private struct CourseLiveActivityView: View {
    let state: CourseActivityAttributes.ContentState

    private let accent = Color(red: 0.55, green: 0.92, blue: 1.0) // #8cecff

    var body: some View {
        HStack(spacing: 12) {
            // Pastille statut + icône
            ZStack {
                Circle()
                    .fill(state.ongoing ? Color.green.opacity(0.25) : accent.opacity(0.18))
                    .frame(width: 40, height: 40)
                Image(systemName: state.ongoing ? "person.fill.checkmark" : "clock.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(state.ongoing ? .green : accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(state.ongoing ? "EN COURS" : "PROCHAIN COURS")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(state.ongoing ? .green : accent)
                Text(state.subject)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    if !state.room.isEmpty {
                        Label(state.room, systemImage: "mappin.and.ellipse")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    if !state.teacher.isEmpty {
                        Text(state.teacher)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            // Compte à rebours / chrono — mis à jour par le système.
            VStack(alignment: .trailing, spacing: 2) {
                Text(timerInterval: min(Date(), state.startDate)...(state.ongoing ? state.endDate : state.startDate), countsDown: true)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                Text("\(state.startDate.formatted(date: .omitted, time: .shortened)) – \(state.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
