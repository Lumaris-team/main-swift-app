import SwiftUI

/// A widget can open the same saved results even when ÉcoleDirecte is offline.
/// Only explicitly starting a review presents the interactive card deck.
struct WidgetDetail: View {
    @ObservedObject var store: WorkspaceStore
    let destination: WidgetDestination
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot = WidgetSnapshotStore.load()
    @State private var deck: Deck?

    private struct Deck: Identifiable {
        let chapter: [String: Any]
        let due: Int
        var id: Int { J.int(chapter,"lesson_id") }
    }

    private var decks: [Deck] {
        let today = J.todayKey()
        return store.chapters.compactMap { chapter -> Deck? in
            let cards = ChapterDetailView.flashcards(of: chapter).filter { !J.str($0,"front").isEmpty }
            guard !cards.isEmpty else { return nil }
            let count = cards.filter { J.str($0,"due") <= today }.count
            return Deck(chapter:chapter, due:count)
        }.sorted { $0.due > $1.due }
    }

    private var title: String {
        switch destination {
        case .grades: "Résultats"
        case .review: "Révisions"
        case .homework: "Devoirs"
        default: "Contrôles à venir"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                switch destination {
                case .grades:
                    if let average = snapshot?.average {
                        Section(snapshot?.averageLabel ?? "Moyenne") {
                            Text(average, format: .number.precision(.fractionLength(2))).font(.largeTitle.bold()).foregroundStyle(store.theme.accent)
                        }
                    }
                    if let marks = snapshot?.marks, !marks.isEmpty {
                        Section("Derniers résultats") {
                            ForEach(marks.indices,id:\.self) { i in
                                let mark = marks[i]
                                HStack {
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(mark.subject).font(.headline)
                                        Text(mark.title).font(.subheadline)
                                        if let date = WidgetSnapshot.civilDay(mark.date) {
                                            Text(date,style:.date).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(mark.value).font(.headline.monospacedDigit()).foregroundStyle(store.theme.accent)
                                }
                            }
                        }
                    } else { empty("Aucune note disponible") }
                case .review:
                    let lists = decks
                    if lists.isEmpty { empty("Crée des flashcards dans tes chapitres.") }
                    ForEach(lists) { item in
                        Button { deck = item } label: {
                            HStack {
                                VStack(alignment:.leading) {
                                    Text(J.str(item.chapter,"lesson_name")).font(.headline)
                                    Text(store.subjectName(J.int(item.chapter,"subject_id"))).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(item.due == 0 ? "Réviser" : "\(item.due) à revoir").font(.subheadline)
                            }
                        }
                    }
                default:
                    let rows = destination == .homework ? snapshot?.homework ?? [] :
                        (snapshot?.exams ?? []).filter { ($0.date ?? .distantPast) >= Calendar.current.startOfDay(for: Date()) }
                    if rows.isEmpty { empty("Aucune échéance disponible") }
                    ForEach(rows.indices,id:\.self) { i in
                        VStack(alignment:.leading,spacing:4) {
                            Text(rows[i].subject).font(.headline)
                            Text(rows[i].title)
                            if let date = rows[i].date { Text(date,style:.date).font(.caption).foregroundStyle(store.theme.accent) }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Fermer") { dismiss() } } }
            .scrollContentBackground(.hidden)
            .background { store.theme.backgroundView() }
            .refreshable {
                await store.loadAll()
                await WidgetSync.refresh(store: store, force: true)
                snapshot = WidgetSnapshotStore.load()
            }
            .onReceive(NotificationCenter.default.publisher(for: .widgetSnapshotUpdated)) { _ in
                snapshot = WidgetSnapshotStore.load()
            }
            .sheet(item:$deck, onDismiss: {
                Task { await WidgetSync.refresh(store: store,force:true) }
            }) { item in FlashcardReviewSheet(store:store,chapter:item.chapter) }
        }
        .frostedSheet()
    }

    @ViewBuilder private func empty(_ message: String) -> some View {
        if store.isLoading { ProgressView() } else { Text(message).foregroundStyle(.secondary) }
    }
}

extension Notification.Name {
    static let widgetSnapshotUpdated = Notification.Name("LumarisWidgetSnapshotUpdated")
}
