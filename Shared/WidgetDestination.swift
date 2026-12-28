import Foundation

// No account, personal data or executable payloads in widget URLs.
enum WidgetDestination: String, Identifiable, Hashable {
    case home, tasks, newTask, planning, tomorrow, week, shortcuts, subjects, review, grades, homework, exams, assistant, pomodoro, luma
    var id: String { rawValue }
    var url: URL { URL(string: "lumaris://widget/" + rawValue)! }

    init?(url: URL) {
        guard url.scheme == "lumaris", url.host == "widget", url.query == nil, url.fragment == nil,
              url.pathComponents.count == 2, let key = url.pathComponents.last else { return nil }
        self.init(rawValue: key)
    }
}
