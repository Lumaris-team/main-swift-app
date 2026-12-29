import SwiftUI
import WidgetKit

extension TileContent {
    func courseRow(_ c: WidgetSnapshot.Course, full: Bool = false) -> some View {
        let active = c.start <= now && now < c.end
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(c.start.clock).font(.caption.weight(.bold).monospacedDigit())
                if full { Text(c.end.clock).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: true, vertical: false)
            Capsule().fill(active ? Color.lagune : .iris.opacity(0.6))
                .frame(width: 3, height: full ? 29 : 18).widgetAccentable()
            Text(c.subject).font(.subheadline.weight(active ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if !c.room.isEmpty {
                Text(c.room).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.primary.opacity(0.07), in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder func nextCourse(_ s: WidgetSnapshot) -> some View {
        if let c = s.upcoming(at: now) {
            let active = c.start <= now
            let today = cal.isDate(c.start, inSameDayAs: now)
            Spacer(minLength: 3)
            focus(c.subject, [today ? "" : c.start.dayLabel(since: now), c.room].filter { !$0.isEmpty }.joined(separator: " · "))
            Spacer(minLength: 2)
            if today {
                HStack(spacing: 4) {
                    Image(systemName: active ? "timer" : "clock")
                    Text(timerInterval: now...(active ? c.end : c.start), countsDown: true)
                        .monospacedDigit().multilineTextAlignment(.leading)
                }
                .font(.headline).foregroundStyle(Color.lagune).widgetAccentable()
                .accessibilityLabel(active ? "Temps restant" : "Début dans")
                if active {
                    ProgressView(timerInterval: c.start...c.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear).tint(Color.lagune).padding(.top, 4)
                }
            }
            Text(c.start.clock + " – " + c.end.clock)
                .font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(.secondary).padding(.top, 3)
        } else if (s.scheduleUntil ?? .distantPast) <= now {
            refreshHint
        } else {
            hint("Aucun cours", "Rien de prévu dans le planning reçu.", "sun.horizon.fill")
        }
    }

    @ViewBuilder func schedule(_ s: WidgetSnapshot) -> some View {
        let today = s.classes(on: now)
        let remaining = today.filter { $0.end > now }
        let maxRows = large ? (crowded ? 4 : 6) : (crowded ? 2 : 3)
        if let first = remaining.first {
            let rows = Array(remaining.prefix(maxRows))
            ForEach(rows.indices, id: \.self) { i in
                Spacer(minLength: 2)
                courseRow(rows[i], full: large || rows.count == 1)
            }
            Spacer(minLength: 2)
            if large {
                let nextDay = now.addingDays(1)
                let next = s.classes(on: nextDay)
                let available = min(3, maxRows - remaining.count - 1)
                if available > 0, !next.isEmpty {
                    Divider()
                    Spacer(minLength: 3)
                    Text("Demain").font(.caption.bold()).foregroundStyle(Color.iris)
                    ForEach(Array(next.prefix(available).indices),id:\.self) { i in
                        Spacer(minLength: 3)
                        Link(destination: WidgetDestination.tomorrow.url) { courseRow(next[i]) }
                    }
                    Spacer(minLength: 3)
                }
                Divider()
                Spacer(minLength: 2)
                let end = today.map(\.end).max() ?? first.end
                HStack {
                    Label("Fin à " + end.clock, systemImage: "flag.checkered")
                    Spacer()
                    Text(remaining.count > maxRows ? "+ \(remaining.count-maxRows) cours" : "\(today.count) cours au total")
                }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
            } else if rows.count == 1 {
                Divider()
                Spacer(minLength: 3)
                if let next = s.classes(on: now.addingDays(1)).first {
                    Link(destination: WidgetDestination.tomorrow.url) {
                        PairLine(label: "Demain · " + next.subject, detail: next.start.clock, icon:"sunrise.fill", tint:.iris)
                    }
                } else {
                    PairLine(label: "Fin de journée", detail: first.end.clock, icon:"flag.checkered", tint:.iris)
                }
            } else if remaining.count > maxRows {
                Text("+ \(remaining.count-maxRows) cours · Fin à " + (today.last?.end.clock ?? ""))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } else if (s.scheduleUntil ?? .distantPast) <= now {
            refreshHint
        } else {
            hint(today.isEmpty ? "Pas de cours aujourd’hui" : "Journée terminée",
                 s.upcoming(at: now).map { "Reprise " + $0.start.dayLabel(since: now).lowercased() + " à " + $0.start.clock } ?? "Aucun autre cours prévu.", "sun.horizon.fill")
            if large, let next = s.upcoming(at: now) {
                let nextDay = s.classes(on: next.start)
                Divider()
                Text(next.start.shortDay.capitalized).font(.caption.bold()).padding(.top, 10)
                ForEach(Array(nextDay.prefix(3).indices),id:\.self) { i in
                    Spacer(minLength: 3)
                    courseRow(nextDay[i])
                }
            }
        }
    }

    @ViewBuilder func cancelled(_ s: WidgetSnapshot) -> some View {
        let list = (s.courses ?? []).filter { $0.cancelled && $0.end > now }.sorted { $0.start < $1.start }
        if !list.isEmpty {
            let limit = crowded ? 2 : 3
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(list.prefix(limit).enumerated()), id: \.offset) { _, course in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(course.subject)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(course.start.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                if list.count > limit {
                    Text("+ \(list.count - limit) autre\(list.count - limit == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 5)
        } else if (s.scheduleUntil ?? .distantPast) <= now {
            refreshHint
        } else {
            hint("Aucune annulation", "Voir le planning.", "checkmark.circle.fill")
        }
    }

    @ViewBuilder func tomorrow(_ s: WidgetSnapshot) -> some View {
        let day = now.addingDays(1)
        let courses = s.classes(on: day).sorted { $0.start < $1.start }
        if let first = courses.first, let last = courses.last {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 5) {
                    tomorrowTime("sunrise.fill", first.start.clock)
                    Spacer(minLength: small ? 4 : 12)
                    Image(systemName: "arrow.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: small ? 4 : 12)
                    tomorrowTime("sunset.fill", last.end.clock, trailing: true)
                }
                Spacer(minLength: small ? 1 : 4)
                PairLine(label: "\(courses.count) cours", detail: s.teachingDurationLabel(on: day),
                         icon: "book.closed.fill", tint: .iris)
            }
            .padding(.top, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Demain, début à \(first.start.clock), fin à \(last.end.clock), \(courses.count) cours, durée totale \(s.teachingDurationLabel(on: day))")
            .widgetURL(WidgetDestination.tomorrow.url)
        } else if (s.scheduleUntil ?? .distantPast) <= day {
            refreshHint
        } else {
            hint("Pas de cours", "Journée libre.", "sun.horizon.fill")
        }
    }

    private func tomorrowTime(_ symbol: String, _ value: String, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.lagune)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(value)
                .font(small ? .title3.bold().monospacedDigit() : .title2.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .accessibilityHidden(true)
    }

    func week(_ s: WidgetSnapshot) -> some View {
        let days = (0..<7).map { start.addingDays($0) }
        let counts = days.map { s.deadlines(s.tasks, on: $0).count }
        let exams = days.map { s.deadlines(s.exams, on: $0).count }
        let highest = CGFloat(max(1, counts.max() ?? 1))
        let total = counts.reduce(0,+)
        let tests = exams.reduce(0,+)
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        let label = days[i].formatted(.dateTime.locale(Locale(identifier:"fr_FR")).weekday(.abbreviated))
                        VStack(spacing: 2) {
                            if counts[i] > 0 { Text("\(counts[i])").font(.caption2.bold()) }
                            Capsule().fill(i == 0 ? Color.lagune : Color.iris.opacity(0.78))
                                .frame(width: 15, height: max(3, (geo.size.height - 37) * CGFloat(counts[i])/highest))
                                .widgetAccentable()
                            HStack(spacing: 2) {
                                Text(String(label.prefix(3))).font(.caption2.weight(i == 0 ? .bold : .medium))
                                if exams[i] > 0 { Image(systemName: "diamond.fill").font(.system(size: 6)).foregroundStyle(Color.iris) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(days[i].shortDay), \(counts[i]) tâches, \(exams[i]) contrôles")
                    }
                }.frame(maxHeight:.infinity,alignment:.bottom)
            }
            HStack {
                Text("\(total) " + (total == 1 ? "tâche" : "tâches"))
                Spacer()
                Label("\(tests) " + (tests == 1 ? "contrôle" : "contrôles"), systemImage: "diamond.fill")
            }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }.padding(.top, 2)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
