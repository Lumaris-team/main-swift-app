import SwiftUI

enum MacSchoolSection: String, Equatable {
    case grades
    case homework
}

private struct MacSchoolMark: Identifiable, Hashable {
    let subject: String
    let title: String
    let value: String
    let rawValue: String
    let scale: String
    let date: String
    let period: String
    let coefficient: String
    let isNonSignificant: Bool
    let classAverage: String
    let classMin: String
    let classMax: String
    let enteredAt: String
    let comment: String
    let source: String

    var id: String { [subject, title, date, period, rawValue, scale, coefficient].joined(separator: "|") }
    var dateLabel: String { MacSchoolDate.display(date) }
}

private struct MacSchoolHomework: Identifiable, Hashable {
    let title: String
    let subject: String
    let date: Date?
    let content: String
    let kind: String

    var id: String { [title, subject, date.map(MacSchoolDate.key) ?? "", kind, content].joined(separator: "|") }
}

private struct MacSchoolAverage: Identifiable {
    let id: String
    let label: String
    let value: String
}

private struct MacSchoolDayOption: Identifiable {
    let key: String
    let title: String
    let count: Int
    var id: String { key }
}

private struct MacSchoolHomeworkGroup: Identifiable {
    let id: String
    let title: String
    let rows: [MacSchoolHomework]
}

private enum MacSchoolSheet: Identifiable {
    case mark(MacSchoolMark)
    case homework(MacSchoolHomework)

    var id: String {
        switch self {
        case .mark(let mark): "mark-\(mark.id)"
        case .homework(let homework): "homework-\(homework.id)"
        }
    }
}

private enum MacSchoolDate {
    static func parse(_ raw: String) -> Date? {
        if let date = WidgetSnapshot.civilDay(raw) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.date(from: raw)
    }

    static func display(_ raw: String) -> String {
        parse(raw)?.formatted(date: .abbreviated, time: .omitted) ?? (raw.isEmpty ? "—" : raw)
    }

    static func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Aujourd’hui" }
        if Calendar.current.isDateInTomorrow(date) { return "Demain" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// Native Mac access to the ÉcoleDirecte results and assignments mirrored by
/// the same client worker used by the website and iPhone app.
struct SchoolDataView: View {
    @ObservedObject var store: WorkspaceStore
    let section: MacSchoolSection

    @State private var marks: [MacSchoolMark] = []
    @State private var homeworks: [MacSchoolHomework] = []
    @State private var averages: [MacSchoolAverage] = []
    @State private var selectedSheet: MacSchoolSheet?
    @State private var selectedTableRow: String?
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var selectedDay = "all"
    @AppStorage("lumaris.notes.layout") private var notesLayout = "list"
    @AppStorage("lumaris.notes.sort") private var notesSort = "noteDate"
    @AppStorage("lumaris.homework.grouping") private var homeworkGrouping = "day"

    private let terms: [(String, String)] = [
        ("trimestre1", "T1"), ("trimestre2", "T2"), ("trimestre3", "T3"),
        ("semestre1", "S1"), ("semestre2", "S2"), ("examen_blanc", "EB"), ("annee", "Année")
    ]

    private var sortedMarks: [MacSchoolMark] {
        marks.sorted { left, right in
            let leftDate = notesSort == "addedAt" ? left.enteredAt : left.date
            let rightDate = notesSort == "addedAt" ? right.enteredAt : right.date
            let l = MacSchoolDate.parse(leftDate)
            let r = MacSchoolDate.parse(rightDate)
            if let l, let r, l != r { return l > r }
            if l != nil && r == nil { return true }
            if l == nil && r != nil { return false }
            return left.id.localizedStandardCompare(right.id) == .orderedAscending
        }
    }

    private var sortedHomework: [MacSchoolHomework] {
        homeworks.sorted { left, right in
            switch (left.date, right.date) {
            case let (l?, r?) where l != r: return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
            }
        }
    }

    private var dayOptions: [MacSchoolDayOption] {
        let grouped = Dictionary(grouping: sortedHomework) { $0.date.map(MacSchoolDate.key) ?? "none" }
        let dated = grouped.keys.compactMap { key -> (String, Date, Int)? in
            guard key != "none", let date = grouped[key]?.first?.date else { return nil }
            return (key, date, grouped[key]?.count ?? 0)
        }.sorted { $0.1 < $1.1 }.map { key, date, count in
            MacSchoolDayOption(key: key, title: MacSchoolDate.dayLabel(date), count: count)
        }
        let undated = grouped["none"]?.count ?? 0
        return [MacSchoolDayOption(key: "all", title: "Tous", count: sortedHomework.count)] + dated
            + (undated > 0 ? [MacSchoolDayOption(key: "none", title: "Sans date", count: undated)] : [])
    }

    private var visibleHomework: [MacSchoolHomework] {
        guard selectedDay != "all" else { return sortedHomework }
        return sortedHomework.filter { item in
            guard let date = item.date else { return selectedDay == "none" }
            return MacSchoolDate.key(date) == selectedDay
        }
    }

    private var homeworkGroups: [MacSchoolHomeworkGroup] {
        let keyAndTitle: (MacSchoolHomework) -> (String, String)
        switch homeworkGrouping {
        case "subject":
            keyAndTitle = { item in
                let name = item.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = name.isEmpty ? "Sans matière" : name
                return ("subject-\(title)", title)
            }
        case "type":
            keyAndTitle = { item in
                let value = item.kind.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = value.isEmpty ? "Devoir" : value
                return ("type-\(title)", title)
            }
        default:
            keyAndTitle = { item in
                guard let date = item.date else { return ("day-none", "Sans date") }
                return ("day-\(MacSchoolDate.key(date))", MacSchoolDate.dayLabel(date))
            }
        }
        let buckets = Dictionary(grouping: visibleHomework, by: { keyAndTitle($0).0 })
        return buckets.keys.compactMap { key in
            guard let rows = buckets[key], let first = rows.first else { return nil }
            return MacSchoolHomeworkGroup(id: key, title: keyAndTitle(first).1, rows: rows)
        }.sorted { left, right in
            if homeworkGrouping == "day" {
                return (left.rows.first?.date ?? .distantFuture) < (right.rows.first?.date ?? .distantFuture)
            }
            return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if loading && !loaded {
                    ProgressView("Chargement des données scolaires…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error, !loaded {
                    ContentUnavailableView {
                        Label("ÉcoleDirecte indisponible", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Réessayer") { Task { await refresh() } }
                            .buttonStyle(.borderedProminent)
                    }
                } else if section == .grades {
                    gradesBody
                } else {
                    homeworkBody
                }
            }
            .navigationTitle(section == .grades ? "Notes" : "Devoirs")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await refresh() } } label: {
                        if loading { ProgressView().controlSize(.small) }
                        else { Label("Actualiser", systemImage: "arrow.clockwise") }
                    }
                    .disabled(loading)
                    .help("Actualiser les données ÉcoleDirecte")
                }
            }
            .task { if !loaded { await refresh() } }
            .sheet(item: $selectedSheet) { sheet in
                switch sheet {
                case .mark(let mark): MacMarkDetailSheet(mark: mark, accent: store.theme.accent)
                case .homework(let homework): MacHomeworkDetailSheet(item: homework, accent: store.theme.accent)
                }
            }
            .onChange(of: selectedTableRow) { _, id in
                guard let id, let mark = marks.first(where: { $0.id == id }) else { return }
                selectedSheet = .mark(mark)
                selectedTableRow = nil
            }
        }
    }

    private var gradesBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !averages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(averages) { average in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(average.label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Text(average.value).font(.title2.bold().monospacedDigit()).foregroundStyle(store.theme.accent)
                            }
                            .frame(minWidth: 105, alignment: .leading)
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Résultats scolaires").font(.title2.bold())
                    Text("\(marks.count) note\(marks.count == 1 ? "" : "s") · classées de la plus récente à la plus ancienne")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Affichage", selection: $notesLayout) {
                    Text("Liste").tag("list")
                    Text("Tableau").tag("table")
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }
            if sortedMarks.isEmpty {
                ContentUnavailableView("Aucune note disponible", systemImage: "chart.bar.xaxis")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if notesLayout == "table" {
                Table(sortedMarks, selection: $selectedTableRow) {
                    TableColumn("Matière", value: \.subject)
                    TableColumn("Évaluation", value: \.title)
                    TableColumn("Note", value: \.value)
                    TableColumn("Période", value: \.period)
                    TableColumn("Date", value: \.dateLabel)
                }
                .alternatingRowBackgrounds()
            } else {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        ForEach(sortedMarks) { mark in
                            Button { selectedSheet = .mark(mark) } label: { markCard(mark) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(20)
    }

    private var homeworkBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Devoirs ÉcoleDirecte").font(.title2.bold())
                    Text("\(homeworks.count) à faire · contenu et matière conservés")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Regrouper par", selection: $homeworkGrouping) {
                    Text("Jour").tag("day")
                    Text("Matière").tag("subject")
                    Text("Type").tag("type")
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dayOptions) { option in
                        Button { selectedDay = option.key } label: {
                            HStack(spacing: 7) {
                                Text(option.title).font(.caption.weight(.semibold))
                                Text("\(option.count)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(store.theme.accent.opacity(0.18), in: Capsule())
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(selectedDay == option.key ? store.theme.accent.opacity(0.15) : Color.clear,
                                        in: Capsule())
                            .overlay(Capsule().stroke(selectedDay == option.key ? store.theme.accent.opacity(0.55) : AppTheme.uiLine, lineWidth: 1))
                            .foregroundStyle(selectedDay == option.key ? store.theme.accent : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if homeworks.isEmpty {
                ContentUnavailableView("Aucun devoir", systemImage: "books.vertical",
                                       description: Text("Les devoirs reçus d’ÉcoleDirecte apparaîtront ici."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleHomework.isEmpty {
                ContentUnavailableView("Aucun devoir ce jour-là", systemImage: "calendar")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(homeworkGroups, id: \.id) { group in
                            VStack(alignment: .leading, spacing: 9) {
                                HStack(spacing: 8) {
                                    Text(group.title).font(.headline)
                                    Text("\(group.rows.count)")
                                        .font(.caption.weight(.bold)).foregroundStyle(store.theme.accent)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(store.theme.accent.opacity(0.12), in: Capsule())
                                }
                                ForEach(group.rows) { item in
                                    Button { selectedSheet = .homework(item) } label: { homeworkCard(item) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(20)
    }

    private func markCard(_ mark: MacSchoolMark) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "text.book.closed.fill")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(store.theme.accent)
                .frame(width: 42, height: 42)
                .background(store.theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(mark.subject.isEmpty ? "Sans matière" : mark.subject).font(.subheadline.weight(.semibold))
                    if !mark.period.isEmpty { Text(mark.period).font(.caption).foregroundStyle(.secondary) }
                    if mark.isNonSignificant { Text("Non comptée").font(.caption2.weight(.semibold)).foregroundStyle(.orange) }
                }
                Text(mark.title.isEmpty ? "Évaluation" : mark.title).font(.body)
                Text(mark.dateLabel).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(mark.value.isEmpty ? "—" : mark.value)
                .font(.title3.bold().monospacedDigit()).foregroundStyle(store.theme.accent)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(store.theme.accent.opacity(0.12), in: Capsule())
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(13)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func homeworkCard(_ item: MacSchoolHomework) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.orange)
                .frame(width: 42, height: 42)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.subject.isEmpty ? "Sans matière" : item.subject).font(.subheadline.weight(.semibold))
                Text(item.title.isEmpty ? "Devoir" : item.title).font(.body).lineLimit(2)
                if !item.content.isEmpty {
                    Text(item.content).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                HStack(spacing: 8) {
                    Text(item.date.map(MacSchoolDate.dayLabel) ?? "Sans date")
                    if !item.kind.isEmpty { Text("· \(item.kind)") }
                }
                .font(.caption2).foregroundStyle(store.theme.accent)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                .padding(.top, 12)
        }
        .padding(13)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        async let gradesResponse = try? store.api.ed("grades", headers: ["filter": "true"])
        async let averagesResponse = try? store.api.ed("averages")
        async let homeworkResponse = try? store.api.ed("homeworks", headers: ["filter": "true"])
        let (grades, averagesPayload, homeworkPayload) = await (gradesResponse, averagesResponse, homeworkResponse)
        guard store.api.isCurrentAccount else { return }
        guard grades != nil || homeworkPayload != nil else {
            error = "Vérifiez la connexion ÉcoleDirecte puis réessayez."
            return
        }

        if let grades, !J.bool(grades, "qcm_required") { marks = parseMarks(grades) }
        if let averagesPayload, !J.bool(averagesPayload, "qcm_required") {
            averages = terms.compactMap { key, label in
                guard let period = J.dict(averagesPayload[key]),
                      let value = period["moyenne_generale"] as? NSNumber,
                      value.doubleValue.isFinite else { return nil }
                return MacSchoolAverage(id: key, label: label,
                                        value: value.doubleValue.formatted(.number.precision(.fractionLength(0...2))))
            }
        }
        if let homeworkPayload, !J.bool(homeworkPayload, "qcm_required") {
            homeworks = parseHomeworks(homeworkPayload)
        }
        loaded = true
        if selectedDay != "all", !dayOptions.contains(where: { $0.key == selectedDay }) { selectedDay = "all" }
    }

    private func parseMarks(_ tree: [String: Any]) -> [MacSchoolMark] {
        var result: [MacSchoolMark] = []
        for (term, label) in terms {
            guard let subjects = J.dict(tree[term]) else { continue }
            for (subject, rows) in subjects {
                for row in J.array(rows) {
                    let raw = J.str(row, "note")
                    let scale = J.str(row, "noteSur")
                    let value = normalizedScore(raw, scale: scale)
                    result.append(MacSchoolMark(
                        subject: subject,
                        title: J.str(row, "titre").isEmpty ? "Évaluation" : J.str(row, "titre"),
                        value: value,
                        rawValue: raw,
                        scale: scale,
                        date: J.str(row, "date"),
                        period: label,
                        coefficient: J.str(row, "coefficient"),
                        isNonSignificant: J.bool(row, "significatif"),
                        classAverage: J.str(row, "moyenne"),
                        classMin: J.str(row, "min"),
                        classMax: J.str(row, "max"),
                        enteredAt: J.str(row, "dateSaisie"),
                        comment: J.str(row, "commentaire"),
                        source: J.str(row, "source") == "manual" ? "Lumaris" : "ÉcoleDirecte"
                    ))
                }
            }
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0.id).inserted }
    }

    private func normalizedScore(_ raw: String, scale: String) -> String {
        let value = Double(raw.replacingOccurrences(of: ",", with: "."))
        let denominator = Double(scale.replacingOccurrences(of: ",", with: "."))
        guard let value, let denominator, denominator > 0 else { return raw }
        return String(format: "%.1f/20", value / denominator * 20).replacingOccurrences(of: ".", with: ",")
    }

    private func parseHomeworks(_ payload: [String: Any]) -> [MacSchoolHomework] {
        guard let byDate = J.dict(payload["data"]) else { return [] }
        var result: [MacSchoolHomework] = []
        for (date, rows) in byDate {
            for row in J.array(rows) where !J.bool(row, "fait") && !J.bool(row, "effectue") {
                let nested = J.dict(row["aFaire"]) ?? [:]
                if J.bool(nested, "fait") { continue }
                let title = firstText(row, ["title", "titre", "intitule", "devoir"])
                    ?? firstText(nested, ["devoir", "intitule", "titre"]) ?? "Devoir"
                let subject = readableSubject(row) ?? readableSubject(nested) ?? ""
                let content = cleanContent(firstText(nested, ["contenu"])
                    ?? firstText(J.dict(nested["contenuDeSeance"]) ?? [:], ["contenu"])
                    ?? firstText(J.dict(row["contenuDeSeance"]) ?? [:], ["contenu"])
                    ?? firstText(row, ["contenu", "content"]) ?? "")
                let kind = readableValue(row["typeDevoir"]) ?? readableValue(row["type"])
                    ?? readableValue(row["nature"]) ?? ""
                result.append(MacSchoolHomework(title: title, subject: subject,
                                                date: MacSchoolDate.parse(date), content: content, kind: kind))
            }
        }
        return result
    }

    private func firstText(_ row: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = row[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private func readableSubject(_ row: [String: Any]) -> String? {
        if let subject = row["matiere"] as? [String: Any],
           let value = firstText(subject, ["libelle", "nom"]) { return value }
        return firstText(row, ["matiereEnseignee", "matiereEnseignement", "subject", "matiere"])
    }

    private func readableValue(_ value: Any?) -> String? {
        if let value = value as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return value }
        if let object = J.dict(value), let text = firstText(object, ["libelle", "nom", "titre", "name"]) { return text }
        return nil
    }

    private func cleanContent(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 8, !value.contains(where: \.isWhitespace),
           value.range(of: #"^[A-Za-z0-9+/_=-]+$"#, options: .regularExpression) != nil {
            let normalized = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let padded = normalized + String(repeating: "=", count: (4 - normalized.count % 4) % 4)
            if let data = Data(base64Encoded: padded), let decoded = String(data: data, encoding: .utf8),
               !decoded.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && ![9, 10, 13].contains($0.value) }) {
                value = decoded
            }
        }
        value = value.replacingOccurrences(of: #"(?i)<\s*br\s*/?\s*>|</\s*(p|div|li)\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        for (entity, replacement) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            value = value.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        return value.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

private struct MacMarkDetailSheet: View {
    let mark: MacSchoolMark
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(mark.subject.isEmpty ? "Sans matière" : mark.subject)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        Text(mark.title).font(.largeTitle.bold())
                        Text(mark.value.isEmpty ? "Résultat indisponible" : mark.value)
                            .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        row("Date", mark.dateLabel)
                        row("Période", mark.period)
                        row("Note d’origine", [mark.rawValue, mark.scale.isEmpty ? nil : "/ \(mark.scale)"]
                            .compactMap { $0 }.joined(separator: " "))
                        row("Coefficient", mark.coefficient)
                        row("Prise en compte", mark.isNonSignificant ? "Non comptée dans la moyenne" : "Comptée")
                        row("Moyenne de classe", mark.classAverage)
                        row("Minimum de classe", mark.classMin)
                        row("Maximum de classe", mark.classMax)
                        row("Saisie le", MacSchoolDate.display(mark.enteredAt))
                        row("Source", mark.source)
                    }
                    .padding(.horizontal, 16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if !mark.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Commentaire").font(.headline)
                            Text(mark.comment).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                .padding(24)
            }
            .navigationTitle("Détail de la note")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
        .frame(minWidth: 500, minHeight: 420)
    }

    @ViewBuilder private func row(_ title: String, _ value: String) -> some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LabeledContent(title, value: value)
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) { Rectangle().fill(AppTheme.uiLine).frame(height: 0.5) }
        }
    }
}

private struct MacHomeworkDetailSheet: View {
    let item: MacSchoolHomework
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        Label(item.subject.isEmpty ? "Sans matière" : item.subject, systemImage: "books.vertical.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        Text(item.title).font(.largeTitle.bold())
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        LabeledContent("À rendre", value: item.date?.formatted(date: .long, time: .omitted) ?? "Sans date")
                            .padding(.vertical, 11)
                        if !item.kind.isEmpty { LabeledContent("Type", value: item.kind).padding(.vertical, 11) }
                    }
                    .padding(.horizontal, 16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Contenu du devoir").font(.headline)
                        Text(item.content.isEmpty ? "ÉcoleDirecte n’a pas transmis de contenu pour ce devoir." : item.content)
                            .foregroundStyle(item.content.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(24)
            }
            .navigationTitle("Détail du devoir")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
        .frame(minWidth: 540, minHeight: 420)
    }
}
