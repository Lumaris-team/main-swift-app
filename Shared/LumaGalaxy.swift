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
    case listening, hearing, thinking, speaking
}

/// A point-cloud projection of an inverted, single-twist Möbius ribbon.
/// The same view is used in Luma and in its text-free Live Activity.
struct LumaGalaxy: View {
    var palette: LumaPalette = .aurora
    var phase: LumaActivityPhase = .listening
    var voiceLevel: Double = 0
    @State private var motionTime = 0.0

    private var animationSpeed: Double {
        switch phase {
        case .listening: 0.24
        case .hearing: 0.55 + min(1, max(0, voiceLevel)) * 1.65
        case .thinking: 1.25
        case .speaking: 0.82
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let speed = animationSpeed
            Canvas { context, size in
                let canvasWidth = Double(size.width)
                let canvasHeight = Double(size.height)
                let t = motionTime
                let scale = min(canvasWidth / 3.12, canvasHeight / 2.12)
                let yaw = sin(t * 0.37) * 0.26 + min(1, max(0, voiceLevel)) * 0.18
                let pitch = cos(t * 0.29) * 0.13
                let pulse = 1 + sin(t * 1.8) * 0.012 + min(1, max(0, voiceLevel)) * 0.10
                let colors = palette.colors
                context.blendMode = .plusLighter
                for band in 0..<25 {
                    let v = (Double(band) + 0.5) / 25.0 * 1.12 - 0.56
                    for step in 0..<144 {
                        let u = Double(step) / 144.0 * Double.pi * 2.0 + t * 0.12
                        let ribbonRadius = 1.0 + v * cos(u / 2.0)
                        let x = ribbonRadius * cos(u)
                        let y = ribbonRadius * sin(u)
                        let z = -v * sin(u / 2.0)
                        let rotatedX = x * cos(yaw) + z * sin(yaw)
                        let rotatedZ0 = -x * sin(yaw) + z * cos(yaw)
                        let rotatedY = y * cos(pitch) - rotatedZ0 * sin(pitch)
                        let rotatedZ = y * sin(pitch) + rotatedZ0 * cos(pitch)
                        let depth = 1.0 / (1.0 + rotatedZ * 0.16)
                        let point = CGPoint(x: CGFloat(canvasWidth / 2 + rotatedX * scale * pulse * depth),
                                            y: CGFloat(canvasHeight / 2 + rotatedY * scale * pulse * depth * 0.70))
                        let speckle = abs(sin(Double(band + 1) * 127.1 + Double(step + 1) * 311.7) * 43758.5453)
                        let brightness = speckle - floor(speckle)
                        let dotRadius = CGFloat(max(0.65, (0.72 + brightness * 0.78 + voiceLevel * 0.28) * depth))
                        let colorIndex = (step / 48 + band / 9 + Int(t * 0.08)) % colors.count
                        let alpha = min(0.97, 0.34 + brightness * 0.54 + max(0, rotatedZ) * 0.08)
                        let dot = Path(ellipseIn: CGRect(x: point.x - dotRadius / 2, y: point.y - dotRadius / 2,
                                                         width: dotRadius, height: dotRadius))
                        context.fill(dot, with: .color(colors[colorIndex].opacity(alpha)))
                    }
                }
            }
            .accessibilityHidden(true)
            .onChange(of: timeline.date) { previous, current in
                let delta = min(0.1, max(0, current.timeIntervalSince(previous)))
                motionTime += delta * speed
            }
        }
    }
}

struct LumaActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var phase: LumaActivityPhase }
    var palette: String
    var startedAt: Date
}

