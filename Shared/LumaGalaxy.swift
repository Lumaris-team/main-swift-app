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
    var rgbComponents: [(Double, Double, Double)] {
        switch self {
        case .aurora: return [(0.30, 0.79, 1), (0.64, 0.42, 1), (0.38, 1, 0.83)]
        case .ocean: return [(0.10, 0.48, 1), (0.20, 0.92, 0.94), (0.36, 0.65, 1)]
        case .rose: return [(1, 0.30, 0.60), (1, 0.61, 0.75), (0.68, 0.37, 1)]
        case .solar: return [(1, 0.43, 0.18), (1, 0.80, 0.29), (0.97, 0.36, 0.58)]
        case .nebula: return [(0.46, 0.28, 1), (0.94, 0.39, 0.92), (0.37, 0.74, 1)]
        }
    }
    var colors: [Color] {
        rgbComponents.map { Color(red: $0.0, green: $0.1, blue: $0.2) }
    }
    /// Dégradé lisse 64 tons comme `makeColors()` côté web — fini les bandes
    /// de couleur dures qui donnaient un rendu « pas à jour » sur iPhone.
    var gradient: [Color] {
        let c = rgbComponents
        return (0..<64).map { i in
            let t = Double(i) / 63.0 * 2
            let (a, b, u) = t < 1 ? (c[0], c[1], t) : (c[1], c[2], t - 1)
            return Color(red: a.0 + (b.0 - a.0) * u, green: a.1 + (b.1 - a.1) * u, blue: a.2 + (b.2 - a.2) * u)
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
    @State private var dragYaw = 0.0
    @State private var dragPitch = 0.0
    @State private var dragging = false
    @State private var dragAnchorYaw = 0.0
    @State private var dragAnchorPitch = 0.0
    @State private var hasDragAnchor = false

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

    /// Index dans le dégradé 64 tons — même formule que `colorIndex` du web.
    private func gradientIndex(u: Double, v: Double, t: Double) -> Int {
        let m = u / (2 * .pi) + (v + 0.56) * 0.14 + t * 0.025
        let wrapped = m - floor(m)
        return min(63, max(0, Int((wrapped * 63).rounded())))
    }

    /// Hash entier déterministe [0,1) — assez de jitter par particule et par
    /// frame sans le coût de transcendantes supplémentaires.
    private func unitHash(_ a: Int, _ b: Int, _ salt: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: a &* 0x9E37_79B1)
            &+ UInt64(truncatingIfNeeded: b &* 0x85EB_CA77)
            &+ UInt64(truncatingIfNeeded: salt &* 0xC2B2_AE3D)
        h ^= h >> 16; h &*= 0x7FEB_352D; h ^= h >> 15; h &*= 0x846C_A68B; h ^= h >> 16
        return Double(h & 0xFF_FFFF) / 16_777_216.0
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
                let yaw = (rotationAngle + sin(t * 0.21) * 0.045 + smoothNoise(t * 0.78, seed: 4.1) * 0.48 * thinkingBlend + activeVoice * 0.12) * exploratory + dragYaw
                let pitch = (sin(t * 0.17) * 0.032 + smoothNoise(t * 1.07, seed: 8.7) * 0.28 * thinkingBlend + activeVoice * 0.10) * exploratory + dragPitch
                let roll = (sin(t * 0.13) * 0.025 + smoothNoise(t * 0.56, seed: 13.2) * 0.22 * thinkingBlend) * exploratory
                let driftX = smoothNoise(t * 1.18, seed: 19.4) * 0.028 * thinkingBlend * exploratory
                let driftY = smoothNoise(t * 0.91, seed: 23.8) * 0.020 * thinkingBlend * exploratory
                let pulse = 1 + sin(t * 1.6) * 0.012 + activeVoice * 0.07
                let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch), cr = cos(roll), sr = sin(roll)
                let colors = palette.gradient
                context.blendMode = .plusLighter
                for band in 0..<27 {
                    let v = (Double(band) + 0.5) / 27.0 * 1.12 - 0.56
                    for step in 0..<576 {
                        let u = Double(step) / 576.0 * Double.pi * 2.0 + activeVoice * 0.018 * sin(t * 5 + Double(step))
                        // Même texture floue que les bords : dispersion dans un
                        // petit volume autour de la surface (plus de bandes saccadées).
                        var base = point(u, v)
                        let spread = 0.016 + unitHash(band, step, 0) * 0.038
                        base.0 += (unitHash(band, step, 1) - 0.5) * spread * 2
                        base.1 += (unitHash(band, step, 2) - 0.5) * spread * 2
                        base.2 += (unitHash(band, step, 3) - 0.5) * spread * 2
                        let rotated = rotate(base, yawCos: cy, yawSin: sy, pitchCos: cp, pitchSin: sp, rollCos: cr, rollSin: sr)
                        let rotatedX = rotated.0, rotatedY = rotated.1, rotatedZ = rotated.2
                        let depth = 1.0 / (1.0 + rotatedZ * 0.16)
                        let projectedX = canvasWidth / 2 + (driftX + rotatedX * pulse) * scale * depth
                        let projectedY = canvasHeight / 2 + (driftY + rotatedY * pulse * 0.70) * scale * depth
                        let projected = CGPoint(x: CGFloat(projectedX), y: CGFloat(projectedY))
                        let noise = sin(Double(band + 1) * 127.1 + Double(step + 1) * 311.7) * 43758.5453
                        let random = noise - floor(noise)
                        let brightness = 0.46 + 0.54 * random
                        // Formule des bords appliquée à toute la galaxie — points
                        // aussi grands et doux que sur le web.
                        let dotRadius = CGFloat(max(1.3, (0.95 + brightness * 1.25 + activeVoice * 0.8) * (0.82 + depth * 0.2)))
                        let alpha = min(0.98, (0.29 + brightness * 0.65) * (0.72 + max(0, rotatedZ) * 0.22))
                        // CGRect plutôt qu'ellipseIn : à ~23k particules, le coût
                        // par point devient le goulot — des points de ~1px sont
                        // visuellement identiques (comme fillRect côté web).
                        let dot = Path(CGRect(x: projected.x - dotRadius / 2, y: projected.y - dotRadius / 2,
                                              width: dotRadius, height: dotRadius))
                        context.fill(dot, with: .color(colors[gradientIndex(u: u, v: v, t: t)].opacity(alpha)))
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
                            let noise = sin(noiseInput) * 43758.5453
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
                            let brightness = 0.38 + random * 0.62
                            let dotRadius = CGFloat(max(1.3, (0.95 + brightness * 1.25 + activeVoice * 0.8) * (0.82 + depth * 0.2)))
                            let alpha = min(0.98, (0.29 + brightness * 0.65) * (0.72 + max(0, rotated.2) * 0.22))
                            let dot = Path(CGRect(x: projected.x - dotRadius / 2, y: projected.y - dotRadius / 2,
                                                  width: dotRadius, height: dotRadius))
                            context.fill(dot, with: .color(colors[gradientIndex(u: u, v: v, t: t)].opacity(alpha)))
                        }
                    }
                }
            }
            .accessibilityHidden(true)
            // Drag direct de la galaxie — inerte dans les widgets/Live Activity
            // (rendu statique) et désactivé en « réflexion » (phase .thinking,
            // mouvement aléatoire). Les offsets retombent à zéro à la relâche.
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard phase != .thinking else { return }
                        if !hasDragAnchor {
                            dragAnchorYaw = dragYaw
                            dragAnchorPitch = dragPitch
                            hasDragAnchor = true
                        }
                        dragging = true
                        dragYaw = dragAnchorYaw - Double(value.translation.width) * 0.0055
                        dragPitch = min(1.15, max(-1.15, dragAnchorPitch + Double(value.translation.height) * 0.0055))
                    }
                    .onEnded { _ in
                        dragging = false
                        hasDragAnchor = false
                    }
            )
            .onChange(of: timeline.date) { previous, current in
                let delta = min(0.1, max(0, current.timeIntervalSince(previous)))
                motionTime += delta * speed
                let target = phase == .thinking ? 1.0 : 0.0
                thinkingBlend += (target - thinkingBlend) * min(1, delta * 2.7)
                let faceTarget = phase == .speaking ? 1.0 : 0.0
                facingBlend += (faceTarget - facingBlend) * min(1, delta * 4.2)
                if phase == .speaking {
                    rotationAngle *= exp(-delta * 4.4)
                } else if !dragging {
                    let turnRate = phase == .thinking ? 0.62 : 0.10 + activeVoice * 0.44
                    rotationAngle = (rotationAngle + delta * turnRate * speed).truncatingRemainder(dividingBy: 2 * .pi)
                }
                if !dragging {
                    dragYaw *= exp(-delta * 3.4)
                    dragPitch *= exp(-delta * 3.4)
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

