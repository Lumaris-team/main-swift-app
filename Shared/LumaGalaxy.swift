#if os(iOS)
import ActivityKit
#endif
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

/// Position de base pré-calculée une fois : évite de recalculer les
/// transcendantes de la surface de Möbius à chaque frame (lag iOS).
private struct LumaGalaxyParticle {
    var x: Double
    var y: Double
    var z: Double
    var u: Double
    var v: Double
    var brightness: Double
}

/// État du drag manipulé hors du graphe de vues : les @State provoquaient une
/// invalidation (donc un redraw complet de ~23k points) à chaque événement
/// tactile — d'où le lag pendant le drag. La TimelineView lit la boîte à
/// 30 fps sans jamais invalider la vue.
final class LumaDragBox {
    var yaw = 0.0
    var pitch = 0.0
    var smoothedVoice = 0.0
    var dragging = false
    var anchorYaw = 0.0
    var anchorPitch = 0.0
    var hasAnchor = false

    // Réflexion : un axe tiré au hasard, gardé jusqu’à la réponse, et une
    // vitesse constante. Même logique que `galaxy.js` sur le site.
    var spinAxis = (0.0, 1.0, 0.0)
    var spinAngle = 0.0
    var spinSpeed = 0.0

    func advanceSpin(thinking: Bool, delta: Double) {
        let turn = 2 * Double.pi
        if thinking {
            if spinAngle == 0 {
                let z = Double.random(in: -1...1), angle = Double.random(in: 0..<turn), radius = sqrt(1 - z * z)
                spinAxis = (radius * cos(angle), radius * sin(angle), z)
                spinSpeed = 0
            }
            spinSpeed += (1.5 - spinSpeed) * min(1, delta * 1.8)
            spinAngle = (spinAngle + max(spinSpeed * delta, 1e-6)).truncatingRemainder(dividingBy: turn)
        } else if spinAngle > 0 {
            // Termine le tour sur le même axe, en ralentissant.
            spinAngle += min((turn - spinAngle) * 2.4, 2.6) * delta
            if turn - spinAngle < 0.004 { spinAngle = 0 }
        }
    }

    /// Matrice de rotation autour de l’axe (formule de Rodrigues), ligne par ligne.
    var spinMatrix: [Double] {
        let (x, y, z) = spinAxis
        let c: Double = cos(spinAngle), s: Double = sin(spinAngle), k: Double = 1 - c
        // Produits séparés : une seule grande expression ralentit le compilateur.
        let xy: Double = x * y * k, xz: Double = x * z * k, yz: Double = y * z * k
        let xs: Double = x * s, ys: Double = y * s, zs: Double = z * s
        let xx: Double = c + x * x * k, yy: Double = c + y * y * k, zz: Double = c + z * z * k
        return [xx, xy - zs, xz + ys, xy + zs, yy, yz - xs, xz - ys, yz + xs, zz]
    }
}

/// A point-cloud projection of an inverted, single-twist Möbius ribbon.
/// The same view is used in Luma and in its text-free Live Activity.
struct LumaGalaxy: View {
    var palette: LumaPalette = .aurora
    var phase: LumaActivityPhase = .listening
    var voiceLevel: Double = 0
    /// `false` pour les vignettes (sélecteur de palette) : une seule frame
    /// statique au lieu d'une TimelineView 30 fps par miniature.
    var animates: Bool = true
    @State private var motionTime = 0.0
    @State private var thinkingBlend = 0.0
    @State private var facingBlend = 0.0
    @State private var rotationAngle = 0.0
    @State private var dragBox = LumaDragBox()

    private var animationSpeed: Double {
        switch phase {
        case .listening: 0.32
        case .hearing: 0.32 + dragBox.smoothedVoice * 0.32
        case .thinking: 0.60
        case .speaking: 0.38
        }
    }

    private static func point(_ u: Double, _ v: Double) -> (Double, Double, Double) {
        let radius = 1 + v * cos(u / 2)
        return (radius * cos(u), radius * sin(u), -v * sin(u / 2))
    }

    private static func normalized(_ vector: (Double, Double, Double)) -> (Double, Double, Double) {
        let length = max(0.0001, sqrt(vector.0 * vector.0 + vector.1 * vector.1 + vector.2 * vector.2))
        return (vector.0 / length, vector.1 / length, vector.2 / length)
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
    private static func unitHash(_ a: Int, _ b: Int, _ salt: Int) -> Double {
        // Calcul en UInt64 : `Int` ne fait que 32 bits sur certaines Apple Watch.
        let ha: UInt64 = UInt64(truncatingIfNeeded: a) &* 0x9E37_79B1
        let hb: UInt64 = UInt64(truncatingIfNeeded: b) &* 0x85EB_CA77
        let hc: UInt64 = UInt64(truncatingIfNeeded: salt) &* 0xC2B2_AE3D
        var h: UInt64 = ha &+ hb &+ hc
        h ^= h >> 16; h &*= 0x7FEB_352D; h ^= h >> 15; h &*= 0x846C_A68B; h ^= h >> 16
        return Double(h & 0xFF_FFFF) / 16_777_216.0
    }

    /// Surface : même topologie que `galaxy.js` (27 bandes × 576 pas) avec le
    /// jitter volumique déjà appliqué — calculé une seule fois pour toutes
    /// les instances (app, widgets, Live Activity).
    private static let surfaceParticles: [LumaGalaxyParticle] = {
        var result: [LumaGalaxyParticle] = []
        result.reserveCapacity(27 * 576)
        for band in 0..<27 {
            let v = (Double(band) + 0.5) / 27.0 * 1.12 - 0.56
            for step in 0..<576 {
                let u = Double(step) / 576.0 * Double.pi * 2
                var base = point(u, v)
                let spread = 0.016 + unitHash(band, step, 0) * 0.038
                base.0 += (unitHash(band, step, 1) - 0.5) * spread * 2
                base.1 += (unitHash(band, step, 2) - 0.5) * spread * 2
                base.2 += (unitHash(band, step, 3) - 0.5) * spread * 2
                let noise = sin(Double(band + 1) * 127.1 + Double(step + 1) * 311.7) * 43758.5453
                let random = noise - floor(noise)
                result.append(LumaGalaxyParticle(x: base.0, y: base.1, z: base.2, u: u, v: v,
                                                  brightness: 0.46 + 0.54 * random))
            }
        }
        return result
    }()

    /// Bords : 2 rives × 480 pas × 8 anneaux, jitter inclus.
    private static let edgeParticles: [LumaGalaxyParticle] = {
        var result: [LumaGalaxyParticle] = []
        result.reserveCapacity(2 * 480 * 8)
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
                    let noiseInput = (side + 2) * 71.9 + Double(step + 1) * 19.19 + Double(around + 1) * 91.73
                    let noise = sin(noiseInput) * 43758.5453
                    let random = noise - floor(noise)
                    let radius = 0.044 + random * 0.034
                    let angle = Double(around) / 8 * Double.pi * 2
                    let ca = cos(angle + (random - 0.5) * 0.28), sa = sin(angle + (random - 0.5) * 0.28)
                    result.append(LumaGalaxyParticle(
                        x: center.0 + radius * (ca * widthDirection.0 + sa * normal.0),
                        y: center.1 + radius * (ca * widthDirection.1 + sa * normal.1),
                        z: center.2 + radius * (ca * widthDirection.2 + sa * normal.2),
                        u: u, v: v, brightness: 0.38 + random * 0.62))
                }
            }
        }
        return result
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animates)) { timeline in
            let speed = animationSpeed
            let activeVoice = dragBox.smoothedVoice
            Canvas { context, size in
                let canvasWidth = Double(size.width)
                let canvasHeight = Double(size.height)
                let t = motionTime
                let scale = min(canvasWidth / 3.72, canvasHeight / 2.48)
                let exploratory = 1 - facingBlend
                // Le léger balancement au repos s’efface pendant la réflexion.
                let sway = 1 - thinkingBlend
                let idleYaw = (sin(t * 0.21) * 0.045 + activeVoice * 0.025) * sway
                let yaw = (rotationAngle + idleYaw) * exploratory + dragBox.yaw
                let pitch = (sin(t * 0.17) * 0.032 + activeVoice * 0.018) * sway * exploratory + dragBox.pitch
                let roll = sin(t * 0.13) * 0.025 * sway * exploratory
                let m = dragBox.spinMatrix
                let m0 = m[0], m1 = m[1], m2 = m[2], m3 = m[3], m4 = m[4], m5 = m[5], m6 = m[6], m7 = m[7], m8 = m[8]
                let pulse = 1 + sin(t * 1.6) * 0.012 + activeVoice * 0.015
                let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch), cr = cos(roll), sr = sin(roll)
                let colors = palette.gradient
                // Source-over : jamais de bloom additif — le modèle ne doit pas
                // être « illuminé », les couleurs restent celles de la palette.
                context.blendMode = .normal

                // Les ~23k particules sont regroupées en un Path par
                // (couleur × palier d'alpha) : ~700 fills par frame au lieu de
                // 23k — c'est ça qui faisait laguer l'app.
                // Modèle petit (widgets, Live Activity, vignettes, mobile) :
                // plancher de point et alpha réduits — les particules restent
                // un nuage doux au lieu de pixels brillants isolés.
                let minDim = min(canvasWidth, canvasHeight)
                let minDot = min(1.3, max(0.4, minDim * 0.004))
                let alphaScale = min(1.0, max(0.6, 0.6 + minDim * 0.0006))
                var buckets: [Int: Path] = [:]
                buckets.reserveCapacity(768)
                let alphaLevels = 12

                func project(_ p: LumaGalaxyParticle) {
                    let base = rotate((p.x, p.y, p.z), yawCos: cy, yawSin: sy, pitchCos: cp, pitchSin: sp, rollCos: cr, rollSin: sr)
                    let spunX: Double = m0 * base.0 + m1 * base.1 + m2 * base.2
                    let spunY: Double = m3 * base.0 + m4 * base.1 + m5 * base.2
                    let spunZ: Double = m6 * base.0 + m7 * base.1 + m8 * base.2
                    let depth = 1.0 / (1.0 + spunZ * 0.16)
                    let px = canvasWidth / 2 + spunX * pulse * scale * depth
                    let py = canvasHeight / 2 + spunY * pulse * 0.70 * scale * depth
                    // Formule des bords appliquée à toute la galaxie — points
                    // aussi grands et doux que sur le web.
                    let dotRadius = max(minDot, (0.95 + p.brightness * 1.25 + activeVoice * 0.12) * (0.82 + depth * 0.2))
                    let alpha = min(0.98, (0.29 + p.brightness * 0.65) * (0.72 + max(0, spunZ) * 0.22) * alphaScale)
                    let colorIndex = gradientIndex(u: p.u, v: p.v, t: t)
                    let alphaBucket = min(alphaLevels - 1, max(0, Int((alpha * Double(alphaLevels)).rounded())))
                    let key = colorIndex * alphaLevels + alphaBucket
                    let rect = CGRect(x: CGFloat(px - dotRadius / 2), y: CGFloat(py - dotRadius / 2),
                                      width: CGFloat(dotRadius), height: CGFloat(dotRadius))
                    buckets[key, default: Path()].addRect(rect)
                }

                for particle in Self.surfaceParticles { project(particle) }
                for particle in Self.edgeParticles { project(particle) }

                for (key, path) in buckets {
                    let colorIndex = key / alphaLevels
                    let alphaBucket = key % alphaLevels
                    let shade = (Double(alphaBucket) + 0.5) / Double(alphaLevels)
                    context.fill(path, with: .color(colors[colorIndex].opacity(shade)))
                }
            }
            .accessibilityHidden(true)
            // Drag direct de la galaxie — inerte dans les widgets/Live Activity
            // (rendu statique) et désactivé en « réflexion », où la galaxie
            // tourne seule. Les offsets retombent à zéro à la relâche.
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard phase != .thinking else { return }
                        if !dragBox.hasAnchor {
                            dragBox.anchorYaw = dragBox.yaw
                            dragBox.anchorPitch = dragBox.pitch
                            dragBox.hasAnchor = true
                        }
                        dragBox.dragging = true
                        dragBox.yaw = dragBox.anchorYaw - Double(value.translation.width) * 0.0055
                        dragBox.pitch = min(1.15, max(-1.15, dragBox.anchorPitch + Double(value.translation.height) * 0.0055))
                    }
                    .onEnded { _ in
                        dragBox.dragging = false
                        dragBox.hasAnchor = false
                    }
            )
            .onChange(of: timeline.date) { previous, current in
                let delta = min(0.1, max(0, current.timeIntervalSince(previous)))
                motionTime += delta * speed
                let targetVoice = min(1, max(0, voiceLevel))
                let smoothing = 1 - exp(-delta * (targetVoice > dragBox.smoothedVoice ? 3.8 : 2.2))
                dragBox.smoothedVoice += (targetVoice - dragBox.smoothedVoice) * smoothing
                let target = phase == .thinking ? 1.0 : 0.0
                thinkingBlend += (target - thinkingBlend) * min(1, delta * 2.7)
                let faceTarget = phase == .speaking ? 1.0 : 0.0
                facingBlend += (faceTarget - facingBlend) * min(1, delta * 4.2)
                if phase == .speaking {
                    rotationAngle *= exp(-delta * 4.4)
                } else if !dragBox.dragging {
                    let turnRate = (0.10 + activeVoice * 0.09) * (1 - thinkingBlend)
                    rotationAngle = (rotationAngle + delta * turnRate).truncatingRemainder(dividingBy: 2 * .pi)
                }
                dragBox.advanceSpin(thinking: phase == .thinking, delta: delta)
                if !dragBox.dragging {
                    dragBox.yaw *= exp(-delta * 3.4)
                    dragBox.pitch *= exp(-delta * 3.4)
                }
            }
        }
    }
}

#if os(iOS)
struct LumaActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var phase: LumaActivityPhase }
    var palette: String
    var startedAt: Date
}
#endif

