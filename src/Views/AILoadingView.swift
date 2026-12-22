import Combine
import SwiftUI

// MARK: - Écran de chargement IA
//
// Overlay plein écran affiché pendant les générations longues (quiz,
// exercices, synthèse, cours…) — remplace le simple spinner de bouton.
// L'animation est purement locale (TimelineView + boucles repeatForever),
// aucun asset requis.

struct AILoadingOrb: View {
    var size: CGFloat = 96
    @State private var spin = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            // Halo qui pulse
            Circle()
                .fill(RadialGradient(
                    colors: [AppTheme.uiAccent.opacity(0.35), AppTheme.uiAccentStrong.opacity(0.08), .clear],
                    center: .center, startRadius: 0, endRadius: size))
                .frame(width: size * 2.1, height: size * 2.1)
                .scaleEffect(pulse ? 1.12 : 0.94)
                .opacity(pulse ? 0.9 : 0.6)

            // Anneau en rotation
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [AppTheme.uiAccent.opacity(0), AppTheme.uiAccent, AppTheme.uiAccentStrong, AppTheme.uiAccent.opacity(0)],
                        center: .center),
                    lineWidth: 3)
                .frame(width: size * 0.86, height: size * 0.86)
                .rotationEffect(.degrees(spin ? 360 : 0))

            // Noyau
            Circle()
                .fill(RadialGradient(
                    colors: [AppTheme.uiAccent.opacity(0.9), AppTheme.uiAccentStrong.opacity(0.55)],
                    center: .center, startRadius: 0, endRadius: size * 0.4))
                .frame(width: size * 0.6, height: size * 0.6)
                .overlay {
                    Image(systemName: "sparkles")
                        .font(.system(size: size * 0.26, weight: .semibold))
                        .foregroundStyle(.white)
                }
        }
        .frame(width: size * 2.1, height: size * 2.1)
        .onAppear {
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// Texte de statut avec points de suspension animés (« Génération… »).
struct AILoadingStatusText: View {
    let text: String
    @State private var dots = 0
    private let timer = Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()

    var body: some View {
        Text(text + String(repeating: ".", count: dots))
            .font(.callout.weight(.medium))
            .foregroundStyle(AppTheme.uiMuted)
            .multilineTextAlignment(.center)
            .onReceive(timer) { _ in dots = (dots + 1) % 4 }
    }
}

/// Overlay plein écran : fond translucide flouté + orbe IA + statut.
/// `progress` (0…1) affiche en plus une barre déterminée (synthèse fractionnée).
struct AILoadingOverlay: View {
    let title: String
    var status: String? = nil
    var progress: Double? = nil
    var detail: String? = nil

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .background(AppTheme.fallback.backgroundView().opacity(0.55).ignoresSafeArea())

            VStack(spacing: 22) {
                AILoadingOrb()

                VStack(spacing: 6) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.uiText)
                    if let status, !status.isEmpty {
                        AILoadingStatusText(text: status)
                    }
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(AppTheme.uiMuted)
                            .multilineTextAlignment(.center)
                    }
                }

                if let progress {
                    VStack(spacing: 6) {
                        ProgressView(value: min(max(progress, 0), 1))
                            .tint(AppTheme.uiAccent)
                            .frame(maxWidth: 260)
                        Text("\(Int(min(max(progress, 0), 1) * 100)) %")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.uiMuted)
                    }
                }
            }
            .padding(32)
        }
        .transition(.opacity)
    }
}

/// Modificateur : `.aiLoading(busy, title: "…", status: "…", progress: 0.4)`.
struct AILoadingModifier: ViewModifier {
    let active: Bool
    let title: String
    var status: String? = nil
    var progress: Double? = nil
    var detail: String? = nil

    func body(content: Content) -> some View {
        content
            .overlay {
                if active {
                    AILoadingOverlay(title: title, status: status, progress: progress, detail: detail)
                        .transition(.opacity.animation(.easeInOut(duration: 0.25)))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: active)
    }
}

extension View {
    func aiLoading(_ active: Bool, title: String, status: String? = nil,
                   progress: Double? = nil, detail: String? = nil) -> some View {
        modifier(AILoadingModifier(active: active, title: title, status: status,
                                   progress: progress, detail: detail))
    }
}
