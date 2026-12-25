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

    private func load() async {
        guard let s = try? await store.api.customization(), !s.isEmpty else { return }
        backgroundType = J.str(s, "background_type").isEmpty ? "gradient" : J.str(s, "background_type")
        gradientStyle = J.str(s, "background_gradient_style").isEmpty ? "linear" : J.str(s, "background_gradient_style")
        gradientOrientation = J.str(s, "background_gradient_orientation").isEmpty ? "135deg" : J.str(s, "background_gradient_orientation")
        if let c = AppTheme.hex(J.str(s, "background_color_1")) { color1 = c }
        if let c = AppTheme.hex(J.str(s, "background_color_2")) { color2 = c }
        if let c = AppTheme.hex(J.str(s, "background_color_3")) { color3 = c }
        if let c = AppTheme.hex(J.str(s, "background_solid_color")) { solidColor = c }
        fontWeight = J.str(s, "background_font_weight").isEmpty ? "500" : J.str(s, "background_font_weight")
        let raw = s["background_font_size"]
        let size = (raw as? Double) ?? (raw as? Int).map(Double.init) ?? (raw as? String).flatMap(Double.init) ?? 16
        fontSize = size
    }

    private func payload() -> [String: Any] {
        [
            "background_type": backgroundType,
            "background_gradient_style": gradientStyle,
            "background_gradient_orientation": gradientOrientation,
            "background_color_1": hex(color1),
            "background_color_2": hex(color2),
            "background_color_3": hex(color3),
            "background_solid_color": hex(solidColor),
            "background_font_weight": fontWeight,
            "background_font_size": fontSize,
        ]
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
