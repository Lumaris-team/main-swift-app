import SwiftUI

/// Données ÉcoleDirecte conservées en cache local, consultables même si le
/// service est momentanément indisponible.
struct WidgetDetail: View {
    @ObservedObject var store: WorkspaceStore
    @ObservedObject private var edSession = EDSessionKeeper.shared
    let destination: WidgetDestination
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot = WidgetSnapshotStore.load()
    @State private var detailSheet: DetailSheet?
    @State private var refreshAfterDeck = false
    @State private var homeworkDay = "all"
    @AppStorage("lumaris.notes.layout") private var notesLayout = "list"
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"

    private struct Deck: Identifiable {
        let chapter: [String: Any]
        let due: Int
        var id: Int { J.int(chapter, "lesson_id") }
    }

    private enum DetailSheet: Identifiable {
        case deck(Deck)
        case mark(WidgetSnapshot.Mark)
        case homework(WidgetSnapshot.Deadline)

        var id: String {
            switch self {
            case .deck(let item): "deck-\(item.id)"
            case .mark(let item): "mark-\(item.id)"
            case .homework(let item): "homework-\(item.id)"
            }
        }
    }

    private struct DayOption: Identifiable {
        let key: String
        let title: String
        let count: Int
        var id: String { key }
    }

    private struct HomeworkGroup: Identifiable {
        let id: String
        let title: String
        let items: [WidgetSnapshot.Deadline]
    }

    private struct MarkGroup: Identifiable {
        let subject: String
        let items: [WidgetSnapshot.Mark]
        var id: String { subject }
    }

    private var decks: [Deck] {
        let today = J.todayKey()
        return store.chapters.compactMap { chapter -> Deck? in
            let cards = ChapterDetailView.flashcards(of: chapter).filter { !J.str($0, "front").isEmpty }
            guard !cards.isEmpty else { return nil }
            let count = cards.filter { J.str($0, "due") <= today }.count
            return Deck(chapter: chapter, due: count)
        }.sorted { $0.due > $1.due }
    }

    private var title: String {
        switch destination {
        case .grades: "Notes"
        case .review: "Révisions"
        case .homework: "Devoirs"
        default: "Contrôles à venir"
        }
    }

    private var sortedMarks: [WidgetSnapshot.Mark] {
        WidgetSnapshot.sortedMarks(snapshot?.marks ?? [], byEntryDate: notesSort == "addedAt")
    }

    private var markGroups: [MarkGroup] {
        let grouped = Dictionary(grouping: sortedMarks) { mark in
            let subject = mark.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            return subject.isEmpty ? "Sans matière" : subject
        }
        return grouped.keys.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }.compactMap { subject in
            guard let items = grouped[subject] else { return nil }
            return MarkGroup(subject: subject, items: items)
        }
    }

    private var homeworkItems: [WidgetSnapshot.Deadline] {
        (snapshot?.homework ?? []).sorted { left, right in
            switch (left.date, right.date) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
            }
        }
    }

    private var homeworkDayOptions: [DayOption] {
        let grouped = Dictionary(grouping: homeworkItems) { item in
            item.date.map(dayKey) ?? "none"
        }
        let dated = grouped.keys.compactMap { key -> (String, Date, Int)? in
            guard key != "none", let date = grouped[key]?.first?.date else { return nil }
            return (key, date, grouped[key]?.count ?? 0)
        }.sorted { $0.1 < $1.1 }.map { key, date, count in
            DayOption(key: key, title: dayTitle(date), count: count)
        }
        let noDateCount = grouped["none"]?.count ?? 0
        return [DayOption(key: "all", title: "Tous", count: homeworkItems.count)]
            + dated
            + (noDateCount > 0 ? [DayOption(key: "none", title: "Sans date", count: noDateCount)] : [])
    }

    private var visibleHomework: [WidgetSnapshot.Deadline] {
        guard homeworkDay != "all" else { return homeworkItems }
        return homeworkItems.filter { item in
            guard let date = item.date else { return homeworkDay == "none" }
            return dayKey(date) == homeworkDay
        }
    }

    private func homeworkGroups(_ items: [WidgetSnapshot.Deadline]) -> [HomeworkGroup] {
        let keyAndTitle: (WidgetSnapshot.Deadline) -> (String, String)
        switch homeworkGrouping {
        case "subject":
            keyAndTitle = { item in
                let value = item.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = value.isEmpty ? "Sans matière" : value
                return ("subject-\(title)", title)
            }
        case "type":
            keyAndTitle = { item in
                let value = item.kind?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = value.isEmpty ? "Devoir" : value
                return ("type-\(title)", title)
            }
        default:
            keyAndTitle = { item in
                guard let date = item.date else { return ("day-none", "Sans date") }
                return ("day-\(dayKey(date))", dayTitle(date))
            }
        }

        let grouped = Dictionary(grouping: items, by: { keyAndTitle($0).0 })
        return grouped.keys.compactMap { key in
            guard let rows = grouped[key], let first = rows.first else { return nil }
            return HomeworkGroup(id: key, title: keyAndTitle(first).1, items: rows)
        }.sorted { left, right in
            if homeworkGrouping == "day" {
                let l = left.items.first?.date ?? .distantFuture
                let r = right.items.first?.date ?? .distantFuture
                return l < r
            }
            return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if (destination == .grades || destination == .homework),
                   let error = edSession.lastError {
                    Section {
                        EDLoginErrorNotice(message: error)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                            .listRowBackground(Color.clear)
                    }
                }
                switch destination {
                case .grades:
                    if let average = snapshot?.average {
                        Section(snapshot?.averageLabel ?? "Moyenne") {
                            Text(average, format: .number.precision(.fractionLength(2)))
                                .font(.largeTitle.bold())
                                .foregroundStyle(store.theme.accent)
                                .listRowBackground(Color.clear)
                        }
                    }
                    if !sortedMarks.isEmpty {
                        Section {
                            HStack(spacing: 10) {
                                Label("Affichage", systemImage: "rectangle.grid.1x2")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                HStack(spacing: 6) {
                                    glassChoice("Liste", selected: notesLayout == "list") { notesLayout = "list" }
                                    glassChoice("Tableau", selected: notesLayout == "table") { notesLayout = "table" }
                                }
                            }
                            .listRowBackground(Color.clear)

                            if notesLayout == "table" {
                                notesTable()
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            } else {
                                notesSortControls
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                ForEach(sortedMarks) { mark in
                                    noteRow(mark)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                }
                            }
                        } header: {
                            Text("Derniers résultats")
                        }
                    } else {
                        empty("Aucune note disponible")
                    }

                case .review:
                    let lists = decks
                    if lists.isEmpty { empty("Crée des flashcards dans tes chapitres.") }
                    ForEach(lists) { item in
                        Button {
                            refreshAfterDeck = true
                            detailSheet = .deck(item)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(J.str(item.chapter, "lesson_name")).font(.headline)
                                    Text(store.subjectName(J.int(item.chapter, "subject_id")))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(item.due == 0 ? "Réviser" : "\(item.due) à revoir")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(store.theme.accent)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                case .homework:
                    if homeworkItems.isEmpty {
                        empty("Aucun devoir disponible")
                    } else {
                        Section {
                            homeworkControls
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                        ForEach(homeworkGroups(visibleHomework)) { group in
                            Section {
                                ForEach(group.items) { homework in
                                    homeworkRow(homework)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                }
                            } header: {
                                SectionChip(title: group.title, count: group.items.count,
                                            accent: store.theme.accent)
                                .padding(.vertical, 3)
                            }
                        }
                        if visibleHomework.isEmpty {
                            empty("Aucun devoir pour ce jour")
                        }
                    }

                default:
                    let rows = (snapshot?.exams ?? []).filter {
                        ($0.date ?? .distantPast) >= Calendar.current.startOfDay(for: Date())
                    }
                    if rows.isEmpty { empty("Aucune échéance disponible") }
                    ForEach(rows) { item in
                        Button { detailSheet = .homework(item) } label: {
                            deadlineRow(item, showContent: false)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
            }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
            .scrollContentBackground(.hidden)
            .background { store.theme.backgroundView() }
            .refreshable {
                await store.loadAll()
                await WidgetSync.refresh(store: store, force: true)
                reloadSnapshot()
            }
            .onReceive(NotificationCenter.default.publisher(for: .widgetSnapshotUpdated)) { _ in
                reloadSnapshot()
            }
            .sheet(item: $detailSheet, onDismiss: {
                guard refreshAfterDeck else { return }
                refreshAfterDeck = false
                Task { await WidgetSync.refresh(store: store, force: true) }
            }) { sheet in
                switch sheet {
                case .deck(let item):
                    FlashcardReviewSheet(store: store, chapter: item.chapter)
                case .mark(let mark):
                    MarkDetailSheet(mark: mark, accent: store.theme.accent)
                case .homework(let item):
                    HomeworkDetailSheet(item: item, accent: store.theme.accent)
                }
            }
        }
        .frostedSheet()
    }

    private var homeworkControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Regrouper par")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    glassChoice("Jour", selected: homeworkGrouping == "day") { homeworkGrouping = "day" }
                    glassChoice("Matière", selected: homeworkGrouping == "subject") { homeworkGrouping = "subject" }
                    glassChoice("Type", selected: homeworkGrouping == "type") { homeworkGrouping = "type" }
                }
            }
            FlowLayout(spacing: 8) {
                ForEach(homeworkDayOptions) { option in
                    Button { homeworkDay = option.key } label: {
                        HStack(spacing: 6) {
                            Text(option.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text("\(option.count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(store.theme.accent.opacity(0.16), in: Capsule())
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(homeworkDay == option.key ? store.theme.accent.opacity(0.11) : Color.clear,
                                    in: Capsule())
                        .liquidGlass()
                        .overlay {
                            Capsule().strokeBorder(homeworkDay == option.key
                                ? store.theme.accent.opacity(0.48) : AppTheme.uiLine, lineWidth: 1)
                        }
                        .foregroundStyle(homeworkDay == option.key ? store.theme.accent : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
    }

    private func glassChoice(_ title: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(selected ? store.theme.accent.opacity(0.12) : Color.clear, in: Capsule())
                .liquidGlass()
                .overlay {
                    Capsule().strokeBorder(selected ? store.theme.accent.opacity(0.42) : AppTheme.uiLine,
                                           lineWidth: 1)
                }
                .foregroundStyle(selected ? store.theme.accent : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var notesSortControls: some View {
        HStack(spacing: 10) {
            Label("Trier par", systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Picker("Trier les notes", selection: $notesSort) {
                Text("Date de la note").tag("noteDate")
                Text("Date d’ajout").tag("addedAt")
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(store.theme.accent)
        }
        .padding(.vertical, 3)
    }

    private func noteRow(_ mark: WidgetSnapshot.Mark) -> some View {
        Button { detailSheet = .mark(mark) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "text.book.closed.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(store.theme.accent)
                    .frame(width: 38, height: 38)
                    .background(store.theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(mark.subject.isEmpty ? "Sans matière" : mark.subject)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(mark.title.isEmpty ? "Évaluation" : mark.title)
                        .font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                    HStack(spacing: 7) {
                        if let date = parsedDate(mark.date) {
                            Text(date, format: .dateTime.day().month(.abbreviated).year())
                        }
                        if let term = mark.term, !term.isEmpty { Text("· \(term)") }
                        if mark.isNonSignificant == true { Text("· Non comptée") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(mark.value.isEmpty ? "—" : mark.value)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(store.theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(store.theme.accent.opacity(0.11), in: Capsule())
            }
            .contentShape(Rectangle())
            .themeCard(padding: 12)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
        .accessibilityHint("Ouvre le détail de cette note")
    }

    @ViewBuilder private func notesTable() -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(markGroups) { group in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.subject)
                            .font(.headline.weight(.semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Text(group.items.count == 1 ? "1 note" : "\(group.items.count) notes")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 3)

                    ForEach(group.items) { mark in
                        Button { detailSheet = .mark(mark) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(mark.title.isEmpty ? "Évaluation" : mark.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(3)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(mark.value.isEmpty ? "—" : mark.value)
                                        .font(.subheadline.weight(.bold).monospacedDigit())
                                        .foregroundStyle(store.theme.accent)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .background(store.theme.accent.opacity(0.12), in: Capsule())
                                }
                                HStack(spacing: 7) {
                                    Text(parsedDate(mark.date)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "Date inconnue")
                                    if let term = mark.term, !term.isEmpty { Text("· \(term)") }
                                    if mark.isNonSignificant == true { Text("· Non comptée") }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .themeCard(padding: 11)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Ouvre le détail de cette note")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowInsets(EdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12))
    }

    private func homeworkRow(_ item: WidgetSnapshot.Deadline) -> some View {
        Button { detailSheet = .homework(item) } label: {
            deadlineRow(item, showContent: true)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
        .accessibilityHint("Ouvre le contenu complet du devoir")
    }

    private func deadlineRow(_ item: WidgetSnapshot.Deadline, showContent: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: showContent ? "book.closed.fill" : "calendar.badge.clock")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.theme.accent)
                .frame(width: 38, height: 38)
                .background(store.theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.subject.isEmpty ? "Sans matière" : item.subject)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(item.title.isEmpty ? (showContent ? "Devoir" : "Contrôle") : item.title)
                    .font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                if showContent, let content = item.content?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty {
                    EDHomeworkRichText(content: content, accent: store.theme.accent,
                                       font: .caption, compact: true)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 7) {
                    if let date = item.date {
                        Label(date.formatted(.dateTime.weekday(.wide).day().month(.wide)), systemImage: "calendar")
                    } else {
                        Label("Sans date", systemImage: "calendar")
                    }
                    if let kind = item.kind, !kind.isEmpty, kind != "Devoir" { Text("· \(kind)") }
                }
                .font(.caption2).foregroundStyle(store.theme.accent)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(padding: 12)
    }

    private func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func dayTitle(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Aujourd’hui" }
        if Calendar.current.isDateInTomorrow(date) { return "Demain" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func parsedDate(_ value: String) -> Date? {
        WidgetSnapshot.gradeDate(value)
    }

    private func reloadSnapshot() {
        snapshot = WidgetSnapshotStore.load()
        if homeworkDay != "all", !homeworkDayOptions.contains(where: { $0.key == homeworkDay }) {
            homeworkDay = "all"
        }
    }

    @ViewBuilder private func empty(_ message: String) -> some View {
        if store.isLoading {
            ProgressView()
        } else {
            ContentUnavailableView(message, systemImage: "tray")
        }
    }
}

private struct MarkDetailSheet: View {
    let mark: WidgetSnapshot.Mark
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(mark.subject.isEmpty ? "Sans matière" : mark.subject)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        Text(mark.title.isEmpty ? "Évaluation" : mark.title)
                            .font(.title2.bold())
                        Text(mark.value.isEmpty ? "Résultat indisponible" : mark.value)
                            .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    detailCard {
                        detailRow("Date", value: dateText(mark.date))
                        detailRow("Période", value: mark.term)
                        let raw = [mark.rawValue, mark.scale.map { "/ \($0)" }]
                            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }.joined(separator: " ")
                        detailRow("Note d’origine", value: raw.isEmpty ? nil : raw)
                        detailRow("Coefficient", value: mark.coefficient)
                        if mark.isNonSignificant == true {
                            detailRow("Prise en compte", value: "Non comptée dans la moyenne")
                        }
                        detailRow("Moyenne de classe", value: mark.classAverage)
                        detailRow("Minimum de classe", value: mark.classMin)
                        detailRow("Maximum de classe", value: mark.classMax)
                        detailRow("Saisie le", value: dateText(mark.enteredAt ?? ""))
                        detailRow("Source", value: mark.source)
                    }
                    if let comment = mark.comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Commentaire").font(.headline)
                            Text(comment).font(.body).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themeCard(padding: 16)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Détail de la note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .frostedSheet()
    }

    private func dateText(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        if let date = WidgetSnapshot.gradeDate(raw) { return date.formatted(date: .long, time: .omitted) }
        return raw
    }

    private func detailCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard(padding: 15)
    }

    @ViewBuilder private func detailRow(_ title: String, value: String?) -> some View {
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabeledContent(title, value: value)
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) { Rectangle().fill(AppTheme.uiLine).frame(height: 0.5) }
        }
    }
}

private struct HomeworkDetailSheet: View {
    let item: WidgetSnapshot.Deadline
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        Label(item.subject.isEmpty ? "Sans matière" : item.subject, systemImage: "books.vertical.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        Text(item.title.isEmpty ? "Devoir" : item.title).font(.title2.bold())
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        LabeledContent("À rendre", value: item.date?.formatted(date: .long, time: .omitted) ?? "Sans date")
                            .padding(.vertical, 12)
                        if let kind = item.kind, !kind.isEmpty {
                            LabeledContent("Type", value: kind).padding(.vertical, 12)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themeCard(padding: 15)

                    VStack(alignment: .leading, spacing: 9) {
                        Text("Contenu du devoir").font(.headline)
                        let content = item.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if content.isEmpty {
                            Text("ÉcoleDirecte n’a pas fourni de contenu pour ce devoir.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        } else {
                            EDHomeworkRichText(content: content, accent: accent, font: .body)
                                .foregroundStyle(.primary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themeCard(padding: 16)
                }
                .padding(20)
            }
            .navigationTitle("Détail du devoir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .frostedSheet()
    }
}

private struct EDHomeworkRichText: View {
    let content: String
    let accent: Color
    let font: Font
    var compact = false

    private var formatted: AttributedString {
        (try? AttributedString(markdown: content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(content)
    }

    @ViewBuilder
    var body: some View {
        if compact {
            Text(formatted)
                .font(font)
                .lineLimit(3, reservesSpace: false)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            MarkdownText(text: content, accent: accent, font: font)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension Notification.Name {
    static let widgetSnapshotUpdated = Notification.Name("LumarisWidgetSnapshotUpdated")
}
