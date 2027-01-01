import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Chapter tools — mirror of chapter-tools.js
// Method library, course reader, lesson import, guided learn sessions,
// spaced review planner, exam plan and AI course editing.

// MARK: - Review method catalog (REVIEW_CATEGORIES)

struct ReviewMethod: Identifiable {
    let key: String
    let label: String
    let desc: String
    var builtIn = false
    var gen = false
    var id: String { key }
}

struct ReviewCategory: Identifiable {
    let title: String
    let methods: [ReviewMethod]
    var id: String { title }
}

enum ReviewCatalog {
    static let categories: [ReviewCategory] = [
        ReviewCategory(title: "1 · Apprendre un cours", methods: [
            ReviewMethod(key: "feynman", label: "Méthode Feynman", desc: "Explique une notion avec tes mots — l'IA traque les incompréhensions"),
            ReviewMethod(key: "guided", label: "Apprentissage guidé", desc: "Notion par notion, avec vérification à chaque étape"),
            ReviewMethod(key: "chunking", label: "Segmentation", desc: "Petits blocs logiques de 3-5 idées, vérifiés un par un"),
            ReviewMethod(key: "examples", label: "Par les exemples", desc: "Des exemples concrets pour illustrer chaque notion"),
            ReviewMethod(key: "analogies", label: "Par les analogies", desc: "Relie chaque notion abstraite au quotidien"),
            ReviewMethod(key: "socratic", label: "Questionnement socratique", desc: "L'IA te guide par questions, sans jamais donner la réponse"),
            ReviewMethod(key: "dual_coding", label: "Dual coding", desc: "Texte + schémas décrits pour chaque notion"),
            ReviewMethod(key: "active_recall", label: "Rappel actif", desc: "Questions sans indices — tu dois retrouver l'info de mémoire"),
        ]),
        ReviewCategory(title: "2 · Réviser un cours", methods: [
            ReviewMethod(key: "spaced", label: "Répétition espacée", desc: "Plan J0 → J+N : choisis semaines et intervalles", builtIn: true),
            ReviewMethod(key: "targeted", label: "Révision ciblée", desc: "Uniquement tes notions les plus fragiles (selon ta maîtrise)"),
            ReviewMethod(key: "cumulative", label: "Révision cumulative", desc: "Mélange tout le cours, le plus ancien d'abord — anti-oubli"),
            ReviewMethod(key: "interleaving", label: "Révision intercalée", desc: "Mélange les types de notions au lieu de bloquer par sujet"),
            ReviewMethod(key: "leitner", label: "Leitner", desc: "Cartes mémoire notées easy/hard — l'IA reprogramme la prochaine revue"),
            ReviewMethod(key: "smart_plan", label: "Plan de révision intelligent", desc: "Document : quoi réviser, dans quel ordre, à quel rythme", gen: true),
        ]),
        ReviewCategory(title: "3 · Relecture rapide", methods: [
            ReviewMethod(key: "skim", label: "Skimming", desc: "Guide de lecture rapide : structure et grandes idées", gen: true),
            ReviewMethod(key: "scan", label: "Scanning", desc: "Fiche de repérage : dates, définitions, formules, noms", gen: true),
            ReviewMethod(key: "keywords", label: "Mots-clés", desc: "Les termes essentiels avec définition en une ligne", gen: true),
            ReviewMethod(key: "outline_read", label: "Titres & sous-titres", desc: "Le squelette du cours pour parcourir vite", gen: true),
            ReviewMethod(key: "synth_read", label: "Lecture synthétique", desc: "Version courte (~300 mots) de l'essentiel", gen: true),
            ReviewMethod(key: "reactivation", label: "Réactivation", desc: "Rappels ultra-courts en rafale sur tout le cours"),
        ]),
        ReviewCategory(title: "4 · Tester ses connaissances", methods: [
            ReviewMethod(key: "quick_check", label: "Mini-test", desc: "3-5 questions — les notions clés sont-elles comprises ?"),
            ReviewMethod(key: "open_questions", label: "Questions ouvertes", desc: "Tu formules ta réponse, l'IA évalue sa complétude"),
            ReviewMethod(key: "true_false", label: "Vrai ou faux", desc: "Affirmations à vérifier, une par une"),
            ReviewMethod(key: "fill_blanks", label: "Texte à trous", desc: "Retrouve les mots manquants des phrases du cours"),
            ReviewMethod(key: "reverse_questions", label: "Questions inversées", desc: "L'IA donne la réponse, tu retrouves la question"),
            ReviewMethod(key: "restatement", label: "Test de restitution", desc: "Retelle une section sans notes — l'IA compare"),
            ReviewMethod(key: "diagnose", label: "Test diagnostique", desc: "Évalue ton niveau initial et liste les lacunes"),
            ReviewMethod(key: "activities", label: "QCM · Examen blanc", desc: "Test chronométré, note /x, remarque de progression", builtIn: true),
        ]),
        ReviewCategory(title: "5 · Structurer le cours", methods: [
            ReviewMethod(key: "course_outline", label: "Plan hiérarchique", desc: "Chapitres → parties → notions, avec descriptions", gen: true),
            ReviewMethod(key: "mindmap", label: "Carte mentale", desc: "La structure du cours en arborescence", gen: true),
            ReviewMethod(key: "concept_map", label: "Concept map", desc: "Réseau de concepts et leurs relations logiques", gen: true),
            ReviewMethod(key: "table", label: "Tableau comparatif", desc: "Notion | définition | exemple | erreur fréquente", gen: true),
            ReviewMethod(key: "timeline", label: "Frise chronologique", desc: "Tous les événements datés dans l'ordre", gen: true),
            ReviewMethod(key: "logic_tree", label: "Arbre logique", desc: "Cause → conséquence → dépendance entre notions", gen: true),
            ReviewMethod(key: "glossary", label: "Glossaire", desc: "Tous les termes importants définis", gen: true),
            ReviewMethod(key: "priorities", label: "Hiérarchisation", desc: "Notions classées : fondamental / secondaire / complémentaire", gen: true),
        ]),
        ReviewCategory(title: "6 · Approfondir en s'exerçant", methods: [
            ReviewMethod(key: "exercises", label: "Exercices progressifs", desc: "Du plus simple au plus dur, corrigé à chaque étape"),
            ReviewMethod(key: "direct_application", label: "Application directe", desc: "Chaque exercice applique UNE notion immédiatement"),
            ReviewMethod(key: "problems", label: "Résolution de problèmes", desc: "Problèmes concrets avec indices avant la solution"),
            ReviewMethod(key: "transfer", label: "Transfert", desc: "Applique une notion du cours à un contexte nouveau"),
            ReviewMethod(key: "pbl", label: "Apprentissage par problèmes", desc: "Tu découvres les notions en résolvant un problème ouvert"),
            ReviewMethod(key: "learning_from_errors", label: "Apprentissage par erreurs", desc: "Repère et corrige les erreurs plantées par l'IA"),
            ReviewMethod(key: "synthesis_exercises", label: "Exercices de synthèse", desc: "Mobilise plusieurs sections du cours à la fois"),
            ReviewMethod(key: "case_study", label: "Cas pratiques", desc: "Scénarios réels à analyser avec le cours"),
            ReviewMethod(key: "oral", label: "Interrogation orale", desc: "Examen oral simulé — question par question, verdict final"),
        ]),
        ReviewCategory(title: "7 · Fiches de révision", methods: [
            ReviewMethod(key: "summary", label: "Fiche synthétique", desc: "Résumé structuré : notions clés, définitions, formules", gen: true),
            ReviewMethod(key: "fiches", label: "Fiches recto-verso", desc: "15-30 cartes Q/R couvrant tout le cours", gen: true),
            ReviewMethod(key: "fiche_theme", label: "Fiches thématiques", desc: "Une fiche par notion : points clés + exemple + erreur", gen: true),
            ReviewMethod(key: "fiche_definitions", label: "Fiche définitions", desc: "Toutes les définitions importantes regroupées", gen: true),
            ReviewMethod(key: "fiche_formulas", label: "Fiche formules", desc: "Formules, propriétés et conditions d'utilisation", gen: true),
            ReviewMethod(key: "fiche_method", label: "Fiche méthode", desc: "Les démarches pas à pas pour résoudre", gen: true),
            ReviewMethod(key: "fiche_errors", label: "Fiche erreurs", desc: "Erreurs fréquentes et leurs corrections", gen: true),
            ReviewMethod(key: "fiche_chrono", label: "Fiche chronologique", desc: "Dates et événements importants", gen: true),
        ]),
        ReviewCategory(title: "8 · Flashcards", methods: [
            ReviewMethod(key: "flashcards", label: "Flashcards", desc: "Cartes dues d'abord, notées Encore/Dur/Bien/Facile — l'IA reprogramme chaque carte (SM-2)", builtIn: true),
        ]),
        ReviewCategory(title: "9 · Revoir le cours du jour", methods: [
            ReviewMethod(key: "immediate_recall", label: "Rappel actif immédiat", desc: "Questions juste après le cours pour consolider"),
            ReviewMethod(key: "blurting", label: "Blurting", desc: "Rejette tout ce dont tu te souviens, puis compare au cours"),
            ReviewMethod(key: "mini_test", label: "Mini-test de compréhension", desc: "3-5 questions + verdict sur les notions fragiles"),
            ReviewMethod(key: "today_fiche", label: "Fiche automatique du jour", desc: "Synthèse de la séance la plus récente", gen: true),
            ReviewMethod(key: "prerequisites", label: "Révision des prérequis", desc: "Les connaissances antérieures nécessaires au nouveau cours"),
        ]),
        ReviewCategory(title: "10 · Fonctionnalités intelligentes", methods: [
            ReviewMethod(key: "error_journal", label: "Journal des erreurs", desc: "Consulte et complète les erreurs d'une matière, avec leur correction et leur gravité", builtIn: true),
            ReviewMethod(key: "weekly_errors", label: "Erreurs de la semaine", desc: "Revois les erreurs rencontrées cette semaine, toutes matières confondues", builtIn: true),
            ReviewMethod(key: "error_analysis", label: "Analyse des erreurs", desc: "Détecte tes erreurs récurrentes et leurs causes"),
            ReviewMethod(key: "gap_prediction", label: "Prédiction des lacunes", desc: "Les notions futures qui te poseront problème"),
        ]),
        ReviewCategory(title: "11 · Révision globale", methods: [
            ReviewMethod(key: "global_synthesis", label: "Révision globale", desc: "Synthèse datée de toutes les matières, par exercices rapides ou flashcards"),
        ]),
    ]

    static let generatorMethods: Set<String> = [
        "summary", "fiches", "mindmap", "table",
        "skim", "scan", "keywords", "outline_read", "synth_read",
        "course_outline", "concept_map", "timeline", "logic_tree", "glossary", "priorities",
        "fiche_definitions", "fiche_formulas", "fiche_method", "fiche_errors", "fiche_chrono", "fiche_theme",
        "smart_plan", "today_fiche",
    ]

    static func method(_ key: String) -> ReviewMethod? {
        categories.flatMap(\.methods).first { $0.key == key }
    }
}

// MARK: - Shared panel style (site .ws-dashboard-panel)

struct ChapterPanel<Content: View>: View {
    let eyebrow: String
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow)
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(AppTheme.uiAccent)
                Text(title).font(.headline.weight(.bold))
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
    }
}

struct ChapterActionButton: View {
    let icon: String
    let title: String
    let desc: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(AppTheme.uiAccent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(prominent ? AppTheme.uiAccent.opacity(0.10) : AppTheme.uiPanel,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(prominent ? AppTheme.uiAccent.opacity(0.35) : AppTheme.uiLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Method library sheet

struct MethodLibrarySheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let onPick: (ReviewMethod) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var gapActions = false
    @State private var pendingPick: ReviewMethod? = nil

    private var weak: [(name: String, score: Double)] { weakNotions(of: chapter) }

    private var notionCount: Int {
        var raw: Any? = chapter["mastery"]
        if let s = raw as? String, let d = s.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { raw = j }
        guard let m = raw as? [String: Any],
              let scores = m["notion_scores"] as? [String: Any] else { return 0 }
        return scores.count
    }

    private var masteryAvg: Double? {
        var raw: Any? = chapter["mastery"]
        if let s = raw as? String, let d = s.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { raw = j }
        guard let m = raw as? [String: Any] else { return nil }
        return (m["avg"] as? Double) ?? (m["avg"] as? Int).map { Double($0) } ?? (m["avg"] as? NSNumber)?.doubleValue
    }

    private var hasFlash: Bool {
        let cards = ChapterDetailView.flashcards(of: chapter)
        return !cards.isEmpty
    }
    private var hasActivities: Bool {
        guard let data = J.str(chapter, "tests").data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let acts = json["activities"] as? [Any] else { return false }
        return !acts.isEmpty
    }
    private var hasPlan: Bool { !J.str(chapter, "review_plan").isEmpty }

    private func status(_ m: ReviewMethod) -> String? {
        switch m.key {
        case "flashcards":
            guard hasFlash else { return "Pas encore de flashcards — générez-les d'abord" }
            let today = J.todayKey()
            let due = ChapterDetailView.flashcards(of: chapter).filter {
                let d = J.str($0, "due")
                return d.isEmpty || d <= today
            }.count
            return due > 0 ? "\(due) carte\(due > 1 ? "s" : "") à réviser" : "Toutes les cartes sont à jour ✓"
        case "activities":
            return hasActivities ? "Test chronométré avec note /x" : "Pas encore d'activités — générez-les d'abord"
        case "spaced":
            return hasPlan ? "Plan de révision existant" : "Planifiez les révisions par semaine / intervalle"
        default: return nil
        }
    }
    private func disabled(_ m: ReviewMethod) -> Bool {
        (m.key == "flashcards" && !hasFlash) || (m.key == "activities" && !hasActivities)
    }

    private var filtered: [ReviewCategory] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return ReviewCatalog.categories }
        return ReviewCatalog.categories.compactMap { cat in
            let methods = cat.methods.filter {
                $0.label.lowercased().contains(q) || $0.desc.lowercased().contains(q)
            }
            return methods.isEmpty ? nil : ReviewCategory(title: cat.title, methods: methods)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if masteryAvg != nil {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Maîtrise \(Int(masteryAvg ?? 0)) %")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(AppTheme.uiAccent)
                                Spacer()
                                Text("\(notionCount) notion\(notionCount > 1 ? "s" : "") évaluée\(notionCount > 1 ? "s" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if weak.isEmpty {
                                Text("Aucune notion fragile — tout est au-dessus de 60 %.")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("À retravailler :")
                                    .font(.caption).foregroundStyle(.secondary)
                                FlowRow(spacing: 6) {
                                    ForEach(weak, id: \.name) { w in
                                        Text("\(w.name) (\(Int(w.score)) %)")
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(AppTheme.uiDanger.opacity(0.12), in: Capsule())
                                            .foregroundStyle(AppTheme.uiDanger)
                                    }
                                }
                                Button { gapActions = true } label: {
                                    Label("Ressources pour les lacunes", systemImage: "plus.circle")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                ForEach(filtered) { cat in
                    Section(cat.title) {
                        ForEach(cat.methods) { m in
                            Button {
                                dismiss()
                                onPick(m)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(m.label).font(.subheadline.weight(.semibold))
                                        if m.builtIn {
                                            Text("intégré").font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(AppTheme.uiAccent.opacity(0.15), in: Capsule())
                                                .foregroundStyle(AppTheme.uiAccent)
                                        }
                                        if m.gen {
                                            Text("document").font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.white.opacity(0.1), in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Text(m.desc).font(.caption).foregroundStyle(.secondary)
                                    if let s = status(m) {
                                        Text(s).font(.caption2).foregroundStyle(AppTheme.uiAccent)
                                    }
                                }
                            }
                            .disabled(disabled(m))
                            .opacity(disabled(m) ? 0.45 : 1)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher une méthode")
            .navigationTitle("Méthodes de travail")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .sheet(isPresented: $gapActions) {
                GapActionsSheet(store: store, chapter: chapter, weak: weak) {
                    pendingPick = ReviewMethod(key: "targeted", label: "Révision ciblée", desc: "")
                }
            }
            .onChange(of: pendingPick != nil) { _, requested in
                guard requested, let m = pendingPick else { return }
                pendingPick = nil
                dismiss()
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    onPick(m)
                }
            }
        }
        .frostedSheet()
    }
}

// MARK: - Learn session launcher (guided methods + generator documents)

/// Routes a picked method: built-ins handled by the caller, generators show a
/// document, everything else opens a guided session (session-start → runner).
enum LearnRouter {
    /// Returns true when the method needs the guided session runner.
    static func isGuided(_ key: String) -> Bool {
        guard let m = ReviewCatalog.method(key) else { return true }
        return !m.gen
    }
}

/// One-shot generator methods → POST learn {method} → material document.
struct LearnMaterialView: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let methodKey: String
    @Environment(\.dismiss) private var dismiss
    @State private var material = ""
    @State private var loading = true
    @State private var error: String?

    private var title: String {
        ReviewCatalog.method(methodKey)?.label ?? methodKey
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading {
                    ProgressView("Préparation du document avec l'IA…")
                        .padding(.top, 40)
                } else if let error {
                    Text(error).foregroundStyle(AppTheme.uiDanger).padding()
                } else {
                    MarkdownText(text: material, accent: AppTheme.uiAccent, font: .callout)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(store.theme.backgroundView())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !material.isEmpty {
                        Button {
                            UIPasteboard.general.string = material
                        } label: { Image(systemName: "doc.on.doc") }
                    }
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                }
            }
        }
        .task { await load() }
        .aiLoading(loading && material.isEmpty, title: title,
                   status: "L'IA prépare le document…")
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let res = try await store.api.learning("learn", [
                "lesson_id": J.int(chapter, "lesson_id"),
                "method": methodKey,
            ])
            material = J.str(res, "material")
            if material.isEmpty { error = "Document vide retourné par l'IA." }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Course reader (openChapterCourse)

struct CourseReaderView: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss
    @State private var visualsTab: Int? = nil
    @State private var courseTab = 0 // 0 = Cours généré, 1 = Importé / notes

    private func visualSpec(_ key: String) -> [String: Any]? {
        let raw = J.str(chapter, key)
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    private var diagramSpec: [String: Any]? { visualSpec("diagram") }
    private var hasMindMap: Bool { visualSpec("mind_card") != nil }

    private var entries: [(day: String, content: String)] {
        WorkspaceStore.courseDays(of: chapter)
    }

    /// Cours généré par l'IA — clé "generated" uniquement (miroir web).
    private var generatedEntry: (day: String, content: String)? {
        entries.first { $0.day == "generated" }
    }

    /// Contenu importé / rédigé — jours datés (récent → ancien) + sans date +
    /// sources brutes. Miroir de chapterImportedEntries() web.
    private var importedEntries: [(label: String, content: String)] {
        var out: [(String, String)] = []
        for e in entries where e.day != "generated" && e.day != "legacy" {
            out.append((courseDayLabel(e.day), e.content))
        }
        if let legacy = entries.first(where: { $0.day == "legacy" }) {
            out.append(("Date de cours inconnue", legacy.content))
        }
        let raw = J.str(chapter, "raw_lessons")
        if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append(("Notes de cours importées", raw))
        }
        let rec = J.str(chapter, "raw_recorded_lessons")
        if !rec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append(("Transcription du cours", rec))
        }
        return out
    }

    private var hasGen: Bool { generatedEntry != nil }
    private var hasImp: Bool { !importedEntries.isEmpty }
    private var showCourseTabs: Bool { hasGen && hasImp }
    private var showGenerated: Bool { showCourseTabs ? courseTab == 0 : hasGen }

    /// « lundi 12 janvier 2026 » — même format que le web (fr-FR long).
    private func courseDayLabel(_ day: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEEE d MMMM yyyy"
        f.timeZone = TimeZone(secondsFromGMT: 0)
        guard let d = f.date(from: day) else { return day }
        return f.string(from: d)
    }

    private var subjectName: String { store.subjectName(J.int(chapter, "subject_id")) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !hasGen && !hasImp {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Aucun cours généré").font(.headline)
                            Text("Le cours affiché ici est celui construit par l'IA à partir de tes notes importées.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(.top, 30)
                    } else {
                        // Switcher « Cours généré / Importé·notes » — un seul
                        // affiché à la fois, comme sur le web.
                        if showCourseTabs {
                            GlassPicker(
                                items: [
                                    (icon: "sparkles", title: "Cours généré"),
                                    (icon: "doc.text", title: "Importé / notes"),
                                ],
                                selection: $courseTab,
                                accent: AppTheme.uiAccent
                            )
                        }
                        if showGenerated, let gen = generatedEntry {
                            MarkdownText(text: gen.content, accent: AppTheme.uiAccent, font: .callout)
                        } else {
                            ForEach(Array(importedEntries.enumerated()), id: \.offset) { _, e in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(e.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    MarkdownText(text: e.content, accent: AppTheme.uiAccent, font: .callout)
                                }
                            }
                        }
                    }

                    if let spec = diagramSpec {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("SCHÉMA").eyebrowStyle
                            Text("Visualisation animée").font(.headline)
                            ChapterDiagramView(spec: spec)
                                .frame(maxHeight: 380)
                                .padding(12)
                                .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.uiLine, lineWidth: 1))
                        }
                    }

                    if diagramSpec != nil || hasMindMap {
                        HStack(spacing: 10) {
                            if hasMindMap {
                                Button { visualsTab = 0 } label: {
                                    Label("Carte mentale", systemImage: "circle.hexagongrid")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                            if diagramSpec != nil {
                                Button { visualsTab = 1 } label: {
                                    Label("Schéma", systemImage: "rectangle.on.rectangle.slash")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                }
                .padding(16)
            }
            .background(store.theme.backgroundView())
            .navigationTitle(J.str(chapter, "lesson_name"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .sheet(isPresented: Binding(
                get: { visualsTab != nil },
                set: { if !$0 { visualsTab = nil } }
            )) {
                ChapterVisualsSheet(chapter: chapter, initialTab: visualsTab ?? 0)
            }
        }
    }
}

// MARK: - Import lesson (clean-lesson → update-chapter append)

/// Pending attachment picked in the import sheet — either a security-scoped
/// file URL (Files app / voice memo) or in-memory data (photo library).
private struct PendingFile: Identifiable {
    let id = UUID()
    let name: String
    let mime: String
    enum Source { case url(URL), data(Data) }
    let source: Source
    var size: Int {
        switch source {
        case .data(let d): return d.count
        case .url(let u):
            return (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
    }
}

/// File série pour les appels AVAudioSession de l'import — setActive peut
/// bloquer : hors du main thread (warning AVAudioSession), ordre FIFO gardé.
private let importAudioSessionQueue = DispatchQueue(label: "lumaris.import-audio-session")

struct ImportLessonSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var target = "raw_lessons"
    @State private var text = ""
    @State private var sessionDate = Date()
    @State private var genFlashcards = false
    @State private var webSearch = ""
    @State private var analyzePhotosWithAI = false
    @State private var photoAnalysisStatus: String?
    @State private var busy = false
    @State private var error: String?

    // Multi-source attachments: files, photos, voice memos — all at once.
    @State private var pending: [PendingFile] = []
    /// Files already stored (MEGA / ED cloud / ED workspace) linked by id —
    /// no upload needed, the id goes straight into linked_files.
    @State private var linkedPicks: [FileLinkItem] = []
    @State private var showFilePicker = false
    @State private var linkPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var recorder: AVAudioRecorder?
    @State private var recordingURL: URL?
    @State private var isRecording = false
    @State private var recordStarted = Date()

    private var hasContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty || !linkedPicks.isEmpty
    }

    /// Brouillon par chapitre — équivalent du sessionStorage du web
    /// (import-lesson.js draftKey) : le texte et les options survivent à la
    /// fermeture de la feuille tant que l'import n'a pas abouti.
    private var draftKey: String { "import_draft_\(J.int(chapter, "lesson_id"))" }

    private func saveDraft() {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withFullDate]
        UserDefaults.standard.set([
            "text": text,
            "target": target,
            "session_date": fmt.string(from: sessionDate),
            "gen_flashcards": genFlashcards,
            "web_search": webSearch,
            "analyze_photos": analyzePhotosWithAI,
        ], forKey: draftKey)
    }

    private func loadDraft() {
        guard let d = UserDefaults.standard.dictionary(forKey: draftKey) else { return }
        if let s = d["text"] as? String, !s.isEmpty { text = s }
        if let s = d["target"] as? String, !s.isEmpty { target = s }
        if let s = d["session_date"] as? String,
           let date = ISO8601DateFormatter().date(from: s) { sessionDate = date }
        if let b = d["gen_flashcards"] as? Bool { genFlashcards = b }
        if let s = d["web_search"] as? String { webSearch = s }
        if let b = d["analyze_photos"] as? Bool { analyzePhotosWithAI = b }
    }

    private func clearDraft() {
        UserDefaults.standard.removeObject(forKey: draftKey)
    }

    private var aiLoadStatus: String {
        let s = photoAnalysisStatus ?? ""
        return s.isEmpty ? "Nettoyage et enregistrement…" : s
    }

    var body: some View {
        importSheet
            .aiLoading(busy, title: "Import de la leçon", status: aiLoadStatus)
    }

    private var importSheet: some View {
        NavigationStack {
            Form {
                destinationSection
                Section("Date de séance") {
                    DatePicker("", selection: $sessionDate, displayedComponents: .date)
                }
                Section("Texte (optionnel si vous joignez des fichiers)") {
                    TextEditor(text: $text)
                        .frame(minHeight: 120)
                }
                attachmentsSection
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Ajouter du cours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Import…" : "Importer") { Task { await importLesson() } }
                        .disabled(busy || !hasContent)
                }
            }
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    for url in urls {
                        let scoped = url.startAccessingSecurityScopedResource()
                        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                        guard !isDir else { if scoped { url.stopAccessingSecurityScopedResource() }; continue }
                        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                        pending.append(PendingFile(name: url.lastPathComponent, mime: mime, source: .url(url)))
                    }
                }
            }
            .sheet(isPresented: $linkPicker) {
                FileLinkPickerSheet(store: store, linked: Set(existingFileIds())) { item in
                    if !linkedPicks.contains(where: { $0.id == item.id }) {
                        linkedPicks.append(item)
                    }
                }
            }
            .onChange(of: photoItems) { _, items in
                Task { await loadPhotos(items) }
            }
            .onChange(of: text) { _, _ in saveDraft() }
            .onChange(of: target) { _, _ in saveDraft() }
            .onChange(of: sessionDate) { _, _ in saveDraft() }
            .onChange(of: genFlashcards) { _, _ in saveDraft() }
            .onChange(of: webSearch) { _, _ in saveDraft() }
            .onChange(of: analyzePhotosWithAI) { _, _ in saveDraft() }
            .onAppear { loadDraft() }
            .onDisappear { stopRecording(save: false) }
        }
        .frostedSheet()
    }

    // MARK: - Pickers

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        photoItems = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            if analyzePhotosWithAI {
                // Vision import — the AI worker picks each provider's native
                // image format (Gemini inline_data, Groq image_url, Workers AI
                // vision). Convert to JPEG first: providers don't read HEIC.
                photoAnalysisStatus = "Analyse IA de la photo…"
                guard let ui = UIImage(data: data),
                      let jpeg = ui.jpegData(compressionQuality: 0.85) else {
                    photoAnalysisStatus = "Photo illisible — ignorée."
                    continue
                }
                do {
                    let res = try await store.api.learning("import-image", [
                        "image": jpeg.base64EncodedString(),
                        "mime": "image/jpeg",
                        "source": "import",
                        "web_search": webSearch,
                    ])
                    if let t = res["text"] as? String,
                       !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? t : "\(text)\n\n\(t)"
                        photoAnalysisStatus = "Texte de la photo ajouté ci-dessus."
                    } else {
                        photoAnalysisStatus = "L'IA n'a rien reconnu sur cette photo."
                    }
                } catch {
                    photoAnalysisStatus = "Analyse IA impossible : \(error.localizedDescription)"
                }
                continue
            }
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
            pending.append(PendingFile(name: "Photo \(pending.count + 1).\(ext)", mime: mime, source: .data(data)))
        }
        if !analyzePhotosWithAI { photoAnalysisStatus = nil }
    }

    private func toggleRecording() {
        if isRecording { stopRecording(save: true) } else { startRecording() }
    }

    private func startRecording() {
        Task {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = await AVAudioApplication.requestRecordPermission()
            } else {
                granted = await withCheckedContinuation { cont in
                    AVAudioSession.sharedInstance().requestRecordPermission { cont.resume(returning: $0) }
                }
            }
            guard granted else {
                error = "Autorisez le micro dans Réglages pour enregistrer un vocal."
                return
            }
            do {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    importAudioSessionQueue.async {
                        do {
                            let s = AVAudioSession.sharedInstance()
                            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                            try s.setActive(true)
                            cont.resume()
                        } catch {
                            cont.resume(throwing: error)
                        }
                    }
                }
                let fmt = DateFormatter()
                fmt.dateFormat = "yyyy-MM-dd HH-mm"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("vocal-\(fmt.string(from: Date())).m4a")
                recordingURL = url
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: 44100,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                ]
                recorder = try AVAudioRecorder(url: url, settings: settings)
                recorder?.record()
                recordStarted = Date()
                isRecording = true
            } catch {
                self.error = "Enregistrement impossible : \(error.localizedDescription)"
            }
        }
    }

    private func stopRecording(save: Bool) {
        guard isRecording else { return }
        recorder?.stop()
        recorder = nil
        isRecording = false
        importAudioSessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        guard save, let url = recordingURL else { return }
        recordingURL = nil
        Task { await transcribeVoice(url: url) }
    }

    /// Dictée vocale → transcription serveur (Groq Whisper via /transcribe)
    /// puis relecture IA (clean-lesson) — le texte rejoint l'éditeur, l'audio
    /// n'est pas joint comme fichier. Mêmes instructions que le web
    /// (script.js setImportCleaner : marqueurs ^…^ / ~…~ conservés).
    private func transcribeVoice(url: URL) async {
        photoAnalysisStatus = "Transcription du vocal…"
        do {
            let data = try Data(contentsOf: url)
            let res = try await store.api.learning("transcribe", [
                "audio": data.base64EncodedString(),
                "mime": "audio/mp4",
                "lang": "",
            ])
            var spoken = J.str(res, "text")
            guard !spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                photoAnalysisStatus = "Rien de reconnu dans le vocal."
                return
            }
            if let cleaned = try? await store.api.learning("clean-lesson", [
                "text": spoken,
                "instructions": "Transcription vocale : corrige les erreurs de reconnaissance et remets le texte en forme logique. CONSERVE intégralement et à l'identique les marqueurs ^…^ (exposant) et ~…~ (indice) — ne les supprime, ne les déplace et ne les reformule pas.",
                "source": "voice-dictation",
                "lesson_id": J.int(chapter, "lesson_id"),
                "subject_id": J.int(chapter, "subject_id"),
                "web_search": webSearch,
            ]), let t = cleaned["text"] as? String,
               !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                spoken = t
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? spoken : "\(text)\n\n\(spoken)"
            photoAnalysisStatus = "Dictée ajoutée au texte ci-dessus."
        } catch {
            photoAnalysisStatus = "Transcription impossible : \(error.localizedDescription)"
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func iconFor(_ mime: String) -> String {
        if mime.hasPrefix("image/") { return "photo" }
        if mime.hasPrefix("audio/") { return "waveform" }
        if mime.contains("pdf") { return "doc.richtext" }
        if mime.contains("word") || mime.contains("document") { return "doc.text" }
        return "doc"
    }

    private func fmtSize(_ bytes: Int) -> String {
        guard bytes > 0 else { return "" }
        let k: Double = 1024
        let units = ["o", "Ko", "Mo", "Go"]
        let i = min(units.count - 1, Int(log(Double(bytes)) / log(k)))
        return String(format: "%.1f %@", Double(bytes) / pow(k, Double(i)), units[i])
    }

    private var attachmentNote: String {
        "\(pending.count + linkedPicks.count) pièce(s) jointe(s) — les nouveaux fichiers sont envoyés sur MEGA, les fichiers existants sont liés par ID."
    }

    @ViewBuilder
    private var destinationSection: some View {
        Section("Destination") {
            Picker("Champ", selection: $target) {
                Text("Notes de cours (brutes)").tag("raw_lessons")
                Text("Leçons enregistrées").tag("raw_recorded_lessons")
            }
            Toggle("Générer des flashcards après import", isOn: $genFlashcards)
            Picker("Recherche web", selection: $webSearch) {
                Text("Désactivée").tag("")
                Text("Vérifier l'orthographe").tag("spelling")
                Text("Vérifier (superficiel)").tag("quick")
                Text("Vérifier en profondeur").tag("deep")
                Text("Ajouter les informations manquantes").tag("enrich")
            }
        }
    }

    @ViewBuilder
    private var attachmentsSection: some View {
        Section {
            HStack(spacing: 10) {
                Button { showFilePicker = true } label: {
                    Label("Fichiers", systemImage: "doc.badge.plus")
                }
                PhotosPicker(selection: $photoItems, maxSelectionCount: 0, matching: .images) {
                    Label("Photos", systemImage: "photo.badge.plus")
                }
                Button { toggleRecording() } label: {
                    Label(isRecording ? "Stop" : "Vocal", systemImage: isRecording ? "stop.circle.fill" : "mic.fill")
                        .foregroundStyle(isRecording ? .red : .primary)
                }
                Button { linkPicker = true } label: {
                    Label("Existant", systemImage: "link")
                }
            }
            .font(.subheadline)
            Toggle("Analyser les photos avec l'IA", isOn: $analyzePhotosWithAI)
            if let photoAnalysisStatus {
                Text(photoAnalysisStatus).font(.caption).foregroundStyle(.secondary)
            }
            if isRecording {
                Label {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("Enregistrement… \(Int(ctx.date.timeIntervalSince(recordStarted))) s")
                            .font(.caption.monospacedDigit())
                    }
                } icon: {
                    Image(systemName: "record.circle").foregroundStyle(.red)
                }
            }
            ForEach(pending) { f in
                HStack {
                    Image(systemName: iconFor(f.mime))
                        .foregroundStyle(AppTheme.uiAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.subheadline).lineLimit(1)
                        Text(fmtSize(f.size)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        pending.removeAll { $0.id == f.id }
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                }
            }
            ForEach(linkedPicks) { f in
                HStack {
                    Image(systemName: f.source == "ed" ? "icloud" : "externaldrive")
                        .foregroundStyle(AppTheme.uiAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(f.name).font(.subheadline).lineLimit(1)
                            if f.source == "ed" {
                                Text("ED").font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(AppTheme.uiAccent.opacity(0.15), in: Capsule())
                                    .foregroundStyle(AppTheme.uiAccent)
                            }
                        }
                        Text(fmtSize(f.size)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        linkedPicks.removeAll { $0.id == f.id }
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                }
            }
            if !pending.isEmpty || !linkedPicks.isEmpty {
                Text(attachmentNote)
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) }
        } header: {
            Text("Supports joints")
        } footer: {
            Text("Images, PDF, audio, fichiers… Plusieurs sources en une seule fois. Le texte et les fichiers sont importés ensemble.")
        }
    }

    // MARK: - Import

    private func importLesson() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            let lessonId = J.int(chapter, "lesson_id")
            var uploadedIds: [String] = []

            // 1. Upload every pending attachment to MEGA first — the chapter
            //    is only touched once all uploads succeeded.
            for item in pending {
                let safe = item.name.replacingOccurrences(of: "[^\\w.\\-]+", with: "_", options: .regularExpression)
                let rel = "attachments/chapters/\(Int(Date().timeIntervalSince1970 * 1000))-\(safe.suffix(80))"
                let resp: [String: Any]
                switch item.source {
                case .data(let data):
                    resp = try await store.api.fileUpload(
                        data: data, filename: item.name, mimeType: item.mime, relativePath: rel)
                case .url(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    resp = try await store.api.fileUpload(
                        fileURL: url, filename: item.name, mimeType: item.mime, relativePath: rel)
                }
                guard let nodeId = J.optStr(resp, "nodeId"), !nodeId.isEmpty else {
                    throw APIClient.APIError.workerError("Réponse d'upload invalide pour \(item.name)")
                }
                uploadedIds.append(nodeId)
            }

            // 2. Text cleanup + merge (skipped when only files were added).
            var mergedField: String?
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var outText = text
                if let cleaned = try? await store.api.learning("clean-lesson", [
                    "text": text,
                    "instructions": "",
                    "source": "import",
                    "lesson_id": lessonId,
                    "subject_id": J.int(chapter, "subject_id"),
                    "web_search": webSearch,
                ]), let cleanedText = cleaned["text"] as? String, !cleanedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    outText = cleanedText
                }
                let current = J.str(chapter, target)
                mergedField = current.isEmpty ? outText : "\(current)\n\n\(outText)"
            }

            // 3. Merge attachment ids into linked_files (JSON array of ids —
            //    MEGA node ids or ED UNC paths for source="ed" rows).
            var fields: [String: Any] = [:]
            if let mergedField { fields[target] = mergedField }
            let linkedIds = uploadedIds + linkedPicks.map(\.id)
            if !linkedIds.isEmpty {
                var ids = existingFileIds()
                for id in linkedIds where !ids.contains(id) { ids.append(id) }
                if let json = String(data: try JSONSerialization.data(withJSONObject: ids), encoding: .utf8) {
                    fields["linked_files"] = json
                }
            }

            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withFullDate]
            fields["session_date"] = fmt.string(from: sessionDate)

            try await store.updateChapter(lessonId: lessonId, fields: fields)
            clearDraft()
            if genFlashcards && mergedField != nil {
                _ = try? await store.api.learning("flashcards", [
                    "lesson_id": lessonId, "append": true,
                ])
            }
            // Visuels à chaque import texte : carte mentale + schéma en mode
            // actualisation — en arrière-plan pour ne pas bloquer la fermeture.
            // À la toute fin du processus : génération automatique du cours
            // s'il n'existe pas encore (jamais de régénération auto).
            if mergedField != nil {
                let lid = lessonId
                Task {
                    _ = try? await store.api.learning("chapter-visuals", [
                        "lesson_id": lid, "update": true,
                    ])
                    let hasCourse = await chapterHasCourse()
                    if !hasCourse {
                        await generateCourseInBackground(lessonId: lid)
                    }
                }
            }
            await store.loadAll()
            onDone()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Le chapitre a-t-il déjà un cours généré ? La clé "generated" du body
    /// JSON couvre le nouveau format ; course-status (job « course » terminé)
    /// couvre l'ancien format où le cours était mélangé aux jours datés.
    private func chapterHasCourse() async -> Bool {
        let raw = J.str(chapter, "body")
        if !raw.isEmpty,
           let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let gen = obj["generated"] as? String,
           !gen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        let lid = J.int(chapter, "lesson_id")
        guard lid > 0,
              let st = try? await store.api.learning("course-status", ["lesson_id": lid]),
              let job = st["job"] as? [String: Any] else { return false }
        return (job["status"] as? String) == "done"
    }

    /// Même flux que le bouton « Générer le cours » : reprise de job,
    /// with_diagram selon le flag matière — sans UI de suivi.
    private func generateCourseInBackground(lessonId: Int) async {
        let subjectId = J.int(chapter, "subject_id")
        _ = try? await store.generateCourse(
            lessonId: lessonId,
            withDiagram: store.subjectDiagramAllowed(subjectId),
            regenerate: false
        )
    }

    /// `linked_files` stores a JSON array of MEGA node IDs (strings or {id}).
    private func existingFileIds() -> [String] {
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
}

// MARK: - Spaced review planner (openSpacedReview + session runner)

struct SpacedReviewSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss

    struct PlanSession: Codable, Identifiable {
        var n: Int
        var date: String
        var done: Bool = false
        var id: Int { n }
    }

    @State private var intervalDays = 3
    @State private var sessionCount = 8
    @State private var sessionMinutes = 20
    @State private var startDate = Date()
    @State private var sessions: [PlanSession] = []
    @State private var loaded = false
    @State private var busy = false
    @State private var error: String?
    @State private var timerSession: PlanSession?

    private var lessonId: Int { J.int(chapter, "lesson_id") }
    private var existingPlan: [String: Any] {
        guard let data = J.str(chapter, "review_plan").data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }
    private var hasPlan: Bool { !J.str(chapter, "review_plan").isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan de révision") {
                    DatePicker("Date de début", selection: $startDate, displayedComponents: .date)
                    Stepper("Intervalle : tous les \(intervalDays) jours", value: $intervalDays, in: 1...30)
                    Stepper("Nombre de séances : \(sessionCount)", value: $sessionCount, in: 1...52)
                    Stepper("Durée de séance : \(sessionMinutes) min", value: $sessionMinutes, in: 1...480)
                    Button(busy ? "Enregistrement…" : "Générer le plan") {
                        Task { await generate() }
                    }
                    .disabled(busy)
                    if let error { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) }
                }

                if !sessions.isEmpty {
                    Section("Séances") {
                        ForEach(sessions) { s in
                            HStack {
                                Text("#\(s.n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Text(s.date).font(.subheadline)
                                if isDue(s) && !s.done {
                                    Text("à faire").font(.caption2.weight(.bold))
                                        .foregroundStyle(AppTheme.uiAccent)
                                }
                                Spacer()
                                if isDue(s) && !s.done {
                                    Button { timerSession = s } label: { Image(systemName: "play.fill") }
                                        .buttonStyle(.borderless)
                                }
                                Button { Task { await toggle(s) } } label: {
                                    Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(s.done ? AppTheme.uiAccent : .secondary)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                } else if !hasPlan {
                    Section { Text("Pas encore de plan — choisissez un intervalle et générez-en un.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Révision espacée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task { loadExisting() }
            .sheet(item: $timerSession) { s in
                SessionTimerSheet(minutes: sessionMinutes, title: "Séance #\(s.n) — \(s.date)") {
                    Task { await markDone(s) }
                }
            }
        }
        .frostedSheet()
    }

    private func isDue(_ s: PlanSession) -> Bool { s.date <= J.todayKey() }

    private func loadExisting() {
        guard !loaded else { return }
        loaded = true
        let plan = existingPlan
        intervalDays = J.int(plan, "interval_days") > 0 ? J.int(plan, "interval_days") : 3
        sessionMinutes = J.int(plan, "session_minutes") > 0 ? J.int(plan, "session_minutes") : 20
        let raw = J.array(plan["sessions"])
        sessions = raw.enumerated().compactMap { idx, item -> PlanSession? in
            let d = item
            return PlanSession(n: J.int(d, "n") > 0 ? J.int(d, "n") : idx + 1,
                               date: J.str(d, "date"),
                               done: J.bool(d, "done"))
        }
        if sessions.isEmpty, let sd = J.date(chapter, "session_date") {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            startDate = sd
        }
    }

    private func fmt(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }

    private func generate() async {
        busy = true
        defer { busy = false }
        let cal = Calendar.current
        sessions = (0..<sessionCount).map { i in
            let d = cal.date(byAdding: .day, value: i * intervalDays, to: startDate) ?? startDate
            return PlanSession(n: i + 1, date: fmt(d))
        }
        do {
            let plan: [String: Any] = [
                "interval_days": intervalDays,
                "session_minutes": sessionMinutes,
                "sessions": sessions.map { ["n": $0.n, "date": $0.date, "done": $0.done] },
            ]
            let data = try JSONSerialization.data(withJSONObject: plan)
            let json = String(data: data, encoding: .utf8) ?? "{}"
            try await store.updateChapter(lessonId: lessonId, fields: [
                "review_plan": json,
                "session_date": fmt(startDate),
            ])
            await store.loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func toggle(_ s: PlanSession) async {
        guard let idx = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[idx].done.toggle()
        await savePlan()
    }

    private func markDone(_ s: PlanSession) async {
        guard let idx = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[idx].done = true
        await savePlan()
    }

    private func savePlan() async {
        do {
            let plan: [String: Any] = [
                "interval_days": intervalDays,
                "session_minutes": sessionMinutes,
                "sessions": sessions.map { ["n": $0.n, "date": $0.date, "done": $0.done] },
            ]
            let data = try JSONSerialization.data(withJSONObject: plan)
            try await store.updateChapter(lessonId: lessonId, fields: [
                "review_plan": String(data: data, encoding: .utf8) ?? "{}",
            ])
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Countdown timer for a spaced-review session (openSessionRunner).
struct SessionTimerSheet: View {
    let minutes: Int
    let title: String
    let onFinish: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var left: Int
    @State private var total: Int
    @State private var running = false
    @State private var finished = false

    init(minutes: Int, title: String, onFinish: @escaping () -> Void) {
        self.minutes = minutes
        self.title = title
        self.onFinish = onFinish
        _total = State(initialValue: max(1, minutes) * 60)
        _left = State(initialValue: max(1, minutes) * 60)
    }

    private var clock: String {
        String(format: "%02d:%02d", left / 60, left % 60)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text(clock)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(left <= 60 && running ? AppTheme.uiDanger : AppTheme.uiText)
                ProgressView(value: Double(total - left), total: Double(total))
                    .tint(AppTheme.uiAccent)
                    .padding(.horizontal, 40)
                Text("Révisez le cours de votre côté — le chrono se cale sur la durée choisie.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 14) {
                    Button {
                        if running { running = false } else if !finished { running = true }
                    } label: {
                        Label(running ? "Pause" : "Démarrer", systemImage: running ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.uiAccent)
                    Button {
                        running = false
                        total = max(1, minutes) * 60
                        left = total
                        finished = false
                    } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, 30)
            }
            .padding(.top, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(storeBackground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard running, !finished else { return }
            left -= 1
            if left <= 0 {
                running = false
                finished = true
                onFinish()
                dismiss()
            }
        }
    }

    private var storeBackground: some View {
        // Neutral dark backdrop — timer is standalone.
        Color(red: 0.03, green: 0.04, blue: 0.09).ignoresSafeArea()
    }
}

// MARK: - Exam plan rows (partagé : plan par chapitre + création d'évaluation)

/// Ligne d'étape de préparation — `offset`/`touched` servent au recalcul des
/// dates quand la date d'évaluation change (modal « Nouvelle évaluation » web).
struct ExamPlanRow: Identifiable {
    let id = UUID()
    var title: String
    var date: String   // yyyy-MM-dd
    var desc: String
    var action: String
    var method: String
    var offset: Int? = nil
    var touched = false
}

/// Actions liées proposées dans les plans d'évaluation — mêmes valeurs que
/// api.linkedActions côté web.
let examLinkedActions: [(value: String, label: String)] = [
    ("import", "Importer une leçon"),
    ("course", "Générer le cours"),
    ("flashcards", "Flashcards"),
    ("activities", "Activités / tests"),
    ("review", "Révision"),
    ("examplan", "Planifier le contrôle"),
    ("ask", "Poser une question IA"),
    ("edit", "Modifier le cours"),
    ("eval", "Évaluation"),
    ("course-view", "Consulter le cours"),
    ("graph", "Laboratoire de graphiques"),
    ("translator", "Traducteur de cours"),
    ("quiz", "Lancer un quiz"),
    ("lumaquiz", "Quiz Luma"),
    ("learn", "Apprentissage guidé"),
    ("run", "Lancer un test"),
    ("session-dashboard", "Tableau de bord d’apprentissage"),
    ("session-exercise", "Séance d’exercices"),
    ("session-review", "Séance de révision des flashcards"),
    ("flashcards-review", "Révision libre des flashcards"),
    ("editai", "Modifier le cours avec l’IA"),
    ("evaluations", "Voir les évaluations"),
    ("mindmap", "Carte mentale"),
    ("diagram", "Schéma"),
    ("translations", "Traductions"),
    ("definitions", "Définitions"),
    ("export", "Exporter le chapitre"),
    ("visuals-refresh", "Régénérer les visuels"),
]

struct ExamPlanRowsEditor: View {
    @ObservedObject var store: WorkspaceStore
    @Binding var rows: [ExamPlanRow]
    var defaultDate: String = ""

    private var methods: [(id: Int, name: String)] { store.methodOptions() }

    private func moveRow(id: UUID, by offset: Int) {
        guard let source = rows.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard rows.indices.contains(destination) else { return }
        rows.swapAt(source, destination)
    }

    var body: some View {
        ForEach($rows) { $row in
            VStack(alignment: .leading, spacing: 8) {
                TextField("Titre de l'étape", text: $row.title)
                DatePicker("", selection: Binding(
                    get: { ExamPlanSheet.parseDate(row.date) ?? Date() },
                    set: {
                        row.date = ExamPlanSheet.fmtDate($0)
                        row.touched = true
                    }
                ), displayedComponents: .date)
                TextField("Détails pour la tâche (optionnel)", text: $row.desc, axis: .vertical)
                    .lineLimit(2...4)
                HStack {
                    Picker("Action", selection: $row.action) {
                        Text("Action —").tag("")
                        ForEach(examLinkedActions, id: \.value) { a in
                            Text(a.label).tag(a.value)
                        }
                    }
                    Picker("Méthode", selection: $row.method) {
                        Text("Méthode —").tag("")
                        ForEach(methods, id: \.id) { m in
                            Text(m.name.isEmpty ? "#\(m.id)" : m.name).tag(String(m.id))
                        }
                    }
                }
                HStack {
                    Button("↑") { moveRow(id: row.id, by: -1) }
                        .disabled(rows.firstIndex(where: { $0.id == row.id }) == 0)
                        .accessibilityLabel("Déplacer l’étape vers le haut")
                    Button("↓") { moveRow(id: row.id, by: 1) }
                        .disabled(rows.firstIndex(where: { $0.id == row.id }) == rows.count - 1)
                        .accessibilityLabel("Déplacer l’étape vers le bas")
                }
                .font(.caption)
            }
            .padding(.vertical, 4)
        }
        .onDelete { rows.remove(atOffsets: $0) }
        Button("＋ Ajouter une étape") {
            rows.append(ExamPlanRow(title: "", date: defaultDate.isEmpty ? ExamPlanSheet.fmtDate(Date()) : defaultDate,
                                    desc: "", action: "", method: ""))
        }
    }
}

// MARK: - Exam plan (openExamPlan → createExamPlanTasks)

struct ExamPlanSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss

    private static let phases: [(title: String, offset: Int, action: String, desc: String)] = [
        ("Identifier le programme et les attentes", -7, "ask", "Repérer le programme du contrôle et noter les attentes de la prof : format, durée, points forts."),
        ("Tester les connaissances et travailler les lacunes", -5, "activities", "Faire un test blanc pour identifier les points faibles, puis travailler les lacunes."),
        ("Approfondir les notions difficiles et exercices", -3, "course", "Reprendre les notions difficiles à fond et enchaîner les exercices ciblés."),
        ("Dernière vérification et revoir les erreurs", -1, "review", "Refaire les exercices ratés et vérifier les définitions et méthodes clés."),
        ("Rappel léger des points essentiels", 0, "flashcards", "Révision courte le jour J — les points essentiels, pas de marathon."),
    ]

    @State private var examDate = Date()
    @State private var rows: [ExamPlanRow] = []
    @State private var busy = false
    @State private var error: String?
    @State private var created = 0

    private var lessonId: Int { J.int(chapter, "lesson_id") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date du contrôle", selection: $examDate, displayedComponents: .date)
                    Text("Le plan crée une succession de tâches datées avant le contrôle. Chaque étape est liée à une action du chapitre et à une méthode.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Étapes") {
                    ExamPlanRowsEditor(store: store, rows: $rows)
                }
                if let error { Section { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) } }
                if created > 0 {
                    Section { Text("\(created) tâche(s) créée(s) ✓").font(.caption).foregroundStyle(AppTheme.uiAccent) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Planifier le contrôle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(created > 0 ? "Fermer" : "Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Création…" : "Créer les tâches") { Task { await create() } }
                        .disabled(busy || rows.allSatisfy { $0.title.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
        }
        .frostedSheet()
        .onAppear(perform: seed)
    }

    private func seed() {
        guard rows.isEmpty else { return }
        let base = J.date(chapter, "tests_date") ?? Date()
        let cal = Calendar.current
        let chapterName = J.str(chapter, "lesson_name")
        rows = Self.phases.map { p in
            let d = cal.date(byAdding: .day, value: p.offset, to: base) ?? base
            return ExamPlanRow(
                title: chapterName.isEmpty ? p.title : "\(p.title) — \(chapterName)",
                date: Self.fmtDate(d),
                desc: p.desc,
                action: p.action,
                method: ""
            )
        }
        examDate = base
    }

    static func fmtDate(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
    }
    static func parseDate(_ s: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)
    }

    private func create() async {
        busy = true
        error = nil
        defer { busy = false }
        let items = rows.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        var made = 0
        for it in items {
            do {
                var fields: [String: Any] = [
                    "title": it.title,
                    "text_body": it.desc,
                    "remind": 1,
                    "frequency": "",
                    "linked_action": it.action.isEmpty ? NSNull() : it.action,
                    "methods_id": Int(it.method).map { $0 as Any } ?? NSNull(),
                    "chapter_id": lessonId,
                    "subject_id": J.int(chapter, "subject_id"),
                    "additional_data": {
                        let obj: [String: Any] = ["exam_plan": lessonId,
                                                  "exam_date": Self.fmtDate(examDate),
                                                  "reminder_mode": "day_before"]
                        guard let d = try? JSONSerialization.data(withJSONObject: obj),
                              let s = String(data: d, encoding: .utf8) else { return "{}" }
                        return s
                    }(),
                ]
                if let d = Self.parseDate(it.date) {
                    let iso = ISO8601DateFormatter()
                    iso.formatOptions = [.withInternetDateTime]
                    fields["remind_date"] = iso.string(from: Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: d) ?? d)
                } else {
                    fields["remind_date"] = ""
                }
                try await store.createTask(table: "tasks", fields: fields)
                made += 1
            } catch {
                self.error = "Étape « \(it.title) » : \(error.localizedDescription)"
            }
        }
        created = made
        await store.loadAll()
    }
}

// MARK: - Nouvelle évaluation (openEvaluationModal → events + plan)
// Miroir du modal web : événement daté (notation /x, durée max) + mise à jour
// du chapitre (tests_date, awaiting_evaluation) + tâches de préparation issues
// du template choisi — « Template basique » (workspace_prefs) ou template de
// la matière (subjects.exam_templates).

struct EvaluationSheet: View {
    @ObservedObject var store: WorkspaceStore
    /// Matière pré-sélectionnée (nil = choix dans la sheet).
    var presetSubject: [String: Any]? = nil
    /// Chapitre pré-sélectionné (nil = choix dans la sheet).
    var presetChapter: [String: Any]? = nil
    @Environment(\.dismiss) private var dismiss

    /// Item de template : {title, desc, offset, action, method} — offset =
    /// jours vs date d'éval (négatif = avant).
    struct TemplateItem {
        var title: String
        var desc: String
        var offset: Int
        var action: String
        var method: String
    }
    struct SubjectTemplate {
        var name: String
        var items: [TemplateItem]
    }

    private static let basicKey = "exam_template_basic"

    /// Défauts = ExamTemplateSheet.defaultItems (5 phases du site).
    private static let defaultItems: [TemplateItem] = [
        TemplateItem(title: "Identifier le programme et les attentes",
                     desc: "Repérer le programme du contrôle et noter les attentes de la prof : format, durée, points forts.",
                     offset: -7, action: "ask", method: ""),
        TemplateItem(title: "Tester les connaissances et travailler les lacunes",
                     desc: "Faire un test blanc pour identifier les points faibles, puis travailler les lacunes.",
                     offset: -5, action: "activities", method: ""),
        TemplateItem(title: "Approfondir les notions difficiles et exercices",
                     desc: "Reprendre les notions difficiles à fond et enchaîner les exercices ciblés.",
                     offset: -3, action: "course", method: ""),
        TemplateItem(title: "Dernière vérification et revoir les erreurs",
                     desc: "Refaire les exercices ratés et vérifier les définitions et méthodes clés.",
                     offset: -1, action: "review", method: ""),
        TemplateItem(title: "Rappel léger des points essentiels",
                     desc: "Révision courte le jour J — les points essentiels, pas de marathon.",
                     offset: 0, action: "flashcards", method: ""),
    ]

    @State private var subjectId = 0
    @State private var chapterId = 0
    @State private var title = ""
    @State private var titleTouched = false
    @State private var examDate = Date().addingTimeInterval(7 * 86400)
    @State private var notation = 20.0
    @State private var maxMinutes = ""
    @State private var templateKey = "basic"
    @State private var rows: [ExamPlanRow] = []
    @State private var basicItems: [TemplateItem] = []
    @State private var subjectTemplates: [SubjectTemplate] = []
    @State private var busy = false
    @State private var error: String?
    @State private var createdNote = ""

    private var chapters: [[String: Any]] {
        subjectId > 0 ? store.chaptersOf(subjectId) : store.chapters
    }
    private var selectedSubject: [String: Any]? {
        store.subjects.first { J.int($0, "subject_id") == subjectId }
    }
    private var selectedChapter: [String: Any]? {
        store.chapters.first { J.int($0, "lesson_id") == chapterId }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Évaluation") {
                    TextField("Titre", text: $title)
                        .onChange(of: title) { _, _ in titleTouched = true }
                    Picker("Matière", selection: $subjectId) {
                        Text("—").tag(0)
                        ForEach(Array(store.subjects.enumerated()), id: \.offset) { _, s in
                            Text(J.str(s, "subject_name")).tag(J.int(s, "subject_id"))
                        }
                    }
                    Picker("Chapitre", selection: $chapterId) {
                        Text("—").tag(0)
                        ForEach(Array(chapters.enumerated()), id: \.offset) { _, c in
                            Text(J.str(c, "lesson_name")).tag(J.int(c, "lesson_id"))
                        }
                    }
                    DatePicker("Date", selection: $examDate, displayedComponents: .date)
                    HStack {
                        Text("Notation (/x)")
                        Spacer()
                        TextField("20", value: $notation, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                    }
                    HStack {
                        Text("Durée max (min, vide = aucune)")
                        Spacer()
                        TextField("ex. 60", text: $maxMinutes)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                }
                Section {
                    Picker("Template de préparation", selection: $templateKey) {
                        Text("Template basique").tag("basic")
                        ForEach(Array(subjectTemplates.enumerated()), id: \.offset) { i, t in
                            Text(t.name).tag("subj-\(i)")
                        }
                    }
                    .onChange(of: templateKey) { _, key in applyTemplate(key) }
                    Text("Chaque étape devient une tâche datée, liée à une action du chapitre et à une méthode — tout est modifiable avant création.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Plan de préparation") {
                    ExamPlanRowsEditor(store: store, rows: $rows,
                                       defaultDate: ExamPlanSheet.fmtDate(examDate))
                }
                if let error { Section { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) } }
                if !createdNote.isEmpty {
                    Section { Text(createdNote).font(.caption).foregroundStyle(AppTheme.uiAccent) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Nouvelle évaluation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(createdNote.isEmpty ? "Annuler" : "Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Création…" : "Créer l'évaluation") { Task { await create() } }
                        .disabled(busy)
                }
            }
        }
        .frostedSheet()
        .task { await loadTemplates() }
        .onAppear(perform: seed)
        .onChange(of: subjectId) { _, _ in
            if chapterId > 0 && !chapters.contains(where: { J.int($0, "lesson_id") == chapterId }) {
                chapterId = 0
            }
            reloadSubjectTemplates()
            templateKey = "basic"
            applyTemplate("basic")
            autoTitle()
        }
        .onChange(of: chapterId) { _, _ in autoTitle() }
        .onChange(of: examDate) { _, newDate in
            // Dates non retouchées = décalées avec l'évaluation (comme le web).
            let cal = Calendar.current
            for i in rows.indices where rows[i].offset != nil && !rows[i].touched {
                if let d = cal.date(byAdding: .day, value: rows[i].offset ?? 0, to: newDate) {
                    rows[i].date = ExamPlanSheet.fmtDate(d)
                }
            }
        }
    }

    private func seed() {
        if let p = presetSubject { subjectId = J.int(p, "subject_id") }
        if let c = presetChapter { chapterId = J.int(c, "lesson_id") }
        autoTitle()
        if rows.isEmpty { applyTemplate("basic") }
    }

    private func autoTitle() {
        guard !titleTouched else { return }
        let chName = selectedChapter.map { J.str($0, "lesson_name") } ?? ""
        let subName = selectedSubject.map { J.str($0, "subject_name") } ?? ""
        let what = !chName.isEmpty ? chName : (!subName.isEmpty ? subName : "générale")
        title = "Évaluation — \(what)"
    }

    // MARK: - Templates

    private func loadTemplates() async {
        // Template basique = workspace_prefs « exam_template_basic ».
        if let prefs = try? await store.api.workspacePrefs(),
           let value = J.dict(prefs[Self.basicKey])?["value"] {
            let arr = value as? [[String: Any]] ?? []
            basicItems = arr.compactMap { d in
                let t = J.str(d, "title")
                guard !t.isEmpty else { return nil }
                return TemplateItem(title: t, desc: J.str(d, "desc"),
                                    offset: J.int(d, "offset"), action: J.str(d, "action"),
                                    method: J.str(d, "method"))
            }
        }
        if basicItems.isEmpty { basicItems = Self.defaultItems }
        reloadSubjectTemplates()
        applyTemplate(templateKey)
    }

    private func reloadSubjectTemplates() {
        subjectTemplates = Self.parseSubjectTemplates(selectedSubject)
        // La clé « subj-i » peut pointer sur un index décalé après rechargement.
        if case .some = templateKey.range(of: "subj-"),
           let idx = Int(templateKey.dropFirst(5)), idx >= subjectTemplates.count {
            templateKey = "basic"
        }
    }

    /// subjects.exam_templates : JSON [{name, items:[{title,desc,offset,action,method}]}]
    static func parseSubjectTemplates(_ subject: [String: Any]?) -> [SubjectTemplate] {
        guard let subject else { return [] }
        var raw: Any? = subject["exam_templates"]
        if let s = raw as? String, !s.isEmpty,
           let data = s.data(using: .utf8) {
            raw = try? JSONSerialization.jsonObject(with: data)
        }
        guard let arr = raw as? [[String: Any]] else { return [] }
        return arr.compactMap { t in
            let name = J.str(t, "name")
            let items = J.array(t["items"]).compactMap { it -> TemplateItem? in
                let title = J.str(it, "title")
                guard !title.isEmpty else { return nil }
                return TemplateItem(title: title, desc: J.str(it, "desc"),
                                    offset: J.int(it, "offset"), action: J.str(it, "action"),
                                    method: J.str(it, "method"))
            }
            return items.isEmpty ? nil : SubjectTemplate(name: name.isEmpty ? "Template" : name, items: items)
        }
    }

    private func applyTemplate(_ key: String) {
        let items: [TemplateItem]
        if key == "basic" {
            items = basicItems.isEmpty ? Self.defaultItems : basicItems
        } else if key.hasPrefix("subj-"),
                  let idx = Int(key.dropFirst(5)), idx < subjectTemplates.count {
            items = subjectTemplates[idx].items
        } else {
            items = []
        }
        let cal = Calendar.current
        rows = items.map { it in
            let d = cal.date(byAdding: .day, value: it.offset, to: examDate) ?? examDate
            return ExamPlanRow(
                title: it.title, date: ExamPlanSheet.fmtDate(d), desc: it.desc,
                action: it.action, method: it.method,
                offset: it.offset, touched: false
            )
        }
    }

    // MARK: - Création

    private func create() async {
        busy = true
        error = nil
        createdNote = ""
        defer { busy = false }
        let finalTitle = title.trimmingCharacters(in: .whitespaces)
        guard !finalTitle.isEmpty else { error = "Titre requis"; return }
        let dateISO = ExamPlanSheet.fmtDate(examDate)
        do {
            // 1. Événement daté portant la config d'évaluation.
            var evalConfig: [String: Any] = ["notation": max(1, notation)]
            if let mins = Int(maxMinutes), mins > 0 { evalConfig["max_minutes"] = mins }
            let ad: [String: Any] = ["evaluation": evalConfig]
            guard let adData = try? JSONSerialization.data(withJSONObject: ad),
                  let adStr = String(data: adData, encoding: .utf8) else { throw APIClient.APIError.workerError("Config invalide") }
            var fields: [String: Any] = [
                "title": finalTitle,
                "remind": 1,
                "chapter_id": chapterId > 0 ? chapterId : NSNull(),
                "subject_id": subjectId > 0 ? subjectId : NSNull(),
                "linked_action": "eval",
                "additional_data": adStr,
            ]
            if let d = ExamPlanSheet.parseDate(dateISO) {
                let remind = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: d) ?? d
                fields["remind_date"] = ISO8601DateFormatter().string(from: remind)
            } else {
                fields["remind_date"] = ""
            }
            try await store.createTask(table: "events", fields: fields)

            // 2. Chapitre : date de test + statut en attente d'évaluation.
            if chapterId > 0 {
                try? await store.updateChapter(lessonId: chapterId, fields: [
                    "tests_date": dateISO, "awaiting_evaluation": 1,
                ])
            }

            // 3. Tâches de préparation (mêmes champs que createExamPlanTasks web).
            var made = 0
            for it in rows where !it.title.trimmingCharacters(in: .whitespaces).isEmpty {
                var tf: [String: Any] = [
                    "title": it.title,
                    "text_body": it.desc,
                    "remind": 1,
                    "frequency": "",
                    "linked_action": it.action.isEmpty ? NSNull() : it.action,
                    "methods_id": Int(it.method).map { $0 as Any } ?? NSNull(),
                    "chapter_id": chapterId > 0 ? chapterId : NSNull(),
                    "subject_id": subjectId > 0 ? subjectId : NSNull(),
                    "additional_data": examPlanData(lessonId: chapterId, examDate: dateISO),
                ]
                if let d = ExamPlanSheet.parseDate(it.date) {
                    let iso = ISO8601DateFormatter()
                    iso.formatOptions = [.withInternetDateTime]
                    tf["remind_date"] = iso.string(from: Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: d) ?? d)
                } else {
                    tf["remind_date"] = ""
                }
                try await store.createTask(table: "tasks", fields: tf)
                made += 1
            }
            createdNote = made > 0
                ? "Évaluation créée — \(made) tâche(s) de préparation"
                : "Évaluation créée"
            await store.loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func examPlanData(lessonId: Int, examDate: String) -> String {
        let obj: [String: Any] = ["exam_plan": lessonId > 0 ? lessonId : NSNull(),
                                  "exam_date": examDate,
                                  "reminder_mode": "day_before"]
        guard let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }
}

// MARK: - Templates d'évaluation par matière (subjects.exam_templates)

struct SubjectExamTemplatesSheet: View {
    @ObservedObject var store: WorkspaceStore
    let subject: [String: Any]
    @Environment(\.dismiss) private var dismiss

    struct Item: Identifiable {
        let id = UUID()
        var title: String
        var desc: String
        var offset: Int
        var action: String
        var method: String
    }
    struct Template: Identifiable {
        let id = UUID()
        var name: String
        var items: [Item]
    }

    @State private var templates: [Template] = []
    @State private var editing: Template?
    @State private var newName = ""
    @State private var busy = false
    @State private var error: String?

    private var methods: [(id: Int, name: String)] { store.methodOptions() }
    private var subjectId: Int { J.int(subject, "subject_id") }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Templates de préparation proposés à la création d'une évaluation pour cette matière. Le « Template basique » des réglages reste toujours disponible.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Templates") {
                    ForEach($templates) { $t in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.name).font(.subheadline.weight(.semibold))
                            Text("\(t.items.count) étape(s)").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { editing = $t.wrappedValue }
                    }
                    .onDelete { templates.remove(atOffsets: $0) }
                    HStack {
                        TextField("Nom du template", text: $newName)
                        Button("Ajouter") {
                            let n = newName.trimmingCharacters(in: .whitespaces)
                            guard !n.isEmpty else { return }
                            templates.append(Template(name: n, items: []))
                            newName = ""
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if let error { Section { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) } }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Templates d'évaluation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Enregistrement…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy)
                }
            }
        }
        .frostedSheet()
        .onAppear(perform: load)
        .sheet(item: $editing) { t in
            TemplateItemsEditor(store: store, template: t) { updated in
                if let i = templates.firstIndex(where: { $0.id == updated.id }) {
                    templates[i] = updated
                }
            }
        }
    }

    private func load() {
        templates = EvaluationSheet.parseSubjectTemplates(subject).map {
            Template(name: $0.name, items: $0.items.map {
                Item(title: $0.title, desc: $0.desc, offset: $0.offset,
                     action: $0.action, method: $0.method)
            })
        }
    }

    private func save() async {
        busy = true
        error = nil
        defer { busy = false }
        let json: [[String: Any]] = templates.map { t in
            [
                "name": t.name,
                "items": t.items.map {
                    ["title": $0.title, "desc": $0.desc, "offset": $0.offset,
                     "action": $0.action, "method": $0.method] as [String: Any]
                },
            ]
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: json)
            let str = String(data: data, encoding: .utf8) ?? "[]"
            try await store.updateSubject(subjectId: subjectId, fields: ["exam_templates": str])
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Édition des étapes d'un template de matière — offset en jours vs éval.
private struct TemplateItemsEditor: View {
    @ObservedObject var store: WorkspaceStore
    @State var template: SubjectExamTemplatesSheet.Template
    let onSave: (SubjectExamTemplatesSheet.Template) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(store: WorkspaceStore, template: SubjectExamTemplatesSheet.Template,
         onSave: @escaping (SubjectExamTemplatesSheet.Template) -> Void) {
        self.store = store
        _template = State(initialValue: template)
        self.onSave = onSave
        _name = State(initialValue: template.name)
    }

    private var methods: [(id: Int, name: String)] { store.methodOptions() }

    private func moveStep(id: UUID, by offset: Int) {
        guard let source = template.items.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard template.items.indices.contains(destination) else { return }
        template.items.swapAt(source, destination)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Nom du template", text: $name)
                }
                Section("Étapes") {
                    ForEach($template.items) { $item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Titre de l'étape", text: $item.title)
                                Stepper(value: $item.offset, in: -60...60) {
                                    Text("J\(item.offset >= 0 ? "+" : "")\(item.offset)")
                                        .font(.caption.monospacedDigit())
                                        .frame(minWidth: 44)
                                }
                                .labelsHidden()
                                Button("↑") { moveStep(id: item.id, by: -1) }
                                    .disabled(template.items.firstIndex(where: { $0.id == item.id }) == 0)
                                    .accessibilityLabel("Déplacer l’étape vers le haut")
                                Button("↓") { moveStep(id: item.id, by: 1) }
                                    .disabled(template.items.firstIndex(where: { $0.id == item.id }) == template.items.count - 1)
                                    .accessibilityLabel("Déplacer l’étape vers le bas")
                            }
                            TextField("Détails pour la tâche (optionnel)", text: $item.desc, axis: .vertical)
                                .lineLimit(2...4)
                            HStack {
                                Picker("Action", selection: $item.action) {
                                    Text("Action —").tag("")
                                    ForEach(examLinkedActions, id: \.value) { a in
                                        Text(a.label).tag(a.value)
                                    }
                                }
                                Picker("Méthode", selection: $item.method) {
                                    Text("Méthode —").tag("")
                                    ForEach(methods, id: \.id) { m in
                                        Text(m.name.isEmpty ? "#\(m.id)" : m.name).tag(String(m.id))
                                    }
                                }
                            }
                            .font(.caption)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { template.items.remove(atOffsets: $0) }
                    Button("＋ Ajouter une étape") {
                        template.items.append(SubjectExamTemplatesSheet.Item(
                            title: "", desc: "", offset: -1, action: "", method: ""))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Modifier le template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        template.name = name.trimmingCharacters(in: .whitespaces)
                        onSave(template)
                        dismiss()
                    }
                }
            }
        }
        .frostedSheet()
    }
}

// MARK: - Edit course with AI (openEditCourseModal → edit-course)

struct EditCourseSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss

    @State private var instruction = ""
    @State private var targetBody = true
    @State private var targetRaw = true
    @State private var targetFlash = true
    @State private var busy = false
    @State private var summary = ""
    @State private var applied = ""
    @State private var error: String?

    private var hasBody: Bool { !J.str(chapter, "body").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var hasRaw: Bool {
        !J.str(chapter, "raw_lessons").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !J.str(chapter, "raw_recorded_lessons").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Explique le problème ou la modification souhaitée. L'IA réécrit uniquement le nécessaire — tout le reste du cours est conservé tel quel.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $instruction)
                        .frame(minHeight: 120)
                }
                Section("Éléments modifiables") {
                    Toggle("Cours généré", isOn: $targetBody).disabled(!hasBody)
                    Toggle("Texte brut de la leçon", isOn: $targetRaw).disabled(!hasRaw)
                    Toggle("Flashcards (si concernées)", isOn: $targetFlash)
                    if !hasBody && !hasRaw {
                        Text("Ce chapitre ne contient encore ni cours ni texte brut — importe d'abord une leçon.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !summary.isEmpty {
                    Section("Résumé de la modification") {
                        MarkdownText(text: summary, accent: AppTheme.uiAccent, font: .callout)
                        if !applied.isEmpty {
                            Text("Éléments modifiés : \(applied)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let error { Section { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) } }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Retoucher le cours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(summary.isEmpty ? "Annuler" : "Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if summary.isEmpty {
                        Button(busy ? "IA au travail…" : "Appliquer") { Task { await apply() } }
                            .disabled(busy || instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .frostedSheet()
        .aiLoading(busy, title: "Retouche du cours",
                   status: "L'IA applique ta consigne…")
        .onAppear {
            targetBody = hasBody
            targetRaw = hasRaw
        }
    }

    private func apply() async {
        busy = true
        error = nil
        defer { busy = false }
        var targets: [String] = []
        if targetBody && hasBody { targets.append("body") }
        if targetRaw && hasRaw { targets.append("raw_lessons") }
        if targetFlash { targets.append("flashcards") }
        guard !targets.isEmpty else { error = "Coche au moins un élément à modifier"; return }
        do {
            let res = try await store.api.learning("edit-course", [
                "lesson_id": J.int(chapter, "lesson_id"),
                "course_date": J.str(chapter, "session_date"),
                "instruction": instruction,
                "targets": targets,
            ])
            summary = J.str(res, "summary")
            applied = (res["applied"] as? [String])?.joined(separator: " + ") ?? ""
            await store.loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Metric tile (ws-chapter-metric)

struct ChapterMetricTile: View {
    let title: String
    let value: String
    var detail: String = ""
    var progress: Double? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button(action: action) { tile }
                    .buttonStyle(.plain)
            } else {
                tile
            }
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            if let progress {
                ProgressView(value: progress).tint(AppTheme.uiAccent)
            }
            if !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
    }
}

// MARK: - Sessions panel (SUIVI — séances récentes + reprise)

@MainActor
struct ChapterSessionsPanel: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]

    @State private var activeSessions: [[String: Any]] = []
    @State private var history: [[String: Any]] = []
    @State private var pointsTotal = 0
    @State private var sessionCount = 0
    @State private var loading = false
    @State private var error: String?
    @State private var pendingSession: [String: Any]?
    @State private var pendingActivity = ""
    @State private var runnerSession: [String: Any]?
    @State private var showResumeChoice = false
    @State private var showRunner = false
    @State private var aiLaunchTitle = ""
    @State private var aiLaunchStatus = ""
    @State private var aiLaunching = false

    var body: some View {
        ChapterPanel(eyebrow: "SUIVI", title: "Séances récentes") {
            HStack {
                Label("\(pointsTotal) points", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.uiAccent)
                Spacer()
                Text("\(sessionCount) séance\(sessionCount > 1 ? "s" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) }

            if loading && activeSessions.isEmpty && history.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
            } else if activeSessions.isEmpty && history.isEmpty {
                Text("Aucune séance enregistrée pour ce chapitre.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach(Array(activeSessions.enumerated()), id: \.offset) { _, session in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(activityLabel(session)).font(.subheadline.weight(.medium))
                        Text(J.str(session, "status") == "awaiting_save" ? "Bilan à enregistrer" : "Séance à reprendre")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(J.str(session, "status") == "awaiting_save" ? "Bilan" : "Reprendre") { resume(session) }
                        .buttonStyle(.bordered).controlSize(.small)
                    Button(role: .destructive) { discard(session) } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }

            ForEach(Array(history.prefix(8).enumerated()), id: \.offset) { _, session in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(activityLabel(session)).font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int((session["score"] as? NSNumber)?.doubleValue ?? 0))% · \(J.int(session, "points")) pts")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.uiAccent)
                    }
                    if !J.str(session, "summary").isEmpty {
                        Text(J.str(session, "summary")).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            }
        }
        .task { await refresh() }
        .fullScreenCover(isPresented: $aiLaunching) {
            AILoadingOverlay(title: aiLaunchTitle, status: aiLaunchStatus)
        }
        .confirmationDialog("Une séance existe déjà", isPresented: $showResumeChoice, titleVisibility: .visible) {
            Button("Reprendre") { resumePending() }
            Button("Supprimer et recommencer", role: .destructive) { discardPendingAndRestart() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Reprenez la progression sauvegardée ou supprimez-la pour recommencer.")
        }
        .sheet(isPresented: $showRunner, onDismiss: { Task { await refresh() } }) {
            if let runnerSession {
                LearningSessionRunnerView(store: store, session: runnerSession) {
                    Task {
                        await store.loadAll()
                        await refresh()
                    }
                }
            }
        }
    }

    private func activityLabel(_ session: [String: Any]) -> String {
        switch J.str(session, "activity_type") {
        case "exercise": return "Exercices · \(J.str(session, "chapter_name"))"
        case "review": return "Révision · \(J.str(session, "chapter_name"))"
        case "test": return "Examen blanc · \(J.str(session, "chapter_name"))"
        default: return "Apprentissage guidé · \(J.str(session, "method"))"
        }
    }

    private func refresh() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await store.api.learning("sessions", ["lesson_id": J.int(chapter, "lesson_id")])
            activeSessions = J.array(result["sessions"])
            history = J.array(result["history"])
            pointsTotal = J.int(result, "points_total")
            sessionCount = J.int(result, "session_count")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start(_ activity: String, options: [String: Any] = [:]) {
        loading = true
        error = nil
        aiLaunching = true
        aiLaunchTitle = [
            "exercise": "Génération des exercices",
            "test": "Génération de l'examen",
            "review": "Préparation de la révision",
            "guided": "Préparation de la séance",
        ][activity] ?? "Préparation de la séance"
        aiLaunchStatus = "L'IA prépare le contenu…"
        Task {
            defer { loading = false; aiLaunching = false }
            do {
                var payload: [String: Any] = [
                    "lesson_id": J.int(chapter, "lesson_id"),
                    "activity_type": activity,
                ]
                for (key, value) in options { payload[key] = value }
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
                self.error = error.localizedDescription
            }
        }
    }

    private func resume(_ session: [String: Any]) {
        Task {
            do {
                let result = try await store.api.learning("session-resume", ["session_id": J.str(session, "id")])
                runnerSession = result
                showRunner = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func resumePending() {
        guard let pendingSession else { return }
        runnerSession = pendingSession
        showRunner = true
    }

    private func discard(_ session: [String: Any]) {
        Task {
            do {
                _ = try await store.api.learning("session-discard", ["session_id": J.str(session, "id")])
                await refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func discardPendingAndRestart() {
        guard let pendingSession else { return }
        Task {
            do {
                _ = try await store.api.learning("session-discard", ["session_id": J.str(pendingSession, "id")])
                start(pendingActivity)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension View {
    /// Site `.ws-dashboard-eyebrow` style.
    var eyebrowStyle: some View {
        font(.system(size: 10, weight: .heavy)).tracking(1.2).foregroundStyle(AppTheme.uiAccent)
    }
}

// MARK: - Mastery & gap actions (openGapActions)

/// Weak notions under 60 % mastery, sorted ascending (top 6) — mirrors web.
func weakNotions(of chapter: [String: Any]) -> [(name: String, score: Double)] {
    var raw: Any? = chapter["mastery"]
    if let s = raw as? String, let d = s.data(using: .utf8),
       let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { raw = j }
    guard let m = raw as? [String: Any],
          let scores = m["notion_scores"] as? [String: Any] else { return [] }
    return scores.compactMap { name, v -> (String, Double)? in
        guard let vd = v as? [String: Any] else { return nil }
        let score = (vd["score"] as? Double) ?? (vd["score"] as? Int).map { Double($0) } ?? (vd["score"] as? NSNumber)?.doubleValue ?? 100
        return score < 60 ? (name, score) : nil
    }
    .sorted { $0.1 < $1.1 }
    .prefix(6)
    .map { $0 }
}

/// Lacunes → ressources durables : Quizlet, site, flashcards ciblées, session ciblée.
struct GapActionsSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    let weak: [(name: String, score: Double)]
    let onTargeted: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var urlPrompt: String? = nil
    @State private var urlTarget = ""
    @State private var urlField = ""
    @State private var busyAction = ""
    @State private var status = ""
    @State private var error: String?

    private var focus: String { weak.map(\.name).joined(separator: ", ") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Ces notions sont sous 60 % de maîtrise. Transforme-les en ressources durables ou attaque-les directement.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Notions fragiles") {
                    ForEach(weak, id: \.name) { w in
                        HStack {
                            Text(w.name).font(.subheadline)
                            Spacer()
                            Text("\(Int(w.score)) %").font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.uiDanger)
                        }
                    }
                }
                Section("Actions") {
                    actionRow(icon: "q.circle", title: "＋ Quizlet", desc: "Lier un set Quizlet") { urlTarget = "linked_quizlets"; urlField = ""; urlPrompt = "quizlet" }
                    actionRow(icon: "globe", title: "＋ Site ressource", desc: "Lier un site / PDF de cours") { urlTarget = "linked_websites"; urlField = ""; urlPrompt = "site" }
                    actionRow(icon: "bolt.fill", title: "⚡ Flashcards ciblées", desc: "Générer des cartes uniquement sur ces notions") {
                        Task { await targetedCards() }
                    }
                    actionRow(icon: "target", title: "🎯 Travailler les lacunes", desc: "Session de révision ciblée", prominent: true) {
                        dismiss()
                        onTargeted()
                    }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(AppTheme.uiAccent) }
                    if let error { Text(error).font(.caption).foregroundStyle(AppTheme.uiDanger) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.theme.backgroundView())
            .navigationTitle("Lacunes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .alert(urlPrompt == "quizlet" ? "URL du set Quizlet" : "URL du site/ressource",
                   isPresented: Binding(get: { urlPrompt != nil }, set: { if !$0 { urlPrompt = nil } })) {
                TextField("https://…", text: $urlField)
                    .keyboardType(.URL)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("Ajouter") { Task { await appendLink() } }
                Button("Annuler", role: .cancel) {}
            }
        }
        .frostedSheet()
    }

    private func actionRow(icon: String, title: String, desc: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(AppTheme.uiAccent).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(desc).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if busyAction == title { ProgressView() }
            }
        }
        .disabled(!busyAction.isEmpty)
    }

    private func appendLink() async {
        let url = urlField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        urlPrompt = nil
        do {
            let current = J.str(chapter, urlTarget)
            var lines = current.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if lines.contains(url) { status = "Cette URL est déjà liée"; return }
            lines.append(url)
            try await store.updateChapter(lessonId: J.int(chapter, "lesson_id"),
                                          fields: [urlTarget: lines.joined(separator: "\n")])
            status = "Ressource liée au chapitre ✓"
            await store.loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func targetedCards() async {
        busyAction = "⚡ Flashcards ciblées"
        error = nil
        defer { busyAction = "" }
        do {
            let res = try await store.api.learning("flashcards", [
                "lesson_id": J.int(chapter, "lesson_id"),
                "focus": focus,
                "append": true,
            ])
            status = "\(J.int(res, "added")) flashcards ciblées ajoutées ✓"
            await store.loadAll()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Minimal wrapping row for chips (macOS 13 / iOS 16 compatible).
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Test simulation setup (openTestSimulation)

/// Config before launching a mock exam: notation /x + max minutes.
struct TestSetupSheet: View {
    let quizCount: Int
    let onStart: (Double, Int?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notation: Double = 20
    @State private var minutesText = ""
    @State private var keyboardInput = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(quizCount) exercice(s) seront servis comme un vrai test. Définissez l'échelle de notation et la limite de temps — un compte à rebours démarre au lancement.")
                        .font(.caption).foregroundStyle(.secondary)
                    Stepper("Notation : /\(notation.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(notation)) : String(notation))",
                            value: $notation, in: 1...100, step: 0.5)
                    TextField("Durée max (minutes, vide = aucune)", text: $minutesText)
                        .keyboardType(.numberPad)
                    Toggle("Questions à saisie clavier", isOn: $keyboardInput)
                } footer: {
                    Text("Sans saisie clavier, seules les activités à correction instantanée sont servies (réponses, indices et justifications pré-calculés — aucune latence).")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.03, green: 0.04, blue: 0.09))
            .navigationTitle("Examen blanc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lancer le test") {
                        let mins = Int(minutesText).map { max(1, min(600, $0)) }
                        onStart(notation, mins, keyboardInput)
                        dismiss()
                    }
                }
            }
        }
        .frostedSheet()
    }
}
