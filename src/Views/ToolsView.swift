import SwiftUI

// MARK: - Outils — tuiles comme « Autres », chaque outil est une page poussée

struct ToolsView: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    toolLink(icon: "plus.forwardslash.minus", title: "Calculatrice", tint: .orange) {
                        CalculatorPane(store: store)
                            .navigationTitle("Calculatrice")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    toolLink(icon: "arrow.left.arrow.right", title: "Conversion", tint: AppTheme.uiAccent) {
                        ConverterPane(store: store)
                            .navigationTitle("Conversion")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    toolLink(icon: "timer", title: "Pomodoro", tint: .pink) {
                        FocusPane(store: store)
                    }
                    toolLink(icon: "globe", title: "Traducteur", tint: .purple) {
                        TranslatorPane(store: store)
                    }
                    toolLink(icon: "chart.xyaxis.line", title: "Grapheur", tint: .mint) {
                        GrapherPane(store: store)
                    }
                }
                .padding(16)
            }
            .background { store.theme.backgroundView() }
            .navigationTitle("Outils")
        }
    }

    /// Tuile outil : même carte que « Autres » — squircle teinté + libellé.
    private func toolLink<Destination: View>(icon: String, title: String, tint: Color,
                                             @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 50, height: 50)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(tint.opacity(0.3), lineWidth: 1)
                    }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 8)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(AppTheme.uiLine, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pomodoro

struct FocusPane: View {
    @ObservedObject var store: WorkspaceStore
    private var accent: Color { store.theme.accent }
    @AppStorage private var resting: Bool
    @AppStorage private var deadline: Double
    @AppStorage private var remaining: Double

    init(store: WorkspaceStore) {
        _store = ObservedObject(wrappedValue: store)
        let key = "pomodoro.\(store.api.auth.username ?? "anonymous")."
        _resting = AppStorage(wrappedValue: false, key + "resting")
        _deadline = AppStorage(wrappedValue: 0.0, key + "deadline")
        _remaining = AppStorage(wrappedValue: 1500.0, key + "remaining")
    }

    private var duration: Double { resting ? 300 : 1500 }

    private func timeLeft(at date: Date) -> Double {
        guard deadline > 0 else { return remaining }
        return max(0, min(duration, deadline - date.timeIntervalSince1970))
    }

    private func reset(rest: Bool) {
        deadline = 0
        resting = rest
        remaining = rest ? 300 : 1500
    }

    private func syncLiveActivity() {
        let end = deadline > 0 ? Date(timeIntervalSince1970: deadline) : nil
        let isBreak = resting
        let seconds = duration
        Task {
            await LiveActivityManager.syncPomodoro(isBreak: isBreak, deadline: end, duration: seconds)
        }
    }

    private func toggle() {
        let now = Date()
        let left = timeLeft(at: now)
        if left <= 0 {
            reset(rest: !resting)
            deadline = now.timeIntervalSince1970 + duration
        } else if deadline > 0 {
            remaining = left
            deadline = 0
        } else {
            deadline = now.timeIntervalSince1970 + remaining
        }
        syncLiveActivity()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Picker("Minuteur", selection: Binding(get: { resting }, set: { rest in
                    if rest != resting {
                        reset(rest: rest)
                        syncLiveActivity()
                    }
                })) {
                    Text("Travail · 25 min").tag(false)
                    Text("Pause · 5 min").tag(true)
                }
                .pickerStyle(.segmented)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = timeLeft(at: context.date)
                    let seconds = Int(ceil(left))
                    let finished = seconds == 0
                    VStack(spacing: 22) {
                        ZStack {
                            Circle().stroke(accent.opacity(0.13), lineWidth: 10)
                            Circle().trim(from: 0, to: left / duration)
                                .stroke(accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                                .font(.system(size: 60, weight: .medium, design: .rounded))
                                .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                                .accessibilityLabel("\(seconds / 60) minutes et \(seconds % 60) secondes")
                        }
                        .aspectRatio(1, contentMode: .fit).frame(maxWidth: 270)
                        .padding(.horizontal, 12)
                        Text(finished ? (resting ? "Pause terminée." : "Séance terminée.")
                             : (resting ? "Posez les yeux loin de l’écran." : "Concentrez-vous sur une seule tâche."))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        let action = finished ? (resting ? "Travailler" : "Lancer la pause")
                            : deadline > 0 ? "Suspendre" : left < duration ? "Reprendre" : "Démarrer"
                        Button(action, action: toggle)
                            .buttonStyle(.borderedProminent).controlSize(.large).tint(accent)
                    }
                    .onChange(of: finished) { _, isFinished in
                        if isFinished { syncLiveActivity() }
                    }
                }
                Button("Réinitialiser") {
                    reset(rest: resting)
                    syncLiveActivity()
                }
                    .tint(accent)
            }
            .padding(22)
        }
        .scrollContentBackground(.hidden)
        .background { store.theme.backgroundView() }
        .navigationTitle("Pomodoro")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { syncLiveActivity() }
    }
}

// MARK: - Calculatrice

struct CalculatorPane: View {
    @ObservedObject var store: WorkspaceStore
    @State private var expression = ""
    @State private var history: [[String: Any]] = []

    private let keys: [[String]] = [
        ["C", "⌫", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["0", ".", "(", ")"],
        ["±", "π", "√", "="],
    ]

    /// Teinte menthe des touches « fonction » — #b8f4d9 du site.
    private let functionTint = Color(.sRGB, red: 0.72, green: 0.96, blue: 0.85)

    private func isOperator(_ k: String) -> Bool { ["÷", "×", "−", "+"].contains(k) }
    private func isFunction(_ k: String) -> Bool { ["C", "⌫", "%", "±", "π", "√", "(", ")"].contains(k) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Display — .calculator-display : panneau surface, résultat + dernière expression.
                VStack(alignment: .trailing, spacing: 4) {
                    if !history.isEmpty {
                        let last = history[0]
                        Text("= \(J.str(last, "result"))  ·  \(J.str(last, "calculation"))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    Text(expression.isEmpty ? "0" : expression)
                        .font(.system(size: 40, weight: .light, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))

                // Keypad — .calc-btn du site : surface + bordure, opérateurs accent-soft.
                VStack(spacing: 8) {
                    ForEach(keys.indices, id: \.self) { r in
                        HStack(spacing: 8) {
                            ForEach(keys[r], id: \.self) { k in
                                Button { press(k) } label: {
                                    Text(k)
                                        .font(.title3.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 56)
                                        .background(keyBackground(k), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(keyBorder(k), lineWidth: 1))
                                        .foregroundStyle(keyForeground(k))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Historique — .calculator-history-container : panneau avec en-tête.
                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Historique")
                                .font(.headline)
                            Spacer()
                            Button("Effacer") {
                                history = []
                                Task { try? await store.api.calcHistoryClear() }
                            }
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(AppTheme.uiAccent)
                        }
                        ForEach(history.indices.prefix(30), id: \.self) { i in
                            let h = history[i]
                            Button {
                                expression = J.str(h, "result")
                            } label: {
                                HStack {
                                    Text(J.str(h, "calculation")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                    Text("= \(J.str(h, "result"))").font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
                }
            }
            .padding(16)
        }
        .scrollContentBackground(.hidden)
        .background { store.theme.backgroundView() }
        .task { history = (try? await store.api.calcHistory()) ?? [] }
    }

    private func keyBackground(_ k: String) -> Color {
        if k == "=" { return AppTheme.uiAccent }
        if isOperator(k) { return AppTheme.uiAccent.opacity(0.14) }
        return AppTheme.uiPanel
    }

    private func keyBorder(_ k: String) -> Color {
        if k == "=" { return AppTheme.uiAccent.opacity(0.4) }
        if isOperator(k) { return AppTheme.uiAccent.opacity(0.3) }
        return AppTheme.uiLine
    }

    private func keyForeground(_ k: String) -> Color {
        if k == "=" { return .white }
        if ["C", "⌫"].contains(k) { return .red }
        if isFunction(k) { return functionTint }
        return Color.primary
    }

    private func press(_ k: String) {
        switch k {
        case "C": expression = ""
        case "⌫": if !expression.isEmpty { expression.removeLast() }
        case "±": expression = expression.hasPrefix("-") ? String(expression.dropFirst()) : "-" + expression
        case "π": expression += "π"
        case "√": expression += "√("
        case "=": evaluate()
        default: expression += k
        }
    }

    /// Minimal safe evaluator: + − × ÷ % parentheses, π, √, unary minus.
    private func evaluate() {
        var expr = expression
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "3.141592653589793")
        // √(x) → sqrt(x) via NSExpression-compatible trick: replace √( with sqrt(
        expr = expr.replacingOccurrences(of: "√(", with: "sqrt(")
        guard !expr.isEmpty else { return }
        let sanitized = expr.replacingOccurrences(of: " ", with: "")
        guard sanitized.range(of: #"^[0-9+\-*/().a-z]+$"#, options: .regularExpression) != nil else { return }
        let nsExpr = NSExpression(format: sanitized)
        if let result = nsExpr.expressionValue(with: nil, context: nil) as? NSNumber {
            let value = result.doubleValue
            guard value.isFinite else { return }
            let text = value == value.rounded() && abs(value) < 1e15
                ? String(Int64(value))
                : String(format: "%.10g", value)
            let calc = expression
            expression = text
            history.insert(["calculation": calc, "result": text,
                            "timestamp": ISO8601DateFormatter().string(from: Date())], at: 0)
            Task { try? await store.api.calcHistoryAdd(calculation: calc, result: text) }
        }
    }
}

// MARK: - Convertisseur

struct ConverterPane: View {
    @ObservedObject var store: WorkspaceStore
    @State private var catalog: [ConvertType] = []
    @State private var catalogFailed = false
    @State private var type = ""
    @State private var from = ""
    @State private var to = ""
    @State private var valueText = "1"
    @State private var result: String?
    @State private var resultText = ""
    @State private var converting = false
    @State private var convertTask: Task<Void, Never>?

    private var typeDef: ConvertType? { catalog.first { $0.key == type } }
    private var unitList: [ConvertUnit] { typeDef?.units ?? [] }

    var body: some View {
        ScrollView {
            if catalogFailed {
                ContentUnavailableView("Unités indisponibles",
                                       systemImage: "wifi.exclamationmark",
                                       description: Text("Impossible de charger le catalogue de conversion."))
                    .padding(.top, 60)
            } else if catalog.isEmpty {
                ProgressView().padding(.top, 60)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    // Catégories — pastilles .st-conv-type du site.
                    FlowLayout(spacing: 7) {
                        ForEach(catalog) { t in
                            Button {
                                selectType(t.key)
                            } label: {
                                Text(t.label)
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(type == t.key ? AppTheme.uiAccent.opacity(0.14) : AppTheme.uiPanel,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(type == t.key ? AppTheme.uiAccent.opacity(0.35) : AppTheme.uiLine,
                                                lineWidth: 1))
                                    .foregroundStyle(type == t.key ? AppTheme.uiAccent : Color.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Grille De ⇄ Vers — .st-conv-grid du site.
                    HStack(alignment: .bottom, spacing: 10) {
                        convGroup(label: "De", isResult: false)
                        Button {
                            swap(&from, &to)
                            scheduleConvert()
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.uiAccent)
                                .frame(width: 38, height: 38)
                                .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        convGroup(label: "Vers", isResult: true)
                    }

                    // Ligne résultat — .st-conv-result du site.
                    Text(resultText)
                        .font(.callout)
                        .foregroundStyle(AppTheme.uiAccent)
                        .frame(minHeight: 18, alignment: .leading)
                }
                .padding(16)
            }
        }
        .scrollContentBackground(.hidden)
        .background { store.theme.backgroundView() }
        .task { await loadCatalog() }
    }

    private func selectType(_ key: String) {
        type = key
        let list = unitList
        from = list.first?.unitId ?? ""
        to = list.count > 1 ? list[1].unitId : list.first?.unitId ?? ""
        result = nil
        resultText = ""
        scheduleConvert()
    }

    private func loadCatalog() async {
        do {
            catalog = try await store.api.convertCatalog()
            if let first = catalog.first {
                type = first.key
                from = first.units.first?.unitId ?? ""
                to = first.units.count > 1 ? first.units[1].unitId : first.units.first?.unitId ?? ""
                scheduleConvert()
            } else {
                catalogFailed = true
            }
        } catch {
            catalogFailed = true
        }
    }

    /// Groupe « De » / « Vers » — label + champ valeur + select unité,
    /// comme .st-conv-group (input/select panel + bordure --line).
    private func convGroup(label: String, isResult: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if isResult {
                Text(result ?? "—")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
            } else {
                TextField("Valeur", text: $valueText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .onChange(of: valueText) { _, _ in scheduleConvert() }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
            }
            unitPicker(isResult ? $to : $from)
                .onChange(of: isResult ? to : from) { _, _ in scheduleConvert() }
        }
        .frame(maxWidth: .infinity)
    }

    /// Select d'unité — .st-conv-group select : panel + bordure, menu.
    private func unitPicker(_ selection: Binding<String>) -> some View {
        Picker("Unité", selection: selection) {
            ForEach(unitList) { u in
                Text(u.label).tag(u.unitId)
            }
        }
        .pickerStyle(.menu)
        .font(.system(size: 13, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
    }

    /// Conversion live comme le site — debounce pour ne pas spammer l'API.
    private func scheduleConvert() {
        convertTask?.cancel()
        convertTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await convert()
        }
    }

    private func convert() async {
        guard let value = Double(valueText.replacingOccurrences(of: ",", with: ".")), !from.isEmpty, !to.isEmpty else {
            result = nil
            resultText = ""
            return
        }
        converting = true
        defer { converting = false }
        do {
            let r = try await store.api.convert(type: type, value: value, from: from, to: to)
            result = r
            let fLabel = unitList.first { $0.unitId == from }?.label ?? from
            let tLabel = unitList.first { $0.unitId == to }?.label ?? to
            resultText = "\(valueText) \(fLabel) = \(r) \(tLabel)"
        } catch {
            result = nil
            resultText = "Échec de la conversion"
        }
    }
}

// MARK: - Traducteur

struct TranslatorPane: View {
    @ObservedObject var store: WorkspaceStore
    @State private var source = ""
    @State private var target = "anglais"
    @State private var output = ""
    @State private var translating = false
    @State private var error: String?
    /// Une seule conversation « Traducteur » par appareil — pas de spam
    /// dans l'historique IA.
    @AppStorage("translator.conversationId") private var conversationId = ""

    /// (clé picker, nom pour le prompt IA)
    private let languages: [(String, String)] = [
        ("français", "français"), ("anglais", "anglais"), ("espagnol", "espagnol"),
        ("allemand", "allemand"), ("italien", "italien"), ("portugais", "portugais"),
        ("néerlandais", "néerlandais"), ("polonais", "polonais"),
        ("suédois", "suédois"), ("danois", "danois"), ("norvégien", "norvégien"),
        ("finnois", "finnois"), ("turc", "turc"), ("russe", "russe"),
        ("ukrainien", "ukrainien"), ("arabe", "arabe"), ("hébreu", "hébreu"),
        ("persan", "persan"), ("chinois", "chinois simplifié"), ("japonais", "japonais"),
        ("coréen", "coréen"), ("vietnamien", "vietnamien"), ("thaï", "thaï"),
        ("latin", "latin"), ("espéranto", "espéranto"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Texte source
                TextEditor(text: $source)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 120)
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))

                // Langues + action
                HStack(spacing: 10) {
                    languagePicker(title: "Vers", selection: $target)
                    Button {
                        Task { await translate() }
                    } label: {
                        if translating {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.uiAccent)
                    .disabled(source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translating)
                }

                if let error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                // Résultat
                if !output.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Traduction").font(.headline)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = output
                            } label: {
                                Label("Copier", systemImage: "doc.on.doc")
                                    .font(.callout.weight(.semibold))
                            }
                            .foregroundStyle(AppTheme.uiAccent)
                        }
                        Text(output)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(14)
                    .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
                }
            }
            .padding(16)
        }
        .scrollContentBackground(.hidden)
        .background { store.theme.backgroundView() }
        .navigationTitle("Traducteur")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func languagePicker(title: String, selection: Binding<String>) -> some View {
        Menu {
            ForEach(languages, id: \.0) { lang in
                Button(lang.0) { selection.wrappedValue = lang.0 }
            }
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(selection.wrappedValue)
                    .font(.system(size: 14, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        }
    }

    private func translate() async {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !translating else { return }
        translating = true
        error = nil
        defer { translating = false }
        do {
            if conversationId.isEmpty {
                conversationId = UUID().uuidString
            }
            let prompt = """
            Traduis le texte suivant en \(target). Réponds UNIQUEMENT avec la traduction, \
            sans commentaire, sans guillemets ni préambule.

            \(text)
            """
            let (reply, _) = try await store.api.aiChat(
                prompt: prompt, category: "basic",
                conversationId: conversationId,
                conversationName: "Traducteur")
            output = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            self.error = "Traduction impossible pour le moment."
        }
    }
}

// MARK: - Grapheur

/// Outil en cours de développement — page volontairement vide pour l'instant.
struct GrapherPane: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        Color.clear
            .background { store.theme.backgroundView() }
            .navigationTitle("Grapheur")
            .navigationBarTitleDisplayMode(.inline)
    }
}
