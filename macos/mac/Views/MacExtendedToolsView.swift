import SwiftUI
import UniformTypeIdentifiers
import WidgetKit
import AppKit
#if canImport(Translation)
import Translation
#endif

private let macGraphColors = ["#61e3ff", "#c0a1ff", "#ffc36f", "#67e8b3", "#ff87ac", "#a9baff", "#e2e980", "#ff9479"]

// MARK: - Translation

private let macLanguages: [(String, String)] = [
    ("en", "Anglais"), ("fr", "Français"), ("es", "Espagnol"), ("de", "Allemand"), ("it", "Italien"),
    ("pt", "Portugais"), ("nl", "Néerlandais"), ("pl", "Polonais"), ("ru", "Russe"), ("uk", "Ukrainien"),
    ("ar", "Arabe"), ("zh", "Chinois"), ("ja", "Japonais"), ("ko", "Coréen"), ("hi", "Hindi"),
    ("tr", "Turc"), ("el", "Grec"), ("la", "Latin"), ("he", "Hébreu"), ("sv", "Suédois"),
    ("da", "Danois"), ("no", "Norvégien"), ("fi", "Finnois"), ("cs", "Tchèque"), ("sk", "Slovaque"),
    ("ro", "Roumain"), ("hu", "Hongrois"), ("bg", "Bulgare"), ("hr", "Croate"), ("sr", "Serbe"),
    ("id", "Indonésien"), ("ms", "Malais"), ("th", "Thaï"), ("vi", "Vietnamien"), ("ca", "Catalan"),
    ("eu", "Basque"), ("gl", "Galicien"), ("fa", "Persan"), ("ur", "Ourdou"), ("bn", "Bengali"),
    ("ta", "Tamoul"), ("te", "Télougou"), ("sw", "Swahili"), ("et", "Estonien"), ("lv", "Letton"), ("lt", "Lituanien")
]

private struct MacTranslatorModel: Identifiable {
    let id: String
    let label: String
}

private struct MacGraphSubject: Identifiable {
    let id: Int
    let name: String
}

private struct MacTranslationRequest: Equatable {
    let id = UUID()
    let text: String
    let target: String
}

#if canImport(Translation)
/// Isolé dans un modificateur : une propriété stockée ne peut pas être réservée
/// à macOS 15 dans une vue qui prend en charge macOS 14.
@available(macOS 15.0, *)
private struct MacLocalTranslation: ViewModifier {
    let request: MacTranslationRequest?
    let completion: (MacTranslationRequest, String?) -> Void
    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .translationTask(configuration) { session in
                guard let request else { return }
                let response = try? await session.translate(request.text)
                completion(request, response?.targetText)
            }
            .onChange(of: request) { _, next in
                guard let next else { return }
                let language = Locale.Language(identifier: next.target)
                if configuration?.target == language {
                    configuration?.invalidate()
                } else {
                    configuration = TranslationSession.Configuration(source: nil, target: language)
                }
            }
    }
}
#endif

struct MacTranslatorView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var provider = "browser"
    @State private var target = "fr"
    @State private var model = ""
    @State private var models: [MacTranslatorModel] = []
    @State private var source = ""
    @State private var output = ""
    @State private var busy = false
    @State private var message = "La traduction locale dépend des langues installées sur ce Mac."
    @State private var translationRequest: MacTranslationRequest?

    @ViewBuilder
    var body: some View {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            content.modifier(MacLocalTranslation(request: translationRequest) { request, text in
                guard request == translationRequest else { return }
                if let text {
                    output = text
                    message = "Traduction locale terminée."
                } else {
                    message = "Traduction locale indisponible : vérifie les langues de macOS ou choisis Gemini."
                }
                busy = false
            })
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        VStack(spacing: 0) {
            Form {
                Section("Moteur et langue") {
                    Picker("Moteur", selection: $provider) {
                        Text("Traduction intégrée à macOS").tag("browser")
                        Text("Gemini").tag("gemini")
                    }
                    Picker("Langue cible", selection: $target) {
                        ForEach(Array(macLanguages.enumerated()), id: \.offset) { item in
                            Text(item.element.1).tag(item.element.0)
                        }
                    }
                    if provider == "gemini" {
                        Picker("Modèle Gemini", selection: $model) {
                            ForEach(models, id: \.id) { Text($0.label).tag($0.id) }
                        }
                        if models.isEmpty {
                            Text("Aucun modèle Gemini n’est disponible dans la configuration de ce compte.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Enregistrer les réglages") { Task { await saveConfig() } }
                    }
                }
                Section("Texte") {
                    TextEditor(text: $source)
                        .font(.body)
                        .frame(minHeight: 160)
                        .overlay(alignment: .topLeading) {
                            if source.isEmpty { Text("Saisis ou colle le texte à traduire…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                        }
                    HStack {
                        Text("\(source.count.formatted()) / 30 000 caractères").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { source = output; output = "" } label: { Label("Inverser", systemImage: "arrow.up.arrow.down") }
                            .disabled(output.isEmpty)
                        Button { Task { await translate() } } label: {
                            if busy { ProgressView().controlSize(.small) }
                            else { Label("Traduire", systemImage: "character.book.closed") }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (provider == "gemini" && model.isEmpty))
                    }
                }
                if !output.isEmpty {
                    Section("Traduction") {
                        Text(output).font(.body).frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading).textSelection(.enabled)
                        HStack {
                            Text(provider == "gemini" ? "Texte transmis au fournisseur Gemini à la demande." : "Traité par les modèles de traduction de macOS.")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(output, forType: .string) } label: {
                                Label("Copier", systemImage: "doc.on.doc")
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .background { store.theme.backgroundView() }
        .task { await loadConfig() }
        .onChange(of: provider) { _, _ in cancelTranslation() }
        .onChange(of: target) { _, _ in cancelTranslation() }
    }

    private func cancelTranslation() {
        translationRequest = nil
        output = ""
        busy = false
    }

    private func loadConfig() async {
        do {
            let response = J.dict(try await store.api.call("api/settings/workspace", method: "GET")) ?? [:]
            let prefs = J.dict(response["prefs"]) ?? [:]
            let value = J.dict(J.dict(prefs["translation.config"])?["value"]) ?? [:]
            provider = J.str(value, "provider") == "gemini" ? "gemini" : "browser"
            let savedTarget = J.str(value, "target")
            if macLanguages.contains(where: { $0.0 == savedTarget }) { target = savedTarget }
            model = J.str(value, "model")
        } catch { message = "Réglages de traduction indisponibles pour le moment." }
        do {
            let response = J.dict(try await store.api.call("api/settings/ai-models?provider=gemini", method: "GET")) ?? [:]
            models = J.array(response["models"]).compactMap { row in
                let id = J.optStr(row, "nativeId") ?? J.optStr(row, "id") ?? ""
                guard !id.isEmpty else { return nil }
                return MacTranslatorModel(id: id, label: J.optStr(row, "label") ?? J.optStr(row, "name") ?? id)
            }
            if !models.contains(where: { $0.id == model }) { model = models.first?.id ?? "" }
        } catch { message = "Catalogue Gemini indisponible. Tu peux utiliser la traduction locale." }
    }

    private func saveConfig() async {
        do {
            _ = try await store.api.call("api/settings/workspace", method: "PUT", body: [
                "setting": "translation.config",
                "value": ["provider": provider, "model": model, "target": target]
            ])
            message = "Réglages enregistrés pour ce compte."
        } catch { message = "Enregistrement impossible : \(error.localizedDescription)" }
    }

    private func translate() async {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 30_000 else { message = "Le texte doit contenir au maximum 30 000 caractères."; return }
        busy = true
        output = ""
        if provider == "gemini" {
            message = "Traduction via Gemini…"
            defer { busy = false }
            do {
                let prompt = "Traduis en \(macLanguages.first(where: { $0.0 == target })?.1 ?? target). Préserve les formules, symboles mathématiques, noms propres et la structure. Renvoie uniquement la traduction.\n\n\(text)"
                let result = try await store.api.aiChat(prompt: prompt, model: model, category: "basic")
                output = result.text
                message = output.isEmpty ? "Gemini n’a renvoyé aucun texte." : "Traduction Gemini terminée."
            } catch { message = "Échec de la traduction : \(error.localizedDescription)" }
            return
        }
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            translationRequest = MacTranslationRequest(text: text, target: target)
        } else {
            busy = false
            message = "La traduction intégrée nécessite macOS 15. Choisis Gemini ou mets macOS à jour."
        }
        #else
        busy = false
        message = "Cette version du SDK ne fournit pas la traduction intégrée à macOS. Choisis Gemini."
        #endif
    }

}

// MARK: - Pomodoro

struct MacPomodoroView: View {
    @ObservedObject var store: WorkspaceStore
    @AppStorage private var isBreak: Bool
    @AppStorage private var deadline: Double
    @AppStorage private var remaining: Double
    private var accent: Color { store.theme.accent }

    init(store: WorkspaceStore) {
        _store = ObservedObject(wrappedValue: store)
        let key = "pomodoro.\(store.api.auth.username ?? "anonymous")."
        _isBreak = AppStorage(wrappedValue: false, key + "resting")
        _deadline = AppStorage(wrappedValue: 0, key + "deadline")
        _remaining = AppStorage(wrappedValue: 1500, key + "remaining")
    }

    private var duration: Double { isBreak ? 300 : 1500 }
    private func left(at date: Date) -> Double { deadline > 0 ? max(0, min(duration, deadline - date.timeIntervalSince1970)) : remaining }

    var body: some View {
        VStack(spacing: 22) {
            Picker("Durée", selection: $isBreak) {
                Text("Concentration · 25 min").tag(false)
                Text("Pause · 5 min").tag(true)
            }
            .pickerStyle(.segmented).frame(maxWidth: 460)
            TimelineView(PeriodicTimelineSchedule(from: .now, by: 1)) { (context: TimelineViewDefaultContext) in
                let seconds = Int(ceil(left(at: context.date)))
                VStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(accent.opacity(0.13), lineWidth: 12)
                        Circle().trim(from: 0, to: duration > 0 ? left(at: context.date) / duration : 0)
                            .stroke(accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                            .font(.system(size: 66, weight: .medium, design: .rounded)).monospacedDigit()
                    }
                    .frame(width: 260, height: 260)
                    Text(seconds == 0 ? (isBreak ? "Pause terminée" : "Séance terminée") : (isBreak ? "Respire et éloigne-toi de l’écran." : "Une tâche, une séance, sans distraction."))
                        .font(.title3).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button(deadline > 0 ? "Suspendre" : (Double(seconds) < duration ? "Reprendre" : "Démarrer")) { toggle(at: context.date) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        Button("Réinitialiser") { reset(); syncWidget() }.buttonStyle(.bordered).controlSize(.large)
                    }
                    .onChange(of: seconds == 0) { _, finished in
                        if finished, deadline > 0 {
                            deadline = 0
                            remaining = 0
                            syncWidget()
                        }
                    }
                }
            }
            Label("Le widget Mac reprend ce minuteur et ouvre directement cette vue.", systemImage: "rectangle.grid.1x2")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { store.theme.backgroundView() }
        .onAppear { syncWidget() }
        .onChange(of: isBreak) { _, _ in reset(); syncWidget() }
    }

    private func reset() { deadline = 0; remaining = isBreak ? 300 : 1500 }
    private func toggle(at now: Date) {
        let value = left(at: now)
        if value <= 0 { isBreak.toggle(); remaining = isBreak ? 300 : 1500; deadline = now.timeIntervalSince1970 + remaining }
        else if deadline > 0 { remaining = value; deadline = 0 }
        else { deadline = now.timeIntervalSince1970 + remaining }
        syncWidget()
    }
    private func syncWidget() {
        var snapshot = WidgetSnapshotStore.load() ?? WidgetSnapshot()
        let now = Date().timeIntervalSince1970
        let running = deadline > now
        let paused = deadline == 0 && remaining > 0 && remaining < duration
        let active = running || paused
        snapshot.pomodoroIsActive = active
        snapshot.pomodoroIsBreak = isBreak
        snapshot.pomodoroStart = running ? Date(timeIntervalSince1970: deadline - remaining) : nil
        snapshot.pomodoroEnd = running ? Date(timeIntervalSince1970: deadline) : nil
        snapshot.pomodoroRemaining = running ? max(0, deadline - now) : remaining
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Graph document model and evaluator

private struct MacGraphSeries: Codable, Identifiable {
    var kind: String
    var name: String
    var color: String
    var visible: Bool
    var expr: String
    var xExpr: String? = nil
    var start: Double? = nil
    var end: Double? = nil
    var initial: Double? = nil
    var points: [[Double]]? = nil
    var mode: String? = nil
    var fit: String? = nil
    var id: String { name + color + kind }

    enum CodingKeys: String, CodingKey { case kind, name, color, visible, expr, xExpr, start, end, initial, points, mode, fit }

    init(kind: String, name: String, color: String, visible: Bool, expr: String,
         xExpr: String? = nil, start: Double? = nil, end: Double? = nil,
         initial: Double? = nil, points: [[Double]]? = nil, mode: String? = nil, fit: String? = nil) {
        self.kind=kind; self.name=name; self.color=color; self.visible=visible; self.expr=expr
        self.xExpr=xExpr; self.start=start; self.end=end; self.initial=initial
        self.points=points; self.mode=mode; self.fit=fit
    }

    init(from decoder: Decoder) throws {
        let container=try decoder.container(keyedBy:CodingKeys.self)
        kind=try container.decode(String.self,forKey:.kind)
        name=try container.decode(String.self,forKey:.name)
        color=try container.decode(String.self,forKey:.color)
        visible=try container.decode(Bool.self,forKey:.visible)
        expr=try container.decodeIfPresent(String.self,forKey:.expr) ?? ""
        xExpr=try container.decodeIfPresent(String.self,forKey:.xExpr)
        start=try container.decodeIfPresent(Double.self,forKey:.start)
        end=try container.decodeIfPresent(Double.self,forKey:.end)
        initial=try container.decodeIfPresent(Double.self,forKey:.initial)
        points=try container.decodeIfPresent([[Double]].self,forKey:.points)
        mode=try container.decodeIfPresent(String.self,forKey:.mode)
        fit=try container.decodeIfPresent(String.self,forKey:.fit)
    }

    static func function(_ index: Int = 0) -> MacGraphSeries {
        .init(kind: "function", name: index == 0 ? "f" : "g", color: macGraphColors[index % macGraphColors.count], visible: true, expr: index == 0 ? "x^2-2" : "cos(x)")
    }
}

private struct MacGraphDocument: Codable {
    var version = 1
    var title = "Étude de fonction"
    var description = ""
    var xLabel = "x"
    var yLabel = "y"
    var xmin = -6.0
    var xmax = 6.0
    var ymin = -5.0
    var ymax = 8.0
    var a = 0.0
    var b = 1.0
    var c = 0.0
    var probe = 1.0
    var probe2 = 2.0
    var from = 0.0
    var to = 2.0
    var grid = true
    var axes = true
    var active = 0
    var series: [MacGraphSeries] = [.function()]
    var derivative = true
    var second = false
    var primitive = true
    var area = true
    var tangent = true
    var secant = false
    var limits = false
    var roots = true
    var extrema = true
    var inflections = false
    var variation = true
    var crossings = false
    var join = false
    var cobweb = false
}

private struct MacSavedGraph: Codable, Identifiable {
    var id: String
    var revision: String
    var updated: String
    var document: MacGraphDocument
}

private struct MacGraphFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var document: MacGraphDocument
    var subject: String?
    init(document: MacGraphDocument, subject: String? = nil) {
        self.document = document
        self.subject = subject
    }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        if let envelope = try? JSONDecoder().decode(MacGraphEnvelope.self, from: data),
           envelope.format == "lumaris-graph", envelope.version == 1 {
            document = envelope.document
            subject = envelope.subject
        } else {
            // Accept direct document JSON too, including files exported by
            // early Mac builds, while the shared file format uses an envelope.
            document = try JSONDecoder().decode(MacGraphDocument.self, from: data)
            subject = nil
        }
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let envelope = MacGraphEnvelope(format: "lumaris-graph", version: 1,
                                        subject: subject, exportedAt: ISO8601DateFormatter().string(from: Date()),
                                        document: document)
        return FileWrapper(regularFileWithContents: try JSONEncoder().encode(envelope))
    }
}

private struct MacGraphEnvelope: Codable {
    let format: String
    let version: Int
    let subject: String?
    let exportedAt: String?
    let document: MacGraphDocument
}

private indirect enum MacMathNode {
    case value(Double), variable(String), unary(String, MacMathNode), binary(String, MacMathNode, MacMathNode), function(String, MacMathNode, MacMathNode?)
    func evaluate(x: Double, n: Double = 0, u: Double = 0, a: Double = 0, b: Double = 0, c: Double = 0) -> Double {
        switch self {
        case .value(let v): return v
        case .variable(let v):
            switch v { case "x", "t", "n": return x; case "u": return u; case "a": return a; case "b": return b; case "c": return c; case "pi": return .pi; case "e": return Foundation.exp(1); default: return .nan }
        case .unary(let op, let value): return op == "-" ? -value.evaluate(x: x, n: n, u: u, a: a, b: b, c: c) : value.evaluate(x: x, n: n, u: u, a: a, b: b, c: c)
        case .binary(let op, let left, let right):
            let l = left.evaluate(x: x, n: n, u: u, a: a, b: b, c: c), r = right.evaluate(x: x, n: n, u: u, a: a, b: b, c: c)
            switch op { case "+": return l+r; case "-": return l-r; case "*": return l*r; case "/": return l/r; case "%": return l.truncatingRemainder(dividingBy: r); default: return Foundation.pow(l, r) }
        case .function(let name, let arg, let second):
            let v = arg.evaluate(x: x, n: n, u: u, a: a, b: b, c: c)
            let w = second?.evaluate(x: x, n: n, u: u, a: a, b: b, c: c) ?? 0
            switch name {
            case "sin": return sin(v); case "cos": return cos(v); case "tan": return tan(v); case "asin": return asin(v); case "acos": return acos(v); case "atan": return atan(v)
            case "sinh": return sinh(v); case "cosh": return cosh(v); case "tanh": return tanh(v); case "exp": return exp(v); case "ln": return log(v); case "log": return log10(v)
            case "sqrt": return sqrt(v); case "cbrt": return cbrt(v); case "abs": return abs(v); case "sign": return v == 0 ? 0 : (v < 0 ? -1 : 1)
            case "floor": return floor(v); case "ceil": return ceil(v); case "round": return v.rounded(); case "min": return min(v, w); case "max": return max(v, w); default: return .nan
            }
        }
    }
}

private extension MacMathNode {
    var dependsOnGraphVariable: Bool {
        switch self {
        case .value: false
        case .variable(let name): ["x", "n", "u", "t"].contains(name)
        case .unary(_, let value): value.dependsOnGraphVariable
        case .binary(_, let left, let right): left.dependsOnGraphVariable || right.dependsOnGraphVariable
        case .function(_, let value, let second): value.dependsOnGraphVariable || (second?.dependsOnGraphVariable ?? false)
        }
    }

    func constantValue(a: Double, b: Double, c: Double) -> Double? {
        guard !dependsOnGraphVariable else { return nil }
        let value=evaluate(x:0,a:a,b:b,c:c)
        return value.isFinite ? value : nil
    }

    func derivative() -> MacMathNode? {
        switch self {
        case .value: return .value(0)
        case .variable(let name): return .value(name == "x" ? 1 : 0)
        case .unary(let op, let value):
            guard let d=value.derivative() else { return nil }
            return op == "-" ? .unary("-",d) : d
        case .binary(let op, let left, let right):
            guard let dl=left.derivative(),let dr=right.derivative() else { return nil }
            switch op {
            case "+", "-": return .binary(op,dl,dr)
            case "*": return .binary("+",.binary("*",dl,right),.binary("*",left,dr))
            case "/": return .binary("/",.binary("-",.binary("*",dl,right),.binary("*",left,dr)),.binary("^",right,.value(2)))
            case "^":
                if !right.dependsOnGraphVariable { return .binary("*",.binary("*",right,dl),.binary("^",left,.binary("-",right,.value(1)))) }
                return .binary("*",self,.binary("+",.binary("*",dr,.function("ln",left,nil)),.binary("/",.binary("*",right,dl),left)))
            default: return nil
            }
        case .function(let name, let argument, let second):
            guard second == nil, let inner=argument.derivative() else { return nil }
            let outer: MacMathNode
            switch name {
            case "sin": outer = .function("cos",argument,nil)
            case "cos": outer = .unary("-",.function("sin",argument,nil))
            case "tan": outer = .binary("/",.value(1),.binary("^",.function("cos",argument,nil),.value(2)))
            case "asin": outer = .binary("/",.value(1),.function("sqrt",.binary("-",.value(1),.binary("^",argument,.value(2))),nil))
            case "acos": outer = .unary("-",.binary("/",.value(1),.function("sqrt",.binary("-",.value(1),.binary("^",argument,.value(2))),nil)))
            case "atan": outer = .binary("/",.value(1),.binary("+",.value(1),.binary("^",argument,.value(2))))
            case "sinh": outer = .function("cosh",argument,nil)
            case "cosh": outer = .function("sinh",argument,nil)
            case "tanh": outer = .binary("/",.value(1),.binary("^",.function("cosh",argument,nil),.value(2)))
            case "exp": outer = self
            case "ln": outer = .binary("/",.value(1),argument)
            case "log": outer = .binary("/",.value(1),.binary("*",argument,.function("ln",.value(10),nil)))
            case "sqrt": outer = .binary("/",.value(1),.binary("*",.value(2),self))
            case "cbrt": outer = .binary("/",.value(1),.binary("*",.value(3),.binary("^",self,.value(2))))
            case "abs": outer = .binary("/",argument,.function("abs",argument,nil))
            default: return nil
            }
            return .binary("*",inner,outer)
        }
    }

    func primitive(a: Double, b: Double, c: Double) -> MacMathNode? {
        if !dependsOnGraphVariable { return .binary("*",self,.variable("x")) }
        switch self {
        case .variable("x"): return .binary("/",.binary("^",.variable("x"),.value(2)),.value(2))
        case .value(_), .variable(_): return nil
        case .unary(let op, let value):
            guard let integral=value.primitive(a:a,b:b,c:c) else { return nil }
            return op == "-" ? .unary("-",integral) : integral
        case .binary(let op, let left, let right):
            if op == "+" || op == "-" {
                guard let l=left.primitive(a:a,b:b,c:c),let r=right.primitive(a:a,b:b,c:c) else { return nil }
                return .binary(op,l,r)
            }
            if op == "*" {
                if !left.dependsOnGraphVariable,let integral=right.primitive(a:a,b:b,c:c) { return .binary("*",left,integral) }
                if !right.dependsOnGraphVariable,let integral=left.primitive(a:a,b:b,c:c) { return .binary("*",right,integral) }
            }
            if op == "/", !right.dependsOnGraphVariable, let integral=left.primitive(a:a,b:b,c:c) { return .binary("/",integral,right) }
            if op == "^", case .variable("x") = left, let power=right.constantValue(a:a,b:b,c:c) {
                if abs(power + 1) < 1e-12 { return .function("ln",.function("abs",.variable("x"),nil),nil) }
                let raised=power+1
                return .binary("/",.binary("^",.variable("x"),.value(raised)),.value(raised))
            }
            if op == "/", case .value(let numerator) = left, numerator == 1, case .variable("x") = right {
                return .function("ln",.function("abs",.variable("x"),nil),nil)
            }
            return nil
        case .function(let name, let argument, let second):
            guard second == nil, let slopeNode=argument.derivative(), let slope=slopeNode.constantValue(a:a,b:b,c:c), abs(slope)>1e-12 else { return nil }
            let base: MacMathNode
            switch name {
            case "sin": base = .unary("-",.function("cos",argument,nil))
            case "cos": base = .function("sin",argument,nil)
            case "tan": base = .unary("-",.function("ln",.function("abs",.function("cos",argument,nil),nil),nil))
            case "exp": base = .function("exp",argument,nil)
            case "sinh": base = .function("cosh",argument,nil)
            case "cosh": base = .function("sinh",argument,nil)
            case "sqrt": base = .binary("/",.binary("*",.value(2),.binary("^",argument,.value(1.5))),.value(3))
            case "cbrt": base = .binary("/",.binary("*",.value(3),.binary("^",argument,.value(4.0/3.0))),.value(4))
            case "ln": base = .binary("-",.binary("*",argument,.function("ln",.function("abs",argument,nil),nil)),argument)
            case "log": base = .binary("/",.binary("-",.binary("*",argument,.function("ln",.function("abs",argument,nil),nil)),argument),.function("ln",.value(10),nil))
            case "abs": base = .binary("/",.binary("*",argument,.function("abs",argument,nil)),.value(2))
            default: return nil
            }
            return .binary("/",base,.value(slope))
        default: return nil
        }
    }

    func formula(_ parentPrecedence: Int = 0) -> String {
        switch self {
        case .value(let value): return value.formatted(.number.precision(.significantDigits(1...8)))
        case .variable(let name): return name == "pi" ? "π" : name
        case .unary(let sign,let child): return (sign == "-" ? "−" : "+") + child.formula(3)
        case .function(let name,let first,let second):
            return name + "(" + first.formula() + (second.map { "; " + $0.formula() } ?? "") + ")"
        case .binary(let op,let left,let right):
            let precedence = ["+":1,"-":1,"*":2,"/":2,"%":2,"^":3][op] ?? 1
            let symbol = ["*":"·","/":"/","^":"^","%":" mod "][op] ?? " \(op) "
            let text = left.formula(precedence + (op == "^" ? 1 : 0)) + symbol + right.formula(precedence + (["-", "/", "%"].contains(op) ? 1 : 0))
            return precedence < parentPrecedence ? "(" + text + ")" : text
        }
    }
}

private struct MacMathParser {
    private var tokens: [String]
    private var index = 0
    private let functions: Set<String> = ["sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "exp", "ln", "log", "sqrt", "cbrt", "abs", "sign", "floor", "ceil", "round", "min", "max"]

    init(_ input: String) throws {
        guard input.count <= 240 else { throw MacGraphError.expression }
        let source = input.lowercased().replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "·", with: "*")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "π", with: "pi").replacingOccurrences(of: "√", with: "sqrt")
            .replacingOccurrences(of: "²", with: "^2").replacingOccurrences(of: "³", with: "^3")
            .replacingOccurrences(of: #"(\d),(?=\d)"#, with: "$1.", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "^")
        let pattern = #"(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?|sinh|cosh|tanh|asin|acos|atan|sin|cos|tan|sign|exp|ln|log|sqrt|cbrt|abs|floor|ceil|round|min|max|pi|[a-z()+*/^%;-]"#
        tokens = (try? NSRegularExpression(pattern: pattern).matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { Range($0.range, in: source).map { String(source[$0]) } }) ?? []
        guard !tokens.isEmpty, tokens.joined() == source, tokens.count <= 150 else { throw MacGraphError.expression }
    }

    func parse() throws -> MacMathNode {
        var copy = self
        return try copy.parseAll()
    }
    private mutating func parseAll() throws -> MacMathNode {
        let result = try sum()
        guard index == tokens.count else { throw MacGraphError.expression }
        return result
    }
    private mutating func sum() throws -> MacMathNode {
        var value = try product()
        while peek == "+" || peek == "-" { let op = take(); value = .binary(op, value, try product()) }
        return value
    }
    private mutating func product() throws -> MacMathNode {
        var value = try power()
        while ["*", "/", "%"].contains(peek) || startsPrimary(peek) {
            let op = ["*", "/", "%"].contains(peek) ? take() : "*"
            value = .binary(op, value, try power())
        }
        return value
    }
    private mutating func power() throws -> MacMathNode {
        if peek == "-" || peek == "+" { let op = take(); return .unary(op, try power()) }
        let value = try atom()
        if peek == "^" { _ = take(); return .binary("^", value, try power()) }
        return value
    }
    private mutating func atom() throws -> MacMathNode {
        guard index < tokens.count else { throw MacGraphError.expression }
        let token = take()
        if token == "(" { let value = try sum(); guard takeIf(")") else { throw MacGraphError.expression }; return value }
        if let number = Double(token) { return .value(number) }
        if ["x", "n", "u", "t", "a", "b", "c", "pi", "e"].contains(token) { return .variable(token) }
        guard functions.contains(token), takeIf("(") else { throw MacGraphError.expression }
        let first = try sum()
        if token == "min" || token == "max" {
            guard takeIf(";") else { throw MacGraphError.expression }
            let second = try sum()
            guard takeIf(")") else { throw MacGraphError.expression }
            return .function(token, first, second)
        }
        guard takeIf(")") else { throw MacGraphError.expression }
        return .function(token, first, nil)
    }
    private var peek: String { index < tokens.count ? tokens[index] : "" }
    private mutating func take() -> String { defer { index += 1 }; return tokens[index] }
    private mutating func takeIf(_ value: String) -> Bool { guard peek == value else { return false }; _ = take(); return true }
    private func startsPrimary(_ token: String) -> Bool { token == "(" || Double(token) != nil || ["x", "n", "u", "t", "a", "b", "c", "pi", "e"].contains(token) || functions.contains(token) }
}

private enum MacGraphError: LocalizedError {
    case expression, invalid, conflict
    var errorDescription: String? {
        switch self { case .expression: "Expression invalide. Utilise x, n, u, π, + − × ÷ ^ et les fonctions usuelles."; case .invalid: "Graphique incomplet ou invalide."; case .conflict: "Le graphique a changé ailleurs. Recharge la matière avant de l’enregistrer." }
    }
}

// MARK: - Grapher

struct MacGrapherView: View {
    @ObservedObject var store: WorkspaceStore
    var initialSubjectID: Int? = nil
    @State private var subjectID = 0
    @State private var graph = MacGraphDocument()
    @State private var records: [MacSavedGraph] = []
    @State private var selectedID: String?
    @State private var loading = false
    @State private var error: String?
    @State private var pointText = "0 ; 1\n1 ; 2\n2 ; 4"
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var showTable = false
    @State private var confirmDelete = false
    @State private var exportDocument = MacGraphFile(document: MacGraphDocument())
    @State private var showAnalysis = true

    private var subjects: [(Int, String)] {
        store.subjects.compactMap { row in
            let id = J.int(row, "subject_id"), name = J.str(row, "subject_name")
            return id > 0 && !name.isEmpty ? (id, name) : nil
        }.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
    private var graphSubjects: [MacGraphSubject] { subjects.map { MacGraphSubject(id: $0.0, name: $0.1) } }
    private var activeSeries: MacGraphSeries { graph.series.indices.contains(graph.active) ? graph.series[graph.active] : graph.series[0] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Matière", selection: $subjectID) {
                    ForEach(graphSubjects) { Text($0.name).tag($0.id) }
                }
                .frame(maxWidth: 260)
                .disabled(subjects.isEmpty)
                Picker("Graphique enregistré", selection: $selectedID) {
                    Text("Nouveau graphique").tag(String?.none)
                    ForEach(records) { Text($0.document.title).tag(String?.some($0.id)) }
                }
                .frame(maxWidth: 260)
                .disabled(subjectID == 0)
                Button { newGraph() } label: { Label("Nouveau", systemImage: "plus") }
                Spacer()
                Button { showImporter = true } label: { Label("Importer", systemImage: "square.and.arrow.down") }
                Button { exportCurrent() } label: { Label("Exporter", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                    .disabled(selectedID == nil)
                Button { Task { await saveGraph() } } label: { Label("Enregistrer", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent).disabled(subjectID == 0 || loading)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        GroupBox("Document") {
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Titre", text: $graph.title)
                                TextField("Explication ou contexte", text: $graph.description, axis: .vertical).lineLimit(2...5)
                                HStack { TextField("Axe horizontal", text: $graph.xLabel); TextField("Axe vertical", text: $graph.yLabel) }
                            }.padding(.top, 5)
                        }
                        GroupBox("Séries et données") {
                            VStack(alignment: .leading, spacing: 9) {
                                Picker("Série active", selection: $graph.active) {
                                    ForEach(graph.series.indices, id: \.self) { Text(graph.series[$0].name).tag($0) }
                                }
                                HStack {
                                    TextField("Nom", text: seriesBinding(\.name))
                                    Picker("Type", selection: Binding(get: { activeSeries.kind }, set: changeSeriesKind)) {
                                        Text("Fonction").tag("function"); Text("Suite explicite").tag("explicit")
                                        Text("Suite récurrente").tag("recurrence"); Text("Valeurs").tag("points")
                                        Text("Paramétrique").tag("parametric"); Text("Polaire").tag("polar")
                                    }
                                }
                                if activeSeries.kind == "points" {
                                    Text("Saisis x ; y, une ligne par point.").font(.caption).foregroundStyle(.secondary)
                                    TextEditor(text: $pointText).font(.system(.body, design: .monospaced)).frame(minHeight: 100)
                                Picker("Tracé", selection: optionalStringBinding(\.mode, fallback: "scatter")) {
                                        Text("Points").tag("scatter"); Text("Ligne").tag("line"); Text("Escalier").tag("step"); Text("Barres").tag("bars")
                                    }
                                    Picker("Ajustement", selection: optionalStringBinding(\.fit, fallback: "none")) {
                                        Text("Aucun").tag("none"); Text("Affine").tag("linear")
                                        Text("Quadratique").tag("quadratic"); Text("Exponentiel").tag("exponential")
                                    }
                                    Text("Points saisis manuellement · ajustements par moindres carrés.")
                                        .font(.caption2).foregroundStyle(.secondary)
                                } else {
                                    TextField(expressionLabel, text: seriesBinding(\.expr)).font(.system(.body, design: .monospaced))
                                    if activeSeries.kind == "parametric" { TextField("x(t)", text: optionalStringBinding(\.xExpr)).font(.system(.body, design: .monospaced)) }
                                    if ["explicit", "recurrence", "parametric", "polar"].contains(activeSeries.kind) {
                                        HStack {
                                            TextField("Début", value: optionalDoubleBinding(\.start), format: .number).frame(maxWidth: 120)
                                            TextField("Fin", value: optionalDoubleBinding(\.end), format: .number).frame(maxWidth: 120)
                                            if activeSeries.kind == "recurrence" { TextField("u₀", value: optionalDoubleBinding(\.initial), format: .number).frame(maxWidth: 100) }
                                        }
                                    }
                                }
                                HStack {
                                    Toggle("Visible", isOn: seriesBinding(\.visible)).toggleStyle(.switch)
                                    Spacer()
                                    Button("Ajouter une série") { addSeries() }.disabled(graph.series.count >= 8)
                                    Button("Supprimer", role: .destructive) { removeSeries() }.disabled(graph.series.count <= 1)
                                }
                            }.padding(.top, 5)
                        }
                        GroupBox("Fenêtre et calcul") {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack { numberField("x min", \.xmin); numberField("x max", \.xmax); numberField("y min", \.ymin); numberField("y max", \.ymax) }
                                HStack { numberField("x₀", \.probe); numberField("x₁", \.probe2); numberField("Intégrale de", \.from); numberField("à", \.to) }
                                HStack { numberField("a", \.a); numberField("b", \.b); numberField("c", \.c) }
                                Toggle("Grille", isOn: $graph.grid).toggleStyle(.switch)
                                Toggle("Axes", isOn: $graph.axes).toggleStyle(.switch)
                                DisclosureGroup("Analyse de f(x)", isExpanded: $showAnalysis) {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 4)], alignment: .leading) {
                                        Toggle("f′(x)", isOn: $graph.derivative); Toggle("f″(x)", isOn: $graph.second)
                                        Toggle("Primitive numérique", isOn: $graph.primitive); Toggle("Intégrale", isOn: $graph.area)
                                        Toggle("Tangente en x₀", isOn: $graph.tangent); Toggle("Sécante x₀–x₁", isOn: $graph.secant)
                                        Toggle("Racines", isOn: $graph.roots); Toggle("Extrema", isOn: $graph.extrema)
                                        Toggle("Inflexions", isOn: $graph.inflections); Toggle("Limites visibles", isOn: $graph.limits)
                                        Toggle("Variations", isOn: $graph.variation); Toggle("Intersection", isOn: $graph.crossings)
                                        Toggle("Relier les points", isOn: $graph.join); Toggle("Escalier récurrent", isOn: $graph.cobweb)
                                    }.toggleStyle(.checkbox).padding(.top, 6)
                                }
                            }.padding(.top, 5)
                        }
                        if let error { Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                    }
                    .padding(16)
                }
                .frame(minWidth: 360, idealWidth: 400, maxWidth: 490)
                VStack(spacing: 0) {
                    MacGraphCanvas(document: graph)
                        .padding(16)
                        .frame(minWidth: 460, minHeight: 360)
                    Divider()
                    analysisFooter
                }
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { store.theme.backgroundView() }
        .navigationTitle("Grapheur")
        .task {
            if let initialSubjectID { subjectID = initialSubjectID }
            else if subjectID == 0 { subjectID = subjects.first?.0 ?? 0 }
            if subjectID > 0 { await loadGraphs() }
        }
        .onChange(of: subjectID) { _, id in selectedID = nil; newGraph(); if id > 0 { Task { await loadGraphs() } } }
        .onChange(of: selectedID) { _, id in
            guard let id, let saved = records.first(where: { $0.id == id }) else { return }
            graph = saved.document
            if activeSeries.kind == "points" { pointText = (activeSeries.points ?? []).map { "\($0[0]) ; \($0[1])" }.joined(separator: "\n") }
            error = nil
        }
        .onChange(of: graph.active) { _, _ in
            guard graph.series.indices.contains(graph.active), graph.series[graph.active].kind == "points" else { return }
            pointText = (graph.series[graph.active].points ?? []).map { "\($0[0]) ; \($0[1])" }.joined(separator: "\n")
        }
        .onChange(of: pointText) { _, value in
            guard graph.series.indices.contains(graph.active), graph.series[graph.active].kind == "points",
                  let points = try? parsePoints(value) else { return }
            graph.series[graph.active].points = points
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            do {
                guard let url = try result.get().first else { return }
                let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                guard data.count <= 100 * 1024 else { throw MacGraphError.invalid }
                let imported: MacGraphDocument
                if let envelope = try? JSONDecoder().decode(MacGraphEnvelope.self, from: data),
                   envelope.format == "lumaris-graph", envelope.version == 1 {
                    imported = envelope.document
                } else {
                    imported = try JSONDecoder().decode(MacGraphDocument.self, from: data)
                }
                try validate(imported)
                graph = imported; selectedID = nil; error = "Graphique importé. Enregistre-le dans une matière pour le conserver."
                if imported.series.indices.contains(imported.active), imported.series[imported.active].kind == "points" {
                    pointText = (imported.series[imported.active].points ?? []).map { "\($0[0]) ; \($0[1])" }.joined(separator: "\n")
                }
            } catch { self.error = "Import impossible : \(error.localizedDescription)" }
        }
        .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .json,
                      defaultFilename: graph.title.replacingOccurrences(of: "/", with: "-").isEmpty ? "graphique-lumaris" : graph.title) { result in
            if case .failure(let failure) = result { error = "Export impossible : \(failure.localizedDescription)" }
        }
        .sheet(isPresented: $showTable) {
            MacGraphTableSheet(document: graph).frame(minWidth: 620, minHeight: 460)
        }
        .confirmationDialog("Supprimer ce graphique enregistré ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { Task { await deleteGraph() } }
            Button("Annuler", role: .cancel) {}
        }
    }

    private var expressionLabel: String { activeSeries.kind == "explicit" ? "uₙ = f(n)" : activeSeries.kind == "recurrence" ? "uₙ₊₁ = f(n,uₙ)" : activeSeries.kind == "polar" ? "r(θ)" : activeSeries.kind == "parametric" ? "y(t)" : "f(x)" }

    private var analysisFooter: some View {
        let tree: MacMathNode?
        tree = try? MacMathParser(activeSeries.expr).parse()
        let f: (Double) -> Double = { x in
            guard let node = tree else { return .nan }
            return node.evaluate(x: x, n: x, u: activeSeries.initial ?? 0, a: graph.a, b: graph.b, c: graph.c)
        }
        let x = graph.probe, h = max(1e-5, abs(x) * 1e-5)
        let y = f(x), derivative = (f(x + h) - f(x - h)) / (2 * h)
        let area = MacGraphMath.integral(f, graph.from, graph.to)
        let exactDerivative = tree?.derivative()?.formula()
        let exactPrimitive = tree?.primitive(a: graph.a, b: graph.b, c: graph.c)?.formula()
        return HStack(spacing: 18) {
            if activeSeries.kind == "function" {
                metric("f(x₀)", y); metric("f′(x₀)", derivative); metric("∫ f", area)
                if graph.derivative, let exactDerivative { metric("f′ algébrique", exactDerivative) }
                if graph.primitive, let exactPrimitive { metric("F algébrique", exactPrimitive + " + C") }
                if graph.tangent { metric("Tangente", derivative.isFinite ? "y = \(derivative.formatted(.number.precision(.fractionLength(0...3))))x + \((y-derivative*x).formatted(.number.precision(.fractionLength(0...3))))" : "—") }
                if graph.variation { metric("Variation locale", !derivative.isFinite ? "indéterminée" : abs(derivative) < 1e-7 ? "stationnaire" : derivative > 0 ? "croissante" : "décroissante") }
                if graph.limits { metric("Limites x₀ ±", "\((f(x-h)).formatted(.number.precision(.fractionLength(0...3)))) · \((f(x+h)).formatted(.number.precision(.fractionLength(0...3))))") }
            } else if ["explicit", "recurrence"].contains(activeSeries.kind) {
                let summary = sequenceSummary(tree)
                metric("Rang n", "\(summary.rank)")
                metric("uₙ", summary.value)
                metric("Somme", summary.sum)
            } else if activeSeries.kind == "points" {
                metric("Points saisis", "\((activeSeries.points ?? []).count)")
                metric("Ajustement", activeSeries.fit == "none" ? "désactivé" : (activeSeries.fit ?? "désactivé"))
            } else {
                metric(activeSeries.kind == "polar" ? "r(θ)" : "Paramètre t", activeSeries.expr)
                let start = (activeSeries.start ?? 0).formatted(.number.precision(.fractionLength(0...3)))
                let end = (activeSeries.end ?? 0).formatted(.number.precision(.fractionLength(0...3)))
                metric("Intervalle", "\(start) … \(end)")
            }
            Button { showTable = true } label: { Label("Table de valeurs", systemImage: "tablecells") }.buttonStyle(.borderless)
            Spacer()
            if !graph.description.isEmpty { Text(graph.description).font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: 280, alignment: .trailing) }
        }
        .padding(12)
    }

    private func sequenceSummary(_ tree: MacMathNode?) -> (rank: Int, value: Double, sum: Double) {
        guard let tree, let start = activeSeries.start, let end = activeSeries.end,
              start.rounded() == start, end.rounded() == end, end >= start, end - start <= 2000,
              abs(start) <= 1e9, abs(end) <= 1e9, graph.probe.isFinite, abs(graph.probe) <= 1e9 else { return (0, .nan, .nan) }
        let lower = Int(start), upper = Int(end)
        let selected = min(upper, max(lower, Int(graph.probe.rounded())))
        var previous = activeSeries.initial ?? 1
        var value = Double.nan
        var sum = 0.0
        for n in lower...upper {
            let rank = Double(n)
            let current = activeSeries.kind == "recurrence"
                ? previous
                : tree.evaluate(x: rank, n: rank, u: previous, a: graph.a, b: graph.b, c: graph.c)
            if current.isFinite { sum += current }
            if n == selected { value = current }
            if activeSeries.kind == "recurrence" {
                previous = tree.evaluate(x: rank, n: rank, u: previous, a: graph.a, b: graph.b, c: graph.c)
            }
        }
        return (selected, value, sum)
    }

    @ViewBuilder private func metric(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).font(.caption2).foregroundStyle(.secondary); Text(value.isFinite ? value.formatted(.number.precision(.fractionLength(0...4))) : "—").font(.caption.monospacedDigit().weight(.semibold)) }
    }
    @ViewBuilder private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).font(.caption2).foregroundStyle(.secondary); Text(value).font(.caption.monospacedDigit().weight(.semibold)) }
    }

    private func seriesBinding<Value>(_ keyPath: WritableKeyPath<MacGraphSeries, Value>) -> Binding<Value> {
        Binding(get: { graph.series.indices.contains(graph.active) ? graph.series[graph.active][keyPath: keyPath] : graph.series[0][keyPath: keyPath] }, set: { value in
            guard graph.series.indices.contains(graph.active) else { return }; graph.series[graph.active][keyPath: keyPath] = value
        })
    }
    private func optionalStringBinding(_ keyPath: WritableKeyPath<MacGraphSeries, String?>, fallback: String = "cos(t)") -> Binding<String> {
        Binding(get: { graph.series[graph.active][keyPath: keyPath] ?? fallback }, set: { graph.series[graph.active][keyPath: keyPath] = $0 })
    }
    private func optionalDoubleBinding(_ keyPath: WritableKeyPath<MacGraphSeries, Double?>) -> Binding<Double> {
        Binding(get: { graph.series[graph.active][keyPath: keyPath] ?? 0 }, set: { graph.series[graph.active][keyPath: keyPath] = $0 })
    }
    private func numberField(_ title: String, _ keyPath: WritableKeyPath<MacGraphDocument, Double>) -> some View {
        TextField(title, value: Binding(get: { graph[keyPath: keyPath] }, set: { graph[keyPath: keyPath] = $0 }), format: .number)
            .textFieldStyle(.roundedBorder).frame(minWidth: 65)
    }
    private func addSeries() {
        let index = graph.series.count
        graph.series.append(.function(index)); graph.active = index
    }
    private func changeSeriesKind(_ kind: String) {
        guard graph.series.indices.contains(graph.active) else { return }
        var series = graph.series[graph.active]
        series.kind = kind
        switch kind {
        case "function":
            series.expr = graph.active == 0 ? "x^2-2" : "cos(x)"
            series.start = nil; series.end = nil
        case "explicit":
            series.expr = "n^2-3n+1"; series.start = 0; series.end = 12
        case "recurrence":
            series.expr = "(u+2/u)/2"; series.start = 0; series.end = 12; series.initial = 3
        case "points":
            series.points = [[0, 1], [1, 2], [2, 2.7], [3, 4.2]]
            series.mode = "scatter"; series.fit = "linear"
        case "parametric":
            series.xExpr = "cos(t)"; series.expr = "sin(t)"; series.start = 0; series.end = 2 * Double.pi
        case "polar":
            series.expr = "2+cos(3t)"; series.start = 0; series.end = 2 * Double.pi
        default: break
        }
        graph.series[graph.active] = series
        if kind == "points" { pointText = (series.points ?? []).map { "\($0[0]) ; \($0[1])" }.joined(separator: "\n") }
    }
    private func removeSeries() {
        guard graph.series.count > 1, graph.series.indices.contains(graph.active) else { return }
        graph.series.remove(at: graph.active); graph.active = min(graph.active, graph.series.count - 1)
    }
    private func newGraph() { graph = MacGraphDocument(); selectedID = nil; pointText = "0 ; 1\n1 ; 2\n2 ; 4"; error = nil }
    private func exportCurrent() {
        var copy=graph
        if copy.series.indices.contains(copy.active),copy.series[copy.active].kind == "points" {
            do {
                copy.series[copy.active].points=try parsePoints(pointText)
                copy.series[copy.active].mode=copy.series[copy.active].mode ?? "scatter"
                copy.series[copy.active].fit=copy.series[copy.active].fit ?? "none"
                try validate(copy)
                exportDocument=MacGraphFile(document:copy, subject: graphSubjects.first(where: { $0.id == subjectID })?.name); showExporter=true
            } catch { self.error=error.localizedDescription }
        } else {
            do {
                try validate(copy)
                exportDocument=MacGraphFile(document:copy, subject: graphSubjects.first(where: { $0.id == subjectID })?.name)
                showExporter=true
            }
            catch { self.error=error.localizedDescription }
        }
    }
    private func loadGraphs() async {
        loading = true; defer { loading = false }
        do {
            let response = try await store.api.subjects("graphs/list", ["subject_id": subjectID])
            let data = try JSONSerialization.data(withJSONObject: J.array(response["graphs"]))
            records = try JSONDecoder().decode([MacSavedGraph].self, from: data)
            if let selectedID, let record = records.first(where: { $0.id == selectedID }) { graph = record.document }
        } catch { self.error = "Chargement des graphiques impossible : \(error.localizedDescription)" }
    }
    private func saveGraph() async {
        do {
            if activeSeries.kind == "points" {
                graph.series[graph.active].points = try parsePoints(pointText)
                graph.series[graph.active].mode = graph.series[graph.active].mode ?? "scatter"
                graph.series[graph.active].fit = graph.series[graph.active].fit ?? "none"
            }
            try validate(graph)
            let encoder = JSONEncoder(); let data = try encoder.encode(graph)
            let document = try JSONSerialization.jsonObject(with: data)
            var payload: [String: Any] = ["subject_id": subjectID, "document": document]
            if let selectedID, let saved = records.first(where: { $0.id == selectedID }) {
                payload["id"] = saved.id; payload["revision"] = saved.revision
            }
            let response = try await store.api.subjects("graphs/save", payload)
            let bytes = try JSONSerialization.data(withJSONObject: J.array(response["graphs"]))
            records = try JSONDecoder().decode([MacSavedGraph].self, from: bytes)
            selectedID = J.optStr(response, "id") ?? selectedID
            error = "Graphique enregistré dans \(graphSubjects.first(where: { $0.id == subjectID })?.name ?? "la matière") ; la révision serveur est synchronisée."
        } catch { self.error = error.localizedDescription }
    }
    private func deleteGraph() async {
        guard let selectedID, let saved = records.first(where: { $0.id == selectedID }) else { return }
        do {
            let response = try await store.api.subjects("graphs/delete", ["subject_id": subjectID, "id": saved.id, "revision": saved.revision])
            let data = try JSONSerialization.data(withJSONObject: J.array(response["graphs"]))
            records = try JSONDecoder().decode([MacSavedGraph].self, from: data)
            newGraph()
            error = "Graphique supprimé de la matière."
        } catch { self.error = error.localizedDescription }
    }
    private func parsePoints(_ input: String) throws -> [[Double]] {
        let rows = input.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !rows.isEmpty, rows.count <= 1000 else { throw MacGraphError.invalid }
        return try rows.map { row in
            let parts = row.split(whereSeparator: { $0 == ";" || $0 == "\t" || $0 == " " }).map { String($0).replacingOccurrences(of: ",", with: ".") }
            guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]), x.isFinite, y.isFinite, abs(x) <= 1e9, abs(y) <= 1e9 else { throw MacGraphError.invalid }
            return [x, y]
        }
    }
    private func validate(_ document: MacGraphDocument) throws {
        guard document.version == 1, !document.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              document.title.count <= 120, document.description.count <= 4000, document.series.count > 0, document.series.count <= 8,
              document.xLabel.count <= 48, document.yLabel.count <= 48,
              [document.xmin, document.xmax, document.ymin, document.ymax, document.a, document.b, document.c, document.probe, document.probe2, document.from, document.to].allSatisfy({ $0.isFinite && abs($0) <= 1e9 }),
              document.xmax > document.xmin, document.ymax > document.ymin, document.active >= 0, document.active < document.series.count else { throw MacGraphError.invalid }
        for series in document.series {
            guard ["function", "explicit", "recurrence", "points", "parametric", "polar"].contains(series.kind), series.name.count <= 60,
                  series.color.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil else { throw MacGraphError.invalid }
            guard series.expr.count <= 240, (series.xExpr?.count ?? 0) <= 240 else { throw MacGraphError.invalid }
            if ["explicit", "recurrence"].contains(series.kind) {
                guard let start = series.start, let end = series.end, start >= 0, end <= 1e9, end >= start, end-start <= 2000,
                      start.rounded() == start, end.rounded() == end else { throw MacGraphError.invalid }
            }
            if series.kind == "recurrence", series.initial?.isFinite != true || abs(series.initial ?? 0) > 1e9 { throw MacGraphError.invalid }
            if ["parametric", "polar"].contains(series.kind) {
                guard let start = series.start, let end = series.end, start.isFinite, end.isFinite,
                      abs(start) <= 1e9, abs(end) <= 1e9, end > start else { throw MacGraphError.invalid }
            }
            if series.kind == "function", series.start != nil || series.end != nil {
                guard let start = series.start, let end = series.end, start.isFinite, end.isFinite,
                      abs(start) <= 1e9, abs(end) <= 1e9, end > start else { throw MacGraphError.invalid }
            }
            if series.kind == "points" {
                guard let points = series.points, !points.isEmpty, points.count <= 1000,
                      let mode = series.mode, ["scatter", "line", "bars", "step"].contains(mode),
                      let fit = series.fit, ["none", "linear", "quadratic", "exponential"].contains(fit),
                      points.allSatisfy({ $0.count == 2 && $0.allSatisfy({ $0.isFinite && abs($0) <= 1e9 }) }) else { throw MacGraphError.invalid }
            }
            else {
                _ = try MacMathParser(series.expr).parse()
                if series.kind == "parametric" {
                    guard let xExpr = series.xExpr else { throw MacGraphError.invalid }
                    _ = try MacMathParser(xExpr).parse()
                }
            }
        }
        guard try JSONEncoder().encode(document).count <= 96 * 1024 else { throw MacGraphError.invalid }
    }
}

private enum MacGraphMath {
    static func integral(_ f: (Double) -> Double, _ start: Double, _ end: Double) -> Double {
        let count = 500
        guard start.isFinite, end.isFinite, abs(end - start) < 1e8 else { return .nan }
        if start == end { return 0 }
        let dx = (end - start) / Double(count)
        var total = (f(start) + f(end)) / 2
        for i in 1..<count { total += f(start + Double(i) * dx) }
        return total * dx
    }

    static func zeros(_ f: (Double) -> Double, _ start: Double, _ end: Double, steps: Int = 500) -> [Double] {
        guard start.isFinite, end.isFinite, end > start else { return [] }
        var result: [Double] = []
        var left = start, leftValue = f(left)
        for i in 1...steps {
            let right = start + (end-start)*Double(i)/Double(steps), rightValue = f(right)
            if leftValue.isFinite, rightValue.isFinite, leftValue == 0 {
                result.append(left)
            } else if leftValue.isFinite, rightValue.isFinite, leftValue * rightValue < 0 {
                var lo = left, hi = right, loValue = leftValue
                for _ in 0..<42 {
                    let mid=(lo+hi)/2, value=f(mid)
                    if !value.isFinite { break }
                    if loValue*value <= 0 { hi=mid } else { lo=mid; loValue=value }
                }
                result.append((lo+hi)/2)
            }
            left=right; leftValue=rightValue
        }
        var unique: [Double] = []
        for value in result.sorted() where unique.last.map({ abs($0-value) >= (end-start)/Double(steps)*1e-3 }) ?? true {
            unique.append(value)
        }
        return unique
    }

    static func regression(_ points: [[Double]], mode: String) -> ((Double) -> Double)? {
        guard ["linear", "quadratic", "exponential"].contains(mode), points.count >= (mode == "quadratic" ? 3 : 2),
              points.allSatisfy({ $0.count == 2 && $0[0].isFinite && $0[1].isFinite }),
              mode != "exponential" || points.allSatisfy({ $0[1] > 0 }) else { return nil }
        let degree = mode == "quadratic" ? 2 : 1, size = degree + 1
        let transformed = points.map { [ $0[0], mode == "exponential" ? log($0[1]) : $0[1] ] }
        var matrix = Array(repeating: Array(repeating: 0.0, count: size + 1), count: size)
        for row in 0..<size {
            for col in 0..<size { matrix[row][col] = transformed.reduce(0) { $0 + Foundation.pow($1[0], Double(row+col)) } }
            matrix[row][size] = transformed.reduce(0) { $0 + Foundation.pow($1[0], Double(row)) * $1[1] }
        }
        for pivot in 0..<size {
            guard let best = (pivot..<size).max(by: { abs(matrix[$0][pivot]) < abs(matrix[$1][pivot]) }), abs(matrix[best][pivot]) > 1e-12 else { return nil }
            if best != pivot { matrix.swapAt(best, pivot) }
            let scale = matrix[pivot][pivot]
            for col in pivot...size { matrix[pivot][col] /= scale }
            for row in 0..<size where row != pivot {
                let factor = matrix[row][pivot]
                for col in pivot...size { matrix[row][col] -= factor * matrix[pivot][col] }
            }
        }
        let coefficients = matrix.map { $0[size] }
        return { x in
            var value = 0.0
            for coefficient in coefficients.reversed() { value = value*x + coefficient }
            return mode == "exponential" ? exp(value) : value
        }
    }
}

private struct MacGraphTableRow: Identifiable {
    let id: Int
    let x: String
    let value: String
    let derivative: String
    let sum: String
}

private struct MacGraphTableSheet: View {
    let document: MacGraphDocument
    @Environment(\.dismiss) private var dismiss
    private var series: MacGraphSeries { document.series.indices.contains(document.active) ? document.series[document.active] : .function() }
    private var rows: [MacGraphTableRow] {
        let tree = series.expr.isEmpty ? nil : (try? MacMathParser(series.expr).parse())
        if series.kind != "points" && tree == nil { return [] }
        let xs: [Double]
        if series.kind == "points" { xs = (series.points ?? []).compactMap { $0.first } }
        else if ["explicit", "recurrence"].contains(series.kind) {
            let start=Int(series.start ?? 0), end=Int(series.end ?? 0)
            guard end >= start, end-start <= 2000 else { return [] }
            xs=(start...end).map(Double.init)
        } else {
            xs=(0...20).map { document.xmin+(document.xmax-document.xmin)*Double($0)/20 }
        }
        var previous=series.initial ?? 1, total=0.0
        return xs.enumerated().map { index, x in
            let value: Double
            if series.kind == "points" { value = series.points?[index].dropFirst().first ?? .nan }
            else if series.kind == "recurrence" {
                value = previous
                previous = tree?.evaluate(x:x,n:x,u:previous,a:document.a,b:document.b,c:document.c) ?? .nan
            }
            else { value=tree?.evaluate(x:x,n:x,u:previous,a:document.a,b:document.b,c:document.c) ?? .nan }
            if ["explicit", "recurrence"].contains(series.kind), value.isFinite { total += value }
            let derivative: Double
            if series.kind == "function", let exact=tree?.derivative() { derivative=exact.evaluate(x:x,a:document.a,b:document.b,c:document.c) }
            else if series.kind == "function", let tree { let h=max(1e-5,abs(x)*1e-5); derivative=(tree.evaluate(x:x+h)-tree.evaluate(x:x-h))/(2*h) }
            else { derivative = .nan }
            return MacGraphTableRow(id:index,x:x.formatted(.number.precision(.fractionLength(0...6))),
                                    value:value.isFinite ? value.formatted(.number.precision(.fractionLength(0...8))) : "—",
                                    derivative:derivative.isFinite ? derivative.formatted(.number.precision(.fractionLength(0...8))) : "—",
                                    sum:total.isFinite ? total.formatted(.number.precision(.fractionLength(0...8))) : "—")
        }
    }
    var body: some View {
        let thirdColumn: KeyPath<MacGraphTableRow, String> = series.kind == "explicit" || series.kind == "recurrence" ? \.sum : \.derivative
        NavigationStack {
            Table(rows) {
                TableColumn(series.kind == "explicit" || series.kind == "recurrence" ? "Rang n" : "Abscisse", value: \.x)
                TableColumn(series.kind == "recurrence" ? "uₙ" : "f(x)", value: \.value)
                TableColumn(series.kind == "explicit" || series.kind == "recurrence" ? "Σ u(k)" : "Dérivée", value: thirdColumn)
            }
            .navigationTitle("Table de valeurs · \(series.name)")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

private struct MacGraphCanvas: View {
    let document: MacGraphDocument

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 42, dy: 20)
            guard rect.width > 0, rect.height > 0, document.xmax > document.xmin, document.ymax > document.ymin else { return }
            let map: (Double, Double) -> CGPoint = { x, y in
                CGPoint(x: rect.minX + (x-document.xmin)/(document.xmax-document.xmin)*rect.width,
                        y: rect.maxY - (y-document.ymin)/(document.ymax-document.ymin)*rect.height)
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.black.opacity(0.12)))
            if document.grid {
                for i in 0...8 {
                    let x = rect.minX + rect.width * CGFloat(i) / 8
                    var p = Path(); p.move(to: CGPoint(x: x, y: rect.minY)); p.addLine(to: CGPoint(x: x, y: rect.maxY))
                    context.stroke(p, with: .color(.secondary.opacity(0.13)), lineWidth: 0.7)
                }
                for i in 0...6 {
                    let y = rect.minY + rect.height * CGFloat(i) / 6
                    var p = Path(); p.move(to: CGPoint(x: rect.minX, y: y)); p.addLine(to: CGPoint(x: rect.maxX, y: y))
                    context.stroke(p, with: .color(.secondary.opacity(0.13)), lineWidth: 0.7)
                }
            }
            if document.axes {
                if document.ymin <= 0 && document.ymax >= 0 { var p = Path(); let y = map(0,0).y; p.move(to: CGPoint(x: rect.minX,y:y)); p.addLine(to: CGPoint(x: rect.maxX,y:y)); context.stroke(p, with: .color(.secondary.opacity(0.7)), lineWidth: 1) }
                if document.xmin <= 0 && document.xmax >= 0 { var p = Path(); let x = map(0,0).x; p.move(to: CGPoint(x:x,y:rect.minY)); p.addLine(to: CGPoint(x:x,y:rect.maxY)); context.stroke(p, with: .color(.secondary.opacity(0.7)), lineWidth: 1) }
            }
            context.drawLayer { layer in
                layer.clip(to: Path(rect))
                let samples = 720
                for series in document.series where series.visible {
                    let points = graphPoints(series, document: document, count: samples)
                    let color = Color(hex: series.color)
                    if series.kind == "points" {
                        if series.mode == "bars" {
                            var bars = Path()
                            for point in points where point.count == 2 && point[0].isFinite && point[1].isFinite {
                                bars.move(to: map(point[0], 0)); bars.addLine(to: map(point[0], point[1]))
                            }
                            layer.stroke(bars, with: .color(color.opacity(0.8)), lineWidth: 1.5)
                        } else {
                            let connects = series.mode == "line" || series.mode == "step" || document.join
                            let traced = series.mode == "step" ? stepped(points) : points
                            draw(points: traced, color: color, lineWidth: 2.1, map: map, context: &layer, connect: connects)
                        }
                        if let fit = MacGraphMath.regression(points, mode: series.fit ?? "none"),
                           let minX = points.compactMap({ $0.first }).min(), let maxX = points.compactMap({ $0.first }).max(), maxX > minX {
                            draw(points: (0...samples).map { let x=minX+(maxX-minX)*Double($0)/Double(samples); return [x,fit(x)] }, color: .orange, lineWidth: 1.5, map: map, context: &layer, connect: true, dash: [6,4])
                        }
                    } else {
                        draw(points: points, color: color, lineWidth: 2.1, map: map, context: &layer, connect: true)
                    }
                }
                if document.series.indices.contains(document.active) {
                    let series = document.series[document.active]
                    if series.kind == "function", let tree = try? MacMathParser(series.expr).parse() {
                        let f: (Double) -> Double = { tree.evaluate(x: $0, a: document.a, b: document.b, c: document.c) }
                        let derivativeTree = tree.derivative()
                        let secondTree = derivativeTree?.derivative()
                        let derivative: (Double) -> Double = { x in
                            if let derivativeTree { return derivativeTree.evaluate(x:x,a:document.a,b:document.b,c:document.c) }
                            let h=max(1e-5,abs(x)*1e-5); return (f(x+h)-f(x-h))/(2*h)
                        }
                        let second: (Double) -> Double = { x in
                            if let secondTree { return secondTree.evaluate(x:x,a:document.a,b:document.b,c:document.c) }
                            let h=max(1e-4,abs(x)*1e-4); return (derivative(x+h)-derivative(x-h))/(2*h)
                        }
                        let primitiveTree = tree.primitive(a:document.a,b:document.b,c:document.c)
                        if document.area {
                            let lo=max(document.xmin,min(document.from,document.to)), hi=min(document.xmax,max(document.from,document.to))
                            let samples = (0...160).map { i -> [Double] in
                                let x=lo+(hi-lo)*Double(i)/160
                                return [x, f(x)]
                            }
                            if samples.allSatisfy({ $0[1].isFinite }) {
                                var area=Path(); area.move(to:map(lo,0))
                                for point in samples { area.addLine(to:map(point[0],point[1])) }
                                area.addLine(to:map(hi,0)); area.closeSubpath()
                                layer.fill(area,with:.color(Color(hex:series.color).opacity(0.16)))
                                layer.stroke(area,with:.color(Color(hex:series.color).opacity(0.6)),lineWidth:1)
                            }
                        }
                        if document.derivative { draw(points:(0...samples).map { let x=document.xmin+(document.xmax-document.xmin)*Double($0)/Double(samples); return [x,derivative(x)] },color:Color(hex:series.color).opacity(0.72),lineWidth:1.4,map:map,context:&layer,connect:true,dash:[5,4]) }
                        if document.second { draw(points:(0...samples).map { let x=document.xmin+(document.xmax-document.xmin)*Double($0)/Double(samples); return [x,second(x)] },color:.orange.opacity(0.85),lineWidth:1.3,map:map,context:&layer,connect:true,dash:[2,3]) }
                        if document.primitive {
                            let primitive: (Double) -> Double = { x in primitiveTree?.evaluate(x:x,a:document.a,b:document.b,c:document.c) ?? MacGraphMath.integral(f,0,x) }
                            draw(points:(0...samples).map { let x=document.xmin+(document.xmax-document.xmin)*Double($0)/Double(samples); return [x,primitive(x)] },color:.purple.opacity(0.75),lineWidth:1.4,map:map,context:&layer,connect:true,dash:[7,4])
                        }
                        if document.tangent {
                            let y=f(document.probe), slope=derivative(document.probe)
                            draw(points:[[document.xmin,y+slope*(document.xmin-document.probe)],[document.xmax,y+slope*(document.xmax-document.probe)]],color:.yellow,lineWidth:1.5,map:map,context:&layer,connect:true,dash:[6,3])
                            dot(map(document.probe,y),color:.yellow,context:&layer)
                        }
                        if document.secant {
                            let y0=f(document.probe), y1=f(document.probe2), slope=(y1-y0)/(document.probe2-document.probe)
                            if slope.isFinite { draw(points:[[document.xmin,y0+slope*(document.xmin-document.probe)],[document.xmax,y0+slope*(document.xmax-document.probe)]],color:.pink,lineWidth:1.5,map:map,context:&layer,connect:true,dash:[6,3]); dot(map(document.probe,y0),color:.pink,context:&layer); dot(map(document.probe2,y1),color:.pink,context:&layer) }
                        }
                        if document.roots { for x in MacGraphMath.zeros(f,document.xmin,document.xmax) { dot(map(x,0),color:.white,context:&layer) } }
                        if document.extrema {
                            for x in MacGraphMath.zeros(derivative,document.xmin,document.xmax) {
                                let epsilon=max(1e-5,(document.xmax-document.xmin)*1e-5), before=derivative(x-epsilon), after=derivative(x+epsilon)
                                if before*after < 0 { dot(map(x,f(x)),color:before < after ? .green : .red,context:&layer) }
                            }
                        }
                        if document.inflections {
                            for x in MacGraphMath.zeros(second,document.xmin,document.xmax) {
                                let epsilon=max(1e-5,(document.xmax-document.xmin)*1e-5)
                                if second(x-epsilon)*second(x+epsilon) < 0 { dot(map(x,f(x)),color:.cyan,context:&layer) }
                            }
                        }
                        if document.limits {
                            dot(map(document.probe-1e-4,f(document.probe-1e-4)),color:.orange,context:&layer)
                            dot(map(document.probe+1e-4,f(document.probe+1e-4)),color:.purple,context:&layer)
                        }
                        if document.crossings {
                            for (index, other) in document.series.enumerated() where index != document.active && other.visible && other.kind == "function" {
                                guard let otherTree = try? MacMathParser(other.expr).parse() else { continue }
                                let difference: (Double) -> Double = { x in f(x)-otherTree.evaluate(x:x,a:document.a,b:document.b,c:document.c) }
                                for x in MacGraphMath.zeros(difference,document.xmin,document.xmax) { dot(map(x,f(x)),color:Color(hex:other.color),context:&layer) }
                            }
                        }
                    }
                }
                if document.cobweb, document.series.indices.contains(document.active), document.series[document.active].kind == "recurrence",
                   let series=document.series.indices.contains(document.active) ? document.series[document.active] : nil,
                   let tree=try? MacMathParser(series.expr).parse() {
                    var value=series.initial ?? 1, path=Path(), started=false
                    let start=Int(series.start ?? 0), end=Int(series.end ?? 0)
                    for index in start..<max(start,min(end,start+16)) {
                        let next=tree.evaluate(x:Double(index),n:Double(index),u:value,a:document.a,b:document.b,c:document.c)
                        guard value.isFinite,next.isFinite else { break }
                        if !started { path.move(to:map(value,0)); started=true }
                        path.addLine(to:map(value,next)); path.addLine(to:map(next,next)); value=next
                    }
                    var diagonal=Path(); diagonal.move(to:map(document.xmin,document.xmin)); diagonal.addLine(to:map(document.xmax,document.xmax))
                    layer.stroke(diagonal,with:.color(.purple.opacity(0.65)),style:StrokeStyle(lineWidth:1,dash:[5,4]))
                    layer.stroke(path,with:.color(.pink),lineWidth:1.4)
                }
            }
            for i in 0...8 {
                let x=document.xmin+(document.xmax-document.xmin)*Double(i)/8
                context.draw(Text(x.formatted(.number.precision(.fractionLength(0...2)))).font(.system(size:10)).foregroundStyle(.secondary), at: CGPoint(x:rect.minX+rect.width*CGFloat(i)/8,y:rect.maxY+14))
            }
            context.draw(Text(document.xLabel).font(.caption.weight(.semibold)).foregroundStyle(.secondary), at: CGPoint(x:rect.maxX-12,y:rect.maxY+28))
            context.draw(Text(document.yLabel).font(.caption.weight(.semibold)).foregroundStyle(.secondary), at: CGPoint(x:rect.minX-21,y:rect.minY+5))
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.uiLine, lineWidth: 1))
        .accessibilityLabel("Graphique mathématique de \(document.title)")
    }

    private func graphPoints(_ series: MacGraphSeries, document: MacGraphDocument, count: Int) -> [[Double]] {
        switch series.kind {
        case "points": return series.points ?? []
        case "explicit", "recurrence":
            guard let start=series.start, let end=series.end, end >= start, end-start <= 2000, let tree=try? MacMathParser(series.expr).parse() else { return [] }
            var result: [[Double]]=[]; var u=series.initial ?? 1
            for n in Int(start)...Int(end) {
                let rank=Double(n)
                let value=series.kind == "recurrence" ? u : tree.evaluate(x:rank,n:rank,u:u,a:document.a,b:document.b,c:document.c)
                result.append([rank,value])
                if series.kind == "recurrence" { u=tree.evaluate(x:rank,n:rank,u:u,a:document.a,b:document.b,c:document.c) }
            }
            return result
        case "parametric", "polar":
            guard let start=series.start,let end=series.end,end>start,let yTree=try? MacMathParser(series.expr).parse() else { return [] }
            let xTree=series.kind == "parametric" ? (try? MacMathParser(series.xExpr ?? "cos(t)").parse()) : nil
            return (0...count).map { i in let t=start+(end-start)*Double(i)/Double(count), r=yTree.evaluate(x:t,n:t,a:document.a,b:document.b,c:document.c); if series.kind == "polar" { return [r*cos(t),r*sin(t)] }; return [xTree?.evaluate(x:t,n:t,a:document.a,b:document.b,c:document.c) ?? .nan,r] }
        default:
            guard let tree=try? MacMathParser(series.expr).parse() else { return [] }
            let start=max(document.xmin,series.start ?? document.xmin), end=min(document.xmax,series.end ?? document.xmax)
            return (0...count).map { i in let x=start+(end-start)*Double(i)/Double(count); return [x,tree.evaluate(x:x,a:document.a,b:document.b,c:document.c)] }
        }
    }
    private func stepped(_ points: [[Double]]) -> [[Double]] {
        let ordered=points.filter { $0.count == 2 && $0.allSatisfy(\.isFinite) }.sorted { $0[0] < $1[0] }
        guard let first=ordered.first else { return [] }
        var result=[first]
        for point in ordered.dropFirst() {
            if let prior=result.last { result.append([point[0],prior[1]]) }
            result.append(point)
        }
        return result
    }
    private func draw(points: [[Double]], color: Color, lineWidth: CGFloat, map: (Double,Double)->CGPoint,
                      context: inout GraphicsContext, connect: Bool, dash: [CGFloat] = []) {
        var path=Path(), started=false
        for item in points where item.count >= 2 {
            guard item[0].isFinite,item[1].isFinite else { started=false; continue }
            let p=map(item[0],item[1])
            guard p.x.isFinite,p.y.isFinite else { started=false; continue }
            if connect { if started { path.addLine(to:p) } else { path.move(to:p); started=true } }
            else { dot(p,color:color,context:&context) }
        }
        if connect { context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:lineWidth,lineCap:.round,lineJoin:.round,dash:dash)) }
    }
    private func dot(_ p: CGPoint, color: Color, context: inout GraphicsContext) {
        guard p.x.isFinite, p.y.isFinite else { return }
        let rect=CGRect(x:p.x-3,y:p.y-3,width:6,height:6); context.fill(Path(ellipseIn:rect),with:.color(color))
    }
}

private extension Color {
    init(hex: String) {
        let raw=hex.trimmingCharacters(in: CharacterSet(charactersIn:"#")); let value=UInt64(raw,radix:16) ?? 0x61e3ff
        self.init(.sRGB,red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255,opacity:1)
    }
}
