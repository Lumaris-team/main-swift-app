import SwiftUI

// MARK: - Réglages — mirrors account-pages/settings (customization)

private enum MacSettingsCategory: Hashable {
    case background
    case typography

    var title: String {
        switch self {
        case .background: return "Arrière-plan"
        case .typography: return "Typographie"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var selectedCategory: MacSettingsCategory = .background

    @State private var backgroundType = "gradient"
    @State private var gradientStyle = "linear"
    @State private var gradientOrientation = "135deg"
    @State private var color1 = Color(red: 0.043, green: 0.247, blue: 0.569)
    @State private var color2 = Color(red: 0.110, green: 0.549, blue: 1.0)
    @State private var color3 = Color(red: 0.545, green: 0.361, blue: 0.965)
    @State private var solidColor = Color(red: 0.031, green: 0.063, blue: 0.059)
    @State private var fontWeight = "500"
    @State private var fontSize: Double = 16

    @State private var saving = false
    @State private var savedFlash = false
    @State private var error: String?
    /// Défauts usine (default_dark du worker) pour « Réinitialiser ».
    @State private var defaults: [String: String] = [:]

    private let orientations = ["0deg", "45deg", "90deg", "135deg", "180deg", "225deg", "270deg", "315deg"]
    private let weights = [("400", "Normal"), ("500", "Moyen"), ("600", "Semibold"), ("700", "Gras"), ("800", "Très gras")]
    private let fontSizes: [Double] = [14, 15, 16, 17, 18, 20, 22, 24, 26, 28]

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
                                        .foregroundStyle(gradientOrientation == o ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }

                colorRow("Couleur 1 (accent)", $color1)
                colorRow("Couleur 3 (milieu)", $color3)
                colorRow("Couleur 2 (fin)", $color2)
            } else {
                colorRow("Couleur unie", $solidColor)
            }
        }
    }

    private var typographySection: some View {
        Section("Typographie") {
            Picker("Gras", selection: $fontWeight) {
                ForEach(weights, id: \.0) { w in Text(w.1).tag(w.0) }
            }
            Picker("Taille", selection: $fontSize) {
                ForEach(fontSizes, id: \.self) { s in Text("\(Int(s)) pt").tag(s) }
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedCategory) {
                Section("Apparence") {
                    Label("Arrière-plan", systemImage: "circle.lefthalf.filled")
                        .tag(MacSettingsCategory.background)
                    Label("Typographie", systemImage: "textformat")
                        .tag(MacSettingsCategory.typography)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 230)
        } detail: {
            Form {
                if selectedCategory == .background {
                    backgroundSection
                } else {
                    typographySection
                }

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

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
            }
            .scrollContentBackground(.hidden)
            .background { store.theme.backgroundView() }
            .navigationTitle(selectedCategory.title)
        }
        .frame(minWidth: 700, minHeight: 520)
        .task { await load() }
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
        gradientStyle = sval(s, ["gradient_style", "background_gradient_style"], fallback: "linear")
        gradientOrientation = sval(s, ["gradient_orientation", "background_gradient_orientation"], fallback: "135deg")
        if let c = AppTheme.hex(sval(s, ["color1", "background_color_1"], fallback: "")) { color1 = c }
        if let c = AppTheme.hex(sval(s, ["color2", "background_color_2"], fallback: "")) { color2 = c }
        if let c = AppTheme.hex(sval(s, ["color3", "background_color_3"], fallback: "")) { color3 = c }
        if let c = AppTheme.hex(sval(s, ["solid_color", "background_solid_color"], fallback: "")) { solidColor = c }
        fontWeight = sval(s, ["font_weight", "background_font_weight"], fallback: "500")
        fontSize = Double(sval(s, ["font_size", "background_font_size"], fallback: "16")) ?? 16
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

    /// Restaure les défauts dans le brouillon — rien n'est persisté tant
    /// que « Enregistrer » n'est pas tapé (comme le site).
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
            savedFlash = true
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            savedFlash = false
        } catch {
            self.error = error.localizedDescription
        }
        saving = false
    }
}
