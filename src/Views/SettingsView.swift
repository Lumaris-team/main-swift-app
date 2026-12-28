import FamilyControls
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

struct SettingsView: View {
    @ObservedObject var store: WorkspaceStore
    @EnvironmentObject var auth: AuthManager
    @ObservedObject private var screenTime = ScreenTimeManager.shared
    @ObservedObject private var calendarSync = CalendarSyncManager.shared
    @State private var confirmClearCalendar = false
    @State private var edRequestsPaused = false
    @State private var edPauseUntil: Date?
    @State private var edPauseChoice = "manual"
    @State private var edPauseBusy = false
    @State private var edPauseMessage: String?

    @State private var backgroundType = "gradient"
    @State private var gradientStyle = "linear"
    @State private var gradientOrientation = "135deg"
    @State private var color1 = Color(red: 0.043, green: 0.247, blue: 0.569)
    @State private var color2 = Color(red: 0.110, green: 0.549, blue: 1.0)
    @State private var color3 = Color(red: 0.545, green: 0.361, blue: 0.965)
    @State private var solidColor = Color(red: 0.031, green: 0.063, blue: 0.059)
    @State private var fontWeight = "500"
    @State private var fontSize: Double = 16

    @State private var stats: [String: Any]?
    @State private var statsLoading = false
    @State private var showWorkspaceAdmin = false
    @State private var showAIPrefs = false
    @State private var showExamTemplate = false
    @State private var sessionBusy = false

    @State private var saving = false
    @State private var savedFlash = false
    @State private var error: String?
    /// Défauts usine (default_dark du worker) pour « Réinitialiser ».
    @State private var defaults: [String: String] = [:]

    private let orientations = ["0deg", "45deg", "90deg", "135deg", "180deg", "225deg", "270deg", "315deg"]
    private let weights = [("400", "Normal"), ("500", "Moyen"), ("600", "Semibold"), ("700", "Gras"), ("800", "Très gras")]
    private let fontSizes: [Double] = [14, 15, 16, 17, 18, 20, 22, 24, 26, 28]

    private var aiPrefsSection: some View {
        Section {
            Button { showAIPrefs = true } label: {
                Label("Priorités des fournisseurs IA", systemImage: "brain")
            }
            Button { showExamTemplate = true } label: {
                Label("Template d'évaluation", systemImage: "calendar.badge.clock")
            }
        } header: {
            Text("Préférences IA")
        } footer: {
            Text("Ordre des modèles et AI Search par contexte, dont Luma et son contrôle indépendant des modifications — synchronisé avec le site. La galaxie et ses cinq palettes se règlent depuis Luma.")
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

    private var personalizationSection: some View {
        Section {
            Picker("Type", selection: $backgroundType) {
                Text("Dégradé").tag("gradient")
                Text("Uni").tag("solid")
            }
            .pickerStyle(.segmented)

            if backgroundType == "gradient" {
                Picker("Style", selection: $gradientStyle) {
                    Text("Linéaire").tag("linear")
                    Text("Radial").tag("radial")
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

                colorRow("Couleur 1 (accent)", $color1)
                colorRow("Couleur 3 (milieu)", $color3)
                colorRow("Couleur 2 (fin)", $color2)
            } else {
                colorRow("Couleur unie", $solidColor)
            }

            Picker("Gras", selection: $fontWeight) {
                ForEach(weights, id: \.0) { w in Text(w.1).tag(w.0) }
            }
            Picker("Taille", selection: $fontSize) {
                ForEach(fontSizes, id: \.self) { s in Text("\(Int(s)) pt").tag(s) }
            }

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

            if let error {
                Text(error).foregroundStyle(AppTheme.uiDanger).font(.footnote)
            }
        } header: {
            Text("Personnalisation")
        } footer: {
            Text("Les réglages sont prévisualisés en direct — « Enregistrer » les synchronise avec le site. « Réinitialiser » restaure les valeurs d'origine dans le brouillon, sans rien sauvegarder.")
        }
    }

    private func settingsPage<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Form { content() }
            .scrollContentBackground(.hidden)
            .softTopScrollEdge()
            .background { store.theme.backgroundView() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await loadStats() }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Préférences") {
                    NavigationLink {
                        settingsPage("Apparence") { personalizationSection }
                    } label: {
                        SettingsIndexLabel(
                            title: "Apparence",
                            detail: "Arrière-plan et typographie",
                            systemImage: "paintbrush.pointed",
                            tint: store.theme.accent
                        )
                    }
                    NavigationLink {
                        settingsPage("Utilisation") {
                            storageSection
                            aiSection
                            databaseSection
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
                        settingsPage("Espace de travail") {
                            Section("Gestion") {
                                Button { showWorkspaceAdmin = true } label: {
                                    Label("Tasks & lookups", systemImage: "square.grid.2x2")
                                }
                            }
                            aiPrefsSection
                        }
                    } label: {
                        SettingsIndexLabel(
                            title: "Espace de travail",
                            detail: "Données et préférences IA",
                            systemImage: "square.grid.2x2",
                            tint: store.theme.accent
                        )
                    }
                }

                Section("Appareil et synchronisation") {
                    NavigationLink {
                        settingsPage("Appareil et synchronisation") {
                            lockedScreenSection
                            screenTimeSection
                            calendarSection
                            edSection
                        }
                    } label: {
                        SettingsIndexLabel(
                            title: "Services et automatisations",
                            detail: "Écran verrouillé, calendrier et ÉcoleDirecte",
                            systemImage: "arrow.triangle.2.circlepath",
                            tint: store.theme.accent
                        )
                    }
                }

                Section("Compte") {
                    NavigationLink {
                        settingsPage("Compte et sécurité") { securitySection }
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
            .onChange(of: fontWeight) { _, _ in refreshTheme() }
            .onChange(of: fontSize) { _, _ in refreshTheme() }
        }
    }

    // MARK: - Stockage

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
        } header: {
            Text("ÉcoleDirecte")
        } footer: {
            Text("La pause empêche les connexions, actualisations et accès directs aux fichiers ÉcoleDirecte depuis Lumaris. Les données déjà synchronisées dans les D1 restent lisibles. Si tu as enregistré tes identifiants, l’actualisation de fond reprend après réactivation. iOS décide du moment exact de chaque passage planifié ; l’intervalle choisi est un minimum.")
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
                        ForEach(AIPrefsModel.providerOrder, id: \.self) { key in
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
        gradientStyle = sval(s, ["gradient_style", "background_gradient_style"], fallback: "linear")
        gradientOrientation = sval(s, ["gradient_orientation", "background_gradient_orientation"], fallback: "135deg")
        if let c = AppTheme.hex(sval(s, ["color1", "background_color_1"], fallback: "")) { color1 = c }
        if let c = AppTheme.hex(sval(s, ["color2", "background_color_2"], fallback: "")) { color2 = c }
        if let c = AppTheme.hex(sval(s, ["color3", "background_color_3"], fallback: "")) { color3 = c }
        if let c = AppTheme.hex(sval(s, ["solid_color", "background_solid_color"], fallback: "")) { solidColor = c }
        fontWeight = sval(s, ["font_weight", "background_font_weight"], fallback: "500")
        let sizeStr = sval(s, ["font_size", "background_font_size"], fallback: "16")
        fontSize = Double(sizeStr) ?? 16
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
            "font_weight": fontWeight,
            "font_size": Int(fontSize),
        ]
    }

    /// Restaure les défauts dans le brouillon (preview live via les
    /// onChange) — rien n'est persisté tant que « Enregistrer » n'est pas
    /// tapé, comme le reset par groupe du site.
    private func resetCustomization() {
        backgroundType = dval("background_type", "gradient")
        gradientStyle = dval("gradient_style", "linear")
        gradientOrientation = dval("gradient_orientation", "135deg")
        if let c = AppTheme.hex(dval("color1", "#090D1F")) { color1 = c }
        if let c = AppTheme.hex(dval("color2", "#192343")) { color2 = c }
        if let c = AppTheme.hex(dval("color3", "#2C2052")) { color3 = c }
        if let c = AppTheme.hex(dval("solid_color", "#08100f")) { solidColor = c }
        fontWeight = dval("font_weight", "500")
        fontSize = Double(dval("font_size", "16")) ?? 16
        refreshTheme()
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
