import ActivityKit
import SwiftUI

enum LumaPalette: String, CaseIterable, Identifiable {
    case aurora, ocean, rose, solar, nebula
    var id: String { rawValue }
    var title: String {
        switch self {
        case .aurora: "Aurore"
        case .ocean: "Océan"
        case .rose: "Rose"
        case .solar: "Solaire"
        case .nebula: "Nébuleuse"
        }
    }
    var colors: [Color] {
        switch self {
        case .aurora: [Color(red: 0.30, green: 0.79, blue: 1), Color(red: 0.64, green: 0.42, blue: 1), Color(red: 0.38, green: 1, blue: 0.83)]
        case .ocean: [Color(red: 0.10, green: 0.48, blue: 1), Color(red: 0.20, green: 0.92, blue: 0.94), Color(red: 0.36, green: 0.65, blue: 1)]
        case .rose: [Color(red: 1, green: 0.30, blue: 0.60), Color(red: 1, green: 0.61, blue: 0.75), Color(red: 0.68, green: 0.37, blue: 1)]
        case .solar: [Color(red: 1, green: 0.43, blue: 0.18), Color(red: 1, green: 0.80, blue: 0.29), Color(red: 0.97, green: 0.36, blue: 0.58)]
        case .nebula: [Color(red: 0.46, green: 0.28, blue: 1), Color(red: 0.94, green: 0.39, blue: 0.92), Color(red: 0.37, green: 0.74, blue: 1)]
        }
    }
}

enum LumaActivityPhase: String, Codable, Hashable {
    case listening, thinking, speaking
}

/// A small, animated projection of a single-twist Möbius ribbon.
/// No text or user content is ever drawn into the Live Activity.
struct LumaGalaxy: View {
    var palette: LumaPalette = .aurora
    var phase: LumaActivityPhase = .listening
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate * (phase == .thinking ? 1.4 : 0.55)
                let width = min(size.width, size.height)
                let scale = width * 0.34
                let tilt = sin(t) * 0.20
                let colors = palette.colors
                for band in -9...9 {
                    let v = Double(band) / 18.0
                    var path = Path()
                    for step in 0...180 {
                        let u = Double(step) / 180.0 * Double.pi * 2.0 + t * 0.14
                        let radius = 1.0 + v * cos(u / 2.0)
                        let x = radius * cos(u)
                        let y = radius * sin(u)
                        let z = v * sin(u / 2.0)
                        let projectedX = x * cos(tilt) - z * sin(tilt)
                        let projectedZ = x * sin(tilt) + z * cos(tilt)
                        let depth = 1.0 / (1.0 + projectedZ * 0.12)
                        let point = CGPoint(x: size.width / 2 + projectedX * scale * depth,
                                            y: size.height / 2 + y * scale * depth * 0.72)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    let alpha = 0.23 + (Double(band + 9) / 18.0) * 0.65
                    context.stroke(path, with: .linearGradient(
                        Gradient(colors: colors.map { $0.opacity(alpha) }),
                        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: size.height)),
                        lineWidth: band == 0 ? max(1.7, width * 0.025) : max(0.65, width * 0.009))
                }
                let glow = CGRect(x: size.width * 0.43, y: size.height * 0.43,
                                  width: size.width * 0.14, height: size.height * 0.14)
                context.fill(Path(ellipseIn: glow), with: .radialGradient(
                    Gradient(colors: [colors[0].opacity(0.6), colors[1].opacity(0.03), .clear]),
                    center: CGPoint(x: size.width / 2, y: size.height / 2), startRadius: 0, endRadius: width * 0.44))
            }
            .accessibilityHidden(true)
        }
    }
}

struct LumaActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var phase: LumaActivityPhase }
    var palette: String
    var startedAt: Date
}

