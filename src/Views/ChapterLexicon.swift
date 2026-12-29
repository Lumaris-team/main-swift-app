import SwiftUI

// MARK: - Lexique du chapitre (definitions / key_concepts / translations)
// Mirrors chapter-definitions.js on the web: three JSON columns filled by the
// backend `chapter-definitions` action, displayed as tabs — empty tabs are
// hidden so a maths course never shows a translations tab.

enum ChapterLexicon {
    struct Definition: Identifiable {
        let id = UUID()
        let term: String
        let definition: String
        let example: String
        let kind: String
    }
    struct Notion: Identifiable {
        let id = UUID()
        let term: String
        let note: String
        let definition: String
        let isVocabulary: Bool
    }
    struct Translation: Identifiable {
        let id = UUID()
        let term: String
        let translation: String
    }
    struct Data {
        var definitions: [Definition] = []
        var notions: [Notion] = []
        var translations: [Translation] = []
        var language: String = ""
        var generatedAt: String = ""
    }

    private static func jsonDict(_ raw: String) -> [String: Any]? {
        guard !raw.isEmpty, raw != "{}", raw != "[]",
              let d = raw.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func parse(_ chapter: [String: Any]) -> Data {
        var out = Data()
        if let d = jsonDict(J.str(chapter, "definitions")),
           let arr = d["definitions"] as? [[String: Any]] {
            out.definitions = arr.compactMap { e in
                let term = J.str(e, "term")
                guard !term.isEmpty else { return nil }
                return Definition(term: term, definition: J.str(e, "definition"),
                                  example: J.str(e, "example"), kind: J.str(e, "kind"))
            }
            out.generatedAt = J.str(d, "generated_at")
        }
        if let d = jsonDict(J.str(chapter, "key_concepts")) {
            for (key, isVocab) in [("notions", false), ("vocabulary", true)] {
                for e in (d[key] as? [[String: Any]] ?? []) {
                    let term = J.str(e, "term")
                    guard !term.isEmpty else { continue }
                    out.notions.append(Notion(term: term, note: J.str(e, "note"),
                                              definition: J.str(e, "definition"), isVocabulary: isVocab))
                }
            }
            if out.generatedAt.isEmpty { out.generatedAt = J.str(d, "generated_at") }
        }
        if let d = jsonDict(J.str(chapter, "translations")),
           let arr = d["items"] as? [[String: Any]] {
            out.language = J.str(d, "language")
            out.translations = arr.compactMap { e in
                let t = J.str(e, "term"), tr = J.str(e, "translation")
                guard !t.isEmpty, !tr.isEmpty else { return nil }
                return Translation(term: t, translation: tr)
            }
        }
        return out
    }

    static func hasContent(_ chapter: [String: Any]) -> Bool {
        let d = parse(chapter)
        return !d.definitions.isEmpty || !d.notions.isEmpty || !d.translations.isEmpty
    }

    static func count(_ chapter: [String: Any]) -> Int {
        let d = parse(chapter)
        return d.definitions.count + d.notions.count + d.translations.count
    }
}

struct ChapterLexiconSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?

    private var data: ChapterLexicon.Data { ChapterLexicon.parse(chapter) }

    private var tabs: [(title: String, icon: String)] {
        var t: [(String, String)] = []
        if !data.definitions.isEmpty { t.append(("Définitions (\(data.definitions.count))", "book")) }
        if !data.notions.isEmpty { t.append(("Notions & vocab (\(data.notions.count))", "text.book.closed")) }
        if !data.translations.isEmpty {
            let lang = data.language.isEmpty ? "" : " · \(data.language)"
            t.append(("Traductions\(lang) (\(data.translations.count))", "character.bubble"))
        }
        return t
    }

    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }
    private var currentTabTitle: String { tab >= 0 && tab < tabs.count ? tabs[tab].title : "" }
    private var isNotionTab: Bool { currentTabTitle.hasPrefix("Notions") }
    private var isTranslationTab: Bool { currentTabTitle.hasPrefix("Traductions") }
    private func match(_ term: String, _ extra: String = "") -> Bool {
        q.isEmpty || term.lowercased().contains(q) || extra.lowercased().contains(q)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !tabs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(tabs.indices, id: \.self) { i in
                                Button { tab = i } label: {
                                    Label(tabs[i].title, systemImage: tabs[i].icon)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(tab == i ? AppTheme.uiAccent.opacity(0.18) : Color(.secondarySystemFill),
                                                    in: Capsule())
                                        .foregroundStyle(tab == i ? AppTheme.uiAccent : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal).padding(.vertical, 8)
                    }
                }
                TextField("Rechercher un terme…", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(10)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal).padding(.bottom, 8)

                if tabs.isEmpty {
                    ContentUnavailableView {
                        Label("Lexique vide", systemImage: "character.book.closed")
                    } description: {
                        Text("Aucune définition, notion ou traduction extraite pour ce chapitre.")
                    }
                } else {
                    List {
                        if isNotionTab {
                            notionRows
                        } else if isTranslationTab {
                            translationRows
                        } else {
                            definitionRows
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red).padding(.horizontal)
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Lexique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await regenerate() }
                    } label: {
                        if busy { ProgressView().controlSize(.small) }
                        else { Label("Régénérer", systemImage: "arrow.clockwise") }
                    }
                    .disabled(busy)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .aiLoading(busy, title: "Lexique", status: "Génération des définitions par l'IA")
    }

    @ViewBuilder private var definitionRows: some View {
        ForEach(data.definitions.filter { match($0.term, $0.definition) }) { d in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(d.term).font(.subheadline.weight(.semibold))
                    kindBadge(d.kind)
                }
                MarkdownText(text: d.definition, accent: AppTheme.uiAccent, font: .callout)
                if !d.example.isEmpty {
                    Text(d.example).font(.caption).foregroundStyle(.secondary).italic()
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var notionRows: some View {
        ForEach(data.notions.filter { match($0.term, $0.note + " " + $0.definition) }) { n in
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(n.term).font(.subheadline.weight(.semibold))
                    Text(n.isVocabulary ? "Vocabulaire" : "Notion")
                        .font(.caption2.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(n.isVocabulary ? Color.green.opacity(0.15) : AppTheme.uiAccent.opacity(0.15),
                                    in: Capsule())
                        .foregroundStyle(n.isVocabulary ? .green : AppTheme.uiAccent)
                }
                if !n.note.isEmpty { Text(n.note).font(.callout).foregroundStyle(.secondary) }
                if !n.definition.isEmpty { MarkdownText(text: n.definition, accent: AppTheme.uiAccent, font: .callout) }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var translationRows: some View {
        ForEach(data.translations.filter { match($0.term, $0.translation) }) { t in
            HStack {
                Text(t.term).font(.subheadline.weight(.medium))
                Spacer()
                Text("→").foregroundStyle(.secondary)
                Text(t.translation).font(.subheadline).foregroundStyle(AppTheme.uiAccent)
            }
            .padding(.vertical, 3)
        }
    }

    private func kindBadge(_ kind: String) -> some View {
        let (label, color): (String, Color) = switch kind {
        case "vocabulaire": ("Vocabulaire", .green)
        case "notion": ("Notion", AppTheme.uiAccent)
        case "formule": ("Formule", .orange)
        default: ("Définition", .blue)
        }
        return Text(label).font(.caption2.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }

    private func regenerate() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            _ = try await store.api.learning("chapter-definitions", ["lesson_id": J.int(chapter, "lesson_id")])
            onChanged()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Journal des erreurs (chapters.error_log)

struct ChapterErrorLog: Identifiable {
    struct Entry: Identifiable {
        let id: String
        let date: String
        let lastSeen: String
        let notion: String
        let question: String
        let given: String
        let expected: String
        let degree: String
        let count: Int
        let source: String
        let method: String
    }
    let id = UUID()
    var entries: [Entry] = []
    var updatedAt: String = ""

    static func parse(_ chapter: [String: Any]) -> ChapterErrorLog {
        let raw = J.str(chapter, "error_log")
        guard !raw.isEmpty, raw != "{}",
              let d = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let arr = json["errors"] as? [[String: Any]] else { return ChapterErrorLog() }
        let entries = arr.enumerated().map { i, e in
            Entry(id: J.optStr(e, "id") ?? "e\(i)",
                  date: J.str(e, "date"), lastSeen: J.str(e, "last_seen"),
                  notion: J.str(e, "notion"), question: J.str(e, "question"),
                  given: J.str(e, "given"), expected: J.str(e, "expected"),
                  degree: J.str(e, "degree"), count: J.int(e, "count"),
                  source: J.str(e, "source"), method: J.str(e, "method"))
        }
        return ChapterErrorLog(entries: entries, updatedAt: J.str(json, "updated_at"))
    }

    var isEmpty: Bool { entries.isEmpty }
}

struct ChapterErrorsSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var log: ChapterErrorLog { ChapterErrorLog.parse(chapter) }
    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }
    private var filtered: [ChapterErrorLog.Entry] {
        q.isEmpty ? log.entries : log.entries.filter {
            $0.notion.lowercased().contains(q) || $0.question.lowercased().contains(q)
                || $0.expected.lowercased().contains(q) || $0.given.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Rechercher une erreur…", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(10)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal).padding(.vertical, 8)
                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune erreur", systemImage: "checkmark.seal")
                    } description: {
                        Text(log.isEmpty ? "Les erreurs des séances enregistrées apparaîtront ici." : "Aucun résultat pour « \(query) ».")
                    }
                } else {
                    List(filtered) { e in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                degreeBadge(e.degree)
                                if e.count > 1 {
                                    Text("×\(e.count)").font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                }
                                if !e.notion.isEmpty {
                                    Text(e.notion).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(J.fmtDate(J.date(["v": e.date.isEmpty ? e.lastSeen : e.date], "v")))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                            if !e.question.isEmpty { Text(e.question).font(.subheadline.weight(.medium)).lineLimit(3) }
                            if !e.given.isEmpty {
                                Text("Donné : \(e.given)").font(.caption).foregroundStyle(.red).lineLimit(2)
                            }
                            if !e.expected.isEmpty {
                                Text("Attendu : \(e.expected)").font(.caption).foregroundStyle(.green).lineLimit(2)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Erreurs (\(log.entries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
    }

    private func degreeBadge(_ degree: String) -> some View {
        let (label, color): (String, Color) = switch degree {
        case "forte": ("Forte", .red)
        case "moyenne": ("Moyenne", .orange)
        default: ("Légère", .yellow)
        }
        return Text(label).font(.caption2.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

// MARK: - Subject error journal

struct SubjectErrorEntry: Identifiable {
    let id: String
    let subjectId: Int
    let subjectName: String
    let lessonName: String
    let notion: String
    let question: String
    let given: String
    let expected: String
    let feedback: String
    let degree: String
    let difficulty: Int?
    let date: String
    let lastSeen: String
    let count: Int
    let method: String
    let source: String
    let origin: String

    var dateLabel: String {
        let key = String((lastSeen.isEmpty ? date : lastSeen).prefix(10))
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM-dd"
        guard let value = parser.date(from: key) else { return "Date inconnue" }
        let output = DateFormatter()
        output.locale = Locale(identifier: "fr_FR")
        output.dateFormat = "EEE d MMM yyyy"
        return output.string(from: value)
    }
}

enum SubjectErrorJournal {
    private static func errors(_ rawValue: Any?) -> [[String: Any]] {
        let raw: String
        if let value = rawValue as? String { raw = value }
        else if let value = rawValue as? [String: Any],
                let data = try? JSONSerialization.data(withJSONObject: value),
                let text = String(data: data, encoding: .utf8) { raw = text }
        else { return [] }
        guard let data = raw.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return value["errors"] as? [[String: Any]] ?? []
    }

    static func entries(subjects: [[String: Any]], chapters: [[String: Any]],
                        subjectId: Int? = nil, weekOnly: Bool = false) -> [SubjectErrorEntry] {
        let range = weekRange()
        var result: [SubjectErrorEntry] = []
        for subject in subjects {
            let sid = J.int(subject, "subject_id")
            guard subjectId == nil || subjectId == sid else { continue }
            let name = J.str(subject, "subject_name")
            let subjectChapters = chapters.filter { J.int($0, "subject_id") == sid }
            let lessonNames = Dictionary(subjectChapters.map { (J.int($0, "lesson_id"), J.str($0, "lesson_name")) },
                                         uniquingKeysWith: { first, _ in first })
            for (index, error) in errors(subject["error_log"]).enumerated() {
                let errorId = J.optStr(error, "id") ?? "\(index)"
                result.append(makeEntry(error, id: "subject-\(sid)-\(errorId)", subjectId: sid,
                                        subjectName: name, lessonName: J.str(error, "lesson_name").isEmpty
                                            ? (lessonNames[J.int(error, "lesson_id")] ?? "") : J.str(error, "lesson_name"),
                                        origin: "subject"))
            }
            for chapter in subjectChapters {
                let lessonName = J.str(chapter, "lesson_name")
                for (index, error) in errors(chapter["error_log"]).enumerated() {
                    let errorId = J.optStr(error, "id") ?? "\(index)"
                    result.append(makeEntry(error, id: "chapter-\(J.int(chapter, "lesson_id"))-\(errorId)",
                                            subjectId: sid, subjectName: name, lessonName: lessonName,
                                            origin: "chapter"))
                }
            }
        }
        return result.filter { entry in
            guard weekOnly else { return true }
            return [entry.date, entry.lastSeen].contains { key in
                let day = String(key.prefix(10))
                return day >= range.from && day <= range.through
            }
        }.sorted {
            let left = $0.lastSeen.isEmpty ? $0.date : $0.lastSeen
            let right = $1.lastSeen.isEmpty ? $1.date : $1.lastSeen
            if left != right { return left > right }
            return $0.notion.localizedCaseInsensitiveCompare($1.notion) == .orderedAscending
        }
    }

    static func weekRange(now: Date = Date()) -> (from: String, through: String) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return (formatter.string(from: start), formatter.string(from: end))
    }

    private static func makeEntry(_ raw: [String: Any], id: String, subjectId: Int,
                                  subjectName: String, lessonName: String, origin: String) -> SubjectErrorEntry {
        let difficulty = J.int(raw, "difficulty")
        return SubjectErrorEntry(
            id: id, subjectId: subjectId, subjectName: subjectName, lessonName: lessonName,
            notion: J.str(raw, "notion"), question: J.str(raw, "question"),
            given: J.str(raw, "given"), expected: J.str(raw, "expected"),
            feedback: J.str(raw, "feedback"), degree: J.str(raw, "degree"),
            difficulty: (1...5).contains(difficulty) ? difficulty : nil,
            date: J.str(raw, "date"), lastSeen: J.str(raw, "last_seen"),
            count: max(1, J.int(raw, "count")), method: J.str(raw, "method"),
            source: J.str(raw, "source"), origin: origin)
    }
}

struct SubjectErrorCard: View {
    let entry: SubjectErrorEntry

    private var degreeColor: Color {
        switch entry.degree {
        case "forte": return .red
        case "legere": return .yellow
        default: return .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(entry.degree == "forte" ? "Forte" : entry.degree == "legere" ? "Légère" : "Moyenne")
                    .font(.caption2.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(degreeColor.opacity(0.14), in: Capsule()).foregroundStyle(degreeColor)
                Text(entry.notion.isEmpty ? "Notion à préciser" : entry.notion)
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 4)
                Text(entry.dateLabel).font(.caption2).foregroundStyle(.secondary)
            }
            if !entry.question.isEmpty { Text(entry.question).font(.callout) }
            if !entry.given.isEmpty { Text("Réponse donnée · \(entry.given)").font(.caption).foregroundStyle(.red) }
            if !entry.expected.isEmpty { Text("Réponse attendue · \(entry.expected)").font(.caption).foregroundStyle(.green) }
            if !entry.feedback.isEmpty { Text(entry.feedback).font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 6) {
                if !entry.subjectName.isEmpty { Label(entry.subjectName, systemImage: "book.closed").lineLimit(1) }
                if !entry.lessonName.isEmpty { Label(entry.lessonName, systemImage: "doc.text").lineLimit(1) }
                if let difficulty = entry.difficulty { Text("Difficulté \(difficulty)/5") }
                if entry.count > 1 { Text("×\(entry.count)") }
                if !entry.method.isEmpty { Text(entry.method).lineLimit(1) }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
    }
}

struct SubjectErrorsSheet: View {
    @ObservedObject var store: WorkspaceStore
    private let fixedSubjectId: Int?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSubjectId: Int
    @State private var query = ""
    @State private var weekOnly: Bool
    @State private var showingAdd = false
    @State private var alertMessage: String?

    init(store: WorkspaceStore, subjectId: Int? = nil, initialWeekOnly: Bool = false) {
        self.store = store
        fixedSubjectId = subjectId
        _selectedSubjectId = State(initialValue: subjectId ?? 0)
        _weekOnly = State(initialValue: initialWeekOnly)
    }

    private var visibleEntries: [SubjectErrorEntry] {
        let scopedId = fixedSubjectId ?? (selectedSubjectId == 0 ? nil : selectedSubjectId)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return SubjectErrorJournal.entries(subjects: store.subjects, chapters: store.chapters,
                                           subjectId: scopedId, weekOnly: weekOnly).filter { entry in
            q.isEmpty || [entry.notion, entry.question, entry.given, entry.expected,
                          entry.feedback, entry.subjectName, entry.lessonName]
                .contains { $0.localizedLowercase.contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if fixedSubjectId == nil {
                    Picker("Matière", selection: $selectedSubjectId) {
                        Text("Toutes les matières").tag(0)
                        ForEach(store.subjects.indices, id: \.self) { index in
                            let subject = store.subjects[index]
                            Text(J.str(subject, "subject_name")).tag(J.int(subject, "subject_id"))
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                Toggle("Afficher uniquement cette semaine", isOn: $weekOnly)
                    .font(.subheadline).padding(.horizontal).padding(.vertical, 8)
                if visibleEntries.isEmpty {
                    ContentUnavailableView {
                        Label(weekOnly ? "Aucune erreur cette semaine" : "Aucune erreur", systemImage: "checkmark.seal")
                    } description: {
                        Text(query.isEmpty ? "Ajoute une erreur manuellement ou termine une séance pour alimenter le journal." : "Aucun résultat pour « \(query) ».")
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    List {
                        ForEach(visibleEntries) { entry in
                            SubjectErrorCard(entry: entry)
                                .listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 14))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if entry.origin == "subject" && entry.source == "manual" {
                                        Button(role: .destructive) {
                                            Task { await delete(entry) }
                                        } label: { Label("Supprimer", systemImage: "trash") }
                                    }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Journal des erreurs · \(visibleEntries.count)")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Rechercher une erreur")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: { Label("Ajouter", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                ManualSubjectErrorSheet(store: store,
                                        subjectId: fixedSubjectId ?? (selectedSubjectId == 0 ? nil : selectedSubjectId))
            }
            .alert("Journal des erreurs", isPresented: Binding(
                get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("OK") { alertMessage = nil }
            } message: { Text(alertMessage ?? "") }
        }
        .frostedSheet()
    }

    private func delete(_ entry: SubjectErrorEntry) async {
        do {
            _ = try await store.api.subjects("delete-subject-error", [
                "subject_id": entry.subjectId, "error_id": entry.id.replacingOccurrences(of: "subject-\(entry.subjectId)-", with: "")
            ])
            await store.loadAll()
        } catch { alertMessage = error.localizedDescription }
    }
}

struct ManualSubjectErrorSheet: View {
    @ObservedObject var store: WorkspaceStore
    private let fixedSubjectId: Int?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSubjectId: Int
    @State private var selectedLessonId = 0
    @State private var notion = ""
    @State private var question = ""
    @State private var given = ""
    @State private var expected = ""
    @State private var feedback = ""
    @State private var date = Date()
    @State private var degree = "moyenne"
    @State private var difficulty = 0
    @State private var count = 1
    @State private var method = ""
    @State private var saving = false
    @State private var alertMessage: String?

    init(store: WorkspaceStore, subjectId: Int? = nil) {
        self.store = store
        fixedSubjectId = subjectId
        _selectedSubjectId = State(initialValue: subjectId ?? store.subjects.first.map { J.int($0, "subject_id") } ?? 0)
    }

    private var chapters: [[String: Any]] {
        store.chapters.filter { J.int($0, "subject_id") == selectedSubjectId && !J.bool($0, "is_book") }
    }

    var body: some View {
        NavigationStack {
            Form {
                if fixedSubjectId == nil {
                    Section("Matière") {
                        Picker("Matière", selection: $selectedSubjectId) {
                            ForEach(store.subjects.indices, id: \.self) { index in
                                let subject = store.subjects[index]
                                Text(J.str(subject, "subject_name")).tag(J.int(subject, "subject_id"))
                            }
                        }
                    }
                }
                Section("Repères") {
                    Picker("Chapitre", selection: $selectedLessonId) {
                        Text("Erreur générale de la matière").tag(0)
                        ForEach(chapters.indices, id: \.self) { index in
                            let chapter = chapters[index]
                            Text(J.str(chapter, "lesson_name")).tag(J.int(chapter, "lesson_id"))
                        }
                    }
                    TextField("Notion", text: $notion, prompt: Text("Ex. dérivée d’un produit"))
                    DatePicker("Date de l’erreur", selection: $date, displayedComponents: .date)
                }
                Section("Erreur") {
                    TextField("Question ou contexte", text: $question, axis: .vertical)
                        .lineLimit(3...7)
                    TextField("Réponse donnée (facultatif)", text: $given, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("Réponse attendue (facultatif)", text: $expected, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("Correction ou conseil (facultatif)", text: $feedback, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section("Suivi") {
                    Picker("Gravité", selection: $degree) {
                        Text("Légère").tag("legere")
                        Text("Moyenne").tag("moyenne")
                        Text("Forte").tag("forte")
                    }
                    Picker("Difficulté", selection: $difficulty) {
                        Text("Non évaluée").tag(0)
                        ForEach(1...5, id: \.self) { value in Text("\(value) / 5").tag(value) }
                    }
                    Stepper("Observée \(count) fois", value: $count, in: 1...100)
                    TextField("Méthode associée (facultatif)", text: $method)
                }
                if let alertMessage {
                    Section { Text(alertMessage).font(.footnote).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Ajouter une erreur")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Enregistrement…" : "Enregistrer") { Task { await save() } }
                        .disabled(saving || selectedSubjectId <= 0 || notion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: selectedSubjectId) { _, _ in selectedLessonId = 0 }
        }
        .frostedSheet()
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone.current
        dateFormatter.dateFormat = "yyyy-MM-dd"
        var error: [String: Any] = [
            "notion": notion.trimmingCharacters(in: .whitespacesAndNewlines),
            "question": question.trimmingCharacters(in: .whitespacesAndNewlines),
            "given": given.trimmingCharacters(in: .whitespacesAndNewlines),
            "expected": expected.trimmingCharacters(in: .whitespacesAndNewlines),
            "feedback": feedback.trimmingCharacters(in: .whitespacesAndNewlines),
            "degree": degree, "date": dateFormatter.string(from: date),
            "count": count, "method": method.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if selectedLessonId > 0 { error["lesson_id"] = selectedLessonId }
        if difficulty > 0 { error["difficulty"] = difficulty }
        do {
            _ = try await store.api.subjects("add-subject-error", ["subject_id": selectedSubjectId, "error": error])
            await store.loadAll()
            dismiss()
        } catch { alertMessage = error.localizedDescription }
    }
}
