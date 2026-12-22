import SwiftUI

// MARK: - Outils — calculatrice, convertisseur et minuteur (mirrors account-pages/tools)

struct ToolsView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var section = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GlassPicker(items: [
                    (icon: nil, title: "Calculatrice"),
                    (icon: nil, title: "Conversion"),
                    (icon: nil, title: "Pomodoro"),
                ], selection: $section, accent: store.theme.accent)
                .padding(.horizontal)
                .padding(.vertical, 10)
                if section == 0 {
                    CalculatorPane(store: store)
                } else if section == 1 {
                    ConverterPane(store: store)
                } else {
                    FocusPane(account: store.api.auth.username ?? "anonymous", accent: store.theme.accent)
                }
            }
                        .background { store.theme.backgroundView() }
            .navigationTitle("Outils")
        }
    }
}

// MARK: - Pomodoro

private struct FocusPane: View {
    private let accent: Color
    @AppStorage private var resting: Bool
    @AppStorage private var deadline: Double
    @AppStorage private var remaining: Double

    init(account: String, accent: Color) {
        self.accent = accent
        let key = "pomodoro.\(account)."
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
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Picker("Minuteur", selection: Binding(get: { resting }, set: { rest in
                    if rest != resting { reset(rest: rest) }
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
                }
                Button("Réinitialiser") { reset(rest: resting) }
                    .tint(accent)
            }
            .padding(22)
        }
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
        ["=", "±", "π", "√"],
    ]

    var body: some View {
        VStack(spacing: 12) {
            // Display
            VStack(alignment: .trailing, spacing: 4) {
                Text(expression.isEmpty ? "0" : expression)
                    .font(.system(size: 40, weight: .light, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 20)
                if !history.isEmpty {
                    let last = history[0]
                    Text("= \(J.str(last, "result"))  •  \(J.str(last, "calculation"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 20)
                }
            }
            .padding(.vertical, 16)
            .liquidGlass()
            .padding(.horizontal)

            // Keypad
            VStack(spacing: 10) {
                ForEach(keys.indices, id: \.self) { r in
                    HStack(spacing: 10) {
                        ForEach(keys[r], id: \.self) { k in
                            Button { press(k) } label: {
                                Text(k)
                                    .font(.title3.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 56)
                                    .background(keyColor(k))
                                    .foregroundStyle(keyForeground(k))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal)

            // History
            if !history.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 6) {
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
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .liquidGlass()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .task { history = (try? await store.api.calcHistory()) ?? [] }
    }

    private func keyColor(_ k: String) -> Color {
        if k == "=" { return store.theme.accent }
        if ["÷", "×", "−", "+", "%"].contains(k) { return Color(.tertiarySystemFill) }
        return Color(.secondarySystemFill)
    }

    private func keyForeground(_ k: String) -> Color {
        if k == "=" { return .white }
        if ["C", "⌫"].contains(k) { return .red }
        return .primary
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
    @State private var type = "length"
    @State private var from = "meter"
    @State private var to = "kilometer"
    @State private var valueText = "1"
    @State private var result: String?
    @State private var resultText = ""
    @State private var converting = false
    @State private var convertTask: Task<Void, Never>?

    private let types: [(String, String)] = [
        ("length", "Longueur"), ("volume", "Volume"),
        ("capacity", "Capacité"), ("currency", "Devise"),
    ]

    private let units: [String: [(String, String)]] = [
        "length": [("meter", "m"), ("kilometer", "km"), ("centimeter", "cm"),
                   ("millimeter", "mm"), ("micrometer", "µm"), ("inch", "in"),
                   ("foot", "ft"), ("yard", "yd"), ("mile", "mi"),
                   ("nautical-mile", "nmi"), ("light-year", "al"), ("parsec", "pc")],
        "volume": [("liter", "L"), ("milliliter", "mL"), ("cubic-meter", "m³"),
                   ("cubic-centimeter", "cm³"), ("gallon-us", "gal US"),
                   ("gallon-uk", "gal UK"), ("pint-us", "pt US"), ("quart-us", "qt US"),
                   ("cup-us", "cup US"), ("tablespoon-us", "c. à s."), ("teaspoon-us", "c. à c."),
                   ("fluid-ounce-us", "fl oz US"), ("barrel", "baril")],
        "capacity": [("liter", "L"), ("milliliter", "mL"), ("cubic-meter", "m³"),
                     ("gallon-us", "gal US"), ("gallon-uk", "gal UK"), ("pint-us", "pt US"),
                     ("quart-us", "qt US"), ("cup-us", "cup US"), ("decaliter", "daL"),
                     ("hectoliter", "hL"), ("kiloliter", "kL"), ("peck", "pichet"), ("bushel", "boisseau")],
        "currency": [("EUR", "€"), ("USD", "$"), ("GBP", "£"), ("CHF", "CHF"),
                     ("JPY", "¥"), ("CAD", "CA$"), ("AUD", "A$"), ("CNY", "¥ CN"),
                     ("INR", "₹"), ("BRL", "R$"), ("MXN", "MX$"), ("TRY", "₺")],
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Types — pastilles .st-conv-type du site.
                FlowLayout(spacing: 7) {
                    ForEach(types, id: \.0) { t in
                        Button {
                            type = t.0
                            let list = units[t.0] ?? []
                            from = list.first?.0 ?? ""
                            to = list.count > 1 ? list[1].0 : list.first?.0 ?? ""
                            result = nil
                            resultText = ""
                            scheduleConvert()
                        } label: {
                            Text(t.1)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(type == t.0 ? AppTheme.uiAccent.opacity(0.14) : AppTheme.uiPanel,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(type == t.0 ? AppTheme.uiAccent.opacity(0.35) : AppTheme.uiLine,
                                            lineWidth: 1))
                                .foregroundStyle(type == t.0 ? AppTheme.uiAccent : Color.secondary)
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
        .scrollContentBackground(.hidden)
        .task { scheduleConvert() }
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
            ForEach(units[type] ?? [], id: \.0) { u in
                Text("\(u.0) (\(u.1))").tag(u.0)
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
            let fLabel = units[type]?.first { $0.0 == from }?.1 ?? from
            let tLabel = units[type]?.first { $0.0 == to }?.1 ?? to
            resultText = "\(valueText) \(fLabel) = \(r) \(tLabel)"
        } catch {
            result = nil
            resultText = "Échec de la conversion"
        }
    }
}
