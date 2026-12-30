import SwiftUI

// MARK: - Réglages — mirrors account-pages/settings (customization)

private enum MacSettingsCategory: Hashable {
    case appearance
    case interface
    case school

    var title: String {
        switch self {
        case .appearance: return "Apparence"
        case .interface: return "Interface"
        case .school: return "Notes et devoirs"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var selectedCategory: MacSettingsCategory = .appearance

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

    @State private var saving = false
    @State private var savedFlash = false
    @State private var error: String?
    @State private var displayPreferencesLoaded = false
    @State private var currentSubpartID = "presets"
    @AppStorage("lumaris.settings.density") private var displayDensity = "comfortable"
    @AppStorage("lumaris.settings.reduceMotion") private var reduceMotion = false
    @AppStorage("lumaris.notes.layout") private var notesLayout = "list"
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"
    /// Défauts usine (default_dark du worker) pour « Réinitialiser ».
    @State private var defaults: [String: String] = [:]

    private let orientations = ["0deg", "45deg", "90deg", "135deg", "180deg", "225deg", "270deg", "315deg"]
    private let weights = [("400", "Normal"), ("500", "Moyen"), ("600", "Semibold"), ("700", "Gras"), ("800", "Très gras")]

    private var presetsSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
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
                                        Text("Aa").font(AppTheme(settings: preset.settings).font).foregroundStyle(.white)
                                    }
                                    .padding(9)
                                }
                                .frame(height: 60)
                                Text(preset.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(preset.description).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(2).multilineTextAlignment(.leading).frame(height: 30, alignment: .top)
                            }
                            .padding(9)
                            .frame(width: 182, alignment: .leading)
                            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .stroke(isAppearancePresetSelected(preset) ? store.theme.accent.opacity(0.85) : Color.white.opacity(0.09), lineWidth: isAppearancePresetSelected(preset) ? 1.5 : 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("\(preset.name) — \(preset.description)")
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Styles Lumaris")
        } footer: {
            Text("Un style remplit les champs ci-dessous. Vous pouvez les modifier librement ; seul le résultat est synchronisé.")
        }
        .id("presets")
    }

    private var backgroundSection: some View {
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
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(orientations, id: \.self) { o in
                                Button { gradientOrientation = o } label: {
                                    Text(o.replacingOccurrences(of: "deg", with: "°"))
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(gradientOrientation == o ? store.theme.accent : Color.white.opacity(0.14))
                                        .foregroundStyle(gradientOrientation == o ? Color.white : Color.primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }

                colorRow(gradientStyle == "diffuse" ? "Fond · 1" : (gradientStyle == "radial" ? "Centre · 1" : "Départ · 1"), $color1)
                colorRow(gradientStyle == "diffuse" ? "Halo · 2" : (gradientStyle == "radial" ? "Transition · 2" : "Étape · 2"), $color2)
                colorRow(gradientStyle == "diffuse" ? "Halo · 3" : (gradientStyle == "radial" ? "Bord · 3" : "Fin · 3"), $color3)
            } else {
                colorRow("Couleur unie", $solidColor)
            }
        }
    }

    private var typographySection: some View {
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
            Text("Les polices sans fichier natif utilisent sur Mac le dessin système le plus proche.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var widgetAppearanceSection: some View {
        Group {
            Section("Aperçu des widgets") {
                WidgetAppearancePreview(appearance: WidgetAppearance(settings: payload()))
                Text("Ce style s’applique aux widgets Lumaris du Mac et suit vos préférences synchronisées.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .id("widgets")

            Section("Fond des widgets") {
                Picker("Style", selection: $widgetBackgroundStyle) {
                    Text("Lumaris").tag("lumaris")
                    Text("Fond de l’app").tag("app")
                    Text("Dégradé personnalisé").tag("gradient")
                    Text("Verre liquide").tag("liquid_glass")
                    Text("Système").tag("system")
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
                            HStack(spacing: 8) {
                                ForEach(orientations, id: \.self) { angle in
                                    Button { widgetGradientOrientation = angle } label: {
                                        Text(angle.replacingOccurrences(of: "deg", with: "°"))
                                            .font(.caption.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 7)
                                            .background(widgetGradientOrientation == angle ? store.theme.accent : Color.white.opacity(0.08), in: Capsule())
                                            .foregroundStyle(widgetGradientOrientation == angle ? Color.white : Color.primary)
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
                    Text("Le matériau dépoli classique des widgets.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .id("widgets-background")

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
            .id("widgets-typography")
        }
    }

    private var displaySection: some View {
        Section("Interface et accessibilité") {
            Picker("Densité", selection: $displayDensity) {
                Text("Confortable").tag("comfortable")
                Text("Compacte").tag("compact")
            }
            Toggle("Réduire les animations", isOn: $reduceMotion)
        }
        .id("interface")
    }

    private var notesSection: some View {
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
    }

    private var homeworkSection: some View {
        Section("Devoirs") {
            Picker("Regrouper par défaut", selection: $homeworkGrouping) {
                Text("Jour").tag("day")
                Text("Matière").tag("subject")
                Text("Type").tag("type")
            }
        }
        .id("homework")
    }

    private var currentSubparts: [(String, String)] {
        switch selectedCategory {
        case .appearance: [("presets", "Styles Lumaris"), ("background", "Arrière-plan"), ("typography", "Typographie"), ("widgets", "Widgets")]
        case .interface: [("interface", "Interface et accessibilité"), ("notifications", "Notifications")]
        case .school: [("notes", "Notes"), ("homework", "Devoirs")]
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedCategory) {
                Section("Apparence") {
                    Label("Apparence", systemImage: "paintbrush.pointed")
                        .tag(MacSettingsCategory.appearance)
                    Label("Interface et notifications", systemImage: "slider.horizontal.3")
                        .tag(MacSettingsCategory.interface)
                }
                Section("École") {
                    Label("Notes et devoirs", systemImage: "books.vertical")
                        .tag(MacSettingsCategory.school)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
        } detail: {
            ScrollViewReader { proxy in
                Form {
                    switch selectedCategory {
                    case .appearance:
                        presetsSection
                        backgroundSection.id("background")
                        typographySection.id("typography")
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
                        } footer: {
                            Text("Prévisualisation en direct — « Enregistrer » synchronise avec le site. « Réinitialiser » restaure les valeurs d'origine dans le brouillon.")
                        }
                    case .interface:
                        displaySection
                        NotificationSettingsSection(store: store).id("notifications")
                    case .school:
                        notesSection
                        homeworkSection
                    }
                    if let error {
                        Section { Text(error).foregroundStyle(.red).font(.footnote) }
                    }
                }
            .scrollContentBackground(.hidden)
            .background { store.theme.backgroundView() }
            .navigationTitle(selectedCategory.title)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            ForEach(currentSubparts, id: \.0) { part in
                                Button {
                                    currentSubpartID = part.0
                                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(part.0, anchor: .top) }
                                } label: {
                                    Label(part.1, systemImage: currentSubpartID == part.0 ? "checkmark.circle.fill" : "circle")
                                }
                            }
                        } label: {
                            Image(systemName: "list.bullet.rectangle")
                        }
                        .help("Sous-partie actuelle : \(currentSubparts.first(where: { $0.0 == currentSubpartID })?.1 ?? selectedCategory.title)")
                    }
                }
            }
        }
        .frame(minWidth: 700, minHeight: 520)
        .task { await load(); await loadDisplayPreferences() }
        .onChange(of: selectedCategory) { _, category in currentSubpartID = category == .appearance ? "presets" : category == .interface ? "interface" : "notes" }
        .onChange(of: displayDensity) { _, _ in saveDisplayPreferences() }
        .onChange(of: reduceMotion) { _, _ in saveDisplayPreferences() }
        .onChange(of: notesLayout) { _, _ in saveDisplayPreferences() }
        .onChange(of: notesSort) { _, _ in saveDisplayPreferences() }
        .onChange(of: homeworkGrouping) { _, _ in saveDisplayPreferences() }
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

    private func colorRow(_ label: String, _ binding: Binding<Color>) -> some View {
        HStack {
            Text(label)
            Spacer()
            ColorPicker("", selection: binding, supportsOpacity: false)
                .labelsHidden()
        }
    }

    /// Lit une préférence : nouvelle API {clé: {value, default_dark, …}}
    /// puis repli sur l'ancien format {clé: "valeur"} et noms legacy.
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

    private func loadDisplayPreferences() async {
        do {
            let prefs = try await store.api.workspacePrefs()
            if let entry = J.dict(prefs["app.settings.display"]),
               let value = J.dict(entry["value"]) {
                displayDensity = J.str(value, "density") == "compact" ? "compact" : "comfortable"
                reduceMotion = (value["reduceMotion"] as? Bool) ?? false
                notesLayout = J.str(value, "notesLayout") == "subject" ? "table" : "list"
                notesSort = J.str(value, "notesSort") == "addedAt" ? "addedAt" : "noteDate"
                let grouping = J.str(value, "homeworkGrouping")
                homeworkGrouping = ["subject", "type"].contains(grouping) ? grouping : "day"
            }
        } catch {
            self.error = "Préférences partagées indisponibles : \(error.localizedDescription)"
            return
        }
        displayPreferencesLoaded = true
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

    private func load() async {
        guard let s = try? await store.api.customization(), !s.isEmpty else { return }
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
        fontSize = Double(sval(s, ["font_size", "background_font_size"], fallback: "16")) ?? 16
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

    /// Restaure les défauts dans le brouillon — rien n'est persisté tant
    /// que « Enregistrer » n'est pas tapé (comme le site).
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
        NSColor(color).usingColorSpace(.sRGB)?.getRed(&r, green: &g, blue: &b, alpha: &a)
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
