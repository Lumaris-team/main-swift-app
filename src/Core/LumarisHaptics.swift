import UIKit

/// Short, optional haptic cues for meaningful learning events.
/// Preferences are local to this iPhone and are managed in Settings.
enum LumarisHaptics {
    static let enabledKey = "lumaris.haptics.enabled"
    static let activityCompletedKey = "lumaris.haptics.activityCompleted"
    static let correctAnswerKey = "lumaris.haptics.correctAnswer"
    static let incorrectAnswerKey = "lumaris.haptics.incorrectAnswer"
    static let flashcardsCompletedKey = "lumaris.haptics.flashcardsCompleted"

    @MainActor
    static func answerResult(correct: Bool) {
        let key = correct ? correctAnswerKey : incorrectAnswerKey
        guard isEnabled(key) else { return }
        notify(correct ? .success : .warning)
    }

    @MainActor
    static func activityCompleted() {
        guard isEnabled(activityCompletedKey) else { return }
        notify(.success)
    }

    @MainActor
    static func flashcardsCompleted() {
        guard isEnabled(flashcardsCompletedKey) else { return }
        notify(.success)
    }

    private static func isEnabled(_ eventKey: String) -> Bool {
        let defaults = UserDefaults.standard
        return (defaults.object(forKey: enabledKey) as? Bool ?? true)
            && (defaults.object(forKey: eventKey) as? Bool ?? true)
    }

    @MainActor
    private static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let feedback = UINotificationFeedbackGenerator()
        feedback.prepare()
        feedback.notificationOccurred(type)
    }
}
