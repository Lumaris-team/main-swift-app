import EventKit
import Foundation

/// Un élément à refléter dans le calendrier Apple.
struct CalendarEntry {
    let key: String        // idempotence : "ed-<id>-<date>" / "<table>-<id>-<date>" / "wake-…"
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let notes: String
    var alarm: Bool = false       // ajoute une alarme EventKit à l'heure de début
}

private struct CalendarBuildResult {
    let entries: [CalendarEntry]
    let timetableAvailable: Bool
    let timetableError: String?
}

/// Synchronisation Calendrier Apple — miroir des 14 prochains jours
/// (semaineA = cette semaine, semaineB = la suivante, données ED) :
/// cours ED + tâches/événements planifiés (slot → horaire précis,
/// daypart → plage par défaut, sinon journée entière).
/// Les événements vivent dans un calendrier dédié « Lumaris » et sont
/// entièrement retirable en un geste (`removeAll`).
@MainActor
final class CalendarSyncManager: ObservableObject {
    static let shared = CalendarSyncManager()

    private static let calendarTitle = "Lumaris"
    private static let mapKey = "appleCalendar.map.v1"
    private static let lastSyncKey = "appleCalendar.lastSync.v1"
    private static let throttle: TimeInterval = 15 * 60

    private let eventStore = EKEventStore()

    @Published private(set) var authorized = false
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "appleCalendar.enabled") }
    }
    @Published private(set) var lastSync: Date? {
        didSet { UserDefaults.standard.set(lastSync?.timeIntervalSince1970, forKey: Self.lastSyncKey) }
    }
    @Published private(set) var status = ""
    @Published private(set) var syncing = false

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "appleCalendar.enabled")
        let t = UserDefaults.standard.double(forKey: Self.lastSyncKey)
        lastSync = t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    // MARK: - Autorisation

    func refreshAuthorization() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Demande l'accès complet (lecture+écriture) aux événements.
    @discardableResult
    func requestAccess() async -> Bool {
        authorized = (try? await eventStore.requestFullAccessToEvents()) ?? false
        return authorized
    }

    // MARK: - Calendrier dédié

    private func lumarisCalendar() -> EKCalendar? {
        if let existing = eventStore.calendars(for: .event).first(where: { $0.title == Self.calendarTitle }) {
            return existing
        }
        guard let source = eventStore.defaultCalendarForNewEvents?.source
                ?? eventStore.sources.first(where: { $0.sourceType == .local }) else { return nil }
        let cal = EKCalendar(for: .event, eventStore: eventStore)
        cal.title = Self.calendarTitle
        cal.source = source
        do {
            try eventStore.saveCalendar(cal, commit: true)
            return cal
        } catch {
            status = "Impossible de créer le calendrier : \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Synchronisation

    /// Point d'entrée appelé après chaque loadAll (throttlé) et depuis les réglages.
    func syncIfNeeded(_ store: WorkspaceStore, force: Bool = false) async {
        guard enabled else { return }
        refreshAuthorization()
        guard authorized else { return }
        if !force, let last = lastSync, Date().timeIntervalSince(last) < Self.throttle { return }
        await syncFromStore(store)
    }

    /// Construit les entrées des 14 prochains jours et les applique.
    func syncFromStore(_ store: WorkspaceStore) async {
        guard enabled else { return }
        guard !syncing else { return }
        refreshAuthorization()
        guard authorized else {
            status = "Autorise l’accès au calendrier Apple dans Réglages pour lancer la synchronisation."
            return
        }
        syncing = true
        defer { syncing = false }
        status = "Synchronisation…"

        let built = await buildEntries(store)
        do {
            try await apply(built.entries, preserveSchoolEvents: !built.timetableAvailable)
            lastSync = Date()
            if built.timetableAvailable {
                status = "\(built.entries.count) élément(s) synchronisé(s)"
            } else {
                let detail = built.timetableError.map { " · \($0)" } ?? ""
                status = "Tâches synchronisées; planning ÉcoleDirecte indisponible, cours existants conservés\(detail)"
            }
        } catch {
            status = "Erreur calendrier : \(error.localizedDescription)"
        }
    }

    /// Supprime TOUS les événements du calendrier « Lumaris » — le moyen
    /// simple de tout retirer d'un coup.
    func removeAll() {
        guard authorized, let cal = lumarisCalendar() else { return }
        let start = Date(timeIntervalSince1970: 0)
        let end = Date(timeIntervalSinceNow: 86400 * 365 * 20)
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [cal])
        for ev in eventStore.events(matching: predicate) {
            try? eventStore.remove(ev, span: .thisEvent, commit: false)
        }
        try? eventStore.commit()
        UserDefaults.standard.removeObject(forKey: Self.mapKey)
        status = "Calendrier « Lumaris » vidé"
    }

    // MARK: - Diff apply

    private func loadMap() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: Self.mapKey),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return map
    }

    private func saveMap(_ map: [String: String]) {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: Self.mapKey)
        }
    }

    private func apply(_ entries: [CalendarEntry], preserveSchoolEvents: Bool) async throws {
        guard let cal = lumarisCalendar() else { throw NSError(domain: "Lumaris", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Calendrier « Lumaris » introuvable"]) }
        let map = loadMap()

        // Fenêtre élargie d'un jour de chaque côté pour les requêtes ED
        // qui peuvent déborder minuit.
        let start = (entries.map(\.start).min() ?? Date()).addingTimeInterval(-86400)
        let end = (entries.map(\.end).max() ?? Date()).addingTimeInterval(86400)
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [cal])
        var byId: [String: EKEvent] = [:]
        for ev in eventStore.events(matching: predicate) {
            byId[ev.calendarItemIdentifier] = ev
        }

        var newMap: [String: String] = [:]
        var dirty = false
        for entry in entries {
            if let id = map[entry.key], let ev = byId[id] {
                let hasAlarm = !(ev.alarms ?? []).isEmpty
                if ev.title != entry.title || ev.startDate != entry.start || ev.endDate != entry.end
                    || ev.isAllDay != entry.isAllDay || (ev.notes ?? "") != entry.notes
                    || hasAlarm != entry.alarm {
                    ev.title = entry.title
                    ev.startDate = entry.start
                    ev.endDate = entry.end
                    ev.isAllDay = entry.isAllDay
                    ev.notes = entry.notes
                    ev.alarms = entry.alarm ? [EKAlarm(relativeOffset: 0)] : []
                    try eventStore.save(ev, span: .thisEvent, commit: false)
                    dirty = true
                }
                newMap[entry.key] = id
                continue
            }
            let ev = EKEvent(eventStore: eventStore)
            ev.calendar = cal
            ev.title = entry.title
            ev.startDate = entry.start
            ev.endDate = entry.end
            ev.isAllDay = entry.isAllDay
            ev.notes = entry.notes
            if entry.alarm { ev.addAlarm(EKAlarm(relativeOffset: 0)) }
            try eventStore.save(ev, span: .thisEvent, commit: false)
            newMap[entry.key] = ev.calendarItemIdentifier
            dirty = true
        }

        // Si le miroir ED est momentanément indisponible, conserver les clés
        // déjà présentes : un import raté ne doit pas vider les cours du
        // calendrier Apple. La prochaine synchro ED valide fera le ménage.
        if preserveSchoolEvents {
            let courseWakePrefixes = Set(WakeUpManager.shared.wakeUps
                .filter { $0.enabled && $0.mode == "courseDays" }
                .map { "wake-\($0.id.uuidString)-" })
            for (key, id) in map where
                (key.hasPrefix("ed-") || courseWakePrefixes.contains(where: { key.hasPrefix($0) })) && newMap[key] == nil {
                newMap[key] = id
            }
        }

        // Événements devenus obsolètes (tâche supprimée, semaine écoulée…).
        for (key, id) in map where newMap[key] == nil {
            if let ev = byId[id] {
                try eventStore.remove(ev, span: .thisEvent, commit: false)
                dirty = true
            } else if let ev = eventStore.calendarItem(withIdentifier: id) as? EKEvent {
                try eventStore.remove(ev, span: .thisEvent, commit: false)
                dirty = true
            }
        }
        // Événements dont l'identifiant a disparu d'Apple Calendar : le map
        // est reconstruit de toute façon, rien à faire.

        if dirty { try eventStore.commit() }
        saveMap(newMap)
    }

    // MARK: - Construction des entrées (14 jours)

    private func buildEntries(_ store: WorkspaceStore) async -> CalendarBuildResult {
        let cal = Calendar.current
        let now = Date()
        let weekday = cal.component(.weekday, from: now) // 1 = dimanche
        let monday = cal.date(byAdding: .day, value: -(weekday == 1 ? 6 : weekday - 2),
                              to: cal.startOfDay(for: now))!
        let days = (0..<14).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
        var entries: [CalendarEntry] = []
        var courseDays = Set<Int>()   // weekdays JS avec ≥1 cours ED (union A/B)
        var timetableAvailable = false
        var timetableError: String?

        // 1) Cours ED — grille semaineA (j 0-6) / semaineB (j 7-13).
        do {
            let resp = try await store.api.ed("timetable", headers: ["filter": "true"])
            var grid: [String: Any]? = nil
            if let direct = J.dict(resp["timetable"]), J.dict(direct["semaineA"]) != nil {
                grid = direct
            } else if J.dict(resp["semaineA"]) != nil {
                grid = J.dict(resp)
            } else if let cached = TimetableView.cachedTimetable(J.dict(resp["cached"])) {
                grid = cached.0
            }
            if let grid {
                timetableAvailable = true
                for (i, day) in days.enumerated() {
                    let weekKey = i < 7 ? "semaineA" : "semaineB"
                    let wd = cal.component(.weekday, from: day) // 1 = dim…7 = sam
                    let name = [1: "dimanche", 2: "lundi", 3: "mardi", 4: "mercredi",
                                5: "jeudi", 6: "vendredi", 7: "samedi"][wd] ?? "lundi"
                    let dayCourses = J.array(J.dict(grid[weekKey])?[name])
                        .filter { !J.bool($0, "isAnnule") }
                    if !dayCourses.isEmpty {
                        courseDays.insert(WakeUpManager.jsWeekday(day, cal: cal))
                    }
                    for c in dayCourses {
                        guard let (s, e) = Self.courseTimes(c, day: day, cal: cal) else { continue }
                        let matiere = J.str(c, "matiereEnseignee").isEmpty ? J.str(c, "libelle") : J.str(c, "matiereEnseignee")
                        var title = matiere.isEmpty ? "Cours" : matiere
                        let salle = J.str(c, "salle")
                        if !salle.isEmpty { title += " · \(salle)" }
                        var notes = "ÉcoleDirecte"
                        let prof = J.str(c, "enseignant")
                        if !prof.isEmpty { notes += " — \(prof)" }
                        let courseID = ["id", "idCours", "id_cours", "idSeance", "id_seance",
                                        "idEvenement", "id_evenement"]
                            .compactMap { J.optStr(c, $0) }.first
                        let identity = courseID ?? [title, J.str(c, "horaireDebut"),
                                                    J.str(c, "horaireFin"), salle]
                            .joined(separator: "|")
                        entries.append(CalendarEntry(
                            key: "ed-\(identity)-\(TimetableView.dayKey(day))",
                            title: title, start: s, end: e, isAllDay: false, notes: notes))
                    }
                }
            } else {
                timetableError = J.optStr(resp, "error") ?? "aucun planning exploitable reçu"
            }
        } catch {
            timetableError = error.localizedDescription
        }

        // 2) Tâches / événements / récurrentes — occurrences des 14 jours.
        for day in days {
            let dayKey = TimetableView.dayKey(day)
            for table in ["tasks", "events", "repeat_tasks", "repeat_events"] {
                for row in store.tables[table] ?? [] {
                    let tid = J.int(row, "task_id")
                    let done: Bool
                    if table.contains("repeat") {
                        guard let anchor = J.date(row, "remind_date") else { continue }
                        let parts = TimetableView.recurrenceParts(row)
                        guard TimetableView.occursOn(rec: parts.rec, freq: parts.freq,
                                                     anchor: anchor, day: day, cal: cal) else { continue }
                        done = TimetableView.doneDates(row).contains(dayKey)
                    } else {
                        guard String(J.str(row, "remind_date").prefix(10)) == dayKey else { continue }
                        done = J.bool(row, "is_done")
                    }
                    if done { continue }
                    let title = J.str(row, "title")
                    guard !title.isEmpty else { continue }
                    guard let (s, e, allDay) = Self.itemTimes(row: row, day: day, cal: cal) else { continue }
                    var notes = ""
                    let body = J.str(row, "text_body")
                    if !body.isEmpty { notes = String(body.prefix(300)) }
                    entries.append(CalendarEntry(
                        key: "\(table)-\(tid)-\(dayKey)",
                        title: title, start: s, end: e, isAllDay: allDay, notes: notes))
                }
            }
        }

        // 3) Réveils — fenêtre de 60 jours : les alarmes doivent exister
        // dans le calendrier AVANT l'heure de sonnerie.
        for w in WakeUpManager.shared.wakeUps where w.enabled {
            guard let (h, m) = WakeUpManager.parseTime(w.time) else { continue }
            for i in 0..<60 {
                guard let day = cal.date(byAdding: .day, value: i,
                                         to: cal.startOfDay(for: now)) else { continue }
                guard WakeUpManager.occurs(w, on: day, courseDays: courseDays, cal: cal) else { continue }
                guard let start = cal.date(bySettingHour: h, minute: m, second: 0, of: day),
                      start > now else { continue }
                entries.append(CalendarEntry(
                    key: "wake-\(w.id.uuidString)-\(TimetableView.dayKey(day))",
                    title: "\u{23F0} \(w.label.isEmpty ? "Réveil" : w.label)",
                    start: start, end: start.addingTimeInterval(5 * 60),
                    isAllDay: false, notes: "Réveil Lumaris", alarm: true))
            }
        }
        return CalendarBuildResult(entries: entries, timetableAvailable: timetableAvailable,
                                   timetableError: timetableError)
    }

    /// Horaire d'un cours ED : "HH:MM[:SS]" ou datetime ISO dans
    /// horaireDebut/horaireFin (ou start/end pour le format brut).
    private static func courseTimes(_ c: [String: Any], day: Date, cal: Calendar) -> (Date, Date)? {
        func hm(_ keys: [String]) -> Int? {
            for key in keys {
                let raw = J.str(c, key).replacingOccurrences(of: "T", with: " ")
                for token in raw.split(whereSeparator: \.isWhitespace).reversed() {
                    let value = String(token.prefix(5))
                    if let minutes = TimetableView.hmToMin(value) { return minutes }
                }
            }
            return nil
        }
        guard let sMin = hm(["horaireDebut", "start", "debut", "start_date"]) else { return nil }
        let eMin = hm(["horaireFin", "end", "fin", "end_date"]) ?? sMin + 55
        func at(_ m: Int) -> Date {
            cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day)!
        }
        return (at(sMin), at(eMin))
    }

    /// Horaire d'un item utilisateur : slot précis > daypart > journée.
    /// Retourne nil si la tâche n'a ni date ni slot (rien à placer).
    private static func itemTimes(row: [String: Any], day: Date, cal: Calendar) -> (Date, Date, Bool)? {
        let slot = J.str(row, "slot")
        let sp = TimetableView.slotParts(slot)
        func at(_ m: Int) -> Date { cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day)! }
        switch sp.kind {
        case "time":
            guard let s = sp.startMin else { return nil }
            return (at(s), at(sp.endMin ?? s + 60), false)
        case "daypart":
            switch slot {
            case "morning": return (at(9 * 60), at(12 * 60), false)
            case "afternoon": return (at(14 * 60), at(18 * 60), false)
            case "evening": return (at(18 * 60), at(21 * 60), false)
            default: return (cal.startOfDay(for: day), cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!, true)
            }
        default:
            // Sans slot : journée entière sur la date d'échéance.
            return (cal.startOfDay(for: day), cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!, true)
        }
    }
}
