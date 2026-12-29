import SwiftUI

/// Theme mirrored from the web dashboard customization
/// (GET /api/settings/customization → customization fields).
/// Same gradient stops as the website: c1 0% → c3 50% → c2 100%.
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

    private var c1 = Color(red: 0.027, green: 0.035, blue: 0.075)   // #070913
    private var c2 = Color(red: 0.075, green: 0.129, blue: 0.243)   // #13213E
    private var c3 = Color(red: 0.090, green: 0.078, blue: 0.227)   // #17143A
    private var solidColor: Color?
    private var gradientStyle = "radial"
    private var gradientOrientation = "135deg"

    static let fallback = AppTheme()

    init() {}

    init(settings: [String: Any]) {
        if let c = Self.hex(Self.setting(settings, ["color1", "background_color_1"])) { c1 = c }
        if let c = Self.hex(Self.setting(settings, ["color2", "background_color_2"])) { c2 = c }
        if let c = Self.hex(Self.setting(settings, ["color3", "background_color_3"])) { c3 = c }
        if Self.setting(settings, ["background_type"]) == "solid",
           let c = Self.hex(Self.setting(settings, ["solid_color", "background_solid_color"])) {
            solidColor = c
        }
        let style = Self.setting(settings, ["gradient_style", "background_gradient_style"])
        if style == "radial" || style == "linear" { gradientStyle = style }
        let orient = Self.setting(settings, ["gradient_orientation", "background_gradient_orientation"])
        if !orient.isEmpty { gradientOrientation = orient }
        let family = Self.setting(settings, ["font_family", "background_font_family"])
        if !family.isEmpty { fontFamilyName = family }
        let weight = Self.setting(settings, ["font_weight", "background_font_weight"])
        if ["400", "500", "600", "700", "800"].contains(weight) { fontWeightName = weight }
        let rawSize = Self.setting(settings, ["font_size", "background_font_size"])
        let size = Double(rawSize) ?? 0
        if size >= 14 && size <= 28 { fontSize = CGFloat(size) }
    }

    private static func setting(_ settings: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            guard let raw = settings[key], !(raw is NSNull) else { continue }
            if let entry = raw as? [String: Any] {
                let value = J.str(entry, "value")
                if !value.isEmpty { return value }
            } else {
                let value = J.str(settings, key)
                if !value.isEmpty { return value }
            }
        }
        return ""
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

    /// Full-bleed background identical to the website's body background.
    @ViewBuilder
    func backgroundView() -> some View {
        if let solid = solidColor {
            solid.ignoresSafeArea()
        } else {
            let stops: [Color] = [c1, c3, c2]
            if gradientStyle == "radial" {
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
