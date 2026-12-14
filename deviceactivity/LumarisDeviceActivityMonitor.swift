import DeviceActivity
import Foundation

/// DeviceActivityMonitor extension — receives threshold events registered by
/// the main app (one DeviceActivity per task linked to apps/sites) and writes
/// them to the shared App Group file consumed by the app on next launch.
///
/// File format: [{"activity": "lumaris.task.<table>.<id>", "date": "YYYY-MM-DD", "at": "<iso8601>"}]
final class LumarisDeviceActivityMonitor: DeviceActivityMonitor {
    private static let groupID = "group.com.danielersen.lumaris"
    private static let hitsFile = "screen_time_hits.json"

    override func intervalDidStart(for activity: DeviceActivityName) {}

    override func intervalDidEnd(for activity: DeviceActivityName) {}

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        recordHit(activity: activity)
    }

    override func intervalWillStartWarning(for activity: DeviceActivityName) {}

    override func intervalWillEndWarning(for activity: DeviceActivityName) {}

    override func eventWillReachThresholdWarning(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {}

    private func recordHit(activity: DeviceActivityName) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.groupID) else { return }
        let url = dir.appendingPathComponent(Self.hitsFile)
        var hits: [[String: Any]] = []
        if let data = try? Data(contentsOf: url),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            hits = arr
        }
        let dayFmt = DateFormatter()
        dayFmt.calendar = Calendar(identifier: .iso8601)
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.dateFormat = "yyyy-MM-dd"
        hits.append([
            "activity": activity.rawValue,
            "date": dayFmt.string(from: Date()),
            "at": ISO8601DateFormatter().string(from: Date()),
        ])
        if hits.count > 200 { hits = Array(hits.suffix(200)) }
        guard let data = try? JSONSerialization.data(withJSONObject: hits) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
