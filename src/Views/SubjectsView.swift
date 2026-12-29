import SwiftUI
import WebKit

/// Matières tab — subject cards → chapter list → chapter detail/editor.
struct SubjectsView: View {
    @ObservedObject var store: WorkspaceStore
    /// Pile de navigation Matières → Chapitre (push depuis la droite).
    @State private var path: [SubjectsRoute] = []
    @State private var newSubject = false
    @State private var newSubjectTemplate: [String: Any]?
    @State private var showGlobalSynthesis = false

    /// template.payload may come back as dict or JSON string.
    private func templatePayloadDict(_ t: [String: Any]) -> [String: Any] {
        if let d = J.dict(t["payload"]) { return d }
        if let s = t["payload"] as? String, !s.isEmpty,
           let data = s.data(using: .utf8),
           let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return d
        }
        return [:]
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Button { showGlobalSynthesis = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.clockwise")
                                .font(.title3).foregroundStyle(AppTheme.uiAccent)
                                .frame(width: 30, height: 30)
                                .background(AppTheme.uiAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Synthèse · Révision globale")
                                    .font(.subheadline.weight(.semibold))
                                Text("Cours récents · exercices rapides ou flashcards")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if store.subjects.isEmpty && !store.isLoading {
                        ContentUnavailableView("Aucune matière", systemImage: "book.closed",
                                               description: Text("Créez votre première matière avec +."))
                            .padding(.top, 60)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                            ForEach(store.subjects, id: \.self.subjectRowId) { subj in
                                subjectCard(subj)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .softTopScrollEdge()
            .background(store.theme.backgroundView())
            .toolbar {
                NavActionsToolbarItem(accent: store.theme.accent) {
                    let tpls = store.templatesOfKind("subject")
                    if tpls.isEmpty {
                        Button { newSubjectTemplate = nil; newSubject = true } label: {
                            NavActionLabel(icon: "plus", accent: store.theme.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ajouter une matière")
                    } else {
                        Menu {
                            Button { newSubjectTemplate = nil; newSubject = true } label: {
                                Label("Nouvelle matière", systemImage: "plus")
                            }
                            Divider()
                            ForEach(tpls, id: \.self.templateRowId) { t in
                                Button(J.str(t, "name")) {
                                    newSubjectTemplate = templatePayloadDict(t)
                                    newSubject = true
                                }
                            }
                            Divider()
                            ForEach(tpls, id: \.self.templateRowId) { t in
                                Button(J.str(t, "name"), role: .destructive) {
                                    Task { await store.templateDelete(templateId: J.int(t, "template_id")) }
                                }
                            }
                        } label: {
                            NavActionLabel(icon: "plus", accent: store.theme.accent)
                        }
                        .menuIndicator(.hidden)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                }
            }
            .refreshable { await store.loadAll() }
            .navigationDestination(for: SubjectsRoute.self) { route in
                switch route {
                case .subject(let id):
                    if let s = store.subjects.first(where: { J.int($0, "subject_id") == id }) {
                        SubjectDetailView(store: store, subject: s) { sel in
                            if let sel {
                                path.append(.chapter(J.int(sel, "lesson_id")))
                            } else {
                                path.removeLast()
                            }
                        }
                    }
                case .chapter(let id):
                    if let c = store.chapters.first(where: { J.int($0, "lesson_id") == id }) {
                        ChapterDetailView(store: store, chapter: c) {
                            path.removeLast()
                        }
                    }
                }
            }
            .sheet(isPresented: $newSubject) {
                SubjectEditorView(store: store, prefill: newSubjectTemplate) {
                    newSubject = false
                    newSubjectTemplate = nil
                }
            }
            .sheet(isPresented: $showGlobalSynthesis) {
                GlobalSynthesisView(store: store)
            }
        }
    }

    private func subjectCard(_ s: [String: Any]) -> some View {
        let sid = J.int(s, "subject_id")
        return Button { path.append(.subject(sid)) } label: {
            HStack(spacing: 10) {
                SubjectIcon(subject: s, store: store)
                Text(J.str(s, "subject_name")).font(.headline).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard()
        }
        .buttonStyle(.plain)
    }
}

/// Routes de la pile Matières : une matière pousse ses chapitres dessus.
private enum SubjectsRoute: Hashable {
    case subject(Int)
    case chapter(Int)
}

/// Icône matière — SVG servie par le site (account-assets/subject-icons),
/// même résolution qu'`subjectIconId()` du web : ids 1-58 et 349-464
/// directs, 59-348 canonisés par blocs de 58 vers 001-058. Fallback :
/// initiale de la matière, comme subjectIconHTML().
private struct SubjectIcon: View {
    let subject: [String: Any]
    let store: WorkspaceStore
    var size: CGFloat = 38

    /// Ids affichés dans le picker — mêmes que SUBJECT_ICON_PICKER du site :
    /// 58 glyphes canoniques (001-058) + icônes matières scolaires (349-464).
    static let pickerFileIds: [String] =
        (1...58).map { String(format: "%03d", $0) } + (349...464).map(String.init)

    /// subjectIconId() du web : ids 1-58 et 349-464 directs, 59-348
    /// canonisés par blocs de 58 vers 001-058.
    static func fileId(forIconValue raw: Any?) -> String? {
        let d = String(describing: raw ?? "").filter(\.isNumber)
        guard let n = Int(d), (1...464).contains(n) else { return nil }
        if (59...348).contains(n) {
            return String(format: "%03d", (n - 59) % 58 + 1)
        }
        return String(format: "%03d", n)
    }

    static func url(fileId: String, store: WorkspaceStore) -> URL? {
        guard let user = store.api.auth.username else { return nil }
        return URL(string: "\(Config.siteBase)/account/\(Config.encoded(user))/assets/subject-icons/\(fileId).svg")
    }

    private var fileId: String? {
        Self.fileId(forIconValue: J.str(subject, "icon_id"))
    }

    private var url: URL? {
        guard let id = fileId else { return nil }
        return Self.url(fileId: id, store: store)
    }

    private var initial: some View {
        Text(String(J.str(subject, "subject_name").prefix(1)).uppercased())
            .font(.title3.weight(.bold))
            .foregroundStyle(AppTheme.uiAccent)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(AppTheme.uiAccent.opacity(0.12))
            if let url {
                SVGRemoteIcon(url: url)
                    .padding(5)
            } else {
                initial
            }
        }
        .frame(width: size, height: size)
    }
}

/// Rendu d'un SVG distant via WKWebView — AsyncImage ne sait pas afficher
/// le format SVG. Le glyph est blanc sur fond transparent : il hérite du
/// fond teinte de la carte (sombre) comme sur le site.
///
/// Les données sont hydratées depuis le miroir puis rafraîplies par
/// loadAll() ; les icônes suivent le même schéma : le cache WKWebView les
/// affiche instantanément, puis une revalidation discrète les retélécharge
/// quand l'app revient au premier plan (et juste après le lancement).
private struct SVGRemoteIcon: UIViewRepresentable {
    let url: URL
    @Environment(\.scenePhase) private var scenePhase

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        /// Dernière URL réellement chargée — uiView.url n'est pas fiable
        /// après loadHTMLString (baseURL ≠ document.url).
        var loadedURL: URL?
        /// Démarre à .background pour que la transition vers .active
        /// déclenche la revalidation discrète après le 1er affichage.
        var lastPhase: ScenePhase = .background
    }

    func makeUIView(context: Context) -> WKWebView {
        let wv = WKWebView()
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.underPageBackgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.isUserInteractionEnabled = false
        context.coordinator.loadedURL = url
        load(into: wv, bust: false)
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        let urlChanged = coordinator.loadedURL != url
        // .active après .background (ou le pseudo-état initial) = l'app
        // revient au premier plan → revalidation silencieuse du SVG.
        let revalidate = !urlChanged && coordinator.lastPhase != .active && scenePhase == .active
        coordinator.lastPhase = scenePhase
        guard urlChanged || revalidate else { return }
        coordinator.loadedURL = url
        load(into: uiView, bust: revalidate)
    }

    private func load(into wv: WKWebView, bust: Bool) {
        // <img> en object-fit:contain → le SVG remplit le cadre sans être
        // rogné, comme le <img class="ws-subject-icon-img"> du site.
        // bust ajoute un nonce à l'URL de l'image : nouvelle clé de cache
        // → retéléchargement garanti, invisible pour l'utilisateur.
        let imgURL = bust
            ? "\(url.absoluteString)\(url.absoluteString.contains("?") ? "&" : "?")v=\(Int(Date().timeIntervalSince1970 * 1000))"
            : url.absoluteString
        let html = """
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;padding:0;background:transparent}img{width:100%;height:100%;object-fit:contain;display:block}</style>
        </head><body><img src="\(imgURL)"></body></html>
        """
        wv.loadHTMLString(html, baseURL: url)
    }
}

/// Compte les ids dans une colonne JSON d'attachements (tableau de
/// strings ou d'objets {id}) — attIds() côté site.
private func jsonIdArrayCount(_ raw: Any?) -> Int {
    var value = raw
    if let s = value as? String, !s.isEmpty, let d = s.data(using: .utf8) {
        value = try? JSONSerialization.jsonObject(with: d)
    }
    guard let arr = value as? [Any] else { return 0 }
    return arr.compactMap { item -> String? in
        if let s = item as? String { return s }
        if let d = item as? [String: Any] { return J.optStr(d, "id") }
        return nil
    }.filter { !$0.isEmpty }.count
}

/// Nombre d'éléments dans une colonne JSON tableau (gaps, tests_results,
/// methods, flashcards.cards…) — les compteurs des chips chapitre.
private func jsonArrayCount(_ raw: Any?) -> Int {
    var value = raw
    if let s = value as? String, !s.isEmpty, let d = s.data(using: .utf8) {
        value = try? JSONSerialization.jsonObject(with: d)
    }
    if let arr = value as? [Any] { return arr.count }
    if let dict = value as? [String: Any] {
        for key in ["cards", "sessions", "items", "results"] {
            if let arr = dict[key] as? [Any] { return arr.count }
        }
    }
    return 0
}

/// Item de sheet pour ouvrir une tâche depuis Matières/Chapitre.
private struct TaskSheetItem: Identifiable {
    let id: String
    let table: String
    let row: [String: Any]
}

private extension Dictionary where Key == String, Value == Any {
    var subjectRowId: Int { J.int(self, "subject_id") }
    var lessonRowId: Int { J.int(self, "lesson_id") }
    var templateRowId: Int { J.int(self, "template_id") }
}

// MARK: - Subject detail

struct SubjectDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let subject: [String: Any]
    let onPickChapter: ([String: Any]?) -> Void
    @State private var editing = false
    @State private var newChapter = false
    @State private var newChapterTemplate: [String: Any]? = nil
    @State private var confirmDelete = false
    @State private var showSynthesis = false
    @State private var showEvaluation = false
    @State private var showExamTemplates = false
    @State private var showQuiz = false
    @State private var showSubjectErrors = false
    @State private var selectedTask: TaskSheetItem? = nil
    @State private var query = ""
    /// Onglet matière : content / readings / calculator / converter —
    /// comme state.subjectTab web, filtré par les flags has_*.
    @State private var subjectTab = "content"

    // Flags outillage par matière (settings → toggles, synchronisés web).
    private var hasReadings: Bool { WorkspaceStore.flagOn(subject["has_readings"]) }
    private var hasCalculator: Bool { WorkspaceStore.flagOn(subject["has_calculator"]) }
    private var hasConverter: Bool { WorkspaceStore.flagOn(subject["has_converter"]) }

    private var chapters: [[String: Any]] {
        store.chaptersOf(J.int(subject, "subject_id"))
    }

    private var subjectErrors: [SubjectErrorEntry] {
        SubjectErrorJournal.entries(subjects: [subject], chapters: chapters,
                                    subjectId: J.int(subject, "subject_id"))
    }
    private var weeklySubjectErrorCount: Int {
        SubjectErrorJournal.entries(subjects: [subject], chapters: chapters,
                                    subjectId: J.int(subject, "subject_id"), weekOnly: true).count
    }

    /// Chapitres filtrés par la recherche de la barre du haut — les livres
    /// (is_book) en sont exclus : ils vivent dans l'onglet « Lectures ».
    private var visibleChapters: [[String: Any]] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = chapters.filter { !WorkspaceStore.flagOn($0["is_book"]) }
        guard !q.isEmpty else { return all }
        return all.filter {
            J.str($0, "lesson_name").lowercased().contains(q)
        }
    }

    /// Livres de la matière (is_book) — onglet « Lectures », seulement si
    /// has_readings est activé dans les réglages de la matière.
    private var bookChapters: [[String: Any]] {
        guard hasReadings else { return [] }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let books = chapters.filter { WorkspaceStore.flagOn($0["is_book"]) }
        guard !q.isEmpty else { return books }
        return books.filter { J.str($0, "lesson_name").lowercased().contains(q) }
    }

    /// Onglets visibles — même ordre que le web : Chapitres, Lectures,
    /// Calculatrice, Convertisseur.
    private var subjectTabs: [(key: String, label: String)] {
        var tabs: [(String, String)] = [("content", "Chapitres")]
        if hasReadings { tabs.append(("readings", "Lectures\(bookChapters.isEmpty ? "" : " · \(bookChapters.count)")")) }
        if hasCalculator { tabs.append(("calculator", "Calculatrice")) }
        if hasConverter { tabs.append(("converter", "Convertisseur")) }
        return tabs
    }
    private var activeTab: String {
        subjectTabs.contains { $0.key == subjectTab } ? subjectTab : "content"
    }

    /// Leçons globales (méthode permanente à l'année) — affichées à part.
    private var globalChapters: [[String: Any]] {
        visibleChapters.filter { J.str($0, "lesson_scope") == "global" }
    }
    private var datedChapters: [[String: Any]] {
        visibleChapters.filter { J.str($0, "lesson_scope") != "global" }
    }

    /// Bouton "+" nouveau chapitre — même apparence que celui des Matières.
    private var chapterAddControl: some View {
        let tpls = store.templatesOfKind("chapter")
        return Group {
            if tpls.isEmpty {
                Button { newChapterTemplate = nil; newChapter = true } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Ajouter un chapitre")
            } else {
                Menu {
                    Button { newChapterTemplate = nil; newChapter = true } label: {
                        Label("Nouveau chapitre", systemImage: "plus")
                    }
                    Divider()
                    ForEach(tpls, id: \.self.templateRowId) { t in
                        Button(J.str(t, "name")) {
                            newChapterTemplate = templatePayload(t)
                            newChapter = true
                        }
                    }
                    Divider()
                    ForEach(tpls, id: \.self.templateRowId) { t in
                        Button(J.str(t, "name"), role: .destructive) {
                            Task { await store.templateDelete(templateId: J.int(t, "template_id")) }
                        }
                    }
                } label: { Image(systemName: "plus") }
            }
        }
    }

    private func templatePayload(_ t: [String: Any]) -> [String: Any] {
        if let d = J.dict(t["payload"]) { return d }
        if let s = t["payload"] as? String, !s.isEmpty,
           let data = s.data(using: .utf8),
           let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return d
        }
        return [:]
    }

    /// Pièces jointes de la matière (attachements_id, JSON) — compteur
    /// pour le chip d'en-tête, comme attIds() côté site.
    private var subjectAttachmentCount: Int {
        jsonIdArrayCount(subject["attachements_id"])
    }

    /// Tâches liées à la matière — non terminées d'abord puis par date,
    /// sous-tâches exclues (même tri que renderSubjectDetail).
    private var subjectTasks: [(table: String, row: [String: Any])] {
        let sid = J.int(subject, "subject_id")
        return store.allRows()
            .filter {
                J.int($0.row, "subject_id") == sid && J.int($0.row, "parenttasks_id") == 0
            }
            .sorted { a, b in
                let da = J.rowDone(a.row, a.table) ? 1 : 0
                let db = J.rowDone(b.row, b.table) ? 1 : 0
                if da != db { return da < db }
                let ka = J.str(a.row, "next_date").isEmpty ? J.str(a.row, "remind_date") : J.str(a.row, "next_date")
                let kb = J.str(b.row, "next_date").isEmpty ? J.str(b.row, "remind_date") : J.str(b.row, "next_date")
                return ka.isEmpty ? kb.isEmpty ? true : false : (kb.isEmpty ? false : ka < kb)
            }
    }

    /// En-tête fixe : identité matière, synthèse, onglets d'outillage.
    private var headerArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            // En-tête matière
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    SubjectIcon(subject: subject, store: store, size: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(J.str(subject, "subject_name")).font(.title2.weight(.bold))
                        HStack(spacing: 6) {
                            Text("\(chapters.count) chapitre\(chapters.count > 1 ? "s" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                            if !J.str(subject, "ed_subject_code").isEmpty {
                                Text(J.str(subject, "ed_subject_code"))
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(AppTheme.uiAccent.opacity(0.12), in: Capsule())
                                    .foregroundStyle(AppTheme.uiAccent)
                            }
                            if !J.str(subject, "ed_subject_name").isEmpty {
                                Text("ED · \(J.str(subject, "ed_subject_name"))")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            if subjectAttachmentCount > 0 {
                                Label("\(subjectAttachmentCount)", systemImage: "paperclip")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            if !J.str(subject, "teacher_notes").isEmpty {
                                Label("attentes prof", systemImage: "graduationcap")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))

            // Synthèse de la matière
            Button { showSynthesis = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title3).foregroundStyle(AppTheme.uiAccent)
                        .frame(width: 30, height: 30)
                        .background(AppTheme.uiAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Synthèse de la matière").font(.subheadline.weight(.semibold))
                        Text("Résumé, exercices ou flashcards sur toute la matière")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(AppTheme.uiAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.uiAccent.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button { showSubjectErrors = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.title3).foregroundStyle(AppTheme.uiAccent)
                        .frame(width: 30, height: 30)
                        .background(AppTheme.uiAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Journal des erreurs · \(subjectErrors.count)").font(.subheadline.weight(.semibold))
                        Text("\(weeklySubjectErrorCount) cette semaine · erreurs de la matière et des chapitres")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Outils matière — mêmes blocs que « Synthèse de la matière »
            // (fond accent, contour, icône), deux par ligne.
            HStack(spacing: 10) {
                Button { showQuiz = true } label: {
                    subjectToolBlock(icon: "sparkles", title: "Quiz en direct")
                }
                .buttonStyle(.plain)
                let tplCount = EvaluationSheet.parseSubjectTemplates(subject).count
                Button { showExamTemplates = true } label: {
                    subjectToolBlock(
                        icon: "list.clipboard",
                        title: "Méthodes d'apprentissage\(tplCount > 0 ? " · \(tplCount)" : "")")
                }
                .buttonStyle(.plain)
            }

            // Onglets outillage — visibles seulement si la matière active
            // au moins un flag (has_readings / has_calculator / has_converter).
            if subjectTabs.count > 1 {
                GlassPicker(
                    items: subjectTabs.map { (icon: nil as String?, title: $0.label) },
                    selection: Binding(
                        get: { subjectTabs.firstIndex { $0.key == activeTab } ?? 0 },
                        set: { subjectTab = subjectTabs[$0].key }
                    ),
                    accent: store.theme.accent
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    /// Bloc outil matière — même habillage que « Synthèse de la matière » :
    /// icône sur fond accent, titre, carte teintée + contour.
    private func subjectToolBlock(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.uiAccent)
                .frame(width: 30, height: 30)
                .background(AppTheme.uiAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(AppTheme.uiAccent.opacity(0.35), lineWidth: 1))
    }

    /// Section « CHAPITRES » — leçons globales puis chapitres datés.
    private var chaptersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(activeTab == "readings" ? "LECTURES" : "CHAPITRES").eyebrowStyle
                Spacer()
            }
            let rows = activeTab == "readings" ? bookChapters : visibleChapters
            if rows.isEmpty {
                Text(activeTab == "readings"
                     ? "Aucun livre — marque un chapitre comme « Lecture (livre) » dans son éditeur."
                     : (query.isEmpty ? "Aucun chapitre — ajoute le premier avec +." : "Aucun résultat pour « \(query) »."))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            if activeTab != "readings" && !globalChapters.isEmpty {
                Text("LEÇONS GLOBALES")
                    .font(.system(size: 10, weight: .bold)).tracking(0.8)
                    .foregroundStyle(Color.yellow.opacity(0.8))
                ForEach(globalChapters, id: \.self.lessonRowId) { c in
                    chapterRow(c)
                }
            }
            if activeTab != "readings" && !datedChapters.isEmpty {
                if !globalChapters.isEmpty {
                    Text("CHAPITRES")
                        .font(.system(size: 10, weight: .bold)).tracking(0.8)
                        .foregroundStyle(.secondary)
                }
                ForEach(datedChapters, id: \.self.lessonRowId) { c in
                    chapterRow(c)
                }
            }
            if activeTab == "readings" {
                ForEach(bookChapters, id: \.self.lessonRowId) { c in
                    chapterRow(c)
                }
            }
            // Tâches liées à la matière — section « Tâches » du site,
            // uniquement dans l'onglet Chapitres.
            if activeTab == "content" && !subjectTasks.isEmpty {
                Text("TÂCHES")
                    .font(.system(size: 10, weight: .bold)).tracking(0.8)
                    .foregroundStyle(.secondary)
                ForEach(Array(subjectTasks.enumerated()), id: \.offset) { _, entry in
                    TaskRow(entry: entry, store: store, showDate: true) {
                        selectedTask = TaskSheetItem(
                            id: "\(entry.table)-\(J.int(entry.row, "task_id"))",
                            table: entry.table, row: entry.row)
                    }
                }
            }
        }
    }

    var body: some View {
        Group {
            VStack(spacing: 0) {
                if activeTab == "calculator" {
                    headerArea
                    CalculatorPane(store: store)
                        .padding(.top, 12)
                } else if activeTab == "converter" {
                    headerArea
                    ConverterPane(store: store)
                        .padding(.top, 12)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            chaptersSection
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                    }
                    .scrollContentBackground(.hidden)
                    .softTopScrollEdge()
                    .topScrollEdgeBar {
                        headerArea
                    }
                }
            }
            .background(store.theme.backgroundView())
            // Titre vide : le nom de la matière est déjà affiché dans
            // l'en-tête juste en dessous (icône + nom).
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                NavBackToolbarItem { onPickChapter(nil) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    chapterAddControl
                    NavSearchField(text: $query)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Modifier la matière") { editing = true }
                        Button("Quiz en direct") { showQuiz = true }
                        Button("Templates d'évaluation") { showExamTemplates = true }
                        Button("Nouvelle évaluation") { showEvaluation = true }
                        Button("Supprimer la matière", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .alert("Supprimer la matière", isPresented: $confirmDelete) {
                Button("Supprimer", role: .destructive) {
                    Task {
                        await store.deleteSubject(subjectId: J.int(subject, "subject_id"))
                        onPickChapter(nil)
                    }
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Tous les chapitres de « \(J.str(subject, "subject_name")) » seront aussi supprimés.")
            }
            .sheet(isPresented: $editing) {
                SubjectEditorView(store: store, subject: subject) { editing = false }
            }
            .sheet(isPresented: $newChapter) {
                ChapterEditorView(store: store, chapter: nil, prefill: newChapterTemplate) {
                    newChapter = false
                    newChapterTemplate = nil
                }
            }
            .sheet(isPresented: $showSynthesis) {
                GlobalSynthesisView(store: store, subjectId: J.int(subject, "subject_id"),
                                    subjectName: J.str(subject, "subject_name"))
            }
            .sheet(isPresented: $showSubjectErrors) {
                SubjectErrorsSheet(store: store, subjectId: J.int(subject, "subject_id"))
            }
            .sheet(isPresented: $showEvaluation) {
                EvaluationSheet(store: store, presetSubject: subject)
            }
            .sheet(isPresented: $showExamTemplates) {
                SubjectExamTemplatesSheet(store: store, subject: subject)
            }
            .sheet(isPresented: $showQuiz) {
                LumaQuizSheet(store: store, subject: subject, chapters: chapters)
            }
            .sheet(item: $selectedTask) { item in
                TaskDetailView(store: store, table: item.table, row: item.row) {
                    selectedTask = nil
                }
            }
            .background { InteractivePopEnabler() }
        }
    }

    private func chapterRow(_ c: [String: Any]) -> some View {
        return Button { onPickChapter(c) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SubjectIcon(subject: subject, store: store, size: 30)
                    Text(J.str(c, "lesson_name")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
                // chapterRowHTML() du site : description puis tous les chips.
                let desc = J.str(c, "lesson_description")
                if !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                ChapterStatusChips(chapter: c)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Tous les chips de statut d'un chapitre — chapterChipsHTML() du site :
/// portée, type, dates, cours, flashcards, maîtrise, lacunes, séances,
/// tests, pièces jointes, méthodes, attentes prof. Utilisé dans les
/// lignes de la liste matière et dans l'en-tête du chapitre.
private struct ChapterStatusChips: View {
    let chapter: [String: Any]

    private var mastery: Int? {
        var raw: Any? = chapter["mastery"]
        if let s = raw as? String, let d = s.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { raw = j }
        guard let m = raw as? [String: Any] else { return nil }
        let avg = (m["avg"] as? Double) ?? (m["avg"] as? Int).map { Double($0) } ?? (m["avg"] as? NSNumber)?.doubleValue
        return avg.map { Int(min(100, max(0, $0.rounded()))) }
    }

    private var flashcardCounts: (total: Int, due: Int) {
        let today = J.todayKey()
        let cards = ChapterDetailView.flashcards(of: chapter).filter { !J.str($0, "front").isEmpty }
        let due = cards.filter { card in
            let d = J.str(card, "due")
            return d.isEmpty || !d.hasPrefix("20") || d <= today
        }.count
        return (cards.count, due)
    }

    private var attachmentCount: Int {
        jsonIdArrayCount(chapter["linked_files"]) + jsonIdArrayCount(chapter["attachements_id"])
    }

    var body: some View {
        FlowLayout(spacing: 6) {
            if J.str(chapter, "lesson_scope") == "global" { chip("leçon globale", tint: .yellow) }
            if J.bool(chapter, "is_method") { chip("méthode") }
            if J.bool(chapter, "is_yearly") { chip("annuel") }
            if J.bool(chapter, "is_book") { chip("lecture") }
            if J.bool(chapter, "awaiting_evaluation") { chip("éval en attente", tint: .orange) }
            if let d = J.date(chapter, "tests_date") { chip("test \(J.fmtDate(d))", tint: AppTheme.uiAccent) }
            if let d = J.date(chapter, "session_date") { chip("séance \(J.fmtDate(d))") }
            if !WorkspaceStore.courseDays(of: chapter).isEmpty {
                chip("cours ✓", tint: AppTheme.uiAccent)
            } else {
                chip("pas de cours")
            }
            let fc = flashcardCounts
            if fc.total > 0 { chip("flashcards", tint: fc.due > 0 ? .orange : nil) }
            if fc.due > 0 { chip("\(fc.due) ⚡", tint: .orange) }
            if let m = mastery {
                chip("\(m) %", tint: m < 40 ? AppTheme.uiDanger : m < 65 ? .orange : AppTheme.uiAccent)
            }
            let gaps = jsonArrayCount(chapter["gaps"])
            if gaps > 0 { chip("\(gaps) lacune\(gaps > 1 ? "s" : "") ⚠", tint: AppTheme.uiDanger) }
            let plan = jsonArrayCount(chapter["review_plan"])
            if plan > 0 { chip("\(plan) ↻") }
            let results = jsonArrayCount(chapter["tests_results"])
            if results > 0 { chip("\(results) ✎") }
            if attachmentCount > 0 { chip("\(attachmentCount) 📎") }
            let methods = jsonArrayCount(chapter["methods"])
            if methods > 0 { chip("\(methods) 🧠") }
            if !J.str(chapter, "teacher_notes").isEmpty { chip("🎓", tint: .purple) }
        }
    }

    private func chip(_ text: String, tint: Color? = nil) -> some View {
        let color = tint ?? .secondary
        return Text(text).font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tint == nil ? Color.white.opacity(0.10) : color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Chapter detail

struct ChapterDetailView: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var deleteName = ""
    @State private var revealed: Set<Int> = []
    @State private var reviewOpen = false
    @State private var askOpen = false
    @State private var askQuestion = ""
    @State private var askAnswer = ""
    @State private var askCategories: [String: Any] = [:]
    @State private var askCategory = "basic"
    @State private var askModel = ""
    @State private var askQuota = ""
    @State private var showAskPreferences = false
    @AppStorage("ai.chat.style") private var chatStyle = "balanced"
    @AppStorage("ai.chat.detail") private var chatDetail = "balanced"
    @AppStorage("ai.chat.language") private var chatLanguage = "auto"
    @AppStorage("ai.chat.presentation") private var chatPresentation = "structured"
    @AppStorage("ai.chat.customInstructions") private var chatCustomInstructions = ""
    @State private var aiBusy: String? = nil
    @State private var aiStatus = ""
    @State private var aiError: String? = nil
    @State private var showRunner = false
    @State private var runnerSession: [String: Any]? = nil
    @State private var pendingSession: [String: Any]? = nil
    @State private var pendingActivity = "exercise"
    @State private var showResumeChoice = false
    @State private var showExerciseSetup = false
    @State private var showTestSetup = false
    @State private var showActivitiesChoice = false
    @State private var courseReader = false
    @State private var importLesson = false
    @State private var methodLibrary = false
    @State private var showQuiz = false
    @State private var learnMaterialKey: String? = nil
    @State private var spacedReview = false
    @State private var examPlan = false
    @State private var editCourse = false
    @State private var globalSynthesis = false
    @State private var visualsTab: Int? = nil
    @State private var lexiconOpen = false
    @State private var errorsOpen = false
    @State private var subjectErrorsOpen = false
    @State private var subjectErrorsWeekOnly = false
    @State private var subjectErrorsAllSubjects = false
    @State private var exportOpen = false
    @State private var sessionCount = 0
    @State private var pointsTotal = 0
    @State private var attFiles: [String: [String: Any]] = [:] // nodeId -> {name,size,path,source,remote_path}
    @State private var attachmentError: String?
    @State private var attShareURL: URL? = nil
    @State private var restorableJobId: Int? = nil
    @State private var selectedTask: TaskSheetItem? = nil

    private var courseDaysEmpty: Bool {
        WorkspaceStore.courseDays(of: chapter).isEmpty
    }

    private var lexiconCount: Int { ChapterLexicon.count(chapter) }
    private var errorLog: ChapterErrorLog { ChapterErrorLog.parse(chapter) }

    private var askCategoryNames: [String] {
        let rows = J.dict(askCategories["categorizedModels"]) ?? [:]
        return rows.keys.filter { $0 != "pictures" && !J.array(rows[$0]).isEmpty }.sorted()
    }

    private var askModels: [AIChatModel] {
        let rows = J.dict(askCategories["categorizedModels"]) ?? [:]
        return J.array(rows[askCategory]).compactMap { row in
            let id = J.str(row, "id")
            guard !id.isEmpty else { return nil }
            return AIChatModel(id: id, name: J.str(row, "name"), brand: J.str(row, "brand"),
                               provider: J.optStr(row, "provider") ?? "workers",
                               nativeId: J.optStr(row, "nativeId") ?? id,
                               limits: J.str(row, "limitSummary"))
        }
    }

    private var selectedAskModel: AIChatModel? {
        askModels.first { $0.id == askModel } ?? askModels.first
    }

    private var askPreferences: [String: Any] {
        ["style": chatStyle, "detail": chatDetail, "language": chatLanguage,
         "presentation": chatPresentation,
         "customInstructions": String(chatCustomInstructions.prefix(1600))]
    }

    /// Due-first SM-2 stats for the review button label.
    private var flashcardStats: (total: Int, due: Int) {
        let today = J.todayKey()
        let iso = try? NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)
        let cards = Self.flashcards(of: chapter).filter { !J.str($0, "front").isEmpty }
        let due = cards.filter { card in
            let d = J.str(card, "due")
            guard !d.isEmpty, iso?.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) != nil else { return true }
            return d <= today
        }.count
        return (cards.count, due)
    }

    // MARK: - AI actions (learning worker)

    private func chapterId() -> Int { J.int(chapter, "lesson_id") }

    /// Tâches liées au chapitre — même filtre/triest que la section
    /// « Tâches » de la page chapitre du site.
    private var chapterTasks: [(table: String, row: [String: Any])] {
        let cid = chapterId()
        return store.allRows()
            .filter {
                J.int($0.row, "chapter_id") == cid && J.int($0.row, "parenttasks_id") == 0
            }
            .sorted { a, b in
                let da = J.rowDone(a.row, a.table) ? 1 : 0
                let db = J.rowDone(b.row, b.table) ? 1 : 0
                if da != db { return da < db }
                let ka = J.str(a.row, "next_date").isEmpty ? J.str(a.row, "remind_date") : J.str(a.row, "next_date")
                let kb = J.str(b.row, "next_date").isEmpty ? J.str(b.row, "remind_date") : J.str(b.row, "next_date")
                return ka.isEmpty ? kb.isEmpty : ka < kb
            }
    }

    private var chapterTasksPanel: some View {
        Group {
            if !chapterTasks.isEmpty {
                ChapterPanel(eyebrow: "SUIVI", title: "Tâches liées") {
                    ForEach(Array(chapterTasks.enumerated()), id: \.offset) { _, entry in
                        TaskRow(entry: entry, store: store, showDate: true) {
                            selectedTask = TaskSheetItem(
                                id: "\(entry.table)-\(J.int(entry.row, "task_id"))",
                                table: entry.table, row: entry.row)
                        }
                    }
                }
            }
        }
    }

    /// Même flux que runCourseGeneration() web : reprise de job, with_diagram
    /// selon le flag matière, regenerate si un cours généré existe, puis
    /// proposition de restauration de la version archivée.
    private func generateCourse() async {
        aiBusy = "course"; aiError = nil
        defer { aiBusy = nil }
        do {
            let subjectId = J.int(chapter, "subject_id")
            let result = try await store.generateCourse(
                lessonId: chapterId(),
                withDiagram: store.subjectDiagramAllowed(subjectId),
                regenerate: WorkspaceStore.hasGeneratedCourse(chapter),
                onStatus: { aiStatus = $0 }
            )
            aiStatus = ""
            if result.canRestore { restorableJobId = result.jobId }
            await store.loadAll()
        } catch {
            aiError = error.localizedDescription
            aiStatus = ""
        }
    }

    /// « Restaurer la version précédente » — proposé après une régénération
    /// qui a archivé l'ancien cours (course-restore, comme sur le web).
    private func restorePreviousCourse() async {
        guard let jobId = restorableJobId else { return }
        do {
            try await store.restoreCourse(jobId: jobId)
            restorableJobId = nil
            await store.loadAll()
        } catch {
            aiError = error.localizedDescription
        }
    }

    private func generateFlashcards() async {
        aiBusy = "flashcards"; aiStatus = "Génération des flashcards…"; aiError = nil
        defer { aiBusy = nil }
        do {
            _ = try await store.api.learning("flashcards", ["lesson_id": chapterId()])
            aiStatus = ""
            await store.loadAll()
        } catch {
            aiError = error.localizedDescription
            aiStatus = ""
        }
    }

    private func generateActivities(instantOnly: Bool = false) async {
        aiBusy = "activities"; aiStatus = "Génération des activités…"; aiError = nil
        defer { aiBusy = nil }
        do {
            _ = try await store.api.learning("activities", [
                "lesson_id": chapterId(), "count": 10,
                "keyboard_input": !instantOnly,
            ])
            aiStatus = ""
            await store.loadAll()
        } catch {
            aiError = error.localizedDescription
            aiStatus = ""
        }
    }

    private func askAI() async {
        let q = askQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        aiBusy = "ask"; aiError = nil
        defer { aiBusy = nil }
        do {
            var payload: [String: Any] = ["lesson_id": chapterId(), "question": q,
                                          "preferences": askPreferences]
            if let model = selectedAskModel?.id { payload["model"] = model }
            let res = try await store.api.learning("ask", payload)
            askAnswer = J.str(res, "answer")
        } catch {
            aiError = error.localizedDescription
        }
    }

    private func loadAskModels() async {
        askCategories = (try? await store.api.aiCategories()) ?? [:]
        let names = askCategoryNames
        askCategory = names.contains("basic") ? "basic" : (names.first ?? "basic")
        if let model = selectedAskModel { askModel = model.id }
    }

    private func methodIdSet(_ v: Any?) -> Set<Int> {
        guard let s = v as? String, !s.isEmpty,
              let data = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return Set(arr.compactMap { ($0 as? NSNumber)?.intValue })
    }

    private func csvIdSet(_ s: String) -> Set<Int> {
        Set(s.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
    }

    /// lines-type JSON columns → array of strings.
    private func linkLines(_ raw: String) -> [String] {
        guard !raw.isEmpty else { return [] }
        if let data = raw.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
            return arr.filter { !$0.isEmpty }
        }
        return raw.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Parse the `flashcards` JSON column → [{front, back, ...}].
    static func flashcards(of chapter: [String: Any]) -> [[String: Any]] {
        let raw = J.str(chapter, "flashcards")
        guard !raw.isEmpty, raw != "[]",
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let dict = json as? [String: Any], let cards = dict["cards"] as? [[String: Any]] { return cards }
        if let arr = json as? [[String: Any]] { return arr }
        return []
    }

    // MARK: - Dashboard data (mirrors chapterDashboardHTML)

    private var masteryValue: Int? {
        var raw: Any? = chapter["mastery"]
        if let s = raw as? String, let d = s.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { raw = j }
        guard let m = raw as? [String: Any] else { return nil }
        let avg = (m["avg"] as? Double) ?? (m["avg"] as? Int).map { Double($0) } ?? (m["avg"] as? NSNumber)?.doubleValue
        guard let avg else { return nil }
        return Int(min(100, max(0, avg.rounded())))
    }

    private var quizCount: Int {
        let raw = J.str(chapter, "tests")
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let acts = json["activities"] as? [Any] else { return 0 }
        return acts.count
    }

    private var hasSources: Bool {
        !J.str(chapter, "raw_lessons").isEmpty
            || !J.str(chapter, "raw_recorded_lessons").isEmpty
            || !J.str(chapter, "body").isEmpty
    }

    private var coursePreview: String {
        guard let latest = WorkspaceStore.courseDays(of: chapter).first else { return "" }
        let c = latest.content
        return c.count > 700 ? String(c.prefix(700)) + "…" : c
    }

    // MARK: - Sessions (same flow as ChapterLearningSection)

    private func startSession(_ activity: String, options: [String: Any] = [:], method: String? = nil) {
        aiBusy = activity; aiError = nil
        aiStatus = [
            "exercise": "Génération des exercices…",
            "test": "Génération de l'examen…",
            "review": "Préparation de la révision…",
            "guided": "Préparation de la séance…",
        ][activity] ?? "Préparation de la séance…"
        Task {
            defer { aiBusy = nil; aiStatus = "" }
            do {
                var payload: [String: Any] = [
                    "lesson_id": chapterId(),
                    "activity_type": activity,
                ]
                for (key, value) in options { payload[key] = value }
                if let method { payload["method"] = method }
                let result = try await store.api.learning("session-start", payload)
                if J.bool(result, "requires_choice"), let session = J.dict(result["session"]) {
                    pendingSession = session
                    pendingActivity = activity
                    showResumeChoice = true
                } else if let session = J.dict(result["session"]) {
                    runnerSession = session
                    showRunner = true
                } else {
                    throw APIClient.APIError.badResponse
                }
            } catch {
                aiError = error.localizedDescription
            }
        }
    }

    private func resumePending() {
        guard let pendingSession else { return }
        runnerSession = pendingSession
        showRunner = true
    }

    private func discardPendingAndRestart() {
        guard let pendingSession else { return }
        let activity = pendingActivity
        let method = J.str(pendingSession, "method")
        Task {
            do {
                _ = try await store.api.learning("session-discard", ["session_id": J.str(pendingSession, "id")])
                startSession(activity, method: method.isEmpty ? nil : method)
            } catch {
                aiError = error.localizedDescription
            }
        }
    }

    /// Chapitres liables aux exercices (focus_lesson_id) — tous les chapitres,
    /// libellé "nom — matière". Le backend combine méthode + chapitre ciblé.
    private var focusChapterOptions: [(id: Int, label: String)] {
        let subjectNames = Dictionary(
            store.subjects.map { (J.int($0, "subject_id"), J.str($0, "subject_name")) },
            uniquingKeysWith: { first, _ in first }
        )
        return store.chapters.compactMap { c in
            let id = J.int(c, "lesson_id")
            guard id > 0 else { return nil }
            let name = J.str(c, "lesson_name")
            let subj = subjectNames[J.int(c, "subject_id")] ?? ""
            return (id, subj.isEmpty ? name : "\(name) — \(subj)")
        }
    }

    private func refreshStats() async {
        do {
            let result = try await store.api.learning("sessions", ["lesson_id": chapterId()])
            sessionCount = J.int(result, "session_count")
            pointsTotal = J.int(result, "points_total")
        } catch {}
    }

    /// Route a picked review method (mirrors openReviewMenu + openLearnSession).
    private func pickMethod(_ m: ReviewMethod) {
        switch m.key {
        case "flashcards":
            if Self.flashcards(of: chapter).isEmpty { aiError = "Aucune flashcard — génère-les d'abord."; return }
            reviewOpen = true
        case "activities":
            if quizCount == 0 { aiError = "Aucune activité — génère-les d'abord."; return }
            showTestSetup = true
        case "spaced":
            spacedReview = true
        case "global_synthesis":
            globalSynthesis = true
        case "error_journal":
            subjectErrorsWeekOnly = false
            subjectErrorsAllSubjects = false
            subjectErrorsOpen = true
        case "weekly_errors":
            subjectErrorsWeekOnly = true
            subjectErrorsAllSubjects = true
            subjectErrorsOpen = true
        default:
            if m.gen {
                learnMaterialKey = m.key
            } else {
                startSession("guided", method: m.key)
            }
        }
    }


    var body: some View {
        chapterSheets2(
            chapterSheets(
                chapterAlerts(
                    chapterChrome(chapterList)
                )
            )
        )
        .aiLoading(aiBusy != nil, title: aiBusyTitle,
                   status: aiStatus.isEmpty ? nil : aiStatus)
        .background { InteractivePopEnabler() }
    }

    /// Liste déroulante du chapitre — extraite du body pour le type-check.
    private var chapterList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                overviewPanel
                metricsGrid
                coursePanel
                pathPanel
                ChapterSessionsPanel(store: store, chapter: chapter)
                evaluationPanel
                methodPanel
                helpPanel
                infoPanel
                chapterTasksPanel
                ForEach(Array(chapterLinks.enumerated()), id: \.offset) { _, link in
                    linksPanel(link.0, link.1)
                }
                attachmentsPanel
                if !J.str(chapter, "teacher_notes").isEmpty {
                    notesPanel("Notes de la prof", J.str(chapter, "teacher_notes"))
                }
                if !J.str(chapter, "comments").isEmpty {
                    notesPanel("Commentaires", J.str(chapter, "comments"))
                }
                if !J.str(chapter, "ai_comments").isEmpty {
                    notesPanel("Commentaire IA", J.str(chapter, "ai_comments"), markdown: true)
                }
                flashcardsPanel
                if let aiError {
                    Text(aiError).font(.caption).foregroundStyle(AppTheme.uiDanger)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.uiDanger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(16)
        }
        .softTopScrollEdge()
    }

    /// Barre de navigation du chapitre — extraite pour le type-check.
    private func chapterChrome<V: View>(_ v: V) -> some View {
        v
            .background(store.theme.backgroundView())
            .navigationTitle("Chapitre")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                NavBackToolbarItem { onClose() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Modifier") { editing = true }
                        Button("Quiz en direct") { showQuiz = true }
                        Button("Supprimer", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
    }

    /// Alerte de suppression, tâche de fond et dialogues de séance —
    /// extrait pour le type-check.
    private func chapterAlerts<V: View>(_ v: V) -> some View {
        v
            .alert("Confirmation de suppression", isPresented: $confirmDelete) {
                TextField("Nom du chapitre", text: $deleteName)
                Button("Supprimer", role: .destructive) {
                    guard deleteName == J.str(chapter, "lesson_name") else { return }
                    Task {
                        await store.deleteChapter(lessonId: J.int(chapter, "lesson_id"))
                        onClose()
                    }
                }
                Button("Annuler", role: .cancel) { deleteName = "" }
            } message: {
                Text("Tape le nom exact du chapitre pour confirmer : « \(J.str(chapter, "lesson_name")) »")
            }
            .task {
                await refreshStats()
                await refreshAttachments()
                await loadAskModels()
            }
            .confirmationDialog(
                "Une séance existe déjà",
                isPresented: $showResumeChoice,
                titleVisibility: .visible
            ) {
                Button("Reprendre") { resumePending() }
                Button("Supprimer et recommencer", role: .destructive) { discardPendingAndRestart() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Reprenez la progression sauvegardée ou supprimez-la pour recommencer.")
            }
            .confirmationDialog(
                "Générer les activités",
                isPresented: $showActivitiesChoice,
                titleVisibility: .visible
            ) {
                Button("Avec saisie clavier") { Task { await generateActivities(instantOnly: false) } }
                Button("Correction instantanée") { Task { await generateActivities(instantOnly: true) } }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Questions avec saisie au clavier (texte libre) ou uniquement des formats à correction instantanée — réponses, indices et justifications pré-calculés, aucune latence.")
            }
    }

    /// Premier lot de sheets du chapitre — extrait pour le type-check.
    private func chapterSheets<V: View>(_ v: V) -> some View {
        v
            .sheet(isPresented: $editing) {
                ChapterEditorView(store: store, chapter: chapter) { editing = false }
            }
            .sheet(isPresented: $reviewOpen) {
                FlashcardReviewSheet(store: store, chapter: chapter)
            }
            .sheet(isPresented: $showRunner) {
                if let runnerSession {
                    LearningSessionRunnerView(store: store, session: runnerSession) {
                        Task {
                            await store.loadAll()
                            await refreshStats()
                        }
                    }
                }
            }
            .sheet(isPresented: $showExerciseSetup) {
                ExerciseSetupSheet(focusChapters: focusChapterOptions) { count, maxMinutes, difficulty, focusId, keyboardInput in
                    var options: [String: Any] = ["count": count, "difficulty": difficulty, "keyboard_input": keyboardInput]
                    if let maxMinutes { options["max_minutes"] = maxMinutes }
                    if focusId > 0 { options["focus_lesson_id"] = focusId }
                    startSession("exercise", options: options)
                }
            }
            .sheet(isPresented: $showTestSetup) {
                TestSetupSheet(quizCount: quizCount) { notation, maxMinutes, keyboardInput in
                    var options: [String: Any] = ["notation": notation, "keyboard_input": keyboardInput]
                    if let maxMinutes { options["max_minutes"] = maxMinutes }
                    startSession("test", options: options, method: "mock_exam")
                }
            }
            .sheet(isPresented: $courseReader) {
                CourseReaderView(store: store, chapter: chapter)
            }
            .sheet(isPresented: $importLesson) {
                ImportLessonSheet(store: store, chapter: chapter) {
                    Task { await store.loadAll(); await refreshStats() }
                }
            }
            .sheet(isPresented: $methodLibrary) {
                MethodLibrarySheet(store: store, chapter: chapter, onPick: pickMethod)
            }
            .sheet(isPresented: $showQuiz) {
                // Portée verrouillée sur ce chapitre ; la matière parente
                // sert juste au titre de la sheet.
                let subjectId = J.int(chapter, "subject_id")
                let subject = store.subjects.first { J.int($0, "subject_id") == subjectId }
                    ?? ["subject_id": subjectId]
                LumaQuizSheet(store: store, subject: subject, chapter: chapter)
            }
    }

    /// Second lot de sheets du chapitre — extrait pour le type-check.
    private func chapterSheets2<V: View>(_ v: V) -> some View {
        v
            .sheet(isPresented: Binding(
                get: { learnMaterialKey != nil },
                set: { if !$0 { learnMaterialKey = nil } }
            )) {
                if let key = learnMaterialKey {
                    LearnMaterialView(store: store, chapter: chapter, methodKey: key)
                }
            }
            .sheet(isPresented: $spacedReview) {
                SpacedReviewSheet(store: store, chapter: chapter)
            }
            .sheet(isPresented: $examPlan) {
                ExamPlanSheet(store: store, chapter: chapter)
            }
            .sheet(isPresented: $editCourse) {
                EditCourseSheet(store: store, chapter: chapter)
            }
            .sheet(isPresented: $globalSynthesis) {
                GlobalSynthesisView(store: store, subjectId: J.int(chapter, "subject_id"))
            }
            .sheet(isPresented: $showAskPreferences) {
                AIChatPreferencesSheet(style: $chatStyle, detail: $chatDetail,
                                       language: $chatLanguage, presentation: $chatPresentation,
                                       customInstructions: $chatCustomInstructions)
            }
            .sheet(item: Binding(
                get: { visualsTab.map { VisualsTab(id: $0) } },
                set: { visualsTab = $0?.id }
            )) { t in
                ChapterVisualsSheet(chapter: chapter, initialTab: t.id)
            }
            .sheet(isPresented: $lexiconOpen) {
                ChapterLexiconSheet(store: store, chapter: chapter) {
                    Task { await store.loadAll() }
                }
            }
            .sheet(isPresented: $errorsOpen) {
                ChapterErrorsSheet(store: store, chapter: chapter)
            }
            .sheet(isPresented: $subjectErrorsOpen) {
                SubjectErrorsSheet(store: store,
                                   subjectId: subjectErrorsAllSubjects ? nil : J.int(chapter, "subject_id"),
                                   initialWeekOnly: subjectErrorsWeekOnly)
            }
            .sheet(isPresented: $exportOpen) {
                ChapterExportSheet(store: store, chapter: chapter)
            }
            .sheet(item: Binding(
                get: { attShareURL.map { AttShareItem(url: $0) } },
                set: { attShareURL = $0?.url }
            )) { item in
                ActivityView(activityItems:[item.url]).onDisappear { try? FileManager.default.removeItem(at:item.url.deletingLastPathComponent()) }
            }
            .alert("Pièce jointe", isPresented:Binding(get:{ attachmentError != nil },set:{ if !$0 { attachmentError = nil } })) {
                Button("OK") { attachmentError = nil }
            } message: { Text(attachmentError ?? "") }
            .sheet(item: $selectedTask) { item in
                TaskDetailView(store: store, table: item.table, row: item.row) {
                    selectedTask = nil
                }
            }
    }

    /// Titre de l'écran de chargement IA selon l'opération en cours
    /// (aiBusy = "course" | "flashcards" | "activities" | "ask" | activity).
    private var aiBusyTitle: String {
        switch aiBusy ?? "" {
        case "course": return "Génération du cours"
        case "flashcards": return "Génération des flashcards"
        case "activities": return "Génération des activités"
        case "ask": return "Question à l'IA"
        case "exercise": return "Génération des exercices"
        case "test": return "Génération de l'examen"
        case "review": return "Préparation de la révision"
        case "guided": return "Préparation de la séance"
        default: return "Travail de l'IA"
        }
    }

    private struct AttShareItem: Identifiable { let id = UUID(); let url: URL }

    // MARK: - Dashboard panels (mirrors chapterDashboardHTML)

    private var overviewPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(store.subjectName(J.int(chapter, "subject_id")).uppercased()) / ESPACE DE TRAVAIL")
                .font(.system(size: 10, weight: .heavy)).tracking(1.2)
                .foregroundStyle(AppTheme.uiAccent)
            HStack(alignment: .top) {
                Text(J.str(chapter, "lesson_name")).font(.title2.weight(.bold))
                Spacer()
            }
            // Chips de statut — chapterChipsHTML() du site : portée, type,
            // dates, compteurs flashcards/lacunes/séances/tests/pièces.
            ChapterStatusChips(chapter: chapter)
            let desc = J.str(chapter, "lesson_description")
            if !desc.isEmpty {
                Text(desc).font(.callout).foregroundStyle(.secondary)
            }
            Button { courseReader = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: courseDaysEmpty ? "book" : "book.fill")
                        .font(.title3).foregroundStyle(AppTheme.uiAccent)
                        .frame(width: 30, height: 30)
                        .background(AppTheme.uiAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(courseDaysEmpty ? "Lire les notes ou générer le cours" : "Ouvrir le cours")
                            .font(.subheadline.weight(.semibold))
                        Text(courseDaysEmpty
                             ? "Pas encore de cours généré"
                             : "\(WorkspaceStore.courseDays(of: chapter).count) contenu(s) · lecture plein écran")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(AppTheme.uiAccent)
                }
                .padding(14)
                .background(AppTheme.uiAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppTheme.uiAccent.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ChapterMetricTile(
                title: "Maîtrise",
                value: masteryValue.map { "\($0) %" } ?? "—",
                detail: masteryValue == nil ? "Aucune notion évaluée" : "Moyenne des notions",
                progress: masteryValue.map { Double($0) / 100 }
            )
            ChapterMetricTile(
                title: "Séances",
                value: sessionCount > 0 ? "\(sessionCount)" : "—",
                detail: "\(pointsTotal) points cumulés"
            )
            ChapterMetricTile(
                title: "Flashcards dues",
                value: "\(flashcardStats.due)",
                detail: flashcardStats.total > 0
                    ? "\(flashcardStats.total) cartes · ouvrir la révision"
                    : "Aucune carte — à générer",
                action: { reviewOpen = true }
            )
            ChapterMetricTile(
                title: "Quiz disponibles",
                value: "\(quizCount)",
                detail: quizCount > 0 ? "Activités prêtes à lancer" : "Activités à générer"
            )
        }
    }

    private var coursePanel: some View {
        ChapterPanel(eyebrow: "CONTENU", title: "Cours récent") {
            let days = WorkspaceStore.courseDays(of: chapter)
            if let latest = days.first {
                Text(latest.day == "legacy" ? "Date inconnue" : latest.day)
                    .font(.caption.weight(.semibold)).foregroundStyle(AppTheme.uiAccent)
                MarkdownText(text: coursePreview, accent: AppTheme.uiAccent, font: .callout)
            } else {
                Text("Aucun cours généré pour ce chapitre.\(hasSources ? " Tes notes importées sont conservées — elles restent accessibles dans le lecteur de cours." : "")")
                    .font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("CONTENU & SUPPORTS").eyebrowStyle
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ChapterActionButton(icon: "square.and.arrow.up", title: "Importer le cours",
                                        desc: "PDF, photos, vocal ou texte") { importLesson = true }
                    ChapterActionButton(icon: "sparkles", title: courseDaysEmpty ? "Construire le cours" : "Reconstruire le cours",
                                        desc: "Organiser et compléter le contenu") { Task { await generateCourse() } }
                    ChapterActionButton(icon: "rectangle.on.rectangle",
                                        title: Self.flashcards(of: chapter).isEmpty ? "Générer des flashcards" : "Régénérer les flashcards",
                                        desc: "Créer les cartes à partir du cours") { Task { await generateFlashcards() } }
                    ChapterActionButton(icon: "checklist", title: "Générer des exercices",
                                        desc: "Créer quiz et activités") { showActivitiesChoice = true }
                }
                Text("VISUALISATIONS").eyebrowStyle
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ChapterActionButton(icon: "circle.hexagongrid", title: "Carte mentale",
                                        desc: J.optStr(chapter, "mind_card") != nil ? "Schéma arborescent du chapitre" : "Générée avec le cours") { visualsTab = 0 }
                    ChapterActionButton(icon: "rectangle.on.rectangle.slash", title: "Schéma animé",
                                        desc: J.optStr(chapter, "diagram") != nil ? "Diagramme du chapitre" : "Généré avec le cours") { visualsTab = 1 }
                }
                Text("LEXIQUE & ERREURS").eyebrowStyle
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ChapterActionButton(icon: "book.closed", title: "Lexique",
                                        desc: lexiconCount > 0 ? "\(lexiconCount) termes — définitions, notions, traductions" : "Définitions et vocabulaire du cours") { lexiconOpen = true }
                    if !errorLog.isEmpty {
                        ChapterActionButton(icon: "exclamationmark.triangle",
                                            title: "Erreurs (\(errorLog.entries.count))",
                                            desc: "Erreurs des séances, par degré") { errorsOpen = true }
                    }
                    ChapterActionButton(icon: "square.and.arrow.up", title: "Exporter",
                                        desc: "PDF ou image — cours, lexique, flashcards") { exportOpen = true }
                }
                if !hasSources {
                    Text("Importe d'abord une leçon (Modifier → Texte de la leçon) pour générer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if aiBusy != nil {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(aiStatus.isEmpty ? "Génération en cours…" : aiStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if restorableJobId != nil {
                    Button {
                        Task { await restorePreviousCourse() }
                    } label: {
                        Label("Restaurer la version précédente", systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
            }
        }
    }

    private var pathPanel: some View {
        ChapterPanel(eyebrow: "PARCOURS", title: "Travailler ce chapitre") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ChapterActionButton(icon: "graduationcap", title: "Apprendre",
                                    desc: "Tutorat guidé, notion par notion", prominent: true) { methodLibrary = true }
                ChapterActionButton(icon: "pencil.and.list.clipboard", title: "S'entraîner",
                                    desc: "Exercices avec corrections") { showExerciseSetup = true }
                ChapterActionButton(icon: "rectangle.stack", title: "Mémoriser",
                                    desc: "Flashcards à réviser") {
                    if Self.flashcards(of: chapter).isEmpty { methodLibrary = true } else { reviewOpen = true }
                }
                ChapterActionButton(icon: "checkmark.seal", title: "Se tester",
                                    desc: "Quiz et évaluation du cours") {
                if quizCount == 0 { aiError = "Aucune activité — génère-les d'abord." } else { showTestSetup = true }
            }
            }
        }
    }

    private var evaluationPanel: some View {
        ChapterPanel(eyebrow: "OBJECTIF", title: "Évaluation") {
            if let d = J.date(chapter, "tests_date") {
                Text("Prochain contrôle : \(J.fmtDate(d))")
                    .font(.subheadline)
            } else {
                Text("Aucun contrôle n'est planifié.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { examPlan = true } label: {
                    Label("Planifier", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    Task {
                        try? await store.updateChapter(lessonId: chapterId(),
                            fields: ["awaiting_evaluation": !J.bool(chapter, "awaiting_evaluation")])
                        await store.loadAll()
                    }
                } label: {
                    Text(J.bool(chapter, "awaiting_evaluation") ? "En attente" : "À évaluer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(J.bool(chapter, "awaiting_evaluation") ? .orange : AppTheme.uiAccent)
            }
        }
    }

    private var methodPanel: some View {
        Button { methodLibrary = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical")
                    .font(.title3).foregroundStyle(AppTheme.uiAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Toutes les méthodes de travail")
                        .font(.subheadline.weight(.semibold))
                    Text("Apprendre, réviser, tester, structurer — \(ReviewCatalog.categories.reduce(0) { $0 + $1.methods.count }) méthodes guidées par l'IA")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var helpPanel: some View {
        ChapterPanel(eyebrow: "ASSISTANCE", title: "Aide & gestion") {
            VStack(spacing: 8) {
                ChapterActionButton(icon: "message", title: "Questionner l'IA",
                                    desc: "À propos du cours") { askOpen.toggle(); if !askOpen { askAnswer = "" } }
                ChapterActionButton(icon: "sparkles", title: "Améliorer le cours",
                                    desc: "Réécriture assistée par l'IA") { editCourse = true }
                ChapterActionButton(icon: "square.and.pencil", title: "Modifier les données",
                                    desc: "Matière et paramètres") { editing = true }
                ChapterActionButton(icon: "calendar.badge.clock", title: "Révision espacée",
                                    desc: "Plan J0 → J+N par intervalles") { spacedReview = true }
            }
            if askOpen {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Type", selection: $askCategory) {
                            ForEach(askCategoryNames, id: \.self) { Text(askCategoryLabel($0)).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .onChange(of: askCategory) { _, _ in askModel = "" }
                        Spacer()
                        Button { showAskPreferences = true } label: {
                            Label("Personnaliser", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                    }
                    if let selected = selectedAskModel {
                        Picker("Modèle", selection: Binding(
                            get: { selected.id }, set: { askModel = $0 }
                        )) {
                            ForEach(askModels) { item in
                                Text("\(item.brand) · \(item.name)").tag(item.id)
                            }
                        }
                        .pickerStyle(.menu)
                        if !selected.limits.isEmpty {
                            Text(selected.limits).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        }
                        Text(askQuota).font(.caption2).foregroundStyle(.secondary)
                            .task(id: selected.id) {
                                askQuota = "Lecture des quotas…"
                                let value = try? await store.api.aiQuota(provider: selected.provider,
                                                                         model: selected.nativeId)
                                if !Task.isCancelled { askQuota = value ?? "Quotas indisponibles" }
                            }
                    } else {
                        Text("Aucun modèle texte disponible pour ce type.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    TextField("Ta question…", text: $askQuestion, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                    Button("Envoyer") { Task { await askAI() } }
                        .disabled(aiBusy != nil || selectedAskModel == nil || askQuestion.trimmingCharacters(in: .whitespaces).isEmpty)
                    if !askAnswer.isEmpty {
                        HStack {
                            Text("Réponse").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            AICopyAction(text: askAnswer, title: "Copier la réponse")
                        }
                        AIMessageBody(text: askAnswer)
                            .font(.callout)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private func askCategoryLabel(_ category: String) -> String {
        ["ai": "IA", "search-web": "Recherche web", "reasoning": "Raisonnement",
         "reasonning": "Raisonnement", "search_web": "Recherche web", "basic": "Standard"][category] ?? category
    }

    private var infoPanel: some View {
        ChapterPanel(eyebrow: "INFOS", title: "Détails du chapitre") {
            VStack(alignment: .leading, spacing: 8) {
                infoRow("Matière", store.subjectName(J.int(chapter, "subject_id")))
                if J.str(chapter, "lesson_scope") == "global" { infoRow("Type", "Leçon globale (permanente)") }
                if J.bool(chapter, "is_method") { infoRow("Type", "Méthode / ressource") }
                if J.bool(chapter, "is_yearly") { infoRow("Révision", "Annuel") }
                let methodIds = methodIdSet(chapter["methods"])
                if !methodIds.isEmpty {
                    infoRow("Méthodes", methodIds.sorted()
                        .compactMap { id in store.methodOptions().first { $0.id == id }?.name }
                        .filter { !$0.isEmpty }.joined(separator: ", "))
                }
                let parents = csvIdSet(J.str(chapter, "parents_lessons_id"))
                if !parents.isEmpty {
                    infoRow("Parents", parents.sorted()
                        .compactMap { id in store.chapters.first { J.int($0, "lesson_id") == id }.map { J.str($0, "lesson_name") } }
                        .filter { !$0.isEmpty }.joined(separator: ", "))
                }
                let childs = csvIdSet(J.str(chapter, "childs_lessons_id"))
                if !childs.isEmpty {
                    infoRow("Enfants", childs.sorted()
                        .compactMap { id in store.chapters.first { J.int($0, "lesson_id") == id }.map { J.str($0, "lesson_name") } }
                        .filter { !$0.isEmpty }.joined(separator: ", "))
                }
                if let d = J.date(chapter, "session_date") { infoRow("Séance", J.fmtDate(d)) }
                if let d = J.date(chapter, "tests_date") { infoRow("Prochain test", J.fmtDate(d)) }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            Text(value).font(.subheadline)
            Spacer()
        }
    }

    private var chapterLinks: [(String, String)] {
        [
            ("Quizlets", J.str(chapter, "linked_quizlets")),
            ("Sites liés", J.str(chapter, "linked_websites")),
        ].filter { !$0.1.isEmpty }
    }

    // MARK: - Attachments (linked_files → MEGA node IDs)

    /// `linked_files` stores a JSON array of MEGA node IDs (strings or {id}).
    private var attachmentIds: [String] {
        let raw = J.str(chapter, "linked_files")
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return arr.compactMap { item in
            if let s = item as? String { return s }
            if let d = item as? [String: Any] { return J.optStr(d, "id") }
            return nil
        }
    }

    private var attachmentsPanel: some View {
        let ids = attachmentIds
        return Group {
            if !ids.isEmpty {
                ChapterPanel(eyebrow: "FICHIERS", title: "Pièces jointes") {
                    ForEach(ids, id: \.self) { id in
                        let meta = attFiles[id]
                        Button { openAttachment(id) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "paperclip")
                                    .foregroundStyle(AppTheme.uiAccent)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(J.str(meta ?? [:], "name").isEmpty ? id : J.str(meta ?? [:], "name"))
                                            .font(.subheadline.weight(.medium)).lineLimit(1)
                                        if J.str(meta ?? [:], "source") == "ed" {
                                            Text("ED").font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(AppTheme.uiAccent.opacity(0.15), in: Capsule())
                                                .foregroundStyle(AppTheme.uiAccent)
                                        }
                                    }
                                    Text(fmtAttSize(J.int(meta ?? [:], "size")))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func fmtAttSize(_ bytes: Int) -> String {
        guard bytes > 0 else { return "" }
        let k: Double = 1024
        let units = ["o", "Ko", "Mo", "Go"]
        let i = min(units.count - 1, Int(log(Double(bytes)) / log(k)))
        return String(format: "%.1f %@", Double(bytes) / pow(k, Double(i)), units[i])
    }

    private func refreshAttachments() async {
        let ids = attachmentIds
        guard !ids.isEmpty else { attFiles = [:]; return }
        if let rows = try? await store.api.storageFilesLookup(ids) {
            var map: [String: [String: Any]] = [:]
            for f in rows { map[J.str(f, "id")] = f }
            attFiles = map
        }
    }

    private func openAttachment(_ id: String) {
        Task {
            do {
                var meta = attFiles[id] ?? [:]
                if meta.isEmpty,
                   let rows = try? await store.api.storageFilesLookup([id]), let f = rows.first {
                    meta = f
                }
                // ED files (cloud / espace de travail): id = UNC path, the
                // worker streams the bytes — save to a temp file and share.
                if J.str(meta, "source") == "ed" {
                    var remote = J.str(meta, "remote_path")
                    if remote.isEmpty { remote = id }
                    guard !remote.isEmpty else { return }
                    let name = J.optStr(meta,"name") ?? remote.split(separator:"\\").last.map(String.init) ?? "Document"
                    attShareURL = try await store.api.privateFile(remote,name:name,ed:true)
                    return
                }
                var path = J.str(meta, "path")
                if path.isEmpty {
                    // Fallback: lookup again in case metadata hasn't loaded.
                    if let rows = try? await store.api.storageFilesLookup([id]), let f = rows.first {
                        path = J.str(f, "path")
                    }
                }
                guard !path.isEmpty else { return }
                let remote = path.replacingOccurrences(of:"^files/",with:"",options:.regularExpression)
                attShareURL = try await store.api.privateFile(remote,name:(remote as NSString).lastPathComponent,ed:false)
            } catch { attachmentError = error.localizedDescription }
        }
    }

    private func linksPanel(_ title: String, _ raw: String) -> some View {
        ChapterPanel(eyebrow: "LIENS", title: title) {
            ForEach(linkLines(raw), id: \.self) { url in
                if let u = URL(string: url), u.scheme != nil {
                    Link(destination: u) {
                        Label(url, systemImage: "link").font(.subheadline).lineLimit(1)
                    }
                } else {
                    Text(url).font(.subheadline)
                }
            }
        }
    }

    private func notesPanel(_ title: String, _ text: String, markdown: Bool = false) -> some View {
        ChapterPanel(eyebrow: "NOTES", title: title) {
            if markdown {
                MarkdownText(text: text, accent: AppTheme.uiAccent, font: .callout)
            } else {
                Text(text).font(.callout).textSelection(.enabled)
            }
        }
    }

    private var flashcardsPanel: some View {
        let cards = Self.flashcards(of: chapter)
        return Group {
            if !cards.isEmpty {
                ChapterPanel(eyebrow: "FLASHCARDS", title: "\(cards.count) carte\(cards.count > 1 ? "s" : "")") {
                    Button { reviewOpen = true } label: {
                        Label {
                            let st = flashcardStats
                            Text(st.due < st.total
                                 ? "Réviser — \(st.due) à réviser sur \(st.total)"
                                 : "Réviser les \(st.total) cartes")
                        } icon: {
                            Image(systemName: "play.rectangle").foregroundStyle(AppTheme.uiAccent)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.uiAccent)
                    ForEach(cards.prefix(3).indices, id: \.self) { i in
                        let card = cards[i]
                        Button {
                            if revealed.contains(i) { revealed.remove(i) } else { revealed.insert(i) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(J.str(card, "front")).font(.subheadline.weight(.medium)).lineLimit(2)
                                if revealed.contains(i) {
                                    Text(J.str(card, "back")).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                                } else {
                                    Text("Retourner pour voir la réponse").font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Flashcard SM-2 review (mirrors openFlashcardReview)

/// Due-first review: flip → grade Encore(g-hard q=2)/Compris(q=4)/Parfait(q=5)
/// → POST review-log → backend reschedules each card (ease/interval/due…).
struct FlashcardReviewSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss

    @State private var queue: [[String: Any]] = []
    @State private var index = 0
    @State private var flipped = false
    @State private var gradedCount = 0
    @State private var failed: [[String: Any]] = []
    @State private var saving = false
    @State private var done = false
    @State private var error: String?

    private var lessonId: Int { J.int(chapter, "lesson_id") }
    private var today: String { J.todayKey() }

    private var current: [String: Any]? {
        index < queue.count ? queue[index] : nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if done {
                    doneView
                } else if let card = current {
                    activeCardView(card)
                }
            }
            .padding(.vertical)
            .background { store.theme.backgroundView() }
            .navigationTitle("Flashcards — SM-2")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") {
                        Task { await store.loadAll() }
                        dismiss()
                    }
                }
            }
            .onAppear {
                let cards = ChapterDetailView.flashcards(of: chapter)
                    .filter { !J.str($0, "front").isEmpty }
                let today = self.today
                let due = cards.filter { card -> Bool in
                    let d = J.str(card, "due")
                    return d.isEmpty || d <= today
                }.shuffled()
                let future = cards.filter { card -> Bool in
                    let d = J.str(card, "due")
                    return !d.isEmpty && d > today
                }.shuffled()
                queue = due + future
            }
        }
        .frostedSheet()
    }

    /// État « révision terminée » — extrait du body pour le type-check.
    private var doneView: some View {
        VStack(spacing: 16) {
            ContentUnavailableView {
                Label("Révision terminée", systemImage: "checkmark.circle")
            } description: {
                Text("\(gradedCount) carte(s) notée(s)\(failed.isEmpty ? "" : " — \(failed.count) à revoir")")
            }
            if !failed.isEmpty {
                Button("Revoir les ratées (\(failed.count))") {
                    queue = failed
                    failed = []
                    index = 0
                    flipped = false
                    done = false
                }
                .buttonStyle(.bordered)
            }
            Button("Fermer") {
                Task { await store.loadAll() }
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    /// Carte active (progression + recto/verso + notes SM-2) — extraite
    /// du body pour le type-check.
    private func activeCardView(_ card: [String: Any]) -> some View {
        VStack(spacing: 16) {
            // Progress
            HStack {
                Text("Carte \(index + 1)/\(queue.count)")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(gradedCount) notée(s)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            // Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if !J.str(card, "learn").isEmpty {
                        Text(J.str(card, "learn"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.theme.accent)
                    }
                    Spacer()
                    if !flipped {
                        Text("À réviser")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(J.str(card, "front"))
                    .font(.title3.weight(.medium))
                    .textSelection(.enabled)
                if flipped {
                    Divider()
                    Text(J.str(card, "back"))
                        .font(.body)
                        .textSelection(.enabled)
                    if !J.str(card, "hint").isEmpty {
                        Text("Indice : \(J.str(card, "hint"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !J.str(card, "ai_commentary").isEmpty {
                        Text(J.str(card, "ai_commentary"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    // SM-2 grades — same mapping as the web reviewer
                    HStack(spacing: 10) {
                        gradeButton("Peu compris", q: 2, hint: "rév. demain", color: .orange)
                        gradeButton("Compris", q: 4, hint: "intervalle normal", color: .blue)
                        gradeButton("Parfait", q: 5, hint: "intervalle prolongé", color: .green)
                    }
                    .disabled(saving)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)

            if !flipped {
                Button("Afficher la réponse") { flipped = true }
                    .buttonStyle(.borderedProminent)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            Spacer()
        }
    }

    private func gradeButton(_ label: String, q: Int, hint: String, color: Color) -> some View {
        Button {
            Task { await grade(q) }
        } label: {
            VStack(spacing: 2) {
                Text(label).font(.subheadline.weight(.semibold))
                Text(hint).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }

    @MainActor
    private func grade(_ q: Int) async {
        guard let card = current else { return }
        saving = true
        error = nil
        defer { saving = false }
        let front = J.str(card, "front")
        do {
            try await store.gradeFlashcard(lessonId: lessonId,
                                           cardId: J.str(card, "card_id"),
                                           front: front, quality: q)
            gradedCount += 1
            if q < 3 { failed.append(card) }
            index += 1
            flipped = false
            if index >= queue.count {
                done = true
                LumarisHaptics.flashcardsCompleted()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Flashcard row (tap to flip)

private struct FlashcardRow: View {
    let card: [String: Any]
    let index: Int
    let accent: Color
    let revealed: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Carte \(index + 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                    Spacer()
                    if !J.str(card, "learn").isEmpty {
                        Text(J.str(card, "learn")).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let kind = J.optStr(card, "kind"), !kind.isEmpty {
                        Text(kind).font(.caption2).foregroundStyle(.secondary)
                    }
                    Image(systemName: revealed ? "eye.fill" : "eye")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(J.str(card, "front"))
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.leading)
                if revealed {
                    Divider()
                    Text(J.str(card, "back"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    if !J.str(card, "hint").isEmpty {
                        Text("Indice : \(J.str(card, "hint"))").font(.caption).foregroundStyle(.secondary)
                    }
                    if !J.str(card, "ai_commentary").isEmpty {
                        Text(J.str(card, "ai_commentary")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard(padding: 12)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
}

// MARK: - Subject editor

/// Mirrors SUBJECT_SECTIONS: identité + codes ED + méthodes, notes,
/// commentaires tests, notes de la prof, commentaire IA.
/// (`attachements_id` files stay managed on the web — no picker here.)
struct SubjectEditorView: View {
    @ObservedObject var store: WorkspaceStore
    var subject: [String: Any]? = nil
    var prefill: [String: Any]? = nil
    let onDone: () -> Void

    @State private var name = ""
    @State private var edId = ""
    @State private var edCode = ""
    @State private var edName = ""
    @State private var methods: Set<Int> = []
    @State private var comments = ""
    @State private var testsComments = ""
    @State private var teacherNotes = ""
    @State private var aiComments = ""
    @State private var isForeignLanguage = false
    @State private var foreignLanguage = ""
    @State private var chaptersDiagram = false
    @State private var iconId = ""
    @State private var showIconPicker = false
    @State private var hasCalculator = false
    @State private var hasConverter = false
    @State private var hasReadings = false
    @State private var showExamTemplates = false
    @State private var aiBusy = false
    @State private var busy = false
    @State private var error: String?
    @State private var showSaveTemplate = false
    @State private var templateName = ""

    private var isNew: Bool { subject == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Matière") {
                    TextField("Nom", text: $name)
                    TextField("ID matière ED", text: $edId)
                        .keyboardType(.numberPad)
                    TextField("Code ED", text: $edCode)
                        .autocorrectionDisabled().textInputAutocapitalization(.characters)
                    TextField("Nom ED", text: $edName)
                    Button { showIconPicker = true } label: {
                        HStack(spacing: 10) {
                            iconPreview
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Icône de la matière").font(.body)
                                Text(iconId.isEmpty ? "Aucune — initiale du nom" : "Icône \(iconId)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    Toggle("Matière de langue étrangère", isOn: $isForeignLanguage)
                    if isForeignLanguage {
                        TextField("Langue de la matière (ex. anglais, espagnol…)", text: $foreignLanguage)
                            .autocorrectionDisabled()
                    }
                }
                Section {
                    Toggle("Onglet Lectures (livres)", isOn: $hasReadings)
                    Toggle("Onglet Calculatrice", isOn: $hasCalculator)
                    Toggle("Onglet Convertisseur", isOn: $hasConverter)
                    Toggle("Schéma dans les chapitres", isOn: $chaptersDiagram)
                } header: {
                    Text("Onglets de la matière")
                } footer: {
                    Text("Active des onglets d'outils dans la page de la matière — livres (chapitres marqués « Lecture »), calculatrice et convertisseur — et le schéma animé dans les chapitres.")
                }
                Section {
                    if !store.methodOptions().isEmpty {
                        Text("Méthodes").font(.caption).foregroundStyle(.secondary)
                        ForEach(store.methodOptions(), id: \.id) { m in
                            Toggle(m.name.isEmpty ? "Méthode \(m.id)" : m.name,
                                   isOn: Binding(
                                    get: { methods.contains(m.id) },
                                    set: { on in if on { methods.insert(m.id) } else { methods.remove(m.id) } }))
                        }
                    }
                }
                Section("Notes") {
                    TextField("Commentaires", text: $comments, axis: .vertical).lineLimit(2...4)
                    TextField("Commentaires tests", text: $testsComments, axis: .vertical).lineLimit(2...4)
                    TextField("Notes de la prof — comment elle teste & attentes", text: $teacherNotes, axis: .vertical).lineLimit(3...6)
                }
                Section("Commentaire IA") {
                    HStack {
                        Text("Généré à partir de la matière et de ses chapitres — modifiable.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(aiBusy ? "…" : (aiComments.isEmpty ? "Générer" : "Régénérer")) {
                            Task { await generateAiComment() }
                        }
                        .disabled(aiBusy || (isNew && name.trimmingCharacters(in: .whitespaces).isEmpty))
                    }
                    if !aiComments.isEmpty {
                        TextField("Commentaire IA", text: $aiComments, axis: .vertical).lineLimit(3...8)
                    }
                }
                if !isNew, subject != nil {
                    Section("Modèles") {
                        Button("Modèles d’évaluation…") { showExamTemplates = true }
                    }
                }
                if isNew {
                    Section("Modèles") {
                        Button("Enregistrer comme modèle…") { showSaveTemplate = true }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouvelle matière" : "Modifier la matière")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let p = prefill { applyPrefill(p) }
                guard let s = subject else { return }
                name = J.str(s, "subject_name")
                edId = J.str(s, "ed_subject_id")
                edCode = J.str(s, "ed_subject_code")
                edName = J.str(s, "ed_subject_name")
                comments = J.str(s, "comments")
                testsComments = J.str(s, "tests_comments")
                teacherNotes = J.str(s, "teacher_notes")
                aiComments = J.str(s, "ai_comments")
                isForeignLanguage = J.bool(s, "is_foreign_language")
                foreignLanguage = J.str(s, "foreign_language")
                chaptersDiagram = WorkspaceStore.flagOn(s["chapters_diagram"])
                iconId = SubjectIcon.fileId(forIconValue: s["icon_id"]) ?? ""
                hasCalculator = WorkspaceStore.flagOn(s["has_calculator"])
                hasConverter = WorkspaceStore.flagOn(s["has_converter"])
                hasReadings = WorkspaceStore.flagOn(s["has_readings"])
                methods = methodIdSet(s["methods"])
            }
            .sheet(isPresented: $showIconPicker) {
                SubjectIconPickerSheet(store: store, selection: $iconId)
            }
            .alert("Nom du modèle", isPresented: $showSaveTemplate) {
                TextField("ex. Matière type", text: $templateName)
                Button("Enregistrer") { Task { await saveTemplate() } }
                Button("Annuler", role: .cancel) {}
            }
            .sheet(isPresented: $showExamTemplates) {
                if let s = subject {
                    SubjectExamTemplatesSheet(store: store, subject: s)
                }
            }
        }
        .frostedSheet()
        .aiLoading(aiBusy, title: "Commentaire IA", status: "Rédaction par l'IA…")
    }

    /// Template payload → same field mapping as load().
    private func applyPrefill(_ p: [String: Any]) {
        func s(_ k: String) -> String { J.str(p, k) }
        if !s("subject_name").isEmpty { name = s("subject_name") }
        if !s("ed_subject_id").isEmpty { edId = s("ed_subject_id") }
        if !s("ed_subject_code").isEmpty { edCode = s("ed_subject_code") }
        if !s("ed_subject_name").isEmpty { edName = s("ed_subject_name") }
        if !s("comments").isEmpty { comments = s("comments") }
        if !s("tests_comments").isEmpty { testsComments = s("tests_comments") }
        if !s("teacher_notes").isEmpty { teacherNotes = s("teacher_notes") }
        if !s("ai_comments").isEmpty { aiComments = s("ai_comments") }
        isForeignLanguage = J.bool(p, "is_foreign_language")
        foreignLanguage = J.str(p, "foreign_language")
        chaptersDiagram = WorkspaceStore.flagOn(p["chapters_diagram"])
        iconId = SubjectIcon.fileId(forIconValue: p["icon_id"]) ?? ""
        hasCalculator = WorkspaceStore.flagOn(p["has_calculator"])
        hasConverter = WorkspaceStore.flagOn(p["has_converter"])
        hasReadings = WorkspaceStore.flagOn(p["has_readings"])
        methods = methodIdSet(p["methods"])
    }

    /// Aperçu de l'icône choisie dans la ligne « Icône de la matière ».
    private var iconPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.uiAccent.opacity(0.12))
            if !iconId.isEmpty, let url = SubjectIcon.url(fileId: iconId, store: store) {
                SVGRemoteIcon(url: url).padding(4)
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.headline.weight(.bold)).foregroundStyle(AppTheme.uiAccent)
            }
        }
        .frame(width: 34, height: 34)
    }

    private func saveTemplate() async {
        let n = templateName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        var payload: [String: Any] = [
            "subject_name": name.trimmingCharacters(in: .whitespaces),
            "ed_subject_id": Int(edId) ?? 0,
            "ed_subject_code": edCode,
            "ed_subject_name": edName,
            "methods": methodsJSON(),
            "comments": comments,
            "tests_comments": testsComments,
            "teacher_notes": teacherNotes,
            "is_foreign_language": isForeignLanguage ? 1 : 0,
            "foreign_language": foreignLanguage,
            "chapters_diagram": chaptersDiagram ? 1 : 0,
            "icon_id": iconId,
            "has_calculator": hasCalculator ? 1 : 0,
            "has_converter": hasConverter ? 1 : 0,
            "has_readings": hasReadings ? 1 : 0,
        ]
        payload["ai_comments"] = aiComments
        do {
            try await store.templateSave(kind: "subject", name: n, payload: payload)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// `methods` column = JSON array of method ids.
    private func methodIdSet(_ v: Any?) -> Set<Int> {
        guard let s = v as? String, !s.isEmpty,
              let data = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return Set(arr.compactMap { ($0 as? NSNumber)?.intValue })
    }

    private func methodsJSON() -> String {
        let ids = methods.sorted()
        guard !ids.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ids),
              let s = String(data: data, encoding: .utf8) else { return "[]" }
        return s
    }

    private func generateAiComment() async {
        aiBusy = true
        defer { aiBusy = false }
        do {
            var payload: [String: Any] = [:]
            if let s = subject {
                payload["subject_id"] = J.int(s, "subject_id")
            } else {
                var context = "subject_name: \(name)"
                if !teacherNotes.isEmpty { context += "\nsubject_teacher_notes: \(teacherNotes)" }
                payload["context"] = context
            }
            let res = try await store.api.learning("ai-comment", payload)
            aiComments = J.str(res, "comment")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let fields: [String: Any] = [
            "subject_name": name.trimmingCharacters(in: .whitespaces),
            "ed_subject_id": Int(edId) ?? 0,
            "ed_subject_code": edCode,
            "ed_subject_name": edName,
            "methods": methodsJSON(),
            "comments": comments,
            "tests_comments": testsComments,
            "teacher_notes": teacherNotes,
            "is_foreign_language": isForeignLanguage ? 1 : 0,
            "foreign_language": foreignLanguage,
            "chapters_diagram": chaptersDiagram ? 1 : 0,
            "icon_id": iconId,
            "has_calculator": hasCalculator ? 1 : 0,
            "has_converter": hasConverter ? 1 : 0,
            "has_readings": hasReadings ? 1 : 0,
            "ai_comments": aiComments,
        ]
        do {
            if isNew { try await store.createSubject(fields: fields) }
            else if let s = subject { try await store.updateSubject(subjectId: J.int(s, "subject_id"), fields: fields) }
            onDone()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Chapter editor

/// Mirrors CHAPTER_SECTIONS: identité + matière + dates + hiérarchie
/// parents/enfants + méthodes, contenu (body par jour, raw_lessons,
/// raw_recorded_lessons), liens, notes et commentaire IA.
/// `review_plan`/`gaps`/`flashcards`/`tests`/`tests_results`/`linked_files`
/// sont gérés par l'IA ou le web — jamais réécrits ici.
struct ChapterEditorView: View {
    @ObservedObject var store: WorkspaceStore
    var chapter: [String: Any]? = nil
    var subjectId: Int = 0
    var prefill: [String: Any]? = nil
    let onDone: () -> Void

    @State private var name = ""
    @State private var subject = 0
    @State private var desc = ""
    @State private var rawLessons = ""
    @State private var rawRecorded = ""
    @State private var teacherNotes = ""
    @State private var comments = ""
    @State private var aiComments = ""
    @State private var aiBusy = false
    @State private var bodyText = ""
    @State private var courseDays: [String: String] = [:]
    @State private var selectedCourseDay = "legacy"
    @State private var hasTest = false
    @State private var testDate = Date()
    @State private var hasSession = true
    @State private var sessionDate = Date()
    @State private var awaitingEval = false
    @State private var isYearly = false
    @State private var isMethod = false
    @State private var isBook = false
    @State private var lessonScope = "chapter"
    @State private var parents: Set<Int> = []
    @State private var childs: Set<Int> = []
    @State private var methods: Set<Int> = []
    @State private var quizletsText = ""
    @State private var websitesText = ""
    @State private var picking: ChapterPick?
    @State private var busy = false
    @State private var error: String?
    @State private var showSaveTemplate = false
    @State private var templateName = ""

    private enum ChapterPick: String, Identifiable {
        case parents, childs
        var id: String { rawValue }
        var title: String { self == .parents ? "Chapitres parents" : "Chapitres enfants" }
    }

    private var isNew: Bool { chapter == nil }
    private var selfLessonId: Int { J.int(chapter ?? [:], "lesson_id") }

    /// Chapters selectable as parent/child — same subject preferred,
    /// but the web allows any chapter; exclude self only.
    private var pickableChapters: [[String: Any]] {
        store.chapters.filter { J.int($0, "lesson_id") != selfLessonId }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Chapitre") {
                    TextField("Nom", text: $name)
                    Picker("Matière", selection: $subject) {
                        Text("—").tag(0)
                        ForEach(store.subjects, id: \.self.subjectRowId) { s in
                            Text(J.str(s, "subject_name")).tag(J.int(s, "subject_id"))
                        }
                    }
                    TextField("Description", text: $desc, axis: .vertical).lineLimit(2...4)
                    TextField("Notes de la prof — comment elle teste & attentes", text: $teacherNotes, axis: .vertical).lineLimit(3...6)
                }
                Section("Contenu") {
                    TextField("Texte de la leçon — collez ou tapez le contenu", text: $rawLessons, axis: .vertical).lineLimit(4...10)
                    TextField("Leçons enregistrées brutes", text: $rawRecorded, axis: .vertical).lineLimit(3...8)
                    Button("Charger ou ajouter la séance choisie") {
                        selectCourseDay(for: sessionDate)
                    }
                    .font(.caption)
                    Button("Renommer la date du jour affiché") {
                        renameCourseDay()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    TextField("Corps du cours", text: $bodyText, axis: .vertical).lineLimit(5...12)
                }
                Section {
                    Toggle("Date de séance", isOn: $hasSession)
                    if hasSession { DatePicker("Séance", selection: $sessionDate, displayedComponents: .date) }
                    Toggle("Prochain test", isOn: $hasTest)
                    if hasTest { DatePicker("Test", selection: $testDate, displayedComponents: .date) }
                    Toggle("En attente d'évaluation", isOn: $awaitingEval)
                    Picker("Type de leçon", selection: $lessonScope) {
                        Text("Chapitre").tag("chapter")
                        Text("Leçon globale (permanente)").tag("global")
                    }
                    Toggle("Annuel", isOn: $isYearly)
                    Toggle("Est une méthode/ressource", isOn: $isMethod)
                    Toggle("Lecture (livre)", isOn: $isBook)
                } header: {
                    Text("Dates & statut")
                } footer: {
                    if isBook {
                        Text("Un chapitre « livre » apparaît dans l'onglet Lectures de la matière (si l'onglet est activé dans les réglages de la matière), jamais dans la liste des chapitres.")
                    }
                }
                Section("Hiérarchie") {
                    Button {
                        picking = .parents
                    } label: {
                        LabeledContent("Chapitres parents", value: parents.isEmpty ? "Aucun" : "\(parents.count) sélectionné(s)")
                    }
                    Button {
                        picking = .childs
                    } label: {
                        LabeledContent("Chapitres enfants", value: childs.isEmpty ? "Aucun" : "\(childs.count) sélectionné(s)")
                    }
                }
                if !store.methodOptions().isEmpty {
                    Section("Méthodes") {
                        ForEach(store.methodOptions(), id: \.id) { m in
                            Toggle(m.name.isEmpty ? "Méthode \(m.id)" : m.name,
                                   isOn: Binding(
                                    get: { methods.contains(m.id) },
                                    set: { on in if on { methods.insert(m.id) } else { methods.remove(m.id) } }))
                        }
                    }
                }
                Section("Liens") {
                    TextField("Quizlets liés (une URL par ligne)", text: $quizletsText, axis: .vertical).lineLimit(2...5)
                    TextField("Sites liés (une URL par ligne)", text: $websitesText, axis: .vertical).lineLimit(2...5)
                }
                Section("Notes") {
                    TextField("Commentaires", text: $comments, axis: .vertical).lineLimit(2...4)
                    HStack {
                        Text("Commentaire IA").foregroundStyle(.secondary)
                        Spacer()
                        Button(aiBusy ? "…" : (aiComments.isEmpty ? "Générer" : "Régénérer")) {
                            Task { await generateAiComment() }
                        }
                        .disabled(aiBusy)
                    }
                    if !aiComments.isEmpty {
                        TextField("Commentaire IA", text: $aiComments, axis: .vertical).lineLimit(3...8)
                    }
                }
                if isNew {
                    Section("Modèles") {
                        Button("Enregistrer comme modèle…") { showSaveTemplate = true }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .frostedScrollSurface()
            .navigationTitle(isNew ? "Nouveau chapitre" : "Modifier le chapitre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty || subject == 0)
                }
            }
            .onAppear {
                if let p = prefill { applyPrefill(p) }
                if let c = chapter {
                    name = J.str(c, "lesson_name")
                    subject = J.int(c, "subject_id")
                    desc = J.str(c, "lesson_description")
                    teacherNotes = J.str(c, "teacher_notes")
                    comments = J.str(c, "comments")
                    aiComments = J.str(c, "ai_comments")
                    rawLessons = J.str(c, "raw_lessons")
                    rawRecorded = J.str(c, "raw_recorded_lessons")
                    quizletsText = linesText(c["linked_quizlets"])
                    websitesText = linesText(c["linked_websites"])
                    parents = csvIdSet(J.str(c, "parents_lessons_id"))
                    childs = csvIdSet(J.str(c, "childs_lessons_id"))
                    methods = methodIdSet(c["methods"])
                    isMethod = J.bool(c, "is_method")
                    lessonScope = J.str(c, "lesson_scope").isEmpty ? "chapter" : J.str(c, "lesson_scope")
                    let entries = WorkspaceStore.courseDays(of: c)
                    courseDays = Dictionary(entries.map { ($0.day, $0.content) }, uniquingKeysWith: { first, _ in first })
                    let sessionDay = String(J.str(c, "session_date").prefix(10))
                    selectedCourseDay = courseDays[sessionDay] != nil
                        ? sessionDay
                        : entries.first(where: { $0.day != "legacy" })?.day ?? (courseDays["legacy"] != nil ? "legacy" : sessionDay)
                    bodyText = courseDays[selectedCourseDay] ?? ""
                    awaitingEval = J.bool(c, "awaiting_evaluation")
                    isYearly = J.bool(c, "is_yearly")
                    isBook = WorkspaceStore.flagOn(c["is_book"])
                    if let d = J.date(c, "tests_date") { hasTest = true; testDate = d }
                    if let d = J.date(c, "session_date") { hasSession = true; sessionDate = d }
                    else { hasSession = selectedCourseDay != "legacy" }
                    if let d = J.date(["date": selectedCourseDay], "date") { sessionDate = d }
                } else {
                    subject = subjectId
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy-MM-dd"
                    selectedCourseDay = formatter.string(from: sessionDate)
                }
            }
            .onChange(of: sessionDate) { _, newDate in
                if hasSession { selectCourseDay(for: newDate) }
            }
            .sheet(item: $picking) { pick in
                ChapterPickSheet(store: store, title: pick.title,
                                 chapters: pickableChapters,
                                 selection: pick == .parents ? $parents : $childs)
            }
            .alert("Nom du modèle", isPresented: $showSaveTemplate) {
                TextField("ex. Chapitre type", text: $templateName)
                Button("Enregistrer") { Task { await saveTemplate() } }
                Button("Annuler", role: .cancel) {}
            }
        }
        .frostedSheet()
        .aiLoading(aiBusy, title: "Commentaire IA", status: "Rédaction par l'IA…")
    }

    /// Template payload → same field mapping as the editor's load().
    private func applyPrefill(_ p: [String: Any]) {
        func s(_ k: String) -> String { J.str(p, k) }
        func i(_ k: String) -> Int { J.int(p, k) }
        if !s("lesson_name").isEmpty { name = s("lesson_name") }
        if i("subject_id") > 0 { subject = i("subject_id") }
        if !s("lesson_description").isEmpty { desc = s("lesson_description") }
        if !s("teacher_notes").isEmpty { teacherNotes = s("teacher_notes") }
        if !s("comments").isEmpty { comments = s("comments") }
        if !s("raw_lessons").isEmpty { rawLessons = s("raw_lessons") }
        if !s("raw_recorded_lessons").isEmpty { rawRecorded = s("raw_recorded_lessons") }
        if !s("linked_quizlets").isEmpty { quizletsText = linesText(p["linked_quizlets"]) }
        if !s("linked_websites").isEmpty { websitesText = linesText(p["linked_websites"]) }
        parents = csvIdSet(s("parents_lessons_id"))
        childs = csvIdSet(s("childs_lessons_id"))
        methods = methodIdSet(p["methods"])
        isMethod = J.bool(p, "is_method")
        isYearly = J.bool(p, "is_yearly")
        isBook = WorkspaceStore.flagOn(p["is_book"])
        let scope = J.str(p, "lesson_scope")
        if !scope.isEmpty { lessonScope = scope }
        awaitingEval = J.bool(p, "awaiting_evaluation")
        if i("tests_date") > 0 || !s("tests_date").isEmpty {
            if let d = J.date(["tests_date": s("tests_date")], "tests_date") { hasTest = true; testDate = d }
        }
        if !s("session_date").isEmpty {
            if let d = J.date(["session_date": s("session_date")], "session_date") { hasSession = true; sessionDate = d }
        }
    }

    private func saveTemplate() async {
        let n = templateName.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let payload: [String: Any] = [
            "lesson_name": name.trimmingCharacters(in: .whitespaces),
            "subject_id": subject,
            "lesson_description": desc,
            "teacher_notes": teacherNotes,
            "comments": comments,
            "raw_lessons": rawLessons,
            "raw_recorded_lessons": rawRecorded,
            "methods": methodsJSON(),
            "is_method": isMethod ? 1 : 0,
            "is_yearly": isYearly ? 1 : 0,
            "is_book": isBook ? 1 : 0,
            "lesson_scope": lessonScope,
            "awaiting_evaluation": awaitingEval ? 1 : 0,
            "parents_lessons_id": csvString(parents),
            "childs_lessons_id": csvString(childs),
            "linked_quizlets": linesJSON(quizletsText),
            "linked_websites": linesJSON(websitesText),
            "tests_date": hasTest ? day.string(from: testDate) : "",
            "session_date": hasSession ? day.string(from: sessionDate) : "",
        ]
        do {
            try await store.templateSave(kind: "chapter", name: n, payload: payload)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func selectCourseDay(for date: Date) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let nextDay = formatter.string(from: date)
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            courseDays.removeValue(forKey: selectedCourseDay)
        } else {
            courseDays[selectedCourseDay] = bodyText
        }
        if selectedCourseDay == "legacy", !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if courseDays[nextDay] == nil { courseDays[nextDay] = bodyText }
            courseDays.removeValue(forKey: "legacy")
        }
        selectedCourseDay = nextDay
        bodyText = courseDays[nextDay] ?? ""
        hasSession = true
    }

    /// « Renommer la date » du web : le contenu du jour affiché est déplacé
    /// sous la date choisie dans le DatePicker — fusionné (\n\n) si le jour
    /// cible existe déjà. Jamais pour le cours généré (pas de date).
    private func renameCourseDay() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let target = formatter.string(from: sessionDate)
        guard target != selectedCourseDay, selectedCourseDay != "generated" else { return }
        // bodyText (éditeur) prioritaire, sinon le contenu stocké du jour —
        // comme bodyField.value || days[currentDay] côté web.
        var content = bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (courseDays[selectedCourseDay] ?? "")
            : bodyText
        content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        courseDays.removeValue(forKey: selectedCourseDay)
        if !content.isEmpty {
            if let existing = courseDays[target],
               !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                courseDays[target] = existing + "\n\n" + content
            } else {
                courseDays[target] = content
            }
        }
        selectedCourseDay = target
        bodyText = courseDays[target] ?? ""
        hasSession = true
    }

    // MARK: - Field codecs

    private func csvIdSet(_ s: String) -> Set<Int> {
        Set(s.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
    }

    private func csvString(_ set: Set<Int>) -> String {
        set.sorted().map(String.init).joined(separator: ",")
    }

    private func methodIdSet(_ v: Any?) -> Set<Int> {
        guard let s = v as? String, !s.isEmpty,
              let data = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return Set(arr.compactMap { ($0 as? NSNumber)?.intValue })
    }

    private func methodsJSON() -> String {
        let ids = methods.sorted()
        guard !ids.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ids),
              let s = String(data: data, encoding: .utf8) else { return "[]" }
        return s
    }

    /// lines-type columns → JSON array of strings (fromLines on web).
    private func linesText(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "" }
        if let s = v as? String {
            if let data = s.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] {
                return arr.compactMap { $0 as? String }.joined(separator: "\n")
            }
            return s
        }
        if let arr = v as? [Any] { return arr.compactMap { $0 as? String }.joined(separator: "\n") }
        return ""
    }

    private func linesJSON(_ text: String) -> String {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: lines),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }

    private func generateAiComment() async {
        aiBusy = true
        defer { aiBusy = false }
        do {
            var payload: [String: Any] = [:]
            if let c = chapter {
                payload["lesson_id"] = J.int(c, "lesson_id")
            } else {
                var context = "lesson_name: \(name)"
                if subject > 0, let s = store.subjects.first(where: { J.int($0, "subject_id") == subject }) {
                    context = "subject_name: \(J.str(s, "subject_name"))\n" + context
                    let tn = J.str(s, "teacher_notes")
                    if !tn.isEmpty { context = "subject_teacher_notes: \(tn)\n" + context }
                }
                if !desc.isEmpty { context += "\nlesson_description: \(desc)" }
                payload["context"] = context
            }
            let res = try await store.api.learning("ai-comment", payload)
            aiComments = J.str(res, "comment")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            courseDays.removeValue(forKey: selectedCourseDay)
        } else {
            courseDays[selectedCourseDay] = bodyText
        }
        let fields: [String: Any] = [
            "lesson_name": name.trimmingCharacters(in: .whitespaces),
            "subject_id": subject,
            "lesson_description": desc,
            "teacher_notes": teacherNotes,
            "comments": comments,
            "ai_comments": aiComments,
            "raw_lessons": rawLessons,
            "raw_recorded_lessons": rawRecorded,
            "body": WorkspaceStore.serializeCourseDays(courseDays),
            "awaiting_evaluation": awaitingEval ? 1 : 0,
            "is_yearly": isYearly ? 1 : 0,
            "is_method": isMethod ? 1 : 0,
            "is_book": isBook ? 1 : 0,
            "lesson_scope": lessonScope,
            "methods": methodsJSON(),
            "parents_lessons_id": csvString(parents),
            "childs_lessons_id": csvString(childs),
            "linked_quizlets": linesJSON(quizletsText),
            "linked_websites": linesJSON(websitesText),
            "tests_date": hasTest ? day.string(from: testDate) : "",
            "session_date": hasSession ? day.string(from: sessionDate) : "",
        ]
        do {
            if isNew { try await store.createChapter(fields: fields) }
            else if let c = chapter { try await store.updateChapter(lessonId: J.int(c, "lesson_id"), fields: fields) }
            onDone()
        } catch { self.error = error.localizedDescription }
    }
}

/// Multi-select sheet for parents/childs chapter links (CSV id columns).
/// Sélecteur d'icône matière — même liste que SUBJECT_ICON_PICKER du site
/// (58 glyphes canoniques + 116 icônes scolaires), « — » = aucune.
private struct SubjectIconPickerSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                    iconCell(fileId: nil)
                    ForEach(SubjectIcon.pickerFileIds, id: \.self) { id in
                        iconCell(fileId: id)
                    }
                }
                .padding(16)
            }
            .background(store.theme.backgroundView())
            .navigationTitle("Icône de la matière")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }

    private func iconCell(fileId: String?) -> some View {
        let selected = (fileId ?? "") == selection
        return Button {
            selection = fileId ?? ""
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.uiAccent.opacity(selected ? 0.25 : 0.10))
                if let fileId, let url = SubjectIcon.url(fileId: fileId, store: store) {
                    SVGRemoteIcon(url: url).padding(6)
                } else {
                    Text("—").font(.title3.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44, height: 44)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? AppTheme.uiAccent : AppTheme.uiLine, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct ChapterPickSheet: View {
    @ObservedObject var store: WorkspaceStore
    let title: String
    let chapters: [[String: Any]]
    @Binding var selection: Set<Int>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(chapters, id: \.self.lessonRowId) { c in
                    let id = J.int(c, "lesson_id")
                    Button {
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                    } label: {
                        HStack {
                            Image(systemName: selection.contains(id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selection.contains(id) ? store.theme.accent : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(J.str(c, "lesson_name")).foregroundStyle(.primary)
                                let sName = store.subjectName(J.int(c, "subject_id"))
                                if !sName.isEmpty {
                                    Text(sName).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        .frostedSheet()
    }
}

struct GlobalSynthesisView: View {
    @ObservedObject var store: WorkspaceStore
    var subjectId: Int? = nil
    var subjectName: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var amount = 1
    @State private var unit = "weeks"
    @State private var mode = "exercises"
    @State private var session: [String: Any]?
    @State private var index = 0
    @State private var revealed = false
    @State private var loading = false
    @State private var saving = false
    @State private var complete = false
    @State private var error: String?
    @State private var synthProgress: Double?
    @State private var synthLabel = ""
    @State private var showErrorJournal = false

    private var exercises: [[String: Any]] { J.array(session?["exercises"]) }
    private var cards: [[String: Any]] { J.array(session?["cards"]) }
    private var isFlashcardMode: Bool { J.str(session ?? [:], "mode") == "flashcards" }
    private var currentItems: [[String: Any]] { isFlashcardMode ? cards : exercises }
    private var weekErrors: [SubjectErrorEntry] {
        SubjectErrorJournal.entries(subjects: store.subjects, chapters: store.chapters,
                                    subjectId: subjectId, weekOnly: true)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let session {
                    sessionContent(session)
                } else {
                    setupContent
                }
            }
            .navigationTitle("Révision globale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .frostedSheet()
        .aiLoading(loading, title: "Révision globale",
                   status: synthLabel.isEmpty ? "Préparation de la synthèse" : synthLabel,
                   progress: synthProgress,
                   detail: mode == "flashcards" ? "Génération des flashcards" : "Génération des exercices")
    }

    private var setupContent: some View {
        Form {
            Section("Période") {
                Stepper("Cours des \(amount) \(unit == "weeks" ? "semaine(s)" : "jour(s)")",
                        value: $amount, in: 1...(unit == "weeks" ? 52 : 365))
                Picker("Unité", selection: $unit) {
                    Text("Semaines").tag("weeks")
                    Text("Jours").tag("days")
                }
                .onChange(of: unit) { _, newUnit in
                    amount = min(amount, newUnit == "weeks" ? 52 : 365)
                }
            }
            Section("Méthode") {
                Picker("Réviser avec", selection: $mode) {
                    Text("Exercices rapides").tag("exercises")
                    Text("Flashcards").tag("flashcards")
                }
            }
            Section("Erreurs de la semaine · \(weekErrors.count)") {
                if weekErrors.isEmpty {
                    Text("Aucune erreur enregistrée cette semaine.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(weekErrors) { entry in SubjectErrorCard(entry: entry) }
                }
                Button("Ouvrir le journal complet", systemImage: "list.bullet.rectangle") {
                    showErrorJournal = true
                }
            }
            if !subjectName.isEmpty {
                Section("Matière") { Text(subjectName) }
            }
            Section {
                Button {
                    Task { await prepare() }
                } label: {
                    HStack {
                        if loading { ProgressView().padding(.trailing, 4) }
                        Text(loading ? "Préparation…" : "Préparer ma révision")
                    }
                }
                .disabled(loading)
                if loading, let synthProgress {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: synthProgress)
                        HStack {
                            Text(synthLabel).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((synthProgress * 100).rounded())) %")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
        }
        .frostedScrollSurface()
        .sheet(isPresented: $showErrorJournal) {
            SubjectErrorsSheet(store: store, subjectId: subjectId, initialWeekOnly: true)
        }
    }

    private func sessionContent(_ value: [String: Any]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Synthèse · \(J.str(value, "from")) → \(J.str(value, "through"))")
                        .font(.headline)
                    MarkdownText(text: J.str(value, "summary"))
                        .font(.callout)
                        .textSelection(.enabled)
                    let difficulties = J.str(value, "difficulties")
                    if !difficulties.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Ce qui ne va pas — points de vigilance")
                            .font(.subheadline.weight(.semibold))
                        MarkdownText(text: difficulties)
                            .font(.footnote)
                            .textSelection(.enabled)
                    }
                    Text("\(J.array(value["lessons"]).count) séance(s) incluse(s) · Révision globale")
                        .font(.caption).foregroundStyle(.secondary)
                    if J.int(value, "undated_count") > 0 {
                        Text("\(J.int(value, "undated_count")) chapitre(s) avec un cours sans date fiable ne sont pas inclus.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))

                if complete || index >= currentItems.count {
                    ContentUnavailableView("Révision terminée", systemImage: "checkmark.circle",
                                           description: Text(isFlashcardMode
                                               ? "Tes progrès de flashcards ont été enregistrés."
                                               : "Tu as parcouru tous les exercices de cette révision."))
                    Button("Terminer") { dismiss() }.buttonStyle(.borderedProminent)
                } else if isFlashcardMode {
                    flashcardContent(currentItems[index])
                } else {
                    exerciseContent(currentItems[index])
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .focusable()
        }
        .frostedScrollSurface()
        .onKeyPress(.rightArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(4)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(2)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard isFlashcardMode, revealed, !saving else { return .ignored }
            gradeCard(5)
            return .handled
        }
    }

    private func flashcardContent(_ card: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Flashcard \(index + 1)/\(cards.count)").font(.caption.weight(.semibold))
                Spacer()
                Text([J.str(card, "source_lesson_name"), J.str(card, "source_date")]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(J.str(card, "learn")).font(.headline).foregroundStyle(store.theme.accent)
            MarkdownText(text: J.str(card, "front")).font(.title3.weight(.medium)).textSelection(.enabled)
            if revealed {
                Divider()
                MarkdownText(text: J.str(card, "back")).font(.body).textSelection(.enabled)
                if !J.str(card, "hint").isEmpty {
                    Text("Indice : \(J.str(card, "hint"))").font(.callout).foregroundStyle(.secondary)
                }
                if !J.str(card, "ai_commentary").isEmpty {
                    MarkdownText(text: J.str(card, "ai_commentary")).font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("↓ Peu compris") { gradeCard(2) }.disabled(saving)
                    Button("→ Compris") { gradeCard(4) }.disabled(saving)
                    Button("↑ Parfait") { gradeCard(5) }.buttonStyle(.borderedProminent).disabled(saving)
                }
                .buttonStyle(.bordered)
                Text("Flèches : ↓ peu compris · → compris · ↑ parfait")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Button("Afficher la réponse") { revealed = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func exerciseContent(_ exercise: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Exercice \(index + 1)/\(exercises.count)").font(.caption.weight(.semibold))
                Spacer()
                Text(J.str(exercise, "source_date")).font(.caption).foregroundStyle(.secondary)
            }
            let qFormat = J.str(exercise, "format")
            let qDetails = J.dict(exercise["details"]) ?? [:]
            if qFormat == "Image" {
                let image = J.str(qDetails, "image")
                if !image.isEmpty {
                    if image.hasPrefix("http"), let url = URL(string: image) {
                        AsyncImage(url: url) { img in img.resizable().scaledToFit() } placeholder: { ProgressView() }
                            .frame(maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        Text(image).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if !J.str(qDetails, "caption").isEmpty {
                    Text(J.str(qDetails, "caption")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if qFormat == "BigText", !J.str(qDetails, "kicker").isEmpty {
                Text(J.str(qDetails, "kicker")).font(.caption.weight(.bold))
                    .foregroundStyle(store.theme.accent)
            }
            MarkdownText(text: J.str(exercise, "question"))
                .font(qFormat == "BigText" ? .title.weight(.bold) : .title3.weight(.medium))
                .textSelection(.enabled)
            if revealed {
                Divider()
                MarkdownText(text: answerMarkdown(exercise["answer"]))
                    .font(.body).textSelection(.enabled)
                if !J.str(exercise, "hint").isEmpty {
                    Text("Indice : \(J.str(exercise, "hint"))").font(.callout).foregroundStyle(.secondary)
                }
                if !J.str(exercise, "explanation").isEmpty {
                    MarkdownText(text: J.str(exercise, "explanation")).font(.callout).foregroundStyle(.secondary)
                }
                Button(index + 1 == exercises.count ? "Terminer" : "Exercice suivant") {
                    index += 1
                    revealed = false
                    if index >= exercises.count { complete = true }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Voir la réponse") { revealed = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    /// Réponse structurée → markdown lisible (jamais de JSON brut) :
    /// Vrai/Faux + justification, texte, trous, sinon lignes clé: valeur.
    private func answerMarkdown(_ raw: Any?) -> String {
        guard let raw, !(raw is NSNull) else { return "" }
        if let s = raw as? String { return s }
        guard let d = raw as? [String: Any] else { return "\(raw)" }
        if let v = d["value"] as? Bool {
            let just = J.str(d, "justification")
            return "**\(v ? "Vrai" : "Faux").**" + (just.isEmpty ? "" : " \(just)")
        }
        for key in ["text", "answer", "solution", "correct"] {
            if let t = d[key] as? String, !t.isEmpty { return t }
        }
        if let blanks = d["blanks"] as? [Any], !blanks.isEmpty {
            return blanks.map { "- \($0)" }.joined(separator: "\n")
        }
        let lines = d.compactMap { k, v -> String? in
            guard !(v is [Any]) && !(v is [String: Any]) && !(v is NSNull) else { return nil }
            return "- **\(k)** : \(v)"
        }
        return lines.joined(separator: "\n")
    }

    private func prepare() async {
        loading = true
        error = nil
        synthProgress = 0
        synthLabel = "Lecture des cours…"
        defer { loading = false; synthProgress = nil; synthLabel = "" }
        do {
            session = try await store.synthesize(amount: amount, unit: unit, mode: mode, subjectId: subjectId) { pct, label in
                synthProgress = pct
                synthLabel = label
            }
            index = 0
            revealed = false
            complete = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func gradeCard(_ quality: Int) {
        guard index < cards.count else { return }
        let card = cards[index]
        saving = true
        error = nil
        Task {
            do {
                try await store.gradeFlashcard(
                    lessonId: J.int(card, "source_lesson_id"),
                    cardId: J.str(card, "card_id"),
                    front: J.str(card, "front"),
                    quality: quality
                )
                index += 1
                revealed = false
                if index >= cards.count {
                    complete = true
                    await store.loadAll()
                }
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}
