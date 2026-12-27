import SwiftUI
import WidgetKit

extension TileContent {
    func dashboard(_ s: WidgetSnapshot) -> some View {
        let tasks = s.deadlines(s.tasks, on: now)
        let remaining = s.classes(on: now).filter { $0.end > now }
        let cardsKnown = s.cardsUpdated != nil
        let exams = s.nextExam(at: now)
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 4)
            if let c = remaining.first {
                Link(destination: WidgetDestination.planning.url) { courseRow(c, full: large) }
            } else if large, let next = s.upcoming(at: now) {
                Link(destination: cal.isDate(next.start, inSameDayAs: now.addingDays(1)) ? WidgetDestination.tomorrow.url : WidgetDestination.planning.url) {
                    PairLine(label: next.subject, detail: next.start.dayLabel(since: now) + " · " + next.start.clock, icon:"book.closed.fill")
                }
            } else if !large, let task = tasks.first {
                Link(destination: WidgetDestination.tasks.url) {
                    PairLine(label: task.title, detail: task.subject, icon: "checkmark.circle")
                }
            } else {
                Text((s.scheduleUntil ?? .distantPast) > now ? "Aucun autre cours aujourd’hui" : "Planning à synchroniser")
                    .font(.headline).lineLimit(1)
            }
            Spacer(minLength: 5)
            Divider()
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Link(destination: WidgetDestination.tasks.url) {
                    Stat(number: tasks.count, label: "À faire", icon: "checklist", tint: .lagune)
                }
                if cardsKnown {
                    Link(destination: WidgetDestination.review.url) {
                        Stat(number: s.cardsDue, label: "À revoir", icon: "rectangle.stack.fill", tint: .iris)
                    }
                }
                if (s.scheduleUntil ?? .distantPast) > now {
                    Link(destination: WidgetDestination.planning.url) {
                        Stat(number: remaining.count, label: "Cours restants", icon: "book.closed.fill", tint: .lagune)
                    }
                } else {
                    Link(destination: WidgetDestination.tasks.url) {
                        Stat(number: overdue(s).count, label: "En retard", icon: "clock", tint: .iris)
                    }
                }
            }
            if large {
                Spacer(minLength: 7)
                Divider()
                let priorities = tasks + overdue(s)
                Spacer(minLength: 5)
                HStack {
                    Text("Priorités").font(.subheadline.bold())
                    Spacer()
                    Link(destination: WidgetDestination.newTask.url) {
                        Label("Ajouter", systemImage: "plus.circle.fill").font(.caption.weight(.semibold))
                            .foregroundStyle(Color.lagune).widgetAccentable()
                    }
                }
                if priorities.isEmpty {
                    Spacer(minLength: 4)
                    Text("Aucune tâche à rattraper.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(priorities.prefix(crowded ? 2 : 3).indices), id: \.self) { i in
                    Spacer(minLength: 3)
                    let task = priorities[i]
                    Link(destination: WidgetDestination.tasks.url) {
                        PairLine(label: task.title, detail: (task.date ?? now) < start ? "En retard" : task.subject)
                    }
                }
                Spacer(minLength: 6)
                Divider()
                Spacer(minLength: 6)
                if let exams, let date = exams.date {
                    Link(destination: WidgetDestination.exams.url) {
                        PairLine(label: exams.subject.nonEmpty ?? exams.title, detail: date.dayLabel(since: now), icon: "graduationcap.fill", tint: .iris)
                    }
                } else {
                    Link(destination: WidgetDestination.tomorrow.url) {
                        PairLine(label: "Voir demain", detail: now.addingDays(1).shortDay, icon: "sunrise.fill", tint: .iris)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    func overdue(_ s: WidgetSnapshot) -> [WidgetSnapshot.Deadline] {
        (s.tasks ?? []).filter { ($0.date ?? .distantFuture) < start }
    }

    @ViewBuilder func deadlines(_ s: WidgetSnapshot) -> some View {
        let values = tile == .homework ? s.homework : (tile == .overdue ? overdue(s) : s.tasks)
        if let values, let first = values.first {
            if small {
                Spacer(minLength: 3)
                hero(String(values.count))
                Spacer(minLength: 2)
                focus(first.title, first.date?.dayLabel(since: now) ?? first.subject)
            } else {
                ForEach(Array(values.prefix(crowded ? 2 : 3).indices), id: \.self) { i in
                    Spacer(minLength: 3)
                    let value = values[i]
                    let late = (value.date ?? .distantFuture) < start
                    PairLine(label: value.title, detail: value.date?.dayLabel(since: now) ?? value.subject,
                             icon: late ? "clock.badge.exclamationmark" : "circle", tint: late ? .orange : .lagune)
                }
                if values.count < 3 { Spacer(minLength: 0) }
            }
        } else if values == nil || (tile == .overdue && s.tasks == nil) {
            refreshHint
        } else {
            hint("À jour", tile == .overdue ? "Aucun retard." : "Rien à terminer.", "checkmark.circle.fill")
        }
    }

    @ViewBuilder func cards(_ s: WidgetSnapshot) -> some View {
        if s.cardsUpdated == nil {
            refreshHint
        } else if s.cardsTotal == 0 {
            hint("Ta première carte", "Crée un jeu dans Matières.", "plus.rectangle.on.rectangle")
        } else {
            Spacer(minLength: 3)
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(.primary.opacity(0.10), lineWidth: 7)
                    Circle().trim(from: 0, to: min(1, CGFloat(s.cardsDue) / CGFloat(s.cardsTotal)))
                        .stroke(Color.lagune, style: .init(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90)).widgetAccentable()
                    Text("\(s.cardsDue)").font(.title2.bold()).minimumScaleFactor(0.6).lineLimit(1).padding(5)
                }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 68, maxHeight: 68).padding(4)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.circle.fill").font(.title2).foregroundStyle(Color.iris)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 3)
            Text(s.cardsDue == 0 ? "Tout est à jour" : "À revoir sur \(s.cardsTotal)")
                .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder func exam(_ s: WidgetSnapshot) -> some View {
        if let item = s.nextExam(at: now), let date = item.date {
            let days = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: date)).day ?? 0
            Spacer(minLength: 2)
            hero(days == 0 ? "Jour J" : "J−\(days)")
            Spacer(minLength: 2)
            focus(item.subject.nonEmpty ?? item.title, item.subject.isEmpty ? date.shortDay : item.title)
        } else {
            hint("Pas de contrôle", "Ajoute une date dans un chapitre.", "calendar.badge.plus")
        }
    }

    @ViewBuilder func results(_ s: WidgetSnapshot) -> some View {
        if tile == .newGrades {
            if let date = s.newMarksDate, cal.isDate(date, inSameDayAs: now), let mark = s.newMarks?.first {
                Spacer(minLength: 3)
                hero(mark.value)
                Spacer(minLength: 3)
                let others = (s.newMarks?.count ?? 1) - 1
                focus(mark.subject, others > 0 ? "+ \(others) " + (others == 1 ? "autre note" : "autres notes") : mark.title)
            } else if s.gradesUpdated == nil {
                refreshHint
            } else {
                hint("Rien de neuf", "Voir mes résultats", "checkmark.seal.fill")
            }
        } else if tile == .averages {
            let terms = [("trimestre1","T1"),("trimestre2","T2"),("trimestre3","T3"),("semestre1","S1"),("semestre2","S2"),("examen_blanc","Blanc"),("annee","Année")]
            let scores = terms.compactMap { key, label in s.averages?[key].map { (label,$0) } }
            if scores.isEmpty {
                refreshHint
            } else {
                HStack(alignment: .bottom, spacing: 9) {
                    ForEach(scores.indices,id:\.self) { i in
                        let (label, score) = scores[i]
                        VStack(spacing: 4) {
                            Text(score.french).font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                            GeometryReader { geo in
                                ZStack(alignment: .bottom) {
                                    Capsule().fill(.primary.opacity(0.07))
                                    Capsule().fill(label == "Année" ? Color.lagune : .iris)
                                        .frame(height: geo.size.height * min(score/20,1)).widgetAccentable()
                                }
                            }.frame(width: 19)
                            Text(label).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }.padding(.top, 8)
            }
        } else if s.average == nil && (s.marks ?? []).isEmpty {
            refreshHint
        } else {
            HStack(spacing: 12) {
                if let avg = s.average {
                    VStack(alignment: .leading, spacing: 2) {
                        hero(avg.french)
                        Text(s.averageLabel).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 100, alignment: .leading)
                }
                if let marks = s.marks, !marks.isEmpty {
                    if s.average != nil { Divider().padding(.vertical, 8) }
                    VStack(spacing: 0) {
                        ForEach(Array(marks.prefix(crowded ? 2 : 3).indices), id:\.self) { i in
                            Spacer(minLength: 1)
                            HStack {
                                Text(marks[i].subject).font(.caption).lineLimit(1)
                                Spacer(minLength: 1)
                                Text(marks[i].value).font(.caption.bold().monospacedDigit()).fixedSize()
                            }
                        }
                        Spacer(minLength: 1)
                    }
                }
            }.padding(.top, 6)
        }
    }

    var shortcuts: some View {
        let actions: [(WidgetDestination,String,String)] = [(.newTask,"plus","Ajouter"),(.review,"rectangle.stack.fill","Réviser"),
                                                             (.planning,"calendar","Planning"),(.assistant,"sparkles","Assistant")]
        return VStack(spacing: 5) {
            Masthead(title: "Lumaris", icon: tile.symbol)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach(actions.indices,id:\.self) { i in
                    let (route, symbol, label) = actions[i]
                    let tint: Color = i.isMultiple(of:2) ? .lagune : .iris
                    Link(destination: route.url) {
                        VStack(spacing: 6) {
                            Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(tint)
                                .widgetAccentable().frame(width: 43,height:43)
                                .background(tint.opacity(0.14),in: Circle())
                            Text(label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
                        }.frame(maxWidth: .infinity)
                    }.accessibilityLabel(i == 0 ? "Ajouter une tâche" : label)
                }
            }
            Spacer(minLength: 0)
        }.buttonStyle(.plain)
    }
}

extension Double {
    var french: String { formatted(.number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(1))) }
}
