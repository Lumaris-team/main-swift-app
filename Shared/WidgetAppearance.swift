import Foundation
import SwiftUI

/// Apparence des widgets synchronisée dans settings/customization et copiée
/// dans le snapshot App Group afin que les extensions restent hors réseau.
struct WidgetAppearance: Codable, Equatable {
    var backgroundStyle = "lumaris"
    var gradientStyle = "diffuse"
    var gradientOrientation = "135deg"
    var color1 = "#04070F"
    var color2 = "#0B2540"
    var color3 = "#1B4E8C"
    var solidColor = "#080912"
    var appBackgroundType = "gradient"
    var appGradientStyle = "diffuse"
    var appGradientOrientation = "135deg"
    var appColor1 = "#04070F"
    var appColor2 = "#0B2540"
    var appColor3 = "#1B4E8C"
    var appSolidColor = "#04070F"
    var fontFamily = "rounded"
    var fontWeight = "500"
    var fontScale = "regular"
    var fontColorMode = "automatic"
    var fontColor = "#F2F0EB"

    init() {}

    init(settings: [String: Any]) {
        backgroundStyle = Self.enumValue(Self.value(settings, "widget_background_style", fallback: "lumaris"),
                                         allowed: ["lumaris", "app", "gradient", "liquid_glass", "system", "basic", "solid"], fallback: "lumaris")
        gradientStyle = Self.enumValue(Self.value(settings, "widget_gradient_style", fallback: "diffuse"),
                                       allowed: ["linear", "radial", "diffuse"], fallback: "diffuse")
        gradientOrientation = Self.orientation(Self.value(settings, "widget_gradient_orientation", fallback: "135deg"))
        color1 = Self.hexValue(Self.value(settings, "widget_background_color1", fallback: "#04070F"), fallback: "#04070F")
        color2 = Self.hexValue(Self.value(settings, "widget_background_color2", fallback: "#0B2540"), fallback: "#0B2540")
        color3 = Self.hexValue(Self.value(settings, "widget_background_color3", fallback: "#1B4E8C"), fallback: "#1B4E8C")
        solidColor = Self.hexValue(Self.value(settings, "widget_solid_color", fallback: "#080912"), fallback: "#080912")

        appBackgroundType = Self.enumValue(Self.value(settings, "background_type", fallback: "gradient"), allowed: ["gradient", "solid"], fallback: "gradient")
        appGradientStyle = Self.enumValue(Self.value(settings, "gradient_style", fallback: "diffuse"), allowed: ["linear", "radial", "diffuse"], fallback: "diffuse")
        appGradientOrientation = Self.orientation(Self.value(settings, "gradient_orientation", fallback: "135deg"))
        appColor1 = Self.hexValue(Self.value(settings, "color1", fallback: "#04070F"), fallback: "#04070F")
        appColor2 = Self.hexValue(Self.value(settings, "color2", fallback: "#0B2540"), fallback: "#0B2540")
        appColor3 = Self.hexValue(Self.value(settings, "color3", fallback: "#1B4E8C"), fallback: "#1B4E8C")
        appSolidColor = Self.hexValue(Self.value(settings, "solid_color", fallback: "#04070F"), fallback: "#04070F")

        fontFamily = Self.enumValue(Self.value(settings, "widget_font_family", fallback: "rounded"),
                                    allowed: ["system", "rounded", "serif", "monospaced"], fallback: "rounded")
        fontWeight = Self.enumValue(Self.value(settings, "widget_font_weight", fallback: "500"),
                                    allowed: ["400", "500", "600", "700", "800"], fallback: "500")
        fontScale = Self.enumValue(Self.value(settings, "widget_font_scale", fallback: "regular"),
                                   allowed: ["small", "regular", "large"], fallback: "regular")
        fontColorMode = Self.enumValue(Self.value(settings, "widget_font_color_mode", fallback: "automatic"),
                                       allowed: ["automatic", "lumaris", "custom"], fallback: "automatic")
        fontColor = Self.hexValue(Self.value(settings, "widget_font_color", fallback: "#F2F0EB"), fallback: "#F2F0EB")
    }

    private static func value(_ settings: [String: Any], _ key: String, fallback: String) -> String {
        guard let raw = settings[key], !(raw is NSNull) else { return fallback }
        if let entry = raw as? [String: Any], let nested = entry["value"] { return string(nested) ?? fallback }
        return string(raw) ?? fallback
    }

    private static func string(_ value: Any) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func enumValue(_ value: String, allowed: [String], fallback: String) -> String {
        allowed.contains(value) ? value : fallback
    }

    private static func orientation(_ value: String) -> String {
        ["0deg", "45deg", "90deg", "135deg", "180deg", "225deg", "270deg", "315deg"].contains(value) ? value : "135deg"
    }

    private static func hexValue(_ value: String, fallback: String) -> String {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hex = normalized.hasPrefix("#") ? String(normalized.dropFirst()) : normalized
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else { return fallback }
        return "#" + hex
    }

    var fontDesign: Font.Design {
        switch fontFamily {
        case "serif": return .serif
        case "monospaced": return .monospaced
        case "rounded": return .rounded
        default: return .default
        }
    }

    var swiftFontWeight: Font.Weight {
        switch fontWeight {
        case "400": return .regular
        case "600": return .semibold
        case "700": return .bold
        case "800": return .heavy
        default: return .medium
        }
    }

    var colorScheme: ColorScheme {
        let brightness: Double
        switch backgroundStyle {
        case "app":
            brightness = appBackgroundType == "solid"
                ? Self.averageBrightness([appSolidColor])
                : Self.averageBrightness([appColor1, appColor2, appColor3])
        case "solid": brightness = Self.averageBrightness([solidColor])
        case "gradient": brightness = Self.averageBrightness([color1, color2, color3])
        default: return .dark
        }
        return brightness > 0.58 ? .light : .dark
    }

    var foregroundColor: Color? {
        switch fontColorMode {
        case "lumaris": return Color(red: 0.55, green: 0.92, blue: 1)
        case "custom": return Self.color(fontColor)
        default: return nil
        }
    }

    func adjustedDynamicType(from current: DynamicTypeSize) -> DynamicTypeSize {
        let sizes: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge,
                                        .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5]
        let index = sizes.firstIndex(of: current) ?? 3
        let shift = fontScale == "small" ? -1 : fontScale == "large" ? 1 : 0
        return sizes[min(sizes.count - 1, max(0, index + shift))]
    }

    static func color(_ hex: String) -> Color {
        let value = String(hex.drop(while: { $0 == "#" }))
        guard value.count == 6, let rgb = UInt64(value, radix: 16) else { return .white }
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    private static func isLight(_ hex: String) -> Bool { averageBrightness([hex]) > 0.58 }

    private static func averageBrightness(_ colors: [String]) -> Double {
        let values = colors.compactMap { hex -> Double? in
            let value = String(hex.drop(while: { $0 == "#" }))
            guard value.count == 6, let rgb = UInt64(value, radix: 16) else { return nil }
            let red = Double((rgb >> 16) & 255) / 255
            let green = Double((rgb >> 8) & 255) / 255
            let blue = Double(rgb & 255) / 255
            return 0.2126 * red + 0.7152 * green + 0.0722 * blue
        }
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }
}

/// One shared rendering surface used by iPhone widgets, Mac widgets and the
/// settings preview. App colors come from the same D1 customization record.
struct WidgetAppearanceSurface: View {
    let appearance: WidgetAppearance

    var body: some View {
        switch appearance.backgroundStyle {
        case "app": configured(type: appearance.appBackgroundType, gradient: appearance.appGradientStyle,
                               orientation: appearance.appGradientOrientation, colors: [appearance.appColor1, appearance.appColor2, appearance.appColor3],
                               solid: appearance.appSolidColor)
        case "gradient": configured(type: "gradient", gradient: appearance.gradientStyle,
                                     orientation: appearance.gradientOrientation, colors: [appearance.color1, appearance.color2, appearance.color3],
                                     solid: appearance.solidColor)
        case "solid": ColorAppearance(hex: appearance.solidColor)
        case "basic": Color(red: 0.035, green: 0.043, blue: 0.071)
        case "liquid_glass":
            // Le vrai Liquid Glass d'Apple : verre réfringent translucide,
            // pas un matériau simulé. La teinte sombre reste légère pour
            // garder le texte lisible ; le matériau ultra-fin dessous sert
            // de secours si le glass ne se rend pas dans l'extension.
            ZStack {
                Color(red: 0.035, green: 0.043, blue: 0.071).opacity(0.22)
                Rectangle().fill(.ultraThinMaterial)
                if #available(iOS 26.0, macOS 26.0, watchOS 26.0, *) {
                    Color.clear
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        case "system":
            // Les couleurs de base des widgets iPhone : matériau dépoli
            // classique + léger dégradé, sans effet glass.
            ZStack {
                Color(red: 0.035, green: 0.043, blue: 0.071).opacity(0.35)
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(colors: [.white.opacity(0.16), .clear, .cyan.opacity(0.07)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        default: lumarisBackground
        }
    }

    @ViewBuilder private func configured(type: String, gradient: String, orientation: String, colors: [String], solid: String) -> some View {
        if type == "solid" {
            ColorAppearance(hex: solid)
        } else if gradient == "diffuse" {
            let base = WidgetAppearance.color(colors[0])
            let color2 = WidgetAppearance.color(colors[1])
            let color3 = WidgetAppearance.color(colors[2])
            ZStack {
                base
                RadialGradient(colors: [color2.opacity(0.48), color2.opacity(0.14), .clear], center: .init(x: 0.12, y: 0.16), startRadius: 0, endRadius: 270)
                RadialGradient(colors: [color3.opacity(0.38), color3.opacity(0.10), .clear], center: .init(x: 0.86, y: 0.22), startRadius: 0, endRadius: 250)
                RadialGradient(colors: [color2.opacity(0.30), .clear], center: .init(x: 0.57, y: 0.94), startRadius: 0, endRadius: 270)
                RadialGradient(colors: [color3.opacity(0.20), .clear], center: .init(x: 0.06, y: 0.76), startRadius: 0, endRadius: 220)
            }
        } else if gradient == "radial" {
            RadialGradient(colors: [colors[0], colors[1], colors[2]].map(WidgetAppearance.color),
                           center: .center, startRadius: 0, endRadius: 470)
        } else {
            LinearGradient(colors: [colors[0], colors[1], colors[2]].map(WidgetAppearance.color),
                           startPoint: Self.gradientPoint(orientation, start: true),
                           endPoint: Self.gradientPoint(orientation, start: false))
        }
    }

    private var lumarisBackground: some View {
        configured(type: "gradient", gradient: "diffuse", orientation: "135deg",
                   colors: ["#04070F", "#0B2540", "#1B4E8C"], solid: "#04070F")
    }

    private static func gradientPoint(_ value: String, start: Bool) -> UnitPoint {
        let deg = Double(value.replacingOccurrences(of: "deg", with: "")) ?? 135
        let radians = deg * .pi / 180
        let dx = sin(radians), dy = -cos(radians)
        let scale = (abs(dx) + abs(dy)) / 2 * (start ? -1 : 1)
        return UnitPoint(x: 0.5 + dx * scale, y: 0.5 + dy * scale)
    }
}

private struct ColorAppearance: View {
    let hex: String
    var body: some View { WidgetAppearance.color(hex) }
}

struct WidgetTypographyModifier: ViewModifier {
    let appearance: WidgetAppearance
    @Environment(\.dynamicTypeSize) private var currentDynamicTypeSize

    func body(content: Content) -> some View {
        let styled = content
            .fontDesign(appearance.fontDesign)
            .fontWeight(appearance.swiftFontWeight)
            .dynamicTypeSize(appearance.adjustedDynamicType(from: currentDynamicTypeSize))
            .environment(\.colorScheme, appearance.colorScheme)
        if let foreground = appearance.foregroundColor {
            styled.foregroundStyle(foreground)
        } else {
            styled
        }
    }
}

extension View {
    func widgetTypography(_ appearance: WidgetAppearance) -> some View {
        modifier(WidgetTypographyModifier(appearance: appearance))
    }
}

struct WidgetAppearancePreview: View {
    let appearance: WidgetAppearance

    var body: some View {
        ZStack {
            WidgetAppearanceSurface(appearance: appearance)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").foregroundStyle(WidgetAppearance.color("#8CEcff"))
                    Text("PROCHAIN COURS").font(.caption2.weight(.bold))
                    Spacer(minLength: 0)
                    Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.green)
                }
                Spacer(minLength: 3)
                Text("Mathématiques").font(.headline)
                Text("10 h 15 · Salle B12").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity).frame(height: 116)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
        .widgetTypography(appearance)
    }
}

/// Five app-level appearance shortcuts. They are interface data only; the
/// settings API receives the resulting colors and typography values.
struct AppAppearancePreset: Identifiable {
    let id: String
    let name: String
    let description: String
    let backgroundType: String
    let gradientStyle: String
    let gradientOrientation: String
    let color1: String
    let color2: String
    let color3: String
    let solidColor: String
    let fontFamily: String
    let fontWeight: String
    let fontSize: Double

    var settings: [String: Any] {
        ["background_type": backgroundType, "gradient_style": gradientStyle, "gradient_orientation": gradientOrientation,
         "color1": color1, "color2": color2, "color3": color3, "solid_color": solidColor,
         "font_family": fontFamily, "font_weight": fontWeight, "font_size": fontSize]
    }

    var previewColors: [Color] { [color1, color2, color3].map(WidgetAppearance.color) }

    static let all: [AppAppearancePreset] = [
        .init(id: "lumaris", name: "Lumaris", description: "Bleu nuit et cyan signature", backgroundType: "gradient", gradientStyle: "diffuse", gradientOrientation: "135deg", color1: "#04070F", color2: "#0B2540", color3: "#1B4E8C", solidColor: "#050912", fontFamily: "Inter, ui-sans-serif, system-ui, sans-serif", fontWeight: "500", fontSize: 16),
        .init(id: "nuit-polaire", name: "Nuit polaire", description: "Bleu profond et lumière froide", backgroundType: "gradient", gradientStyle: "radial", gradientOrientation: "135deg", color1: "#070B18", color2: "#171D3C", color3: "#263C70", solidColor: "#080D1C", fontFamily: "Inter, ui-sans-serif, system-ui, sans-serif", fontWeight: "500", fontSize: 16),
        .init(id: "lagon", name: "Lagon", description: "Dégradé minéral aux reflets marins", backgroundType: "gradient", gradientStyle: "linear", gradientOrientation: "135deg", color1: "#071313", color2: "#0D2C32", color3: "#14505A", solidColor: "#081B1E", fontFamily: "'IBM Plex Sans', ui-sans-serif, system-ui, sans-serif", fontWeight: "600", fontSize: 16),
        .init(id: "velours", name: "Velours", description: "Prune feutré, esprit éditorial", backgroundType: "gradient", gradientStyle: "radial", gradientOrientation: "225deg", color1: "#120D18", color2: "#29182E", color3: "#4A2B48", solidColor: "#160F19", fontFamily: "'Lora', Georgia, serif", fontWeight: "500", fontSize: 17),
        .init(id: "sable", name: "Sable", description: "Fond uni chaud et doux", backgroundType: "solid", gradientStyle: "linear", gradientOrientation: "180deg", color1: "#17100D", color2: "#302319", color3: "#533A28", solidColor: "#17100D", fontFamily: "'Poppins', ui-sans-serif, system-ui, sans-serif", fontWeight: "600", fontSize: 16),
        .init(id: "atelier", name: "Atelier", description: "Graphite précis et compact", backgroundType: "gradient", gradientStyle: "linear", gradientOrientation: "315deg", color1: "#0B0E12", color2: "#1B242D", color3: "#303D4A", solidColor: "#101418", fontFamily: "'JetBrains Mono', ui-monospace, monospace", fontWeight: "400", fontSize: 15.5),
    ]
}
