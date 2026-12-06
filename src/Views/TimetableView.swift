import SwiftUI

/// Emploi du temps tab — ED timetable via /api/ed/timetable.
/// iPhone layout: week picker → day chips → course cards.
/// When ED demands the 2FA questionnaire, a sheet relays it to the user.
struct TimetableView: View {
    @ObservedObject var store: WorkspaceStore

    @State private var data: [String: Any]?
    @State private var loading = false
    @State private var error: String?
    @State private var qcm: (question: String, propositions: [String])?
    @State private var week = 0 // 0 = cette semaine, 1 = semaine suivante
    @State private var dayIndex = -1 // -1 = aujourd'hui si possible
    @State private var reconnect: EDReconnectModel?
    @State private var staleAt: String?

    private let days = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private let dayLabels = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]
    private let weekKeys = ["semaineA", "semaineB"]

    private var weekData: [String: Any]? {
        J.dict(data?[weekKeys[week]])
    }

    private var selectedDay: Int {
        if dayIndex >= 0 && dayIndex < days.count { return dayIndex }
        // default: today for the current week, Monday otherwise
        if week == 0 {
            let wd = Calendar.current.component(.weekday, from: Date()) // 1 = dimanche
            return [2: 0, 3: 1, 4: 2, 5: 3, 6: 4, 7: 5][wd] ?? 0
        }
        return 0
    }

    private var courses: [[String: Any]] {
        guard let wd = weekData else { return [] }
        return J.array(wd[days[selectedDay]])
            .sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GlassPicker(items: [
                    (icon: "calendar", title: "Cette semaine"),
                    (icon: "calendar.badge.plus", title: "Semaine prochaine"),
                ], selection: $week, accent: store.theme.accent)
                .padding(.horizontal).padding(.top, 10)

                HStack(spacing: 4) {
                    ForEach(days.indices, id: \.self) { i in
                        Button {
                            dayIndex = i
                        } label: {
                            Text(dayLabels[i])
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(i == selectedDay ? store.theme.accent : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .liquidGlass()
                .padding(.horizontal).padding(.vertical, 10)

                if let staleAt {
                    Label("Données ÉcoleDirecte du \(staleAt) — session expirée, reconnecte-toi pour actualiser.",
                          systemImage: "clock.arrow.circlepath")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(.horizontal)
                        .padding(.top, 6)
                }
                if loading {
                    ProgressView("Connexion à ÉcoleDirecte…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    ContentUnavailableView {
                        Label("ÉcoleDirecte indisponible", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Reconnecter ÉcoleDirecte") { openReconnect() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List(courses, id: \.self.courseId) { c in
                        CourseCard(course: c, accent: store.theme.accent)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if courses.isEmpty {
                            ContentUnavailableView("Aucun cours", systemImage: "calendar",
                                                   description: Text("Pas de cours ce jour-là."))
                        }
                    }
                }
            }
            .background { store.theme.backgroundView() }
            .toolbarBackground(.hidden, for: .navigationBar)
            .refreshable { await load() }
            .task { if data == nil { await load() } }
            .sheet(item: Binding(
                get: { qcm.map { QCMItem(id: UUID(), question: $0.question, propositions: $0.propositions) } },
                set: { if $0 == nil { qcm = nil } }
            )) { item in
                QCMSheet(question: item.question, propositions: item.propositions, accent: store.theme.accent) { choice in
                    qcm = nil
                    Task { await answerQCM(choice) }
                }
            }
            .sheet(item: $reconnect) { model in
                EDReconnectSheet(model: model)
            }
        }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            var resp = try await store.api.ed("timetable", headers: ["filter": "true"])
            if J.bool(resp, "qcm_required") {
                let props = (resp["propositions"] as? [String]) ?? []
                qcm = (J.str(resp, "question"), props)
                return
            }
            if J.bool(resp, "ed_session_cold") {
                // Session froide : rendre le dernier snapshot D1 au lieu de
                // bloquer, et proposer la reconnexion.
                if let cached = Self.cachedTimetable(J.dict(resp["cached"])) {
                    data = cached.0
                    staleAt = cached.1
                } else {
                    error = "ÉcoleDirecte hors ligne — reconnecte-toi pour voir l'emploi du temps."
                }
                openReconnect()
                return
            }
            if let tt = J.dict(resp["timetable"]), tt["json"] != nil || tt["ok"] as? Bool == false {
                throw APIClient.APIError.workerError(J.str(resp, "error"))
            }
            data = resp
            staleAt = nil
            updateAdjacentState()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func openReconnect() {
        guard reconnect == nil else { return }
        let model = EDReconnectModel(api: store.api)
        model.onDone = {
            Task { @MainActor in
                self.reconnect = nil
                await self.load()
            }
        }
        reconnect = model
    }

    /// Cold-session fallback — mirrors cachedTimetableWeeks() in the web
    /// timetable.js: prefer the processed {semaineA, semaineB} grids stored
    /// by the worker (ed_timetable), else rebuild them from the raw course
    /// list (ed_imports payload or {raw} snapshot).
    /// Returns (data, staleDateString).
    static func cachedTimetable(_ cached: [String: Any]?) -> ([String: Any], String)? {
        guard let cached else { return nil }
        let at = (J.optStr(cached, "timetable_at") ?? "").isEmpty
            ? (J.optStr(cached, "snapshot_at") ?? "")
            : (J.optStr(cached, "timetable_at") ?? "")
        let stale = at.isEmpty ? nil : Self.fmtDate(at)

        let direct = J.dict(cached["timetable"]) ?? [:]
        if direct["semaineA"] != nil, direct["semaineB"] != nil {
            return (direct, stale ?? "")
        }

        // Raw course array candidates, in priority order.
        var courses: [[String: Any]] = []
        if let raw = direct["raw"] as? [Any], !raw.isEmpty { courses = raw.compactMap { $0 as? [String: Any] } }
        if courses.isEmpty, let arr = direct["data"] as? [Any], !arr.isEmpty { courses = arr.compactMap { $0 as? [String: Any] } }
        if courses.isEmpty, let payload = J.dict(J.dict(cached["payloads"]) ?? [:]["timetable"]) {
            if let arr = payload["data"] as? [Any], !arr.isEmpty { courses = arr.compactMap { $0 as? [String: Any] } }
            else if let arr = J.dict(payload["json"])?["data"] as? [Any] { courses = arr.compactMap { $0 as? [String: Any] } }
        }
        guard !courses.isEmpty else { return nil }

        let dayNames = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
        var weeks: [String: [String: [[String: Any]]]] = ["semaineA": [:], "semaineB": [:]]
        for w in weeks.keys {
            for d in dayNames { weeks[w]?[d] = [] }
        }
        let cal = Calendar.current
        let now = Date()
        let weekday = cal.component(.weekday, from: now) // 1 = dimanche
        let monday = cal.date(byAdding: .day, value: -(weekday == 1 ? 6 : weekday - 2), to: cal.startOfDay(for: now))!
        let nextMonday = cal.date(byAdding: .day, value: 7, to: monday)!

        for c in courses {
            let startStr = J.str(c, "horaireDebut").isEmpty ? J.str(c, "start") : J.str(c, "horaireDebut")
            guard !startStr.isEmpty else { continue }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let d = iso.date(from: startStr) ?? ISO8601DateFormatter().date(from: startStr)
                ?? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"; return f.date(from: startStr) }()
            guard let date = d else { continue }
            // weekday: 1=dimanche…7=samedi → map to day name
            let wd = cal.component(.weekday, from: date)
            guard let dayName = [2: "lundi", 3: "mardi", 4: "mercredi", 5: "jeudi", 6: "vendredi", 7: "samedi"][wd] else { continue }
            let weekKey = date >= nextMonday ? "semaineB" : (date >= monday ? "semaineA" : nil)
            guard let weekKey else { continue }
            weeks[weekKey]?[dayName]?.append(c)
        }
        let out: [String: Any] = [
            "semaineA": weeks["semaineA"] ?? [:],
            "semaineB": weeks["semaineB"] ?? [:],
        ]
        return (out, stale ?? "")
    }

    private static func fmtDate(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date = d else { return iso }
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: date)
    }

    /// « Cours adj » = deux cours consécutifs sans trou (fin = début).
    /// Si le planning avait des cours adjacents et qu'il n'y en a plus à
    /// l'actualisation, on mémorise le déclencheur : la barre des tâches
    /// fait alors fondre « Aujourd'hui » en « Après-cours ».
    private func updateAdjacentState() {
        let wd = Calendar.current.component(.weekday, from: Date()) // 1 = dimanche
        guard wd >= 2 && wd <= 7 else { return } // pas de cours le dimanche
        let names = ["", "dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
        let day = J.array(J.dict(data?["semaineA"])?[names[wd]])
            .filter { !J.bool($0, "isAnnule") }
            .sorted { J.str($0, "horaireDebut") < J.str($1, "horaireDebut") }
        guard !day.isEmpty else { return }
        func hm(_ c: [String: Any], _ k: String) -> String { String(J.str(c, k).prefix(5)) }
        let hasAdjacent = (0..<(day.count - 1)).contains { i in
            hm(day[i], "horaireFin") == hm(day[i + 1], "horaireDebut")
        }
        let d = UserDefaults.standard
        if hasAdjacent {
            d.set(false, forKey: "edAfterClassMorph")
        } else if d.bool(forKey: "edHadAdjacentCourses") {
            d.set(true, forKey: "edAfterClassMorph")
        }
        d.set(hasAdjacent, forKey: "edHadAdjacentCourses")
    }

    private func answerQCM(_ choice: Int) async {
        do {
            _ = try await store.api.edPost("qcm", ["choice": choice])
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct QCMItem: Identifiable {
    let id: UUID
    let question: String
    let propositions: [String]
}

private struct CourseCard: View {
    let course: [String: Any]
    let accent: Color
    private var cancelled: Bool { J.bool(course, "isAnnule") }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(J.str(course, "horaireDebut")) – \(J.str(course, "horaireFin"))")
                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
                Text(J.str(course, "matiereEnseignee").isEmpty ? J.str(course, "libelle") : J.str(course, "matiereEnseignee"))
                    .font(.body.weight(.medium))
                if !J.str(course, "enseignant").isEmpty {
                    Text(J.str(course, "enseignant")).font(.caption).foregroundStyle(.secondary)
                }
                if !J.str(course, "salle").isEmpty {
                    Label(J.str(course, "salle"), systemImage: "mappin")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if cancelled {
                Text("Annulé").font(.caption2).foregroundStyle(.red)
            }
        }
        .themeCard()
        .opacity(cancelled ? 0.5 : 1)
    }
}

private extension Dictionary where Key == String, Value == Any {
    var courseId: Int { J.int(self, "id") }
}

// MARK: - QCM sheet

private struct QCMSheet: View {
    let question: String
    let propositions: [String]
    let accent: Color
    let onAnswer: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("ÉcoleDirecte demande une vérification.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(question)
                    .font(.headline)
                ForEach(propositions.indices, id: \.self) { i in
                    Button {
                        busy = true
                        onAnswer(i)
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(UnicodeScalar(65 + i)!))
                                .font(.caption.weight(.bold))
                                .frame(width: 26, height: 26)
                                .background(accent.opacity(0.2))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(propositions[i])
                                .font(.body)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color(.secondarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Vérification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Plus tard") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
