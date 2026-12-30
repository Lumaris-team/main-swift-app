import SwiftUI

/// Theme mirrored from the web dashboard customization
/// (GET /api/settings/customization → background_* fields).
/// Same gradient stops as the website: c1 0% → c2 50% → c3 100%.
struct AppTheme {
    /// Site UI palette — workspace style.css :root (fixed values, like the web)
    static let uiAccent = Color(red: 0.549, green: 0.925, blue: 1.0)    // #8cecff
    static let uiAccentStrong = Color(red: 0.416, green: 0.659, blue: 1.0) // #6aa8ff
    static let uiText = Color(red: 0.949, green: 0.941, blue: 0.922)    // #f2f0eb
    static let uiMuted = Color(red: 0.604, green: 0.596, blue: 0.651)   // #9a98a6
    static let uiDanger = Color(red: 0.984, green: 0.443, blue: 0.522)  // #fb7185
    static let uiPanel = Color.white.opacity(0.04)
    static let uiLine = Color.white.opacity(0.09)

    /// Interactive accent — always the site cyan, never the background color1.
    var accent = AppTheme.uiAccent
    var accentStrong = AppTheme.uiAccentStrong
    var fontFamilyName = "Inter, ui-sans-serif, system-ui, sans-serif"
    var fontWeightName = "500"
    var fontSize: CGFloat = 16
    /// Vrai tant qu'aucun réglage customization n'a été appliqué (ni miroir
    /// disque ni réseau) — le fond affiché est alors le brand background de
    /// la page de login, pas le dégradé par défaut.
    private(set) var isDefault = true

    private var c1 = Color(red: 0.016, green: 0.027, blue: 0.059)   // #04070F
    private var c2 = Color(red: 0.043, green: 0.145, blue: 0.251)   // #0B2540
    private var c3 = Color(red: 0.106, green: 0.306, blue: 0.549)   // #1B4E8C
    private var solidColor: Color?
    private var gradientStyle = "diffuse"
    private var gradientOrientation = "135deg"

    static let fallback = AppTheme()

    init() {}

    /// Lit une valeur de préférence : nouvelle API {clé: {value, …}} ou
    /// ancien format {clé: "valeur"} / clés legacy background_*.
    private static func settingValue(_ settings: [String: Any], _ key: String) -> String {
        if let entry = settings[key] as? [String: Any] {
            return J.str(entry, "value")
        }
        return J.str(settings, key)
    }

    init(settings: [String: Any]) {
        // Nouvelles clés (table customization clé/valeur) puis legacy.
        if let c = Self.hex(Self.settingValue(settings, "color1").isEmpty ? J.str(settings, "background_color_1") : Self.settingValue(settings, "color1")) { c1 = c }
        if let c = Self.hex(Self.settingValue(settings, "color2").isEmpty ? J.str(settings, "background_color_2") : Self.settingValue(settings, "color2")) { c2 = c }
        if let c = Self.hex(Self.settingValue(settings, "color3").isEmpty ? J.str(settings, "background_color_3") : Self.settingValue(settings, "color3")) { c3 = c }
        let bgType = Self.settingValue(settings, "background_type")
        let solidRaw = Self.settingValue(settings, "solid_color").isEmpty
            ? J.str(settings, "background_solid_color") : Self.settingValue(settings, "solid_color")
        if bgType == "solid", let c = Self.hex(solidRaw) {
            solidColor = c
        }
        let style = Self.settingValue(settings, "gradient_style").isEmpty
            ? J.str(settings, "background_gradient_style") : Self.settingValue(settings, "gradient_style")
        if ["radial", "linear", "diffuse"].contains(style) { gradientStyle = style }
        let orient = Self.settingValue(settings, "gradient_orientation").isEmpty
            ? J.str(settings, "background_gradient_orientation") : Self.settingValue(settings, "gradient_orientation")
        if !orient.isEmpty { gradientOrientation = orient }
        fontFamilyName = Self.settingValue(settings, "font_family").isEmpty
            ? J.str(settings, "background_font_family") : Self.settingValue(settings, "font_family")
        fontWeightName = Self.settingValue(settings, "font_weight").isEmpty
            ? J.str(settings, "background_font_weight") : Self.settingValue(settings, "font_weight")
        let sizeStr = Self.settingValue(settings, "font_size").isEmpty
            ? J.str(settings, "background_font_size") : Self.settingValue(settings, "font_size")
        let size = Double(sizeStr) ?? 0
        if size >= 14 && size <= 28 { fontSize = CGFloat(size) }
        isDefault = false
    }

    static func hex(_ s: String) -> Color? {
        var h = s.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt64(h, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xff) / 255,
                     green: Double((v >> 8) & 0xff) / 255,
                     blue: Double(v & 0xff) / 255)
    }

    /// Base font mirroring the web font-weight/font-size settings.
    var font: Font {
        let w: Font.Weight
        switch fontWeightName {
        case "400": w = .regular
        case "600": w = .semibold
        case "700": w = .bold
        case "800": w = .heavy
        default: w = .medium
        }
        let family = fontFamilyName.lowercased()
        let design: Font.Design
        if family.contains("jetbrains mono") { design = .monospaced }
        else if family.contains("lora") { design = .serif }
        else if family.contains("poppins") { design = .rounded }
        else { design = .default }
        return .system(size: fontSize, weight: w, design: design)
    }

    /// Fond signature Lumaris — identique à la page de login globale :
    /// nuit profonde traversée de halos cyan/bleu dans les tons du logo.
    /// Utilisé comme fond par défaut tant que le fond d'écran de l'user
    /// n'a pas été récupéré (customization pas encore chargée).
    @ViewBuilder
    static func brandBackgroundView() -> some View {
        ZStack {
            Color(red: 0.016, green: 0.027, blue: 0.059)
            GeometryReader { geometry in
                let radius = max(geometry.size.width, geometry.size.height) * 0.72
                ZStack {
                    RadialGradient(colors: [Color(red: 0.043, green: 0.145, blue: 0.251).opacity(0.48), Color(red: 0.043, green: 0.145, blue: 0.251).opacity(0.14), .clear],
                                   center: .init(x: 0.12, y: 0.16), startRadius: 0, endRadius: radius * 0.72)
                    RadialGradient(colors: [Color(red: 0.106, green: 0.306, blue: 0.549).opacity(0.38), Color(red: 0.106, green: 0.306, blue: 0.549).opacity(0.10), .clear],
                                   center: .init(x: 0.86, y: 0.22), startRadius: 0, endRadius: radius * 0.66)
                    RadialGradient(colors: [Color(red: 0.043, green: 0.145, blue: 0.251).opacity(0.30), .clear],
                                   center: .init(x: 0.57, y: 0.94), startRadius: 0, endRadius: radius * 0.68)
                    RadialGradient(colors: [Color(red: 0.106, green: 0.306, blue: 0.549).opacity(0.20), .clear],
                                   center: .init(x: 0.06, y: 0.76), startRadius: 0, endRadius: radius * 0.54)
                }
            }

            // Voile subtil pour garder la lisibilité de la carte
            Color.black.opacity(0.18)
        }
        .ignoresSafeArea()
    }

    /// Full-bleed background identical to the website's body background.
    @ViewBuilder
    func backgroundView() -> some View {
        if isDefault {
            Self.brandBackgroundView()
        } else if let solid = solidColor {
            solid.ignoresSafeArea()
        } else {
            let stops: [Color] = [c1, c2, c3]
            if gradientStyle == "diffuse" {
                ZStack {
                    c1
                    GeometryReader { geometry in
                        let radius = max(geometry.size.width, geometry.size.height) * 0.72
                        ZStack {
                            RadialGradient(colors: [c2.opacity(0.48), c2.opacity(0.14), .clear], center: .init(x: 0.12, y: 0.16), startRadius: 0, endRadius: radius * 0.72)
                            RadialGradient(colors: [c3.opacity(0.38), c3.opacity(0.10), .clear], center: .init(x: 0.86, y: 0.22), startRadius: 0, endRadius: radius * 0.66)
                            RadialGradient(colors: [c2.opacity(0.30), .clear], center: .init(x: 0.57, y: 0.94), startRadius: 0, endRadius: radius * 0.68)
                            RadialGradient(colors: [c3.opacity(0.20), .clear], center: .init(x: 0.06, y: 0.76), startRadius: 0, endRadius: radius * 0.54)
                        }
                    }
                }
                .ignoresSafeArea()
            } else if gradientStyle == "radial" {
                RadialGradient(colors: stops, center: .center, startRadius: 0, endRadius: 460)
                    .ignoresSafeArea()
            } else {
                LinearGradient(colors: stops,
                               startPoint: Self.gradientPoint(gradientOrientation, start: true),
                               endPoint: Self.gradientPoint(gradientOrientation, start: false))
                    .ignoresSafeArea()
            }
        }
    }

    /// CSS angle (0deg = vers le haut, sens horaire) → UnitPoint.
    private static func gradientPoint(_ cssAngle: String, start: Bool) -> UnitPoint {
        var deg = 135.0
        if let d = Double(cssAngle.replacingOccurrences(of: "deg", with: "")) { deg = d }
        let rad = deg * .pi / 180
        // direction "to" in screen coords (y down)
        let dx = sin(rad), dy = -cos(rad)
        let k = (abs(dx) + abs(dy)) / 2 // half-length so corners are covered
        let sign: CGFloat = start ? -1 : 1
        return UnitPoint(x: 0.5 + sign * dx * k, y: 0.5 + sign * dy * k)
    }
}
