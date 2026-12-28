import ActivityKit
import SwiftUI
import UIKit

extension Notification.Name {
    static let lumaStopRequested = Notification.Name("Lumaris.luma.stop")
}

@MainActor
final class LumaActivityManager: ObservableObject {
    static let shared = LumaActivityManager()
    @Published private(set) var isActive = false
    private var activity: Activity<LumaActivityAttributes>?
    private var stateTask: Task<Void, Never>?
    private var lockObserver: NSObjectProtocol?

    private init() {
        lockObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        Task { await watchExistingActivities() }
    }

    func begin(phase: LumaActivityPhase, palette: LumaPalette) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent<LumaActivityAttributes.ContentState>(
            state: LumaActivityAttributes.ContentState(phase: phase),
            staleDate: Date().addingTimeInterval(30 * 60)
        )
        if let activity {
            Task { await activity.update(content) }
            isActive = true
            return
        }
        do {
            let attributes = LumaActivityAttributes(palette: palette.rawValue, startedAt: Date())
            let created = try Activity<LumaActivityAttributes>.request(
                attributes: attributes,
                content: content
            )
            activity = created
            isActive = true
            watch(created)
        } catch { isActive = false }
    }

    func update(phase: LumaActivityPhase) {
        guard let activity else { return }
        let content = ActivityContent<LumaActivityAttributes.ContentState>(
            state: LumaActivityAttributes.ContentState(phase: phase),
            staleDate: Date().addingTimeInterval(30 * 60)
        )
        Task { await activity.update(content) }
    }

    func stop() {
        stateTask?.cancel()
        stateTask = nil
        let current = activity
        activity = nil
        isActive = false
        if let current { Task { await current.end(nil, dismissalPolicy: .immediate) } }
        NotificationCenter.default.post(name: .lumaStopRequested, object: nil)
    }

    private func watchExistingActivities() async {
        guard let current = Activity<LumaActivityAttributes>.activities.first else { return }
        activity = current
        isActive = true
        watch(current)
    }

    private func watch(_ current: Activity<LumaActivityAttributes>) {
        stateTask?.cancel()
        stateTask = Task { [weak self] in
            for await state in current.activityStateUpdates {
                guard state == .dismissed || state == .ended else { continue }
                await MainActor.run { self?.stop() }
                return
            }
        }
    }
}
