#if os(iOS)
import ActivityKit
import Foundation

/// Live Activity « prochain cours » — affichée sur l'écran verrouillé et le
/// Dynamic Island, démarrée par l'app (LiveActivityManager) quand un cours
/// entre dans sa fenêtre d'affichage : 20 min avant le début → 5 min après.
/// Partagée entre l'app et l'extension widgets via le groupe Shared/.
struct CourseActivityAttributes: ActivityAttributes {
    /// Clé d'identité du cours — évite les doublons d'activities.
    var courseKey: String = ""

    struct ContentState: Codable, Hashable {
        var subject: String
        var room: String
        var teacher: String
        /// Dates réelles du cours — le widget affiche un `Text(…, style:
        /// .timer)` qui décompte/se chronomètre tout seul sans update.
        var startDate: Date
        var endDate: Date
        /// true = le cours a démarré (fenêtre cours en cours), false = à venir.
        var ongoing: Bool
    }
}
#endif
