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
