import SwiftUI

// MARK: - Outils — calculatrice + convertisseur (mirrors account-pages/tools)

struct ToolsView: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                    tool("Calculatrice", icon: "plus.forwardslash.minus", tint: .orange) {
                        CalculatorPane(store: store).navigationTitle("Calculatrice")
                    }
                    tool("Conversion", icon: "arrow.left.arrow.right", tint: .blue) {
                        ConverterPane(store: store).navigationTitle("Conversion")
                    }
                    tool("Traducteur", icon: "globe.americas.fill", tint: .purple) {
                        MacTranslatorView(store: store).navigationTitle("Traducteur")
                    }
                    tool("Grapheur", icon: "chart.xyaxis.line", tint: .mint) {
                        MacGrapherView(store: store).navigationTitle("Grapheur")
                    }
                    tool("Pomodoro", icon: "timer", tint: .pink) {
                        MacPomodoroView(store: store).navigationTitle("Pomodoro")
                    }
                }
                .padding(22)
            }
            .background { store.theme.backgroundView() }
            .navigationTitle("Outils")
        }
    }

    private func tool<Destination: View>(_ title: String, icon: String, tint: Color,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 46, height: 46)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(toolSubtitle(title)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func toolSubtitle(_ title: String) -> String {
        switch title {
        case "Calculatrice": "Calculs et historique synchronisé"
        case "Conversion": "Unités, grandeurs et devises"
        case "Traducteur": "Traduction sur Mac ou avec Gemini"
        case "Grapheur": "Fonctions, suites, dérivées et intégrales"
        default: "Séances de concentration et pauses"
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
        if ["÷", "×", "−", "+", "%"].contains(k) { return Color.white.opacity(0.2) }
        return Color.white.opacity(0.1)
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
    @State private var converting = false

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
        Form {
            Section("Type") {
                Picker("Type", selection: $type) {
                    ForEach(types, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: type) { _, t in
                    let list = units[t] ?? []
                    from = list.first?.0 ?? ""
                    to = list.count > 1 ? list[1].0 : list.first?.0 ?? ""
                    result = nil
                }
            }

            Section("Valeur") {
                TextField("Valeur", text: $valueText)
                HStack {
                    Picker("De", selection: $from) {
                        ForEach(units[type] ?? [], id: \.0) { Text("\($0.1) (\($0.0))").tag($0.0) }
                    }
                    Button {
                        swap(&from, &to)
                        result = nil
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }
                    Picker("Vers", selection: $to) {
                        ForEach(units[type] ?? [], id: \.0) { Text("\($0.1) (\($0.0))").tag($0.0) }
                    }
                }
                Button("Convertir") { Task { await convert() } }
                    .disabled(converting || Double(valueText) == nil || from.isEmpty || to.isEmpty)
                if let result {
                    Text("= \(result)").font(.headline).foregroundStyle(store.theme.accent)
                }
            }
        }
        .frostedScrollSurface()
    }

    private func convert() async {
        guard let value = Double(valueText.replacingOccurrences(of: ",", with: ".")) else { return }
        converting = true
        defer { converting = false }
        result = try? await store.api.convert(type: type, value: value, from: from, to: to)
    }
}
