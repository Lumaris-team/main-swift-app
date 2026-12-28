import SwiftUI
import UIKit

/// Message reçu par l'iPhone pendant une connexion ÉcoleDirecte.
/// Partagé entre les espaces Planning, Notes et Devoirs.
struct EDLoginErrorNotice: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("ÉcoleDirecte — connexion impossible", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
            Text(message)
                .font(.footnote)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(AppTheme.uiDanger)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.uiDanger.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.uiDanger.opacity(0.22), lineWidth: 1)
        }
    }
}

/// Capsule filter bar — pill selector styled after the web accent.
struct PillPicker: View {
    let options: [String]
    @Binding var selection: Int
    var accent: Color = AppTheme.uiAccent

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = i }
                } label: {
                    Text(options[i])
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        // Site .ws-seg: selected = accent-soft bg + accent text
                        .background(selection == i ? accent.opacity(0.14) : Color.white.opacity(0.14))
                        .foregroundStyle(selection == i ? accent : AppTheme.uiText)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .liquidGlass()
    }
}

/// Compact selector styled like the iOS 26 tab bar — floating Liquid Glass
/// capsule, icon + label per item, accent on the selection. Narrower than a
/// real tab bar since it only switches a local filter.
struct GlassPicker: View {
    let items: [(icon: String?, title: String)]
    @Binding var selection: Int
    var accent: Color = AppTheme.uiAccent

    var body: some View {
        HStack(spacing: 3) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = i }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = items[i].icon {
                            Image(systemName: icon)
                        }
                        Text(items[i].title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .minimumScaleFactor(0.6)
                    }
                    .id("\(i):\(items[i].icon ?? ""):\(items[i].title)")
                    .transition(.opacity)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .foregroundStyle(selection == i ? accent : .secondary)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .liquidGlass()
        .frame(maxWidth: .infinity)
    }
}

/// Barre d'actions de la toolbar — UNE SEULE capsule Liquid Glass qui
/// regroupe les boutons d'action (« + », trier, alarme…), strictement
/// identique sur Tâches / Matières / Planning : mêmes espacements,
/// mêmes tailles de bouton, icônes à la couleur accent du thème
/// (comme les onglets de la barre du bas).
struct NavActions<Content: View>: View {
    var accent: Color = AppTheme.uiAccent
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 6) {
            content()
        }
        // Pas de padding trailing : le bord droit de la capsule doit
        // tomber à 16 pt du bord écran — la marge système des bar buttons
        // iOS 26 — comme les barres de sélection en dessous.
        .padding(.top, 4)
        .padding(.bottom, 4)
        .padding(.leading, 4)
        // Pas de capsule ici : chaque NavActionLabel porte son propre
        // glass. Le fond partagé du ToolbarItem est masqué en amont par
        // NavActionsToolbarItem (sharedBackgroundVisibility, iOS 26).
    }
}

/// ToolbarItem d'actions NavActions — sur iOS 26, masque le fond glass
/// partagé du groupe pour que chaque bouton garde sa propre capsule
/// (NavActionLabel.liquidGlass) au lieu d'un glass global + glass
/// imbriqués. En dessous d'iOS 26, le matériau de liquidGlass() suffit.
struct NavActionsToolbarItem<Content: View>: ToolbarContent {
    var accent: Color = AppTheme.uiAccent
    @ViewBuilder var content: () -> Content

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarTrailing) {
                NavActions(accent: accent) { content() }
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                NavActions(accent: accent) { content() }
            }
        }
    }
}

/// Bouton retour à gauche — même capsule glass que les actions en haut
/// à droite (NavActionLabel), pour les vues poussées en navigation.
struct NavBackToolbarItem: ToolbarContent {
    var accent: Color = AppTheme.uiAccent
    let action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: action) {
                    NavActionLabel(icon: "chevron.left", accent: accent)
                }
                .buttonStyle(.plain)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: action) {
                    NavActionLabel(icon: "chevron.left", accent: accent)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Libellé d'action dans NavActions — icône accent sur cadre fixe,
/// pour les Button comme pour les Menu de la barre d'actions.
struct NavActionLabel: View {
    let icon: String
    var accent: Color = AppTheme.uiAccent
    var font: Font = .callout.weight(.semibold)

    var body: some View {
        Image(systemName: icon)
            .font(font)
            .frame(width: 44, height: 44)
            .foregroundStyle(accent)
            .liquidGlass()
    }
}

/// Champ de recherche compact pour la barre de navigation — toujours
/// placé à droite du bouton "+" (ToolbarItemGroup .topBarTrailing),
/// comme la recherche à côté des onglets sur le web.
struct NavSearchField: View {
    @Binding var text: String
    var prompt: String = "Rechercher"

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: 120)
        .toolbarItemGlass()
    }
}

/// Pastille d'en-tête de section — même style partout (Tâches, Planning…) :
/// capsule matériau, point couleur optionnel, titre et compteur accent.
struct SectionChip: View {
    let title: String
    var color: String = ""
    var count = 0
    var accent: Color = AppTheme.uiAccent

    var body: some View {
        HStack(spacing: 6) {
            if !color.isEmpty, let c = AppTheme.hex(color) {
                Circle().fill(c).frame(width: 8, height: 8)
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
            if count > 0 {
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(accent.opacity(0.22))
                    .foregroundStyle(accent)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }
}

extension View {
    /// Assouplit le flou de bord de scroll automatique (iOS 26) : la fondu
    /// s'étend plus bas et reste un flou pur, sans teinte marquée.
    /// Sans effet sous iOS 26 — le comportement système reste.
    @ViewBuilder
    func softTopScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// iOS 26 : `safeAreaBar` prolonge le flou de bord de scroll sous TOUTE
    /// la hauteur de la barre — `safeAreaInset` ne le fait pas, ce qui
    /// laissait les grandes en-têtes (fiche matière) sans flou en bas.
    /// Repli sur `safeAreaInset` sous iOS 26.
    @ViewBuilder
    func topScrollEdgeBar<Content: View>(spacing: CGFloat = 0,
                                        @ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .top, spacing: spacing, content: content)
        } else {
            safeAreaInset(edge: .top, spacing: spacing, content: content)
        }
    }
}

extension View {
    func frostedSheet() -> some View {
        presentationBackground(.thickMaterial)
    }

    @ViewBuilder
    func frostedScrollSurface() -> some View {
        #if os(macOS)
        scrollContentBackground(.hidden)
            .background(.thickMaterial)
            .scrollDisabled(false)
            .scrollIndicators(.visible)
        #else
        scrollContentBackground(.hidden)
            .background(.thickMaterial)
            .scrollDisabled(false)
            .scrollIndicators(.automatic)
        #endif
    }

    /// Neutral Liquid Glass card with a strong frosted-material fallback.
    func themeCard(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background {
                if #available(iOS 26.0, *) {
                    Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.thickMaterial)
                }
            }
    }

    /// iOS 26 Liquid Glass capsule; falls back to material below iOS 26.
    @ViewBuilder
    func liquidGlass() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }

    /// Capsule matériau UNIQUEMENT sous iOS 26 — dans un ToolbarItem, iOS 26
    /// rend déjà le contenu en Liquid Glass système : ajouter glassEffect
    /// produirait un double glass. En dessous, capsule matériau maison.
    @ViewBuilder
    func toolbarItemGlass() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }

    /// Rond Liquid Glass pour les boutons d'action de la barre d'outils
    /// (« + », alarme…) — fallback matériau sous iOS 26.
    @ViewBuilder
    func glassCircleButton() -> some View {
        background {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: Circle())
            } else {
                Circle().fill(.thinMaterial)
            }
        }
    }
}

/// En-tête de section de liste — pastille glass (matière du site) :
/// point couleur optionnel, titre, badge compteur teinté accent.
/// Utilisé pour les groupes de Tâches et de Planning.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal: proposal, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(proposal: proposal, subviews: subviews) {
            var x = bounds.minX
            for idx in row.indices {
                let size = subviews[idx].sizeThatFits(.unspecified)
                subviews[idx].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> [(indices: [Int], height: CGFloat)] {
        let maxWidth = proposal.width ?? .infinity
        var rows: [(indices: [Int], height: CGFloat)] = []
        var current: [Int] = []
        var currentWidth: CGFloat = 0
        var currentHeight: CGFloat = 0
        for (i, sub) in subviews.enumerated() {
            let size = sub.sizeThatFits(.unspecified)
            let needed = current.isEmpty ? size.width : currentWidth + spacing + size.width
            if !current.isEmpty && needed > maxWidth {
                rows.append((current, currentHeight))
                current = [i]
                currentWidth = size.width
                currentHeight = size.height
            } else {
                current.append(i)
                currentWidth = needed
                currentHeight = max(currentHeight, size.height)
            }
        }
        if !current.isEmpty { rows.append((current, currentHeight)) }
        return rows
    }
}

/// Réactive le geste de retour interactif (glisser depuis le bord gauche)
/// sur les écrans poussés dont le bouton retour est masqué — le
/// recognizer UIKit reste sinon désactivé avec navigationBarBackButtonHidden.
/// Le delegate n'autorise le geste que s'il y a une vue à dépiler.
struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopGestureHost { PopGestureHost() }

    func updateUIViewController(_ vc: PopGestureHost, context: Context) {
        vc.installIfNeeded()
    }
}

final class PopGestureHost: UIViewController, UIGestureRecognizerDelegate {
    private weak var nav: UINavigationController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        installIfNeeded()
    }

    func installIfNeeded() {
        guard let n = navigationController, n !== nav else { return }
        nav = n
        n.interactivePopGestureRecognizer?.isEnabled = true
        n.interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (nav?.viewControllers.count ?? 0) > 1
    }
}
