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

    private var cancelledCourses: [[String: Any]] {
        J.array(data?["cancelledNext3Months"])
    }

    private var modifiedCourses: [[String: Any]] {
        J.array(data?["modifiedNext3Months"])
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PillPicker(options: ["Cette semaine", "Semaine prochaine"], selection: $week, accent: store.theme.accent)
                    .padding(.horizontal).padding(.top, 10)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(days.indices, id: \.self) { i in
                            Button {
                                dayIndex = i
                            } label: {
                                Text(dayLabels[i])
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                                    .background(i == selectedDay ? store.theme.accent : Color.white.opacity(0.14))
                                    .foregroundStyle(i == selectedDay ? Color.white : Color.primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal).padding(.vertical, 10)
                }

                if loading {
                    ProgressView("Connexion à ÉcoleDirecte…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    ContentUnavailableView("ÉcoleDirecte indisponible", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                } else {
                    List {
                        if !courses.isEmpty {
                            Section("Cours du jour") {
                                ForEach(courses, id: \.self.courseId) { c in
                                    CourseCard(course: c, accent: store.theme.accent)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                                }
                            }
                        }
                        if !cancelledCourses.isEmpty {
                            Section("Cours annulés · 3 prochains mois") {
                                ForEach(Array(cancelledCourses.enumerated()), id: \.offset) { _, c in
                                    MacCancellationCourseCard(course: c)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                                }
                            }
                        }
                        if !modifiedCourses.isEmpty {
                            Section("Cours modifiés · 3 prochains mois") {
                                ForEach(Array(modifiedCourses.enumerated()), id: \.offset) { _, c in
                                    MacModifiedCourseCard(course: c)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if courses.isEmpty && cancelledCourses.isEmpty && modifiedCourses.isEmpty {
                            ContentUnavailableView("Aucun cours", systemImage: "calendar",
                                                   description: Text("Pas de cours ce jour-là."))
                        }
                    }
                }
            }
            .navigationTitle("Emploi du temps")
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
        }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let resp = try await store.api.ed("timetable", headers: ["filter": "true"])
            if J.bool(resp, "qcm_required") {
                let props = (resp["propositions"] as? [String]) ?? []
                qcm = (J.str(resp, "question"), props)
                return
            }
            if let tt = J.dict(resp["timetable"]), tt["json"] != nil || tt["ok"] as? Bool == false {
                throw APIClient.APIError.workerError(J.str(resp, "error"))
            }
            data = resp
        } catch {
            self.error = error.localizedDescription
        }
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

private struct MacCancellationCourseCard: View {
    let course: [String: Any]

    private var dateLabel: String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "fr_FR")
        parser.timeZone = TimeZone(identifier: "Europe/Paris")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: J.str(course, "date")) else { return "Date à confirmer" }
        let output = DateFormatter()
        output.locale = parser.locale
        output.timeZone = parser.timeZone
        output.dateFormat = "EEEE d MMMM"
        return output.string(from: date).capitalized
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark")
                .foregroundStyle(.red)
                .frame(width: 34, height: 34)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(J.str(course, "subject").isEmpty ? "Cours" : J.str(course, "subject"))
                    .font(.body.weight(.semibold))
                HStack(spacing: 5) {
                    Text(dateLabel)
                    let start = J.str(course, "horaireDebut")
                    let end = J.str(course, "horaireFin")
                    if !start.isEmpty || !end.isEmpty {
                        Text("·")
                        Text("\(start)\(end.isEmpty ? "" : "–\(end)")").monospacedDigit()
                    }
                    if !J.str(course, "salle").isEmpty { Text("· \(J.str(course, "salle"))") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Annulé").font(.caption2.weight(.semibold)).foregroundStyle(.red)
        }
        .themeCard()
    }
}

private struct MacModifiedCourseCard: View {
    let course: [String: Any]
    private var before: [String: Any]? { J.dict(course["before"]) }
    private var after: [String: Any] { J.dict(course["after"]) ?? course }
    private var fields: Set<String> { Set(course["changedFields"] as? [String] ?? []) }

    private func dateLabel(_ value: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "fr_FR")
        parser.timeZone = TimeZone(identifier: "Europe/Paris")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value) else { return value.isEmpty ? "Date à confirmer" : value }
        let output = DateFormatter()
        output.locale = parser.locale
        output.timeZone = parser.timeZone
        output.dateFormat = "EEEE d MMMM"
        return output.string(from: date).capitalized
    }

    private func schedule(_ value: [String: Any]) -> String {
        let start = J.str(value, "horaireDebut")
        let end = J.str(value, "horaireFin")
        let time = start.isEmpty ? "" : " · \(start)\(end.isEmpty ? "" : "–\(end)")"
        return "\(dateLabel(J.str(value, "date")))\(time)"
    }

    private var lines: [String] {
        guard let before else { return ["Modification signalée par ÉcoleDirecte · \(schedule(after))"] }
        var result: [String] = []
        if fields.contains("date") || fields.contains("horaireDebut") || fields.contains("horaireFin") {
            result.append("Horaire · \(schedule(before)) → \(schedule(after))")
        }
        if fields.contains("salle") {
            result.append("Salle · \(J.str(before, "salle").isEmpty ? "Non précisée" : J.str(before, "salle")) → \(J.str(after, "salle").isEmpty ? "Non précisée" : J.str(after, "salle"))")
        }
        if fields.contains("subject") {
            result.append("Matière · \(J.str(before, "subject").isEmpty ? "Cours" : J.str(before, "subject")) → \(J.str(after, "subject").isEmpty ? "Cours" : J.str(after, "subject"))")
        }
        return result.isEmpty ? ["Modification signalée par ÉcoleDirecte · \(schedule(after))"] : result
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .foregroundStyle(.blue)
                .frame(width: 34, height: 34)
                .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(J.str(course, "subject").isEmpty ? "Cours" : J.str(course, "subject"))
                    .font(.body.weight(.semibold))
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Text("Modifié").font(.caption2.weight(.semibold)).foregroundStyle(.blue)
        }
        .themeCard()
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
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Vérification")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Plus tard") { dismiss() }
                }
            }
        }
    }
}
