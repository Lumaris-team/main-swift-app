import Foundation

/// Read-only access to the Shortcuts JSON payloads written by WidgetSync —
/// the watch UI is built almost entirely from these pre-computed blobs.
enum WatchPayloads {
    static func load(_ key: String) -> [String: Any]? {
        guard let raw = ShortcutJSONStore.load(key),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }

    static func items(_ key: String, _ field: String = "items") -> [[String: Any]] {
        J.array(load(key)?[field])
    }

    static func count(_ key: String) -> Int {
        J.int(load(key) ?? [:], "count")
    }
}
