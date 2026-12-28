import Foundation
import ActivityKit
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// Pilote la Live Activity « prochain cours » — l'app décide seule de
/// l'afficher (comme l'enregistrement Strava), ce n'est PAS un widget
/// ajoutable à la main. Fenêtre d'affichage : de 20 min avant le début du
/// cours à 5 min après. Activable/désactivable dans Réglages.
///
/// Déclenchée par WidgetSync.refresh (lancement, BG refresh, syncs) et par
/// un BGAppRefreshTask dédié planifié au début de chaque fenêtre pour que
/// l'activity apparaisse à l'heure même app fermée — « si possible », iOS
/// décide du moment exact comme pour tout BG task.
@MainActor
enum LiveActivityManager {
    static let enabledKey = "lumaris.liveActivity.nextCourse"
    static let pomodoroEnabledKey = "lumaris.liveActivity.pomodoro"

    /// 20 min avant le début → 5 min après : la fenêtre « prochain cours ».
    private static let leadMinutes = 20
    private static let graceMinutes = 5

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static var isPomodoroEnabled: Bool {
        UserDefaults.standard.object(forKey: pomodoroEnabledKey) as? Bool ?? true
    }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
        if on {
            Task { await refresh() }
        } else {
            Task { await endCourses() }
        }
    }

    static func setPomodoroEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: pomodoroEnabledKey)
        if !on { Task { await endPomodoro() } }
    }

    // MARK: - Données

    /// todayCourses depuis l'App Group — même JSON que les widgets
    /// ({subject, start, end, teacher, room}).
    private static func todayCourses() -> [[String: Any]] {
        if let snapshot = WidgetSnapshotStore.load(), snapshot.courses != nil {
            let time = DateFormatter()
            time.locale = Locale(identifier: "fr_FR")
            time.dateFormat = "HH:mm"
            return snapshot.classes(on: Date()).map {
                ["subject": $0.subject, "room": $0.room, "start": time.string(from: $0.start), "end": time.string(from: $0.end)]
            }
        }
        guard let raw = ShortcutJSONStore.load("todayCourses"),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stamp = obj["generated_at"] as? String,
              let date = ISO8601DateFormatter().date(from: stamp), Calendar.current.isDateInToday(date),
              let courses = obj["courses"] as? [[String: Any]] else { return [] }
        return courses
    }

    /// Extrait HH:mm d'un horaire ED — accepte "HH:mm", "HH:mm:ss" et
    /// l'ISO complet "2025-…T08:00:00" (le préfixe 5 chars seul échouait
    /// sur l'ISO et le cours était ignoré → pas d'activity).
    private static func minutes(_ s: String) -> Int? {
        guard let r = s.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression) else { return nil }
        let parts = s[r].split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    /// Date aujourd'hui à HH:mm (nil si la chaîne est inexploitable).
    private static func todayDate(_ hm: String) -> Date? {
        guard let mins = minutes(hm) else { return nil }
        let cal = Calendar.current
        let day = cal.startOfDay(for: Date())
        return cal.date(byAdding: .minute, value: mins, to: day)
    }

    /// Cours dans la fenêtre [start-20min, start+5min], plus proche d'abord.
    private static func courseInWindow(_ courses: [[String: Any]], now: Date) -> (course: [String: Any], start: Date, end: Date)? {
        let nowMin = Calendar.current.component(.hour, from: now) * 60
            + Calendar.current.component(.minute, from: now)
        var best: ([String: Any], Date, Date, Int)?
        for c in courses {
            guard let sMin = minutes(str(c, "start")),
                  let start = todayDate(str(c, "start")), let end = todayDate(str(c, "end")) else { continue }
            let windowStart = sMin - leadMinutes
            let windowEnd = sMin + graceMinutes
            guard nowMin >= windowStart, nowMin <= windowEnd else { continue }
            if best == nil || sMin < best!.3 {
                best = (c, start, end, sMin)
            }
        }
        return best.map { ($0.0, $0.1, $0.2) }
    }

    private static func str(_ d: [String: Any], _ k: String) -> String {
        (d[k] as? String) ?? ""
    }

    // MARK: - Activity lifecycle

    /// Appele après chaque sync de données — crée, met à jour ou ferme
    /// l'activity selon la fenêtre du prochain cours.
    static func refresh() async {
        guard isEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            await endCourses()
            return
        }
        let courses = todayCourses()
        if let hit = courseInWindow(courses, now: Date()) {
            await upsert(hit)
        } else {
            await endCourses()
        }
        scheduleWake(for: courses)
    }

    private static func upsert(_ hit: ([String: Any], Date, Date)) async {
        let (course, start, end) = hit
        let subject = str(course, "subject")
        let state = CourseActivityAttributes.ContentState(
            subject: subject.isEmpty ? "Cours" : subject,
            room: str(course, "room"),
            teacher: str(course, "teacher"),
            startDate: start,
            endDate: end,
            ongoing: Date() >= start
        )
        let key = "\(state.subject)|\(state.startDate.timeIntervalSince1970)|\(state.endDate.timeIntervalSince1970)|\(state.room)"

        // Si l'app ne tourne plus après la fin du cours, iOS grise puis
        // retire la bannière toute seule au lieu de la laisser affichée.
        let stale = end.addingTimeInterval(TimeInterval(graceMinutes * 60))
        let activities = Activity<CourseActivityAttributes>.activities
        if let existing = activities.first(where: { $0.attributes.courseKey == key }) {
            if existing.content.state != state {
                await existing.update(ActivityContent(state: state, staleDate: stale))
            }
            // Doublons éventuels → on n'en garde qu'un.
            for extra in activities where extra.id != existing.id {
                await extra.end(nil, dismissalPolicy: .immediate)
            }
            return
        }
        // Un cours différent est affiché → on remplace.
        for old in activities { await old.end(nil, dismissalPolicy: .immediate) }
        let attrs = CourseActivityAttributes(courseKey: key)
        _ = try? Activity.request(
            attributes: attrs,
            content: ActivityContent(state: state, staleDate: stale),
            pushType: nil
        )
    }

    private static func endCourses() async {
        for activity in Activity<CourseActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Synchronise le compte à rebours Pomodoro avec la Live Activity.
    /// Le système anime le timer lui-même, même quand Lumaris est en arrière-plan.
    static func syncPomodoro(isBreak: Bool, deadline: Date?, duration: TimeInterval) async {
        guard isPomodoroEnabled,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              let deadline, deadline > Date(), duration > 0 else {
            await endPomodoro()
            return
        }

        let state = PomodoroActivityAttributes.ContentState(
            isBreak: isBreak,
            startDate: deadline.addingTimeInterval(-duration),
            endDate: deadline
        )
        let content = ActivityContent(
            state: state,
            staleDate: deadline.addingTimeInterval(20)
        )
        let activities = Activity<PomodoroActivityAttributes>.activities
        if let existing = activities.first {
            if existing.content.state != state {
                await existing.update(content)
            }
            for duplicate in activities where duplicate.id != existing.id {
                await duplicate.end(nil, dismissalPolicy: .immediate)
            }
            return
        }
        _ = try? Activity.request(
            attributes: PomodoroActivityAttributes(),
            content: content,
            pushType: nil
        )
    }

    private static func endPomodoro() async {
        for activity in Activity<PomodoroActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Appelé à la déconnexion pour retirer les activités du compte courant.
    static func endAll() async {
        await endCourses()
        await endPomodoro()
    }

    // MARK: - Réveil BG à l'heure de la fenêtre

    /// Planifie un BGAppRefreshTask au début de la prochaine fenêtre
    /// (start-20min) pour que l'activity apparaisse à l'heure même app
    /// fermée. Une seule demande par fenêtre (marqueur en UserDefaults).
    private static func scheduleWake(for courses: [[String: Any]]) {
        #if canImport(BackgroundTasks)
        guard isEnabled, let now = Optional(Date()) else { return }
        // Prochaine fenêtre future parmi les cours d'aujourd'hui.
        var earliest: Date?
        let nowMin = Calendar.current.component(.hour, from: now) * 60
            + Calendar.current.component(.minute, from: now)
        for c in courses {
            guard let sMin = minutes(str(c, "start")),
                  let start = todayDate(str(c, "start")) else { continue }
            let windowStart = sMin - leadMinutes
            guard nowMin < windowStart else { continue } // fenêtre déjà ouverte/passée
            let wake = Calendar.current.date(byAdding: .minute, value: -leadMinutes, to: start) ?? start
            if wake > now.addingTimeInterval(120), earliest == nil || wake < earliest! {
                earliest = wake
            }
        }
        guard let wake = earliest else { return }
        let markerKey = "lumaris.laWakeScheduled"
        let last = UserDefaults.standard.double(forKey: markerKey)
        // Déjà planifié pour cette fenêtre (à 2 min près) → on ne re-soumet pas.
        if abs(last - wake.timeIntervalSince1970) < 120 { return }
        UserDefaults.standard.set(wake.timeIntervalSince1970, forKey: markerKey)
        let request = BGAppRefreshTaskRequest(identifier: LocalSync.bgTaskId)
        request.earliestBeginDate = wake
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }
}
