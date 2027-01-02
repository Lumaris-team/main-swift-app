#if SCREEN_TIME
import FamilyControls
#endif
import SwiftUI
import UIKit

// MARK: - Réglages — mirrors account-pages/settings (customization)

private struct SettingsIndexLabel: View {
    let title: String
    let detail: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 30)
        }
        .padding(.vertical, 4)
    }
}

private struct SettingsSubpart: Identifiable {
    let id: String
    let title: String
}

private struct EDBreakFolderChoice: Identifiable {
    let path: String
    let name: String
    var id: String { path }
}

private struct TranslationLanguageChoice: Identifiable {
    let code: String
    let name: String
    var id: String { code }
}

private struct SettingsPartOffsetsKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private extension View {
    /// Reports each settings section's position so the menu reflects the
    /// section currently visible after the user scrolls by hand.
    func settingsPart(_ id: String) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: SettingsPartOffsetsKey.self,
                    value: [id: geometry.frame(in: .named("lumaris-settings-page")).minY]
                )
            }
        }
    }
}

/// Chaque grande rubrique garde son propre Form et son propre défilement.
/// Le menu en haut permet de retrouver une sous-partie sans quitter la rubrique.
private struct SettingsCategoryPage<Content: View>: View {
    let title: String
    let parts: [SettingsSubpart]
    let refresh: () async -> Void
    let content: Content
    @State private var currentPartID: String

    init(title: String, parts: [SettingsSubpart], refresh: @escaping () async -> Void,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.parts = parts
        self.refresh = refresh
        self.content = content()
        _currentPartID = State(initialValue: parts.first?.id ?? "")
    }

    private var currentPartTitle: String {
        parts.first(where: { $0.id == currentPartID })?.title ?? "Sous-parties"
    }

    var body: some View {
        ScrollViewReader { proxy in
            Form { content }
                .scrollContentBackground(.hidden)
                .softTopScrollEdge()
                .coordinateSpace(name: "lumaris-settings-page")
                .onPreferenceChange(SettingsPartOffsetsKey.self) { offsets in
                    guard !offsets.isEmpty else { return }
                    let aboveTop = offsets.filter { $0.value <= 120 }
                    let active = aboveTop.max { $0.value < $1.value }
                        ?? offsets.min { $0.value < $1.value }
                    if let active, currentPartID != active.key { currentPartID = active.key }
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !parts.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                ForEach(parts) { part in
                                    Button {
                                        currentPartID = part.id
                                        withAnimation(.easeInOut(duration: 0.28)) {
                                            proxy.scrollTo(part.id, anchor: .top)
                                        }
                                    } label: {
                                        Label(part.title, systemImage: currentPartID == part.id ? "checkmark.circle.fill" : "circle")
                                    }
                                }
                            } label: {
                                Label(currentPartTitle, systemImage: "list.bullet.rectangle")
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .accessibilityLabel("Sous-partie actuelle : \(currentPartTitle)")
                        }
                    }
                }
                .refreshable { await refresh() }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject var auth: AuthManager
    #if SCREEN_TIME
    @ObservedObject private var screenTime = ScreenTimeManager.shared
    #endif
    @ObservedObject private var calendarSync = CalendarSyncManager.shared
    @State private var confirmClearCalendar = false
    @State private var edRequestsPaused = false
    @State private var edPauseUntil: Date?
    @State private var edPauseChoice = "manual"
    @State private var edPauseBusy = false
    @State private var edPauseMessage: String?
    @State private var edTestRefreshBusy = false
    @State private var edTestRefreshAwaitingQCM = false
    @State private var edTestRefreshMessage: String?

    @State private var backgroundType = "gradient"
    @State private var gradientStyle = "diffuse"
    @State private var gradientOrientation = "135deg"
    @State private var color1 = Color(red: 0.016, green: 0.027, blue: 0.059)
    @State private var color2 = Color(red: 0.043, green: 0.145, blue: 0.251)
    @State private var color3 = Color(red: 0.106, green: 0.306, blue: 0.549)
    @State private var solidColor = Color(red: 0.016, green: 0.027, blue: 0.059)
    @State private var fontFamily = "Inter, ui-sans-serif, system-ui, sans-serif"
    @State private var fontWeight = "500"
    @State private var fontSize: Double = 16
    @State private var widgetBackgroundStyle = "lumaris"
    @State private var widgetGradientStyle = "diffuse"
    @State private var widgetGradientOrientation = "135deg"
    @State private var widgetColor1 = Color(red: 0.016, green: 0.027, blue: 0.059)
    @State private var widgetColor2 = Color(red: 0.043, green: 0.145, blue: 0.251)
    @State private var widgetColor3 = Color(red: 0.106, green: 0.306, blue: 0.549)
    @State private var widgetSolidColor = Color(red: 0.031, green: 0.035, blue: 0.071)
    @State private var widgetFontFamily = "rounded"
    @State private var widgetFontWeight = "500"
    @State private var widgetFontScale = "regular"
    @State private var widgetFontColorMode = "automatic"
    @State private var widgetFontColor = Color(red: 0.949, green: 0.941, blue: 0.922)

    @State private var stats: [String: Any]?
    @State private var statsLoading = false
    @State private var showWorkspaceAdmin = false
    @State private var showAIPrefs = false
    @State private var showExamTemplate = false
    @State private var sessionBusy = false
    @AppStorage("lumaris.settings.density") private var displayDensity = "comfortable"
    @AppStorage("lumaris.settings.reduceMotion") private var reduceMotion = false
    @AppStorage("lumaris.notes.layout") private var notesLayout = "list"
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"
    @AppStorage("taskGroupBy") private var taskGroupBy = "due"
    @AppStorage("taskSortBy") private var taskSortBy = "date"
    @AppStorage("taskSortDir") private var taskSortDir = 1
    @State private var displayPreferencesLoaded = false
    @AppStorage(LumarisHaptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(LumarisHaptics.activityCompletedKey) private var hapticsActivityCompleted = true
    @AppStorage(LumarisHaptics.correctAnswerKey) private var hapticsCorrectAnswer = true
    @AppStorage(LumarisHaptics.incorrectAnswerKey) private var hapticsIncorrectAnswer = true
    @AppStorage(LumarisHaptics.flashcardsCompletedKey) private var hapticsFlashcardsCompleted = true
    @AppStorage("luma.palette", store: UserDefaults(suiteName: WidgetSnapshotStore.suiteName))
    private var lumaPaletteRaw = LumaPalette.aurora.rawValue
    @AppStorage("luma.voice.muted") private var lumaVoiceMuted = false

    @State private var edBreaksEnabled = false
    @State private var edBreakTaskIds = Set<String>()
    @State private var edBreakFolderPaths = Set<String>()
    @State private var edBreakExcludedIds = Set<String>()
    @State private var edBreakSearch = ""
    @State private var edBreakSaving = false
    @State private var edBreakStatus: String?
    @State private var translationProvider = "browser"
    @State private var translationModel = ""
    @State private var translationTarget = "en"
    @State private var translationModels: [AIChatModel] = []
    @State private var translationSaving = false
    @State private var translationStatus: String?

    @State private var saving = false
    @State private var savedFlash = false
    @State private var error: String?
    /// Défauts usine (default_dark du worker) pour « Réinitialiser ».
    @State private var defaults: [String: String] = [:]

    private let orientations = ["0deg", "45deg", "90deg", "135deg", "180deg", "225deg", "270deg", "315deg"]
    private let weights = [("400", "Normal"), ("500", "Moyen"), ("600", "Semibold"), ("700", "Gras"), ("800", "Très gras")]

    private var aiPrefsSection: some View {
        Section {
            Button { showAIPrefs = true } label: {
                Label("Priorités des fournisseurs IA", systemImage: "brain")
            }
        } header: {
            Text("Préférences IA")
        } footer: {
            Text("Ordre des modèles et AI Search par contexte, dont Luma et son contrôle indépendant des modifications — synchronisé avec le site.")
        }
    }

    private var examTemplateSection: some View {
        Section {
            Button { showExamTemplate = true } label: {
                Label("Choisir le template d’évaluation", systemImage: "calendar.badge.clock")
            }
        } header: {
            Text("Évaluations")
        } footer: {
            Text("Définit le format de planning utilisé par la génération et l’organisation des évaluations.")
        }
    }

    private var lumaSettingsSection: some View {
        Section {
            ForEach(LumaPalette.allCases) { option in
                Button {
                    lumaPaletteRaw = option.rawValue
                    Task { try? await store.api.workspacePrefPut(setting: "luma.appearance", value: option.rawValue) }
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 32, height: 32)
                            .overlay { Image(systemName: "sparkle").font(.caption2.weight(.bold)).foregroundStyle(.white) }
                        Text(option.title).foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        if lumaPaletteRaw == option.rawValue {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(option.colors[0])
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Toggle("Couper la voix de Luma", isOn: $lumaVoiceMuted)
        } header: {
            Text("Luma")
        } footer: {
            Text("La palette s’applique au site, à l’app et à l’Îlot dynamique. La coupure de voix est synchronisée avec les autres appareils.")
        }
        .onChange(of: lumaVoiceMuted) { _, value in
            Task { try? await store.api.workspacePrefPut(setting: "luma.voice.muted", value: value) }
        }
    }

    private var edBreakTasks: [[String: Any]] {
        (store.tables["repeat_tasks"] ?? [])
            .filter { J.int($0, "task_id") > 0 }
            .sorted { J.str($0, "title").localizedCaseInsensitiveCompare(J.str($1, "title")) == .orderedAscending }
    }

    private var edBreakFolders: [EDBreakFolderChoice] {
        let folders = store.meta["folders"] ?? []
        var names: [String: String] = [:]
        for folder in folders {
            let path = J.str(folder, "path")
            guard !path.isEmpty, path != "/" else { continue }
            names[path] = J.str(folder, "name").isEmpty ? path : J.str(folder, "name")
        }
        let taskPaths = Set(edBreakTasks.map { J.str($0, "path") }.filter { !$0.isEmpty && $0 != "/" })
        for path in taskPaths where names[path] == nil { names[path] = path }
        let paths = Set(names.keys)
        return paths.filter { path in
            edBreakTasks.contains { task in
                let taskPath = J.str(task, "path")
                return taskPath == path || taskPath.hasPrefix(path.hasSuffix("/") ? path : path + "/")
            }
        }.map { EDBreakFolderChoice(path: $0, name: names[$0] ?? $0) }.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var filteredEDBreakTasks: [[String: Any]] {
        let query = edBreakSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return edBreakTasks }
        return edBreakTasks.filter {
            J.str($0, "title").localizedCaseInsensitiveContains(query) ||
            J.str($0, "path").localizedCaseInsensitiveContains(query)
        }
    }

    private var edBreakSettingsSection: some View {
        Section {
            Toggle(isOn: $edBreaksEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Suspendre pendant les congés")
                        .font(.body.weight(.semibold))
                    Text("Les éléments choisis ne créeront pas d’occurrence sur ces périodes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .tint(store.theme.accent)
            if edBreakTasks.isEmpty {
                ContentUnavailableView("Aucune tâche récurrente", systemImage: "repeat", description: Text("Crée d’abord une tâche récurrente dans l’espace de travail."))
                    .frame(maxWidth: .infinity)
            } else {
                DisclosureGroup {
                    TextField("Rechercher", text: $edBreakSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ForEach(Array(filteredEDBreakTasks.enumerated()), id: \.offset) { item in
                        edBreakChoice(task: item.element, set: .tasks)
                    }
                    if filteredEDBreakTasks.isEmpty {
                        Text("Aucun résultat.").font(.footnote).foregroundStyle(.secondary)
                    }
                } label: {
                    edBreakDisclosureLabel(
                        "Tâches précises", subtitle: "Choisir les récurrences à suspendre",
                        selected: edBreakTasks.filter { edBreakTaskIds.contains(String(J.int($0, "task_id"))) }.count,
                        total: edBreakTasks.count
                    )
                }
                DisclosureGroup {
                    if edBreakFolders.isEmpty {
                        Text("Aucun dossier ne contient de tâche récurrente.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(edBreakFolders) { folder in
                            edBreakFolderChoice(folder)
                        }
                    }
                } label: {
                    edBreakDisclosureLabel(
                        "Dossiers", subtitle: "Suspendre un dossier entier",
                        selected: edBreakFolders.filter { edBreakFolderPaths.contains($0.path) }.count,
                        total: edBreakFolders.count
                    )
                }
                DisclosureGroup {
                    Text("Ces tâches restent actives, même dans un dossier suspendu.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("Rechercher", text: $edBreakSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ForEach(Array(filteredEDBreakTasks.enumerated()), id: \.offset) { item in
                        edBreakChoice(task: item.element, set: .excluded)
                    }
                    if filteredEDBreakTasks.isEmpty {
                        Text("Aucun résultat.").font(.footnote).foregroundStyle(.secondary)
                    }
                } label: {
                    edBreakDisclosureLabel(
                        "Exceptions", subtitle: "Garder certaines tâches actives",
                        selected: edBreakTasks.filter { edBreakExcludedIds.contains(String(J.int($0, "task_id"))) }.count,
                        total: edBreakTasks.count
                    )
                }
            }
            Button {
                Task { await saveEDBreakSettings() }
            } label: {
                if edBreakSaving { ProgressView().frame(maxWidth: .infinity) }
                else { Label("Enregistrer", systemImage: "checkmark.circle") }
            }
            .disabled(edBreakSaving || edBreakTasks.isEmpty)
            if let edBreakStatus {
                Text(edBreakStatus).font(.footnote).foregroundStyle(edBreakStatus.hasPrefix("Enregistré") ? Color.secondary : AppTheme.uiDanger)
            }
        } header: {
            Text("Tâches pendant les congés")
        } footer: {
            Text("Les exceptions restent actives, même si leur dossier est suspendu.")
        }
    }

    private func edBreakDisclosureLabel(_ title: String, subtitle: String, selected: Int, total: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text("\(selected)/\(total)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(selected > 0 ? store.theme.accent : Color.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(store.theme.accent.opacity(selected > 0 ? 0.12 : 0.06), in: Capsule())
        }
        .contentShape(Rectangle())
    }

    private enum EDBreakSelection: Equatable { case tasks, excluded }

    private func edBreakChoice(task: [String: Any], set selection: EDBreakSelection) -> some View {
        let id = String(J.int(task, "task_id"))
        let selected = selection == .tasks ? edBreakTaskIds.contains(id) : edBreakExcludedIds.contains(id)
        return Button {
            switch selection {
            case .tasks:
                if !edBreakTaskIds.insert(id).inserted { edBreakTaskIds.remove(id) }
            case .excluded:
                if !edBreakExcludedIds.insert(id).inserted { edBreakExcludedIds.remove(id) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? store.theme.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(J.str(task, "title").isEmpty ? "Tâche récurrente" : J.str(task, "title"))
                        .foregroundStyle(.primary).lineLimit(2)
                    if !J.str(task, "path").isEmpty {
                        Text(J.str(task, "path")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func edBreakFolderChoice(_ folder: EDBreakFolderChoice) -> some View {
        let selected = edBreakFolderPaths.contains(folder.path)
        return Button {
            if !edBreakFolderPaths.insert(folder.path).inserted { edBreakFolderPaths.remove(folder.path) }
        } label: {
            Label(folder.name, systemImage: selected ? "checkmark.circle.fill" : "folder")
                .foregroundStyle(selected ? store.theme.accent : Color.primary)
                .lineLimit(2)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
    }

    private var translationLanguages: [TranslationLanguageChoice] {
        [("en", "Anglais"), ("fr", "Français"), ("es", "Espagnol"), ("de", "Allemand"),
         ("it", "Italien"), ("pt", "Portugais"), ("nl", "Néerlandais"), ("pl", "Polonais"),
         ("ru", "Russe"), ("uk", "Ukrainien"), ("ar", "Arabe"), ("zh", "Chinois"),
         ("ja", "Japonais"), ("ko", "Coréen"), ("hi", "Hindi"), ("tr", "Turc"),
         ("el", "Grec"), ("la", "Latin"), ("he", "Hébreu"), ("sv", "Suédois"),
         ("da", "Danois"), ("no", "Norvégien"), ("fi", "Finnois"), ("cs", "Tchèque"),
         ("sk", "Slovaque"), ("ro", "Roumain"), ("hu", "Hongrois"), ("bg", "Bulgare"),
         ("hr", "Croate"), ("sr", "Serbe"), ("id", "Indonésien"), ("ms", "Malais"),
         ("th", "Thaï"), ("vi", "Vietnamien"), ("ca", "Catalan"), ("eu", "Basque"),
         ("gl", "Galicien"), ("fa", "Persan"), ("ur", "Ourdou"), ("bn", "Bengali"),
         ("ta", "Tamoul"), ("te", "Télougou"), ("sw", "Swahili"), ("et", "Estonien"),
         ("lv", "Letton"), ("lt", "Lituanien")]
            .map { TranslationLanguageChoice(code: $0.0, name: $0.1) }
    }

    private var translationSettingsSection: some View {
        Section {
            Picker("Moteur", selection: $translationProvider) {
                Text("Navigateur · local").tag("browser")
                Text("Gemini · modèle configuré").tag("gemini")
            }
            if translationProvider == "gemini" {
                Picker("Modèle Gemini", selection: $translationModel) {
                    Text("Sélectionner un modèle").tag("")
                    ForEach(translationModels, id: \.nativeId) { model in
                        Text(model.name.isEmpty ? model.nativeId : model.name).tag(model.nativeId)
                    }
                }
                if translationModels.isEmpty {
                    Text("Aucun modèle Gemini n’est disponible. Vérifie le fournisseur IA dans les réglages du site.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Picker("Langue cible par défaut", selection: $translationTarget) {
                ForEach(translationLanguages) { language in
                    Text(language.name).tag(language.code)
                }
            }
            Button {
                Task { await saveTranslationSettings() }
            } label: {
                if translationSaving { ProgressView().frame(maxWidth: .infinity) }
                else { Label("Enregistrer le traducteur", systemImage: "checkmark.circle") }
            }
            .disabled(translationSaving || (translationProvider == "gemini" && translationModel.isEmpty))
            if let translationStatus {
                Text(translationStatus).font(.footnote).foregroundStyle(translationStatus.hasPrefix("Enregistré") ? Color.secondary : AppTheme.uiDanger)
            }
        } header: {
            Text("Traducteur des chapitres")
        } footer: {
            Text(translationProvider == "gemini"
                 ? "Le texte envoyé à traduire passe par le modèle Gemini choisi."
                 : "Le navigateur tente une traduction locale selon ses fonctions et les langues disponibles.")
        }
    }

    private var lockedScreenSection: some View {
        Section {
            Toggle("Activité du prochain cours", isOn: Binding(
                get: { LiveActivityManager.isEnabled },
                set: { LiveActivityManager.setEnabled($0) }
            ))
            Toggle("Pomodoro dans l’Îlot dynamique", isOn: Binding(
                get: { LiveActivityManager.isPomodoroEnabled },
                set: { LiveActivityManager.setPomodoroEnabled($0) }
            ))
        } header: {
            Text("Écran verrouillé")
        } footer: {
            Text("Le prochain cours apparaît de 20 min avant le début à 5 min après, sur l’écran verrouillé et dans l’Îlot dynamique compatible. Le Pomodoro affiche son compte à rebours pendant une séance ou une pause active. iOS garde le contrôle de l’affichage.")
        }
    }

    private var securitySection: some View {
        Section("Sécurité") {
            LabeledContent("Compte", value: auth.username ?? "inconnu")
            LabeledContent("Expiration JWT", value: auth.jwtExp > .distantPast
                ? J.fmtDateTime(auth.jwtExp) : "—")
            HStack(spacing: 16) {
                Button {
                    Task {
                        sessionBusy = true
                        _ = await auth.exchange()
                        sessionBusy = false
                    }
                } label: {
                    Label(sessionBusy ? "Actualisation…" : "Actualiser la session",
                          systemImage: "arrow.clockwise")
                }
                .disabled(sessionBusy)
                Button(role: .destructive) {
                    auth.signOut()
                } label: {
                    Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
    }

    private var sharedDisplayPreferences: some View {
        Group {
            Section("Interface et accessibilité") {
                Picker("Densité", selection: $displayDensity) {
                    Text("Confortable").tag("comfortable")
                    Text("Compacte").tag("compact")
                }
                Toggle("Réduire les animations", isOn: $reduceMotion)
            }
            .id("interface")
            .settingsPart("interface")

            Section {
                Toggle("Vibrations de Lumaris", isOn: $hapticsEnabled)
                Toggle("Réponse correcte", isOn: $hapticsCorrectAnswer).disabled(!hapticsEnabled)
                Toggle("Réponse à retravailler", isOn: $hapticsIncorrectAnswer).disabled(!hapticsEnabled)
                Toggle("Fin d’un test ou d’une activité", isOn: $hapticsActivityCompleted).disabled(!hapticsEnabled)
                Toggle("Fin d’une révision flashcards", isOn: $hapticsFlashcardsCompleted).disabled(!hapticsEnabled)
            } header: {
                Text("Vibrations")
            } footer: {
                Text("Réglages propres à cet iPhone. Les vibrations suivent aussi les réglages système de l’appareil.")
            }
            .id("haptics")
            .settingsPart("haptics")

            Section("Notes") {
                Picker("Présentation", selection: $notesLayout) {
                    Text("Liste chronologique").tag("list")
                    Text("Tableau par matière").tag("table")
                }
                Picker("Trier par", selection: $notesSort) {
                    Text("Date de la note").tag("noteDate")
                    Text("Date d’ajout").tag("addedAt")
                }
            }
            .id("notes")
            .settingsPart("notes")

            Section("Devoirs") {
                Picker("Regrouper par défaut", selection: $homeworkGrouping) {
                    Text("Jour").tag("day")
                    Text("Matière").tag("subject")
                    Text("Type").tag("type")
                }
            }
            .id("homework")
            .settingsPart("homework")

            Section {
                Picker("Regrouper par défaut", selection: $taskGroupBy) {
                    if store.taskFieldIsVisible("remind_date") { Text("Échéance").tag("due") }
                    if store.taskFieldIsVisible("subject_id") { Text("Matière").tag("subject") }
                    if store.taskFieldIsVisible("priority_id") { Text("Priorité").tag("priority") }
                    if store.taskFieldIsVisible("labels_id") { Text("Étiquette").tag("label") }
                    if store.taskFieldIsVisible("type_id") { Text("Type").tag("type") }
                    if store.taskFieldIsVisible("path") { Text("Dossier").tag("path") }
                    Text("Aucun regroupement").tag("none")
                }
                Picker("Trier par", selection: $taskSortBy) {
                    if store.taskFieldIsVisible("remind_date") { Text("Date").tag("date") }
                    if store.taskFieldIsVisible("priority_id") { Text("Priorité").tag("priority") }
                    Text("Titre").tag("title")
                    Text("Récemment créé").tag("recent")
                }
                Picker("Ordre", selection: $taskSortDir) {
                    Text("Croissant").tag(1)
                    Text("Décroissant").tag(-1)
                }
            } header: {
                Text("Tâches")
            } footer: {
                Text("Ces choix s’appliquent à l’onglet Tâches de cet iPhone.")
            }
            .id("tasks")
            .settingsPart("tasks")

            Section {
                ForEach(WorkspaceStore.taskFieldOptions, id: \.0) { key, label in
                    Toggle(label, isOn: Binding(
                        get: { store.taskFieldIsVisible(key) },
                        set: { visible in Task { await store.setTaskFieldVisibility(key, visible: visible) } }
                    ))
                }
            } header: {
                Text("Champs des tâches")
            } footer: {
                Text("Un champ masqué n’est plus affiché ni modifiable. Ses données restent enregistrées et reviennent si vous le réactivez.")
            }
            .id("task-fields")
            .settingsPart("task-fields")

            lumaSettingsSection
                .id("luma")
                .settingsPart("luma")

            if let error {
                Section("Synchronisation") { Text(error).foregroundStyle(AppTheme.uiDanger).font(.footnote) }
            }
        }
        .onChange(of: taskSortBy) { _, value in
            taskSortDir = ["priority": -1, "recent": -1][value] ?? 1
        }
        .onChange(of: store.taskFieldVisibility) { _, fields in
            let groupField = ["due": "remind_date", "subject": "subject_id", "priority": "priority_id", "label": "labels_id", "type": "type_id", "path": "path"][taskGroupBy]
            if let groupField, fields[groupField] == false { taskGroupBy = "none" }
            if (taskSortBy == "priority" && fields["priority_id"] == false) || (taskSortBy == "date" && fields["remind_date"] == false) { taskSortBy = "title" }
        }
    }

    private func loadDisplayPreferences() async {
        do {
            let prefs = try await store.api.workspacePrefs()
            if let entry = J.dict(prefs[WorkspaceStore.taskFieldsSetting]),
               let value = J.dict(entry["value"]) {
                store.applyTaskFieldVisibility(value)
            }
            guard let entry = J.dict(prefs["app.settings.display"]),
                  let value = J.dict(entry["value"]) else {
                displayPreferencesLoaded = true
                return
            }
            displayDensity = J.str(value, "density") == "compact" ? "compact" : "comfortable"
            reduceMotion = (value["reduceMotion"] as? Bool) ?? false
            notesLayout = J.str(value, "notesLayout") == "subject" ? "table" : "list"
            notesSort = J.str(value, "notesSort") == "addedAt" ? "addedAt" : "noteDate"
            let grouping = J.str(value, "homeworkGrouping")
            homeworkGrouping = ["subject", "type"].contains(grouping) ? grouping : "day"
        } catch {
            self.error = "Préférences partagées indisponibles : \(error.localizedDescription)"
            return
        }
        displayPreferencesLoaded = true
    }

    private func loadWorkspaceExtras(loadModels: Bool) async {
        if let prefs = try? await store.api.workspacePrefs() {
            if let raw = J.dict(prefs["luma.appearance"])?["value"] as? String,
                      LumaPalette(rawValue: raw) != nil {
                lumaPaletteRaw = raw
            }
            if let muted = J.dict(prefs["luma.voice.muted"])?["value"] as? Bool {
                lumaVoiceMuted = muted
            }
            if let config = J.dict(J.dict(prefs["translation.config"])?["value"]) {
                translationProvider = J.str(config, "provider") == "gemini" ? "gemini" : "browser"
                translationModel = J.str(config, "model")
                let target = J.str(config, "target")
                if translationLanguages.contains(where: { $0.code == target }) { translationTarget = target }
            }
        }

        guard loadModels, translationModels.isEmpty,
              let catalog = try? await store.api.aiCategories() else { return }
        let grouped = J.dict(catalog["categorizedModels"]) ?? [:]
        var seen = Set<String>()
        translationModels = grouped.keys.sorted().flatMap { category in
            J.array(grouped[category]).compactMap { row -> AIChatModel? in
                let id = J.str(row, "id")
                let nativeId = J.optStr(row, "nativeId") ?? id
                let provider = (J.optStr(row, "provider") ?? "").lowercased()
                let brand = J.str(row, "brand")
                guard !nativeId.isEmpty,
                      provider.contains("gemini") || brand.localizedCaseInsensitiveContains("Gemini"),
                      seen.insert(nativeId).inserted else { return nil }
                return AIChatModel(id: id, name: J.str(row, "name"), brand: brand,
                                   provider: provider, nativeId: nativeId,
                                   limits: J.str(row, "limitSummary"))
            }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func loadEDBreakSettings() async {
        do {
            let prefs = try await store.api.workspacePrefs()
            guard let value = J.dict(J.dict(prefs["ed.breaks.recurrence"])?["value"]) else { return }
            edBreaksEnabled = (value["enabled"] as? Bool) ?? false
            edBreakTaskIds = Set(value["taskIds"] as? [String] ?? [])
            edBreakFolderPaths = Set(value["folderPaths"] as? [String] ?? [])
            edBreakExcludedIds = Set(value["excludedTaskIds"] as? [String] ?? [])
        } catch {
            edBreakStatus = "Chargement impossible : \(error.localizedDescription)"
        }
    }

    private func saveEDBreakSettings() async {
        edBreakSaving = true
        edBreakStatus = nil
        defer { edBreakSaving = false }
        let value: [String: Any] = [
            "enabled": edBreaksEnabled,
            "taskIds": edBreakTaskIds.sorted(),
            "folderPaths": edBreakFolderPaths.sorted(),
            "excludedTaskIds": edBreakExcludedIds.sorted(),
        ]
        do {
            try await store.api.workspacePrefPut(setting: "ed.breaks.recurrence", value: value)
            edBreakStatus = "Enregistré. La règle s’appliquera aux prochaines occurrences calculées."
        } catch {
            edBreakStatus = "Enregistrement impossible : \(error.localizedDescription)"
        }
    }

    private func saveTranslationSettings() async {
        translationSaving = true
        translationStatus = nil
        defer { translationSaving = false }
        do {
            try await store.api.workspacePrefPut(setting: "translation.config", value: [
                "provider": translationProvider,
                "model": translationModel,
                "target": translationTarget,
            ])
            translationStatus = "Enregistré. Le traducteur des chapitres utilisera ce choix."
        } catch {
            translationStatus = "Enregistrement impossible : \(error.localizedDescription)"
        }
    }

    private func saveDisplayPreferences() {
        guard displayPreferencesLoaded else { return }
        let value: [String: Any] = [
            "density": displayDensity,
            "reduceMotion": reduceMotion,
            "notesLayout": notesLayout == "table" ? "subject" : "list",
            "notesSort": notesSort == "addedAt" ? "addedAt" : "gradeDate",
            "homeworkGrouping": homeworkGrouping,
        ]
        Task {
            do { try await store.api.workspacePrefPut(setting: "app.settings.display", value: value) }
            catch { self.error = "Préférences non synchronisées : \(error.localizedDescription)" }
        }
    }

    private var personalizationSection: some View {
        Group {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(AppAppearancePreset.all) { preset in
                            Button { applyAppearancePreset(preset) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack(alignment: .bottomLeading) {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.clear)
                                            .background {
                                                if preset.backgroundType == "solid" {
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .fill(AppTheme.hex(preset.solidColor) ?? .black)
                                                } else {
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .fill(LinearGradient(colors: preset.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                                }
                                            }
                                        HStack(spacing: 4) {
                                            ForEach(Array(preset.previewColors.enumerated()), id: \.offset) { item in
                                                let color = item.element
                                                Circle().fill(color).frame(width: 9, height: 9)
                                                    .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 0.5))
                                            }
                                            Spacer()
                                            Text("Aa")
                                                .font(AppTheme(settings: preset.settings).font)
                                                .foregroundStyle(.white)
                                        }
                                        .padding(9)
                                    }
                                    .frame(height: 60)
                                    Text(preset.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(preset.description).font(.caption2).foregroundStyle(.secondary)
                                        .lineLimit(2).multilineTextAlignment(.leading).frame(height: 30, alignment: .top)
                                }
                                .padding(9)
                                .frame(width: 166, alignment: .leading)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                                        .stroke(isAppearancePresetSelected(preset) ? store.theme.accent.opacity(0.85) : Color.white.opacity(0.09), lineWidth: isAppearancePresetSelected(preset) ? 1.5 : 1)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Style \(preset.name), \(preset.description)")
                            .accessibilityAddTraits(isAppearancePresetSelected(preset) ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 3)
                }
            } header: {
                Text("Styles Lumaris")
            } footer: {
                Text("Un style remplit les champs ci-dessous. Vous pouvez ensuite les modifier librement ; seul le résultat est synchronisé.")
            }
            .id("appearance-presets")
            .settingsPart("appearance-presets")

            Section("Arrière-plan") {
                Picker("Type", selection: $backgroundType) {
                    Text("Dégradé").tag("gradient")
                    Text("Uni").tag("solid")
                }
                .pickerStyle(.segmented)

                if backgroundType == "gradient" {
                    Picker("Style", selection: $gradientStyle) {
                        Text("Linéaire").tag("linear")
                        Text("Radial").tag("radial")
                        Text("Diffus").tag("diffuse")
                    }
                    .pickerStyle(.segmented)

                    if gradientStyle == "linear" {
                        HStack(spacing: 4) {
                            ForEach(orientations, id: \.self) { o in
                                Button { gradientOrientation = o } label: {
                                    Text(o.replacingOccurrences(of: "deg", with: "°"))
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .foregroundStyle(gradientOrientation == o ? store.theme.accent : .secondary)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .liquidGlass()
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }

                    colorRow(gradientStyle == "diffuse" ? "Fond · 1" : (gradientStyle == "radial" ? "Centre · 1" : "Départ · 1"), $color1)
                    colorRow(gradientStyle == "diffuse" ? "Halo · 2" : (gradientStyle == "radial" ? "Transition · 2" : "Étape · 2"), $color2)
                    colorRow(gradientStyle == "diffuse" ? "Halo · 3" : (gradientStyle == "radial" ? "Bord · 3" : "Fin · 3"), $color3)
                } else {
                    colorRow("Couleur unie", $solidColor)
                }
            }
            .id("appearance-background")
            .settingsPart("appearance-background")

            Section("Typographie") {
                Picker("Police", selection: $fontFamily) {
                    Text("Inter · sans-serif").tag("Inter, ui-sans-serif, system-ui, sans-serif")
                    Text("IBM Plex Sans · sobre").tag("'IBM Plex Sans', ui-sans-serif, system-ui, sans-serif")
                    Text("Poppins · arrondie").tag("'Poppins', ui-sans-serif, system-ui, sans-serif")
                    Text("JetBrains Mono · monospace").tag("'JetBrains Mono', ui-monospace, monospace")
                    Text("Lora · sérif").tag("'Lora', Georgia, serif")
                    Text("Système").tag("system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif")
                }
                Picker("Gras", selection: $fontWeight) {
                    ForEach(weights, id: \.0) { w in Text(w.1).tag(w.0) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Taille")
                        Spacer()
                        Text(fontSize.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(fontSize)) pt" : String(format: "%.1f pt", fontSize))
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $fontSize, in: 14...28, step: 0.5)
                        .accessibilityLabel("Taille du texte")
                }
                Text("Les polices sans fichier natif utilisent sur iPhone le dessin système le plus proche.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .id("appearance-typography")
            .settingsPart("appearance-typography")

            widgetAppearanceSection

            Section {
                Button {
                    resetCustomization()
                } label: {
                    Label("Réinitialiser la personnalisation", systemImage: "arrow.counterclockwise")
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        if saving { ProgressView() } else { Image(systemName: "checkmark.circle.fill") }
                        Text(savedFlash ? "Enregistré !" : "Enregistrer les réglages")
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(saving)
                .foregroundStyle(store.theme.accent)
                if let error { Text(error).foregroundStyle(AppTheme.uiDanger).font(.footnote) }
            } footer: {
                Text("Prévisualisation en direct — « Enregistrer » synchronise avec le site. « Réinitialiser » restaure le brouillon sans rien sauvegarder.")
            }
        }
    }

    private var widgetAppearanceSection: some View {
        Group {
            Section("Aperçu des widgets") {
                WidgetAppearancePreview(appearance: WidgetAppearance(settings: payload()))
                Text("Ce style s’applique aux widgets Lumaris de l’iPhone. Il est synchronisé avec vos autres appareils Apple.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .id("appearance-widgets")
            .settingsPart("appearance-widgets")

            Section("Fond des widgets") {
                Picker("Style", selection: $widgetBackgroundStyle) {
                    Text("Lumaris").tag("lumaris")
                    Text("Fond de l’app").tag("app")
                    Text("Dégradé personnalisé").tag("gradient")
                    Text("Verre liquide").tag("liquid_glass")
                    Text("Système iOS").tag("system")
                    Text("Sobre").tag("basic")
                    Text("Couleur unie").tag("solid")
                }
                if widgetBackgroundStyle == "gradient" {
                    Picker("Dégradé", selection: $widgetGradientStyle) {
                        Text("Radial").tag("radial")
                        Text("Linéaire").tag("linear")
                        Text("Diffus").tag("diffuse")
                    }.pickerStyle(.segmented)
                    if widgetGradientStyle == "linear" {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(orientations, id: \.self) { angle in
                                    Button { widgetGradientOrientation = angle } label: {
                                        Text(angle.replacingOccurrences(of: "deg", with: "°"))
                                            .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                                            .foregroundStyle(widgetGradientOrientation == angle ? store.theme.accent : .secondary)
                                            .background(widgetGradientOrientation == angle ? store.theme.accent.opacity(0.15) : Color.white.opacity(0.05), in: Capsule())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    colorRow(widgetGradientStyle == "radial" ? "Centre · 1" : (widgetGradientStyle == "diffuse" ? "Fond · 1" : "Départ · 1"), $widgetColor1)
                    colorRow(widgetGradientStyle == "radial" ? "Transition · 2" : (widgetGradientStyle == "diffuse" ? "Halo · 2" : "Étape · 2"), $widgetColor2)
                    colorRow(widgetGradientStyle == "radial" ? "Bord · 3" : (widgetGradientStyle == "diffuse" ? "Halo · 3" : "Fin · 3"), $widgetColor3)
                } else if widgetBackgroundStyle == "solid" {
                    colorRow("Couleur du fond", $widgetSolidColor)
                } else if widgetBackgroundStyle == "app" {
                    Text("Le widget reprend automatiquement le fond choisi dans Apparence.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if widgetBackgroundStyle == "liquid_glass" {
                    Text("Le vrai verre Liquid Glass d’Apple — translucide, avec reflets et reliefs.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if widgetBackgroundStyle == "system" {
                    Text("Le matériau dépoli classique des widgets iOS.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .id("appearance-widgets-background")
            .settingsPart("appearance-widgets-background")

            Section("Écriture des widgets") {
                Picker("Police", selection: $widgetFontFamily) {
                    Text("Système").tag("system")
                    Text("Arrondie").tag("rounded")
                    Text("Sérif").tag("serif")
                    Text("Monospace").tag("monospaced")
                }
                Picker("Épaisseur", selection: $widgetFontWeight) {
                    ForEach(weights, id: \.0) { item in Text(item.1).tag(item.0) }
                }
                Picker("Taille", selection: $widgetFontScale) {
                    Text("Petite").tag("small")
                    Text("Standard").tag("regular")
                    Text("Grande").tag("large")
                }
                Picker("Couleur", selection: $widgetFontColorMode) {
                    Text("Automatique").tag("automatic")
                    Text("Cyan Lumaris").tag("lumaris")
                    Text("Personnalisée").tag("custom")
                }
                if widgetFontColorMode == "custom" { colorRow("Couleur du texte", $widgetFontColor) }
            }
            .id("appearance-widgets-typography")
            .settingsPart("appearance-widgets-typography")
        }
    }

    private var deviceParts: [SettingsSubpart] {
        var parts = [
            SettingsSubpart(id: "notifications", title: "Notifications"),
            SettingsSubpart(id: "locked-screen", title: "Écran verrouillé"),
        ]
        #if SCREEN_TIME
        parts.append(SettingsSubpart(id: "screen-time", title: "Temps d’écran"))
        #endif
        parts += [
            SettingsSubpart(id: "calendar", title: "Calendrier"),
            SettingsSubpart(id: "ed", title: "ÉcoleDirecte"),
            SettingsSubpart(id: "ed-breaks", title: "Tâches pendant les congés"),
        ]
        return parts
    }

    private func settingsPage<Content: View>(
        _ title: String,
        parts: [SettingsSubpart] = [],
        @ViewBuilder content: () -> Content
    ) -> some View {
        SettingsCategoryPage(title: title, parts: parts, refresh: { await loadStats() }, content: content)
            .background { store.theme.backgroundView() }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Préférences") {
                    NavigationLink {
                        settingsPage("Apparence", parts: [
                            SettingsSubpart(id: "appearance-presets", title: "Styles Lumaris"),
                            SettingsSubpart(id: "appearance-background", title: "Arrière-plan"),
                            SettingsSubpart(id: "appearance-typography", title: "Typographie"),
                            SettingsSubpart(id: "appearance-widgets", title: "Widgets"),
                            SettingsSubpart(id: "appearance-widgets-background", title: "Fond des widgets"),
                            SettingsSubpart(id: "appearance-widgets-typography", title: "Écriture des widgets"),
                        ]) { personalizationSection }
                    } label: {
                        SettingsIndexLabel(
                            title: "Apparence",
                            detail: "Arrière-plan et typographie",
                            systemImage: "paintbrush.pointed",
                            tint: store.theme.accent
                        )
                    }
                    NavigationLink {
                        settingsPage("Préférences", parts: [
                            SettingsSubpart(id: "interface", title: "Interface et accessibilité"),
                            SettingsSubpart(id: "haptics", title: "Vibrations"),
                            SettingsSubpart(id: "notes", title: "Notes"),
                            SettingsSubpart(id: "homework", title: "Devoirs"),
                            SettingsSubpart(id: "tasks", title: "Tâches"),
                            SettingsSubpart(id: "task-fields", title: "Champs des tâches"),
                            SettingsSubpart(id: "luma", title: "Luma"),
                        ]) {
                            sharedDisplayPreferences
                        }
                        .task { await loadDisplayPreferences() }
                        .task { await loadWorkspaceExtras(loadModels: false) }
                        .onChange(of: displayDensity) { _, _ in saveDisplayPreferences() }
                        .onChange(of: reduceMotion) { _, _ in saveDisplayPreferences() }
                        .onChange(of: notesLayout) { _, _ in saveDisplayPreferences() }
                        .onChange(of: notesSort) { _, _ in saveDisplayPreferences() }
                        .onChange(of: homeworkGrouping) { _, _ in saveDisplayPreferences() }
                    } label: {
                        SettingsIndexLabel(
                            title: "Préférences",
                            detail: "Interface, tâches, notes, Luma et vibrations",
                            systemImage: "slider.horizontal.3",
                            tint: store.theme.accent
                        )
                    }
                    NavigationLink {
                        settingsPage("Utilisation", parts: [
                            SettingsSubpart(id: "storage", title: "Stockage"),
                            SettingsSubpart(id: "ai", title: "Intelligence artificielle"),
                            SettingsSubpart(id: "database", title: "Bases de données"),
                            SettingsSubpart(id: "worker-requests", title: "Requêtes Workers"),
                        ]) {
                            storageSection.id("storage").settingsPart("storage")
                            aiSection.id("ai").settingsPart("ai")
                            databaseSection.id("database").settingsPart("database")
                            workerUsageSection.id("worker-requests").settingsPart("worker-requests")
                        }
                    } label: {
                        SettingsIndexLabel(
                            title: "Utilisation",
                            detail: "Stockage, IA et base de données",
                            systemImage: "chart.pie",
                            tint: store.theme.accent
                        )
                    }
                    NavigationLink {
                        settingsPage("Espace de travail", parts: [
                            SettingsSubpart(id: "workspace", title: "Gestion de l’espace"),
                            SettingsSubpart(id: "ai-preferences", title: "Préférences IA"),
                            SettingsSubpart(id: "translation", title: "Traducteur"),
                            SettingsSubpart(id: "exam-template", title: "Évaluations"),
                        ]) {
                            Section("Gestion") {
                                Button { showWorkspaceAdmin = true } label: {
                                    Label("Tasks & lookups", systemImage: "square.grid.2x2")
                                }
                            }.id("workspace").settingsPart("workspace")
                            aiPrefsSection
                                .id("ai-preferences")
                                .settingsPart("ai-preferences")
                            translationSettingsSection
                                .id("translation")
                                .settingsPart("translation")
                            examTemplateSection
                                .id("exam-template")
                                .settingsPart("exam-template")
                        }
                        .task { await loadWorkspaceExtras(loadModels: true) }
                    } label: {
                        SettingsIndexLabel(
                            title: "Espace de travail",
                            detail: "Données, IA et traducteur",
                            systemImage: "square.grid.2x2",
                            tint: store.theme.accent
                        )
                    }
                }

                Section("Appareil et synchronisation") {
                    NavigationLink {
                        settingsPage("Appareil et synchronisation", parts: deviceParts) {
                            NotificationSettingsSection(store: store).id("notifications").settingsPart("notifications")
                            lockedScreenSection.id("locked-screen").settingsPart("locked-screen")
                            #if SCREEN_TIME
                            screenTimeSection.id("screen-time").settingsPart("screen-time")
                            #endif
                            calendarSection.id("calendar").settingsPart("calendar")
                            edSection.id("ed").settingsPart("ed")
                            edBreakSettingsSection.id("ed-breaks").settingsPart("ed-breaks")
                        }
                        .task { await loadEDBreakSettings() }
                    } label: {
                        SettingsIndexLabel(
                            title: "Services et automatisations",
                            detail: "Notifications, calendrier et ÉcoleDirecte",
                            systemImage: "arrow.triangle.2.circlepath",
                            tint: store.theme.accent
                        )
                    }
                }

                Section("Compte") {
                    NavigationLink {
                        settingsPage("Compte et sécurité", parts: [
                            SettingsSubpart(id: "session", title: "Session et compte"),
                    ]) { securitySection.id("session").settingsPart("session") }
                    } label: {
                        SettingsIndexLabel(
                            title: "Compte et sécurité",
                            detail: "Session et déconnexion",
                            systemImage: "person.crop.circle",
                            tint: store.theme.accent
                        )
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .softTopScrollEdge()
            .background { store.theme.backgroundView() }
            .navigationTitle("Réglages")
            .task {
                await load()
                await loadStats()
                await loadEDRequestPolicy()
            }
            .refreshable { await loadStats() }
            .sheet(isPresented: $showWorkspaceAdmin) {
                WorkspaceAdminView(store: store)
            }
            .sheet(isPresented: $showAIPrefs) {
                AIPrefsSheet(store: store)
            }
            .sheet(isPresented: $showExamTemplate) {
                ExamTemplateSheet(store: store)
            }
            .onChange(of: backgroundType) { _, _ in refreshTheme() }
            .onChange(of: gradientStyle) { _, _ in refreshTheme() }
            .onChange(of: gradientOrientation) { _, _ in refreshTheme() }
            .onChange(of: color1) { _, _ in refreshTheme() }
            .onChange(of: color3) { _, _ in refreshTheme() }
            .onChange(of: color2) { _, _ in refreshTheme() }
            .onChange(of: solidColor) { _, _ in refreshTheme() }
            .onChange(of: fontFamily) { _, _ in refreshTheme() }
            .onChange(of: fontWeight) { _, _ in refreshTheme() }
            .onChange(of: fontSize) { _, _ in refreshTheme() }
        }
    }

    // MARK: - Stockage

    #if SCREEN_TIME
    @ViewBuilder
    private var screenTimeSection: some View {
        Section {
            if !ScreenTimeManager.familyControlsAvailable {
                Text("Le suivi du temps d'écran nécessite un compte Apple Developer payant — la fonctionnalité est désactivée sur cette version.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if !screenTime.authorized {
                Button {
                    Task { await screenTime.requestAuthorization() }
                } label: {
                    Label("Autoriser le temps d'écran", systemImage: "hourglass")
                }
                Text("L'autorisation « Temps d'écran » d'iOS est nécessaire pour lire l'usage des apps et les bloquer.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach($screenTime.rules) { $rule in
                    ScreenTimeRuleRow(rule: $rule) {
                        screenTime.rules.removeAll { $0.id == rule.id }
                    }
                }
                .onDelete { screenTime.rules.remove(atOffsets: $0) }
                Button {
                    screenTime.rules.append(ScreenTimeRule())
                } label: {
                    Label("Ajouter une règle de blocage", systemImage: "plus.circle")
                }
            }
            if let err = screenTime.lastError {
                Text(err).foregroundStyle(AppTheme.uiDanger).font(.footnote)
            }
        } header: {
            Text("Temps d'écran")
        } footer: {
            Text("Chaque règle masque les apps, catégories ou sites choisis tant qu'il reste au moins le nombre de tâches indiqué — le bouclier se lève dès qu'il n'en reste plus assez. Le blocage utilise l'autorisation Family Controls d'Apple (disponible en développement ; une approbation Apple est requise pour la distribution).")
        }
    }

    #endif

    private var calendarSection: some View {
        Section {
            if !calendarSync.authorized {
                Button {
                    Task {
                        if await calendarSync.requestAccess() {
                            calendarSync.refreshAuthorization()
                        }
                    }
                } label: {
                    Label("Autoriser l'accès au calendrier", systemImage: "calendar.badge.plus")
                }
                Text("L'accès au calendrier permet de mirer les cours ED et tes tâches dans un calendrier « Lumaris » dédié.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Toggle("Synchroniser vers Apple Calendrier", isOn: Binding(
                    get: { calendarSync.enabled },
                    set: { on in
                        calendarSync.enabled = on
                        if on {
                            Task { await calendarSync.syncFromStore(store) }
                        }
                    }
                ))
                if calendarSync.enabled {
                    LabeledContent("Dernière synchro", value: calendarSync.lastSync.map { J.fmtDateTime($0) } ?? "—")
                    if !calendarSync.status.isEmpty {
                        Text(calendarSync.status).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button {
                            Task { await calendarSync.syncFromStore(store) }
                        } label: {
                            Label(calendarSync.syncing ? "Synchro…" : "Synchroniser maintenant",
                                  systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(calendarSync.syncing)
                        Spacer()
                        Button("Vider le calendrier", role: .destructive) {
                            confirmClearCalendar = true
                        }
                        .font(.footnote)
                    }
                }
            }
        } header: {
            Text("Calendrier Apple")
        } footer: {
            Text("Reflète les 14 prochains jours : cours ÉcoleDirecte + tes tâches et événements planifiés (créneau précis → horaire, moment de la journée → plage, sinon journée entière). Tout vit dans un calendrier « Lumaris » dédié — « Vider le calendrier » le retire entièrement, et les événements obsolètes sont supprimés à chaque synchro.")
        }
        .confirmationDialog("Vider le calendrier « Lumaris » ?",
                            isPresented: $confirmClearCalendar, titleVisibility: .visible) {
            Button("Tout retirer", role: .destructive) { calendarSync.removeAll() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tous les événements synchronisés seront supprimés du calendrier Apple. Le calendrier lui-même est conservé.")
        }
        .task { calendarSync.refreshAuthorization() }
    }

    private var edSection: some View {
        Section {
            if edRequestsPaused {
                Label(edPauseUntil.map { "En pause jusqu’au \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "En pause jusqu’à réactivation manuelle",
                      systemImage: "pause.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                Button {
                    Task { await saveEDRequestPolicy(paused: false, until: nil) }
                } label: {
                    Label(edPauseBusy ? "Réactivation…" : "Réactiver les requêtes ÉcoleDirecte", systemImage: "play.circle")
                }
                .disabled(edPauseBusy)
            } else {
                Picker("Mettre en pause", selection: $edPauseChoice) {
                    Text("1 heure").tag("1")
                    Text("6 heures").tag("6")
                    Text("24 heures").tag("24")
                    Text("7 jours").tag("168")
                    Text("Jusqu’à réactivation manuelle").tag("manual")
                }
                Button {
                    let until = edPauseChoice == "manual"
                        ? nil
                        : Date().addingTimeInterval((Double(edPauseChoice) ?? 1) * 3600)
                    Task { await saveEDRequestPolicy(paused: true, until: until) }
                } label: {
                    Label(edPauseBusy ? "Mise en pause…" : "Suspendre les requêtes ÉcoleDirecte", systemImage: "pause.circle")
                }
                .disabled(edPauseBusy)
            }
            if let edPauseMessage {
                Text(edPauseMessage).font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Connexion automatique en arrière-plan", isOn: Binding(
                get: { EDSessionKeeper.shared.enabled },
                set: { EDSessionKeeper.shared.enabled = $0 }
            ))
            if !EDSessionKeeper.shared.credentialsSaved {
                Text("Nécessite des identifiants enregistrés — choisis « Enregistrer » lors de la prochaine reconnexion ÉcoleDirecte.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Fréquence de réactualisation", selection: Binding(
                get: { EDRefresh.intervalHours },
                set: { EDRefresh.intervalHours = $0; EDRefresh.schedule() }
            )) {
                ForEach(EDRefresh.options) { o in
                    Text(o.label).tag(o.hours)
                }
            }
            Button {
                Task { await testEDRefresh() }
            } label: {
                Label(edTestRefreshBusy ? "Test d’actualisation…" : "Tester l’actualisation",
                      systemImage: edTestRefreshBusy ? "arrow.triangle.2.circlepath" : "arrow.clockwise.circle")
            }
            .disabled(edTestRefreshBusy)
            if let edTestRefreshMessage {
                Text(edTestRefreshMessage)
                    .font(.caption)
                    .foregroundStyle(edTestRefreshMessage.hasPrefix("Actualisation") ? Color.secondary : Color.orange)
            }
        } header: {
            Text("ÉcoleDirecte")
        } footer: {
            Text("La pause empêche les connexions, actualisations et accès directs aux fichiers ÉcoleDirecte depuis Lumaris. Les données déjà synchronisées dans les D1 restent lisibles. Si tu as enregistré tes identifiants, l’actualisation de fond reprend après réactivation. iOS décide du moment exact de chaque passage planifié ; l’intervalle choisi est un minimum.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .edSessionRefreshed)) { _ in
            guard edTestRefreshAwaitingQCM else { return }
            edTestRefreshAwaitingQCM = false
            Task {
                await store.loadAll()
                edTestRefreshMessage = EDSessionKeeper.shared.lastWarning ?? "Actualisation test terminée."
                edTestRefreshBusy = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .edAutoLoginFailed)) { _ in
            guard edTestRefreshAwaitingQCM else { return }
            edTestRefreshAwaitingQCM = false
            edTestRefreshMessage = EDSessionKeeper.shared.lastError ?? "Le test d’actualisation a échoué."
            edTestRefreshBusy = false
        }
    }

    private func testEDRefresh() async {
        edTestRefreshBusy = true
        edTestRefreshAwaitingQCM = false
        edTestRefreshMessage = nil
        let keeper = EDSessionKeeper.shared
        switch await keeper.refreshNow(api: store.api) {
        case .done:
            await store.loadAll()
            edTestRefreshMessage = keeper.lastWarning ?? "Actualisation test terminée."
            edTestRefreshBusy = false
        case .needsQCM:
            edTestRefreshAwaitingQCM = true
            edTestRefreshMessage = "Réponds au contrôle ÉcoleDirecte pour terminer l’actualisation."
        case .failed, .skipped:
            edTestRefreshMessage = keeper.lastError ?? "Le test d’actualisation a échoué."
            edTestRefreshBusy = false
        }
    }

    private var storageSection: some View {
        Section("Stockage") {
            if statsLoading && stats == nil {
                HStack { ProgressView(); Text("Chargement…").foregroundStyle(.secondary) }
            } else if let stats {
                let storage = J.dict(stats["storage"]) ?? [:]
                let capGB = J.int(storage, "capacityGB") > 0 ? J.int(storage, "capacityGB") : 20
                let total = doubleValue(storage["totalBytes"])
                let items = J.array(storage["items"])
                let filesBytes = (items.first { J.str($0, "key") == "files/" })
                    .map { doubleValue($0["bytes"]) } ?? 0
                statRing(
                    fraction: total > 0 ? filesBytes / total : 0,
                    pct: total > 0 ? (total / Double(capGB) / 1024 / 1024 / 1024) * 100 : 0,
                    center: total > 0 ? "sur \(capGB) Go" : "vide",
                    title: "Fichiers",
                    legend: "\(formatGB(filesBytes)) Go utilisés",
                    color: AppTheme.uiAccentStrong
                )
                // Détail par préfixe R2 — miroir du breakdown web
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let bytes = doubleValue(item["bytes"])
                    if bytes > 0 {
                        LabeledContent(J.str(item, "label").isEmpty ? J.str(item, "key") : J.str(item, "label"),
                                       value: formatBytes(bytes))
                            .font(.footnote)
                    }
                }
            } else {
                Text("Statistiques indisponibles.").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Intelligence artificielle

    @ViewBuilder
    private var aiSection: some View {
        Section("Intelligence artificielle") {
            if statsLoading && stats == nil {
                HStack { ProgressView(); Text("Chargement…").foregroundStyle(.secondary) }
            } else if let stats {
                let ai = J.dict(stats["ai"]) ?? [:]
                let daily = J.dict(ai["daily"]) ?? [:]
                let providers = J.dict(ai["providers"]) ?? [:]
                if daily["used"] is NSNumber {
                    LabeledContent("Tokens enregistrés aujourd’hui", value: String(J.int(daily, "used")))
                    let total = Double(J.int(daily, "used"))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 12) {
                        ForEach(AIPrefsModel.fallbackProviderOrder, id: \.self) { key in
                            providerRing(providers: providers, key: key == "workers" ? "workers_ai" : key,
                                         total: total, title: AIPrefsModel.providerLabels[key] ?? key, color: AppTheme.uiAccent)
                        }
                    }
                } else {
                    Text("Statistiques indisponibles.").foregroundStyle(.secondary)
                }
            } else {
                Text("Statistiques indisponibles.").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Base de données

    @ViewBuilder
    private var databaseSection: some View {
        Section("Base de données") {
            if statsLoading && stats == nil {
                HStack { ProgressView(); Text("Chargement…").foregroundStyle(.secondary) }
            } else if let stats {
                let d1 = J.dict(stats["d1"]) ?? [:]
                let d1Bytes = doubleValue(d1["totalBytes"])
                let d1CapGB = J.int(d1, "capacityGB") > 0 ? J.int(d1, "capacityGB") : 10
                let d1CapBytes = Double(d1CapGB) * 1024 * 1024 * 1024
                let topTable = (J.array(d1["tables"]).first).map { J.str($0, "label") } ?? "Données"
                statRing(
                    fraction: d1CapBytes > 0 ? d1Bytes / d1CapBytes : 0,
                    pct: d1CapBytes > 0 ? d1Bytes / d1CapBytes * 100 : 0,
                    center: "sur \(d1CapGB) Go",
                    title: "D1",
                    legend: "\(topTable) — \(formatBytes(d1Bytes))",
                    color: AppTheme.uiAccent
                )
                Text(J.str(d1, "limitLabel").isEmpty ? "Référence Workers Free : 5 Go cumulés par compte." : J.str(d1, "limitLabel"))
                    .font(.footnote).foregroundStyle(.secondary)
                let databases = J.array(d1["items"])
                if !databases.isEmpty {
                    ForEach(Array(databases.enumerated()), id: \.offset) { _, item in
                        let label = J.str(item, "label").isEmpty ? J.str(item, "key") : J.str(item, "label")
                        let available = item["available"] as? Bool ?? false
                        LabeledContent(label, value: available ? formatBytes(doubleValue(item["bytes"])) : "non reliée")
                            .font(.footnote)
                    }
                }
            } else {
                Text("Statistiques indisponibles.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var workerUsageSection: some View {
        Section("Requêtes des Workers") {
            if statsLoading && stats == nil {
                HStack { ProgressView(); Text("Chargement…").foregroundStyle(.secondary) }
            } else if let stats, let workers = J.dict(stats["workers"]) {
                if workers["available"] as? Bool == true {
                    let daily = J.array(workers["daily"]).suffix(30)
                    let maxRequests = daily.map { J.int($0, "requests") }.max() ?? 0
                    LabeledContent("Requêtes aujourd’hui", value: J.int(workers, "requestsToday").formatted())
                    LabeledContent("Total sur 30 jours", value: J.int(workers, "requests30d").formatted())
                    LabeledContent("Erreurs sur 30 jours", value: J.int(workers, "errors30d").formatted())
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Requêtes par jour").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("30 derniers jours · UTC").font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(Array(daily.enumerated()), id: \.offset) { _, point in
                                let value = J.int(point, "requests")
                                let barHeight = maxRequests > 0 ? max(3, CGFloat(value) / CGFloat(maxRequests) * 92) : 3
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(AppTheme.uiAccent.gradient)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: barHeight)
                                    .accessibilityLabel("\(J.str(point, "date")) : \(value.formatted()) requêtes")
                            }
                        }
                        .frame(height: 96, alignment: .bottom)
                        .accessibilityElement(children: .contain)
                    }
                    .padding(.vertical, 6)
                    LabeledContent("Repère Workers Free", value: "100 000 / jour")
                    Text("Limite de référence globale du forfait gratuit Cloudflare. Le quota réel dépend de la formule du compte. Les volumes Analytics peuvent être estimés.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if workers["incomplete"] as? Bool == true {
                        Text("Cloudflare a limité les points renvoyés; cette courbe peut être incomplète.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } else {
                    Text("Statistiques Workers indisponibles. Vérifie que le token Cloudflare de l’updater dispose du droit de lecture Analytics.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Statistiques indisponibles.").foregroundStyle(.secondary)
            }
        }
    }

    private func doubleValue(_ v: Any?) -> Double {
        (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? String).flatMap(Double.init) ?? 0
    }

    private func providerUsed(_ providers: [String: Any], _ key: String) -> Double {
        doubleValue(J.dict(providers[key])?["used"])
    }

    private func formatGB(_ bytes: Double) -> String {
        String(format: "%.1f", bytes / 1024 / 1024 / 1024)
    }

    private func formatBytes(_ bytes: Double) -> String {
        if bytes <= 0 { return "0 Ko" }
        if bytes < 1024 * 1024 { return "\(Int(bytes / 1024)) Ko" }
        if bytes < 1024 * 1024 * 1024 { return String(format: "%.1f Mo", bytes / 1024 / 1024) }
        return String(format: "%.2f Go", bytes / 1024 / 1024 / 1024)
    }

    private func statRing(fraction: Double, pct: Double, center: String,
                          title: String, legend: String, color: Color) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 9)
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text(pct > 0 && pct < 1 ? String(format: "%.1f%%", pct)
                         : "\(Int(pct.rounded()))%")
                        .font(.subheadline.weight(.bold))
                    Text(center).font(.system(size: 8)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 76, height: 76)
            Text(title).font(.caption.weight(.semibold))
            Text(legend).font(.system(size: 9)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    /// Provider ring — share of today's total AI tokens (no daily quota).
    private func providerRing(providers: [String: Any], key: String, total: Double,
                              title: String, color: Color) -> some View {
        let used = providerUsed(providers, key)
        let share = total > 0 ? used / total : 0
        return statRing(
            fraction: share,
            pct: share * 100,
            center: "\(Int(used)) tok",
            title: title,
            legend: "\(formatCount(used)) tokens aujourd'hui",
            color: color
        )
    }

    private func formatCount(_ n: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "fr_FR")
        return f.string(from: NSNumber(value: n)) ?? "\(Int(n))"
    }

    private func loadStats() async {
        statsLoading = true
        defer { statsLoading = false }
        stats = try? await store.api.stats()
    }

    private func colorRow(_ label: String, _ binding: Binding<Color>) -> some View {
        HStack {
            Text(label)
            Spacer()
            ColorPicker("", selection: binding, supportsOpacity: false)
                .labelsHidden()
        }
    }

    /// Lit une préférence : nouvelle API {clé: {value, default_dark, …}}
    /// puis repli sur l'ancien format {clé: "valeur"} et noms legacy
    /// (background_color_1 → color1…).
    private func sval(_ s: [String: Any], _ keys: [String], fallback: String) -> String {
        for key in keys {
            if let entry = s[key] as? [String: Any] {
                let v = J.str(entry, "value")
                if !v.isEmpty { return v }
            }
            let v = J.str(s, key)
            if !v.isEmpty { return v }
        }
        return fallback
    }

    private func dval(_ key: String, _ fallback: String) -> String {
        guard let v = defaults[key], !v.isEmpty else { return fallback }
        return v
    }

    private func loadEDRequestPolicy() async {
        guard let entry = try? await store.api.workspacePrefs()["ed.requests.policy"] else { return }
        let value = J.dict(J.dict(entry)?["value"]) ?? [:]
        let paused = value["paused"] as? Bool == true || (value["paused"] as? NSNumber)?.boolValue == true
        let untilValue = value["until"]
        let until: Date?
        if untilValue is NSNull { until = nil }
        else if let milliseconds = untilValue as? NSNumber { until = Date(timeIntervalSince1970: milliseconds.doubleValue / 1000) }
        else { until = nil }
        edRequestsPaused = paused && (until.map { $0 > Date() } ?? true)
        edPauseUntil = edRequestsPaused ? until : nil
        var cached: [String: Any] = ["paused": edRequestsPaused]
        if let edPauseUntil { cached["until"] = NSNumber(value: edPauseUntil.timeIntervalSince1970 * 1000) }
        else { cached["until"] = NSNull() }
        EDSessionKeeper.shared.cacheEDRequestPolicy(cached, scope: store.api.auth.workerBase?.absoluteString ?? store.api.auth.username ?? "anonymous")
    }

    private func saveEDRequestPolicy(paused: Bool, until: Date?) async {
        edPauseBusy = true
        edPauseMessage = nil
        var policy: [String: Any] = ["paused": paused]
        if let until { policy["until"] = NSNumber(value: until.timeIntervalSince1970 * 1000) }
        else { policy["until"] = NSNull() }
        do {
            try await store.api.workspacePrefPut(setting: "ed.requests.policy", value: policy)
            edRequestsPaused = paused && (until.map { $0 > Date() } ?? true)
            edPauseUntil = edRequestsPaused ? until : nil
            var cached: [String: Any] = ["paused": edRequestsPaused]
            if let edPauseUntil { cached["until"] = NSNumber(value: edPauseUntil.timeIntervalSince1970 * 1000) }
            else { cached["until"] = NSNull() }
            EDSessionKeeper.shared.cacheEDRequestPolicy(cached, scope: store.api.auth.workerBase?.absoluteString ?? store.api.auth.username ?? "anonymous")
            edPauseMessage = edRequestsPaused
                ? (until.map { "Pause active jusqu’au \($0.formatted(date: .abbreviated, time: .shortened))." } ?? "Pause active jusqu’à réactivation manuelle.")
                : "Les requêtes directes ÉcoleDirecte sont réactivées."
        } catch { edPauseMessage = error.localizedDescription }
        edPauseBusy = false
    }

    private func load() async {
        guard let s = try? await store.api.customization(), !s.isEmpty else { return }
        // Défauts usine par clé (default_dark, sinon default_light) —
        // utilisés par « Réinitialiser », comme fetchDefaultSettings() du site.
        var d: [String: String] = [:]
        for (key, raw) in s {
            guard let entry = raw as? [String: Any] else { continue }
            let dark = J.str(entry, "default_dark")
            let light = J.str(entry, "default_light")
            let v = dark.isEmpty ? light : dark
            if !v.isEmpty { d[key] = v }
        }
        defaults = d

        backgroundType = sval(s, ["background_type"], fallback: "gradient")
        gradientStyle = sval(s, ["gradient_style", "background_gradient_style"], fallback: "diffuse")
        gradientOrientation = sval(s, ["gradient_orientation", "background_gradient_orientation"], fallback: "135deg")
        if let c = AppTheme.hex(sval(s, ["color1", "background_color_1"], fallback: "")) { color1 = c }
        if let c = AppTheme.hex(sval(s, ["color2", "background_color_2"], fallback: "")) { color2 = c }
        if let c = AppTheme.hex(sval(s, ["color3", "background_color_3"], fallback: "")) { color3 = c }
        if let c = AppTheme.hex(sval(s, ["solid_color", "background_solid_color"], fallback: "")) { solidColor = c }
        fontFamily = sval(s, ["font_family", "background_font_family"], fallback: "Inter, ui-sans-serif, system-ui, sans-serif")
        fontWeight = sval(s, ["font_weight", "background_font_weight"], fallback: "500")
        let sizeStr = sval(s, ["font_size", "background_font_size"], fallback: "16")
        fontSize = Double(sizeStr) ?? 16
        widgetBackgroundStyle = sval(s, ["widget_background_style"], fallback: "lumaris")
        widgetGradientStyle = sval(s, ["widget_gradient_style"], fallback: "diffuse")
        widgetGradientOrientation = sval(s, ["widget_gradient_orientation"], fallback: "135deg")
        if let c = AppTheme.hex(sval(s, ["widget_background_color1"], fallback: "#04070F")) { widgetColor1 = c }
        if let c = AppTheme.hex(sval(s, ["widget_background_color2"], fallback: "#0B2540")) { widgetColor2 = c }
        if let c = AppTheme.hex(sval(s, ["widget_background_color3"], fallback: "#1B4E8C")) { widgetColor3 = c }
        if let c = AppTheme.hex(sval(s, ["widget_solid_color"], fallback: "#080912")) { widgetSolidColor = c }
        widgetFontFamily = sval(s, ["widget_font_family"], fallback: "rounded")
        widgetFontWeight = sval(s, ["widget_font_weight"], fallback: "500")
        widgetFontScale = sval(s, ["widget_font_scale"], fallback: "regular")
        widgetFontColorMode = sval(s, ["widget_font_color_mode"], fallback: "automatic")
        if let c = AppTheme.hex(sval(s, ["widget_font_color"], fallback: "#F2F0EB")) { widgetFontColor = c }
    }

    private func payload() -> [String: Any] {
        [
            "background_type": backgroundType,
            "gradient_style": gradientStyle,
            "gradient_orientation": gradientOrientation,
            "color1": hex(color1),
            "color2": hex(color2),
            "color3": hex(color3),
            "solid_color": hex(solidColor),
            "font_family": fontFamily,
            "font_weight": fontWeight,
            "font_size": fontSize,
            "widget_background_style": widgetBackgroundStyle,
            "widget_gradient_style": widgetGradientStyle,
            "widget_gradient_orientation": widgetGradientOrientation,
            "widget_background_color1": hex(widgetColor1),
            "widget_background_color2": hex(widgetColor2),
            "widget_background_color3": hex(widgetColor3),
            "widget_solid_color": hex(widgetSolidColor),
            "widget_font_family": widgetFontFamily,
            "widget_font_weight": widgetFontWeight,
            "widget_font_scale": widgetFontScale,
            "widget_font_color_mode": widgetFontColorMode,
            "widget_font_color": hex(widgetFontColor),
        ]
    }

    /// Restaure les défauts dans le brouillon (preview live via les
    /// onChange) — rien n'est persisté tant que « Enregistrer » n'est pas
    /// tapé, comme le reset par groupe du site.
    private func resetCustomization() {
        backgroundType = dval("background_type", "gradient")
        gradientStyle = dval("gradient_style", "diffuse")
        gradientOrientation = dval("gradient_orientation", "135deg")
        if let c = AppTheme.hex(dval("color1", "#04070F")) { color1 = c }
        if let c = AppTheme.hex(dval("color2", "#0B2540")) { color2 = c }
        if let c = AppTheme.hex(dval("color3", "#1B4E8C")) { color3 = c }
        if let c = AppTheme.hex(dval("solid_color", "#04070F")) { solidColor = c }
        fontFamily = dval("font_family", "Inter, ui-sans-serif, system-ui, sans-serif")
        fontWeight = dval("font_weight", "500")
        fontSize = Double(dval("font_size", "16")) ?? 16
        widgetBackgroundStyle = dval("widget_background_style", "lumaris")
        widgetGradientStyle = dval("widget_gradient_style", "diffuse")
        widgetGradientOrientation = dval("widget_gradient_orientation", "135deg")
        if let c = AppTheme.hex(dval("widget_background_color1", "#04070F")) { widgetColor1 = c }
        if let c = AppTheme.hex(dval("widget_background_color2", "#0B2540")) { widgetColor2 = c }
        if let c = AppTheme.hex(dval("widget_background_color3", "#1B4E8C")) { widgetColor3 = c }
        if let c = AppTheme.hex(dval("widget_solid_color", "#080912")) { widgetSolidColor = c }
        widgetFontFamily = dval("widget_font_family", "rounded")
        widgetFontWeight = dval("widget_font_weight", "500")
        widgetFontScale = dval("widget_font_scale", "regular")
        widgetFontColorMode = dval("widget_font_color_mode", "automatic")
        if let c = AppTheme.hex(dval("widget_font_color", "#F2F0EB")) { widgetFontColor = c }
        refreshTheme()
    }

    private func applyAppearancePreset(_ preset: AppAppearancePreset) {
        backgroundType = preset.backgroundType
        gradientStyle = preset.gradientStyle
        gradientOrientation = preset.gradientOrientation
        color1 = AppTheme.hex(preset.color1) ?? color1
        color2 = AppTheme.hex(preset.color2) ?? color2
        color3 = AppTheme.hex(preset.color3) ?? color3
        solidColor = AppTheme.hex(preset.solidColor) ?? solidColor
        fontFamily = preset.fontFamily
        fontWeight = preset.fontWeight
        fontSize = preset.fontSize
        refreshTheme()
    }

    private func isAppearancePresetSelected(_ preset: AppAppearancePreset) -> Bool {
        backgroundType == preset.backgroundType && gradientStyle == preset.gradientStyle &&
        gradientOrientation == preset.gradientOrientation && hex(color1).lowercased() == preset.color1.lowercased() &&
        hex(color2).lowercased() == preset.color2.lowercased() && hex(color3).lowercased() == preset.color3.lowercased() &&
        hex(solidColor).lowercased() == preset.solidColor.lowercased() && fontFamily == preset.fontFamily &&
        fontWeight == preset.fontWeight && abs(fontSize - preset.fontSize) < 0.01
    }

    private func hex(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    /// Live-preview the theme as the user edits.
    private func refreshTheme() {
        store.theme = AppTheme(settings: payload())
    }

    private func save() async {
        saving = true
        error = nil
        do {
            try await store.api.saveCustomization(payload())
            WidgetSnapshotStore.updateAppearance(WidgetAppearance(settings: payload()))
            savedFlash = true
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            savedFlash = false
        } catch {
            self.error = error.localizedDescription
        }
        saving = false
    }
}

// MARK: - Workspace lookups admin (miroir de settings/workspace-admin.js)

/// CRUD for the timetable lookup tables: labels, flags, types, methods,
/// priorities, attention levels, folders — via POST /api/tasks/lookup.
struct WorkspaceAdminView: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    @State private var entityKey = "labels"
    @State private var editing: LookupDraft?
    @State private var error: String?

    struct LookupField {
        let key: String
        let label: String
        let kind: Kind
        var required = false
        var placeholder = ""
        enum Kind { case text, number, color }
    }

    struct LookupEntity {
        let key: String
        let label: String
        let idKey: String
        let fields: [LookupField]
    }

    private static let entities: [LookupEntity] = [
        LookupEntity(key: "labels", label: "Étiquettes", idKey: "label_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "description", label: "Description", kind: .text),
        ]),
        LookupEntity(key: "flags", label: "Drapeaux", idKey: "flag_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "icon", label: "Icône", kind: .text, placeholder: "emoji ou nom"),
            LookupField(key: "description", label: "Description", kind: .text),
        ]),
        LookupEntity(key: "types", label: "Types", idKey: "type_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "description", label: "Description", kind: .text),
        ]),
        LookupEntity(key: "methods", label: "Méthodes", idKey: "method_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "description", label: "Description", kind: .text),
        ]),
        LookupEntity(key: "priorities", label: "Priorités", idKey: "priority_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "level", label: "Niveau", kind: .number),
        ]),
        LookupEntity(key: "attention", label: "Attention", idKey: "attention_level_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "level", label: "Niveau", kind: .number),
        ]),
        LookupEntity(key: "folders", label: "Dossiers", idKey: "folder_id", fields: [
            LookupField(key: "name", label: "Nom", kind: .text, required: true),
            LookupField(key: "path", label: "Chemin", kind: .text, required: true, placeholder: "/"),
            LookupField(key: "color", label: "Couleur", kind: .color),
            LookupField(key: "icon", label: "Icône", kind: .text, placeholder: "emoji ou nom"),
            LookupField(key: "parent_id", label: "ID parent", kind: .number),
        ]),
    ]

    private var entity: LookupEntity { Self.entities.first { $0.key == entityKey } ?? Self.entities[0] }
    private var rows: [[String: Any]] { store.meta[entityKey] ?? [] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Entité", selection: $entityKey) {
                    ForEach(Self.entities, id: \.key) { Text($0.label).tag($0.key) }
                }
                .pickerStyle(.segmented)
                .padding()

                List {
                    Section {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            let id = J.int(row, entity.idKey)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(J.str(row, "name").isEmpty ? "#\(id)" : J.str(row, "name"))
                                        .font(.body.weight(.medium))
                                    let chips = entity.fields
                                        .filter { $0.key != "name" }
                                        .compactMap { f -> String? in
                                            let v = J.str(row, f.key)
                                            return v.isEmpty ? nil : "\(f.label) : \(v)"
                                        }
                                    if !chips.isEmpty {
                                        Text(chips.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button { editing = LookupDraft(entity: entity, row: row) } label: {
                                    Image(systemName: "pencil")
                                }
                                Button(role: .destructive) {
                                    Task { await delete(id) }
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                        if rows.isEmpty {
                            Text("Aucun élément — ajoutez-en un ci-dessous.")
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        Button {
                            editing = LookupDraft(entity: entity, row: nil)
                        } label: {
                            Label("Ajouter un élément", systemImage: "plus")
                        }
                    }
                    if let error {
                        Section { Text(error).foregroundStyle(.red).font(.footnote) }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background { store.theme.backgroundView() }
            .navigationTitle("Lookups — \(entity.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .sheet(item: $editing) { draft in
                LookupEditorView(store: store, draft: draft) { editing = nil }
            }
        }
        .frostedSheet()
    }

    private func delete(_ id: Int) async {
        error = nil
        do {
            try await store.lookupEntity(entityKey, op: "delete", id: id)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct LookupDraft: Identifiable {
    let entity: WorkspaceAdminView.LookupEntity
    let row: [String: Any]?
    var id: String { "\(entity.key)-\(J.int(row ?? [:], entity.idKey))" }
    var isNew: Bool { row == nil }
}

private struct LookupEditorView: View {
    @ObservedObject var store: WorkspaceStore
    let draft: LookupDraft
    let onDone: () -> Void

    @State private var values: [String: String] = [:]
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                ForEach(draft.entity.fields, id: \.key) { f in
                    Section(f.label + (f.required ? " *" : "")) {
                        switch f.kind {
                        case .color:
                            HStack {
                                Text(values[f.key] ?? "#000000")
                                    .font(.caption.monospaced())
                                Spacer()
                                ColorPicker("", selection: Binding(
                                    get: { AppTheme.hex(values[f.key] ?? "") ?? .clear },
                                    set: { values[f.key] = hexColor($0) }
                                ), supportsOpacity: false)
                                .labelsHidden()
                            }
                        case .number:
                            TextField(f.placeholder.isEmpty ? "0" : f.placeholder,
                                      text: Binding(
                                        get: { values[f.key] ?? "" },
                                        set: { values[f.key] = $0 }
                                      ))
                                .keyboardType(.numbersAndPunctuation)
                        case .text:
                            TextField(f.placeholder, text: Binding(
                                get: { values[f.key] ?? "" },
                                set: { values[f.key] = $0 }
                            ))
                        }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .frostedScrollSurface()
            .navigationTitle(draft.isNew ? "Ajouter — \(draft.entity.label)" : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : "Enregistrer") { Task { await save() } }
                        .disabled(busy)
                }
            }
            .onAppear {
                guard let row = draft.row else { return }
                for f in draft.entity.fields {
                    let v = row[f.key]
                    if let n = v as? NSNumber { values[f.key] = "\(n)" }
                    else if let s = v as? String { values[f.key] = s }
                    else if v != nil { values[f.key] = "\(v!)" }
                }
            }
        }
        .frostedSheet()
    }

    private func hexColor(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    private func save() async {
        // Required-field check (name / path)
        for f in draft.entity.fields where f.required {
            if (values[f.key] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                error = "\(f.label) est requis"
                return
            }
        }
        var fields: [String: Any] = [:]
        for f in draft.entity.fields {
            let raw = (values[f.key] ?? "").trimmingCharacters(in: .whitespaces)
            switch f.kind {
            case .number:
                fields[f.key] = raw.isEmpty ? NSNull() : (Double(raw) ?? Int(raw) ?? 0)
            case .color:
                fields[f.key] = raw.isEmpty ? NSNull() : raw
            case .text:
                fields[f.key] = raw.isEmpty ? NSNull() : raw
            }
        }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let id = J.int(draft.row ?? [:], draft.entity.idKey)
            if draft.isNew {
                try await store.lookupEntity(draft.entity.key, op: "create", fields: fields)
            } else {
                try await store.lookupEntity(draft.entity.key, op: "update", id: id, fields: fields)
            }
            onDone()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

#if SCREEN_TIME
// MARK: - Règle de blocage temps d'écran

private struct ScreenTimeRuleRow: View {
    @Binding var rule: ScreenTimeRule
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Nom de la règle", text: $rule.label)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Toggle("Active", isOn: $rule.enabled).labelsHidden()
            }
            FamilyActivityPicker(selection: $rule.selection)
            Stepper(value: $rule.minTasks, in: 1...50) {
                Text("Blocage si ≥ \(rule.minTasks) tâche(s) restante(s)")
                    .font(.subheadline)
            }
            Button("Supprimer la règle", role: .destructive) { onDelete() }
                .font(.footnote)
        }
        .padding(.vertical, 4)
    }
}
#endif
