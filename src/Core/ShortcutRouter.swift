import Foundation
import Combine

/// File d'attente des actions rapides de l'icône d'accueil
/// (UIApplicationShortcutItem). AppDelegate y dépose la destination ;
/// RootView la consomme comme un deep-link widget.
final class ShortcutRouter: ObservableObject {
    static let shared = ShortcutRouter()
    @Published var pending: WidgetDestination?
    private init() {}
}
