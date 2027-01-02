import AVFoundation
import Foundation

/// Cleans Luma's replies and spells out common mathematical notation before
/// handing the text to Apple's on-device speech synthesizer.
enum LumaSpeechText {
    static func preferredFrenchVoice() -> AVSpeechSynthesisVoice? {
        let frenchVoices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("fr") }
        let franceVoices = frenchVoices.filter { $0.language.caseInsensitiveCompare("fr-FR") == .orderedSame }
        let candidates = franceVoices.isEmpty ? frenchVoices : franceVoices
        if let voice = candidates.max(by: { qualityRank($0.quality) < qualityRank($1.quality) }) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: "fr-FR")
    }

    private static func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 2
        case .enhanced: return 1
        default: return 0
        }
    }

    private static let words: [String: String] = [
        "times": "fois", "cdot": "fois", "div": "divisé par", "pm": "plus ou moins",
        "mp": "moins ou plus", "leq": "inférieur ou égal à", "le": "inférieur ou égal à",
        "leqslant": "inférieur ou égal à", "geq": "supérieur ou égal à", "ge": "supérieur ou égal à",
        "geqslant": "supérieur ou égal à", "neq": "différent de", "ne": "différent de",
        "approx": "environ égal à", "simeq": "environ égal à", "equiv": "congru à",
        "infty": "l'infini", "to": "tend vers", "rightarrow": "donne", "longrightarrow": "donne",
        "mapsto": "donne", "Rightarrow": "donc", "implies": "donc", "Leftrightarrow": "équivaut à",
        "iff": "équivaut à", "in": "appartient à", "notin": "n'appartient pas à",
        "subset": "est inclus dans", "cup": "union", "cap": "inter", "forall": "pour tout",
        "exists": "il existe", "emptyset": "l'ensemble vide", "perp": "perpendiculaire à",
        "parallel": "parallèle à", "sin": "sinus", "cos": "cosinus", "tan": "tangente",
        "ln": "logarithme népérien", "log": "logarithme", "exp": "exponentielle", "lim": "limite",
        "sum": "somme", "prod": "produit", "int": "intégrale", "circ": "degrés", "degree": "degrés",
        "dots": "et ainsi de suite", "ldots": "et ainsi de suite", "cdots": "et ainsi de suite",
        "alpha": "alpha", "beta": "bêta", "gamma": "gamma", "delta": "delta", "epsilon": "epsilon",
        "theta": "thêta", "lambda": "lambda", "mu": "mu", "nu": "nu", "pi": "pi", "rho": "rho",
        "sigma": "sigma", "tau": "tau", "phi": "phi", "omega": "oméga", "Delta": "delta", "Omega": "oméga",
    ]

    private static let symbols: [String: String] = [
        "×": "fois", "⋅": "fois", "÷": "divisé par", "±": "plus ou moins", "≤": "inférieur ou égal à",
        "≥": "supérieur ou égal à", "≠": "différent de", "≈": "environ égal à", "∞": "l'infini",
        "π": "pi", "→": "donne", "⇒": "donc", "⇔": "équivaut à", "∈": "appartient à",
        "∉": "n'appartient pas à", "∀": "pour tout", "∃": "il existe", "∪": "union", "∩": "inter",
        "∑": "somme", "∫": "intégrale", "α": "alpha", "β": "bêta", "θ": "thêta", "λ": "lambda",
        "μ": "mu", "Δ": "delta", "Ω": "oméga", "ω": "oméga",
    ]

    private static let sets: [String: String] = [
        "R": "l'ensemble des réels", "N": "l'ensemble des entiers naturels",
        "Z": "l'ensemble des entiers relatifs", "Q": "l'ensemble des rationnels", "C": "l'ensemble des complexes",
    ]

    private static let units: [(String, String)] = [
        ("km/h", "kilomètres par heure"), ("m/s²", "mètres par seconde carrée"), ("m/s", "mètres par seconde"),
        ("g/mol", "grammes par mole"), ("mol/L", "moles par litre"), ("g/L", "grammes par litre"),
        ("kg/m³", "kilogrammes par mètre cube"), ("g/cm³", "grammes par centimètre cube"),
        ("km²", "kilomètres carrés"), ("cm²", "centimètres carrés"), ("mm²", "millimètres carrés"),
        ("m²", "mètres carrés"), ("cm³", "centimètres cubes"), ("dm³", "décimètres cubes"),
        ("m³", "mètres cubes"), ("°C", "degrés Celsius"), ("°", "degrés"), ("kWh", "kilowattheures"),
        ("km", "kilomètres"), ("cm", "centimètres"), ("mm", "millimètres"), ("kg", "kilogrammes"),
        ("mg", "milligrammes"), ("mL", "millilitres"), ("cL", "centilitres"), ("Hz", "hertz"),
        ("kJ", "kilojoules"), ("min", "minutes"), ("m", "mètres"), ("g", "grammes"), ("L", "litres"),
        ("N", "newtons"), ("J", "joules"), ("W", "watts"), ("V", "volts"), ("A", "ampères"),
        ("%", "pour cent"),
    ]

    static func prepare(_ raw: String) -> String {
        var text = raw
        text = replacing(text, pattern: #"```[\s\S]*?```"#, with: " ")
        text = replacingMatches(text, pattern: #"!?\[([^\]]*)\]\([^)]*\)"#) { match, source in
            captured(match, group: 1, in: source) ?? " "
        }
        text = replacing(text, pattern: #"https?://\S+"#, with: " ")
        text = replacingMathDelimiters(text)
        text = replacingMatches(text, pattern: #"\\(?:d?frac|sqrt|vec)(?:\[[^\]]*\])?\{[^\n.;]*"#) { match, source in
            guard let range = Range(match.range, in: source) else { return "" }
            return " \(formula(String(source[range]))) "
        }
        text = replaceUnits(text)
        text = replacingNumericFractions(text)
        text = operations(text, readSlashes: false)
        text = replacing(text, pattern: #"<[^>]+>"#, with: " ")
        text = replacing(text, pattern: #"^\s*(?:#{1,6}|[-*•]|:::\w*)\s*"#, with: "", options: .anchorsMatchLines)
        text = replacing(text, pattern: #"[*_`~|]+"#, with: "")
        text = replacing(text, pattern: #"\s+"#, with: " ")
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2_000))
    }

    private static func replacingMathDelimiters(_ source: String) -> String {
        let pattern = #"\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)|\$([^$\n]{1,300}?)\$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let nsSource = source as NSString
        var output = source
        for match in regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)).reversed() {
            let formulaRange = (1...4).map { match.range(at: $0) }.first { $0.location != NSNotFound }
            guard let formulaRange else { continue }
            let value = nsSource.substring(with: formulaRange)
            guard let range = Range(match.range, in: output) else { continue }
            output.replaceSubrange(range, with: " \(formula(value)) ")
        }
        return output
    }

    private static func formula(_ source: String) -> String {
        var text = replacing(source, pattern: #"\\(?:left|right|displaystyle|textstyle|limits|quad|qquad)(?![A-Za-z])|\\[,;!:]"#, with: " ")
        text = replacing(text, pattern: #"\^\s*(?:\\circ(?![A-Za-z])|\{\s*\\circ\s*\})"#, with: " degrés ")
        text = replacing(text, pattern: #"\\(?:big|Big|bigg|Bigg)[lr]?|\\\\|&|\\(?:begin|end)\{[^}]*\}"#, with: " ")

        text = replacingCommand(text, name: "dfrac", argumentCount: 2) { fraction($0, $1) }
        text = replacingCommand(text, name: "tfrac", argumentCount: 2) { fraction($0, $1) }
        text = replacingCommand(text, name: "frac", argumentCount: 2) { fraction($0, $1) }
        text = replacingCommand(text, name: "sqrt", argumentCount: 1, supportsOption: true) { value, root in
            guard !root.isEmpty, root != "2" else { return "racine carrée de \(formula(value))" }
            return "racine \(root == "3" ? "cubique" : "\(root)-ième") de \(formula(value))"
        }
        text = replacingCommand(text, name: "vec", argumentCount: 1) { value, _ in "vecteur \(formula(value))" }
        text = replacingCommand(text, name: "overrightarrow", argumentCount: 1) { value, _ in "vecteur \(formula(value))" }
        text = replacingCommand(text, name: "overline", argumentCount: 1) { value, _ in "\(formula(value)) barre" }
        text = replacingCommand(text, name: "mathbb", argumentCount: 1) { value, _ in sets[value.trimmingCharacters(in: .whitespaces)] ?? value }
        for name in ["text", "mathrm", "mathbf", "mathit", "operatorname", "boxed"] {
            text = replacingCommand(text, name: name, argumentCount: 1) { value, _ in formula(value) }
        }
        text = replacingMatches(text, pattern: #"\\([A-Za-z]+)"#) { match, source in
            let name = captured(match, group: 1, in: source) ?? ""
            return " \(words[name] ?? (name == "varphi" ? "phi" : name == "varepsilon" ? "epsilon" : "")) "
        }
        text = replacing(text, pattern: #"\\([%{}#&_$])"#, with: "$1")
        return operations(text)
    }

    private static func operations(_ source: String, readSlashes: Bool = true) -> String {
        var text = source
        for (symbol, word) in symbols {
            text = text.replacingOccurrences(of: symbol, with: " \(word) ")
        }
        text = replacingMatches(text, pattern: #"\(([^()]*[+\-−][^()]*)\)\s*\^\s*(?:\{([^{}]*)\}|(-?\w+))"#) { match, source in
            let inside = captured(match, group: 1, in: source) ?? ""
            let exponent = captured(match, group: 2, in: source) ?? captured(match, group: 3, in: source) ?? ""
            return "\(inside), le tout\(power(exponent)),"
        }
        text = replacingMatches(text, pattern: #"\^\s*\{([^{}]*)\}|\^\s*(-?\d+|\w)"#) { match, source in
            power(captured(match, group: 1, in: source) ?? captured(match, group: 2, in: source) ?? "")
        }
        text = replacing(text, pattern: #"_\s*\{([^{}]*)\}"#, with: " indice $1 ")
        text = replacing(text, pattern: #"_\s*(\w)"#, with: " indice $1 ")
        text = replacing(text, pattern: #"([a-zA-Z])''\s*\("#, with: "$1 seconde (")
        text = replacing(text, pattern: #"([a-zA-Z])['′]\s*\("#, with: "$1 prime (")
        text = replacing(text, pattern: #"\(([^()]*)\)"#, with: " $1 ")
        text = replacing(text, pattern: #"\s*\*\s*"#, with: " fois ")
        text = replacing(text, pattern: #"(\d)\s*(?=\()"#, with: "$1 fois ")
        text = replacing(text, pattern: #"[()[\]{}]"#, with: " ")
        text = replacing(text, pattern: #"<="#, with: " inférieur ou égal à ")
        text = replacing(text, pattern: #">="#, with: " supérieur ou égal à ")
        text = replacing(text, pattern: #"<"#, with: " inférieur à ")
        text = replacing(text, pattern: #">"#, with: " supérieur à ")
        text = replacing(text, pattern: #"="#, with: " égale ")
        text = replacing(text, pattern: #"\+"#, with: " plus ")
        text = replacing(text, pattern: #"(?<![a-zà-ÿ]{2})[-−]|[-−](?![a-zà-ÿ]{2})"#, with: " moins ")
        if readSlashes { text = replacing(text, pattern: #"/"#, with: " sur ") }
        text = replacing(text, pattern: #"!"#, with: " factorielle ")
        return text
    }

    private static func replaceUnits(_ source: String) -> String {
        var text = source
        for (unit, spoken) in units {
            let escaped = NSRegularExpression.escapedPattern(for: unit)
            text = replacing(text, pattern: #"(\d+(?:[.,]\d+)?)[\s\x{00a0}\x{202f}]?"# + escaped + #"(?![\p{L}\d²³/])"#, with: "$1 \(spoken)")
        }
        return text
    }

    private static func replacingNumericFractions(_ source: String) -> String {
        let dateWords = "le|du|au|dès le|avant le|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche"
        let pattern = #"(?i)(\b(?:"# + dateWords + #")\s+)?(?<![\d/])(\d+(?:[.,]\d+)?)\s*/\s*(\d+)\b(?!/)"#
        return replacingMatches(source, pattern: pattern) { match, value in
            if let datePrefix = captured(match, group: 1, in: value), !datePrefix.isEmpty {
                guard let range = Range(match.range, in: value) else { return "" }
                return String(value[range])
            }
            let numerator = captured(match, group: 2, in: value) ?? ""
            let denominator = captured(match, group: 3, in: value) ?? ""
            return "\(numerator) sur \(denominator)"
        }
    }

    private static func fraction(_ numerator: String, _ denominator: String) -> String {
        let top = numerator.trimmingCharacters(in: .whitespacesAndNewlines)
        let bottom = denominator.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = ["2": "demi", "3": "tiers", "4": "quart"]
        if top.range(of: #"^\d+$"#, options: .regularExpression) != nil, let name = names[bottom] {
            let plural = Int(top).map { $0 > 1 && name != "tiers" } == true ? "s" : ""
            return "\(top) \(name)\(plural)"
        }
        return top.range(of: #"[+\-=]"#, options: .regularExpression) != nil || bottom.range(of: #"[+\-=]"#, options: .regularExpression) != nil
            ? "\(formula(top)), le tout sur \(formula(bottom)),"
            : "\(formula(top)) sur \(formula(bottom))"
    }

    private static func power(_ raw: String) -> String {
        let exponent = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if exponent == "2" { return " au carré" }
        if exponent == "3" { return " au cube" }
        return " puissance \(exponent)"
    }

    private static func replacingCommand(
        _ source: String,
        name: String,
        argumentCount: Int,
        supportsOption: Bool = false,
        transform: (String, String) -> String
    ) -> String {
        let input = source as NSString
        let marker = "\\\(name)" as NSString
        var output = ""
        var cursor = 0
        while cursor < input.length {
            let searchRange = NSRange(location: cursor, length: input.length - cursor)
            let found = input.range(of: marker as String, options: [], range: searchRange)
            guard found.location != NSNotFound else {
                output += input.substring(from: cursor)
                break
            }
            var position = NSMaxRange(found)
            if position < input.length, isLetter(input.character(at: position)) {
                output += input.substring(with: NSRange(location: cursor, length: NSMaxRange(found) - cursor))
                cursor = NSMaxRange(found)
                continue
            }
            output += input.substring(with: NSRange(location: cursor, length: found.location - cursor))
            var option = ""
            if supportsOption, position < input.length, input.character(at: position) == 91,
               let end = closingBracket(in: input, start: position) {
                option = input.substring(with: NSRange(location: position + 1, length: end - position - 2))
                position = end
            }
            var arguments: [String] = []
            while arguments.count < argumentCount {
                while position < input.length, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(input.character(at: position)) ?? " ") { position += 1 }
                guard position < input.length else { break }
                if input.character(at: position) == 123, let end = closingBrace(in: input, start: position) {
                    arguments.append(input.substring(with: NSRange(location: position + 1, length: end - position - 2)))
                    position = end
                } else {
                    let range = input.rangeOfComposedCharacterSequence(at: position)
                    arguments.append(input.substring(with: range))
                    position = NSMaxRange(range)
                }
            }
            guard arguments.count == argumentCount else {
                output += input.substring(with: found)
                cursor = NSMaxRange(found)
                continue
            }
            output += " \(transform(arguments[0], argumentCount > 1 ? arguments[1] : option)) "
            cursor = position
        }
        return output
    }

    private static func closingBrace(in text: NSString, start: Int) -> Int? {
        var depth = 0
        for index in start..<text.length {
            let character = text.character(at: index)
            if character == 123 { depth += 1 }
            if character == 125 {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
        }
        return nil
    }

    private static func closingBracket(in text: NSString, start: Int) -> Int? {
        guard let end = (start..<text.length).first(where: { text.character(at: $0) == 93 }) else { return nil }
        return end + 1
    }

    private static func isLetter(_ value: unichar) -> Bool {
        (value >= 65 && value <= 90) || (value >= 97 && value <= 122)
    }

    private static func captured(_ match: NSTextCheckingResult, group: Int, in source: String) -> String? {
        let range = match.range(at: group)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: source) else { return nil }
        return String(source[swiftRange])
    }

    private static func replacingMatches(
        _ source: String,
        pattern: String,
        transform: (NSTextCheckingResult, String) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let nsSource = source as NSString
        var output = source
        for match in regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)).reversed() {
            guard let range = Range(match.range, in: output) else { continue }
            output.replaceSubrange(range, with: transform(match, source))
        }
        return output
    }

    private static func replacing(_ source: String, pattern: String, with template: String, options: NSRegularExpression.Options = []) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return source }
        return regex.stringByReplacingMatches(in: source, range: NSRange(location: 0, length: (source as NSString).length), withTemplate: template)
    }
}
