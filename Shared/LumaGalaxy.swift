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
    @State private var thinkingBlend = 0.0
    @State private var facingBlend = 0.0
    @State private var rotationAngle = 0.0

    private var animationSpeed: Double {
        switch phase {
        case .listening: 0.32
        case .hearing: 0.55 + min(1, max(0, voiceLevel)) * 1.65
        case .thinking: 1.30
        case .speaking: 0.38
        }
    }

    private func point(_ u: Double, _ v: Double) -> (Double, Double, Double) {
        let radius = 1 + v * cos(u / 2)
        return (radius * cos(u), radius * sin(u), -v * sin(u / 2))
    }

    private func normalized(_ vector: (Double, Double, Double)) -> (Double, Double, Double) {
        let length = max(0.0001, sqrt(vector.0 * vector.0 + vector.1 * vector.1 + vector.2 * vector.2))
        return (vector.0 / length, vector.1 / length, vector.2 / length)
    }

    private func smoothNoise(_ time: Double, seed: Double) -> Double {
        let segment = floor(time), blend = time - segment
        let eased = blend * blend * (3 - 2 * blend)
        func sample(_ index: Double) -> Double {
            let raw = sin((index + seed) * 127.1 + seed * 311.7) * 43_758.5453
            return (raw - floor(raw)) * 2 - 1
        }
        let first = sample(segment)
        return first + (sample(segment + 1) - first) * eased
    }

    private func rotate(_ point: (Double, Double, Double), yawCos cy: Double, yawSin sy: Double,
                        pitchCos cp: Double, pitchSin sp: Double, rollCos cr: Double, rollSin sr: Double) -> (Double, Double, Double) {
        let x = point.0 * cy + point.2 * sy
        let z = -point.0 * sy + point.2 * cy
        let y2 = point.1 * cp - z * sp
        let z2 = point.1 * sp + z * cp
        return (x * cr - y2 * sr, x * sr + y2 * cr, z2)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let speed = animationSpeed
            let activeVoice = min(1, max(0, voiceLevel))
            Canvas { context, size in
                let canvasWidth = Double(size.width)
                let canvasHeight = Double(size.height)
                let t = motionTime
                let scale = min(canvasWidth / 3.72, canvasHeight / 2.48)
                let exploratory = 1 - facingBlend
                let yaw = (rotationAngle + sin(t * 0.21) * 0.045 + smoothNoise(t * 0.78, seed: 4.1) * 0.48 * thinkingBlend + activeVoice * 0.12) * exploratory
                let pitch = (sin(t * 0.17) * 0.032 + smoothNoise(t * 1.07, seed: 8.7) * 0.28 * thinkingBlend + activeVoice * 0.10) * exploratory
                let roll = (sin(t * 0.13) * 0.025 + smoothNoise(t * 0.56, seed: 13.2) * 0.22 * thinkingBlend) * exploratory
                let driftX = smoothNoise(t * 1.18, seed: 19.4) * 0.028 * thinkingBlend * exploratory
                let driftY = smoothNoise(t * 0.91, seed: 23.8) * 0.020 * thinkingBlend * exploratory
                let pulse = 1 + sin(t * 1.6) * 0.012 + activeVoice * 0.07
                let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch), cr = cos(roll), sr = sin(roll)
                let colors = palette.colors
                context.blendMode = .plusLighter
                for band in 0..<27 {
                    let v = (Double(band) + 0.5) / 27.0 * 1.12 - 0.56
                    for step in 0..<576 {
                        let u = Double(step) / 576.0 * Double.pi * 2.0 + activeVoice * 0.018 * sin(t * 5 + Double(step))
                        let base = point(u, v)
                        let rotated = rotate(base, yawCos: cy, yawSin: sy, pitchCos: cp, pitchSin: sp, rollCos: cr, rollSin: sr)
                        let rotatedX = rotated.0, rotatedY = rotated.1, rotatedZ = rotated.2
                        let depth = 1.0 / (1.0 + rotatedZ * 0.16)
                        let projectedX = canvasWidth / 2 + (driftX + rotatedX * pulse) * scale * depth
                        let projectedY = canvasHeight / 2 + (driftY + rotatedY * pulse * 0.70) * scale * depth
                        let projected = CGPoint(x: CGFloat(projectedX), y: CGFloat(projectedY))
                        let speckle = abs(sin(Double(band + 1) * 127.1 + Double(step + 1) * 311.7) * 43758.5453)
                        let brightness = speckle - floor(speckle)
                        let dotRadius = CGFloat(max(0.65, (0.72 + brightness * 0.78 + activeVoice * 0.38) * depth))
                        let colorIndex = (step / 48 + band / 9 + Int(t * 0.08)) % colors.count
                        let alpha = min(0.97, 0.34 + brightness * 0.54 + max(0, rotatedZ) * 0.08)
                        // CGRect plutôt qu'ellipseIn : à ~23k particules, le coût
                        // par point devient le goulot — des points de ~1px sont
                        // visuellement identiques (comme fillRect côté web).
                        let dot = Path(CGRect(x: projected.x - dotRadius / 2, y: projected.y - dotRadius / 2,
                                              width: dotRadius, height: dotRadius))
                        context.fill(dot, with: .color(colors[colorIndex].opacity(alpha)))
                    }
                }

                // Soft rounded particle cylinders continue the ribbon's one
                // boundary without leaving a flat, sharply delimited edge.
                for side in [-1.0, 1.0] {
                    for step in 0..<480 {
                        let u = Double(step) / 480.0 * Double.pi * 2
                        let v = side * 0.56
                        let center = point(u, v)
                        let before = point(u - 0.012, v)
                        let after = point(u + 0.012, v)
                        let tangent = normalized((after.0 - before.0, after.1 - before.1, after.2 - before.2))
                        let widthDirection = normalized((cos(u / 2) * cos(u), cos(u / 2) * sin(u), -sin(u / 2)))
                        let normal = normalized((
                            tangent.1 * widthDirection.2 - tangent.2 * widthDirection.1,
                            tangent.2 * widthDirection.0 - tangent.0 * widthDirection.2,
                            tangent.0 * widthDirection.1 - tangent.1 * widthDirection.0
                        ))
                        for around in 0..<8 {
                            let angle = Double(around) / 8 * Double.pi * 2
                            let noiseInput = (side + 2) * 71.9 + Double(step + 1) * 19.19 + Double(around + 1) * 91.73
                            let noiseWave = sin(noiseInput)
                            let noise = abs(noiseWave * 43758.5453)
                            let random = noise - floor(noise)
                            let radius = 0.044 + random * 0.034
                            let ca = cos(angle + (random - 0.5) * 0.28), sa = sin(angle + (random - 0.5) * 0.28)
                            let edge = (center.0 + radius * (ca * widthDirection.0 + sa * normal.0),
                                        center.1 + radius * (ca * widthDirection.1 + sa * normal.1),
                                        center.2 + radius * (ca * widthDirection.2 + sa * normal.2))
                            let rotated = rotate(edge, yawCos: cy, yawSin: sy, pitchCos: cp, pitchSin: sp, rollCos: cr, rollSin: sr)
                            let depth = 1.0 / (1.0 + rotated.2 * 0.16)
                            let projectedX = canvasWidth / 2 + (driftX + rotated.0 * pulse) * scale * depth
                            let projectedY = canvasHeight / 2 + (driftY + rotated.1 * pulse * 0.70) * scale * depth
                            let projected = CGPoint(x: CGFloat(projectedX), y: CGFloat(projectedY))
                            let dotRadius = CGFloat((0.95 + random * 1.05 + activeVoice * 0.65) * depth)
                            let color = colors[(step / 40 + around / 3 + Int(t * 0.08)) % colors.count]
                            let dot = Path(CGRect(x: projected.x - dotRadius / 2, y: projected.y - dotRadius / 2,
                                                  width: dotRadius, height: dotRadius))
                            context.fill(dot, with: .color(color.opacity(0.38 + random * 0.52)))
                        }
                    }
                }
            }
            .accessibilityHidden(true)
            .onChange(of: timeline.date) { previous, current in
                let delta = min(0.1, max(0, current.timeIntervalSince(previous)))
                motionTime += delta * speed
                let target = phase == .thinking ? 1.0 : 0.0
                thinkingBlend += (target - thinkingBlend) * min(1, delta * 2.7)
                let faceTarget = phase == .speaking ? 1.0 : 0.0
                facingBlend += (faceTarget - facingBlend) * min(1, delta * 4.2)
                if phase == .speaking {
                    rotationAngle *= exp(-delta * 4.4)
                } else {
                    let turnRate = phase == .thinking ? 0.62 : 0.10 + activeVoice * 0.44
                    rotationAngle = (rotationAngle + delta * turnRate * speed).truncatingRemainder(dividingBy: 2 * .pi)
                }
            }
        }
    }
}

struct LumaActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var phase: LumaActivityPhase }
    var palette: String
    var startedAt: Date
}

