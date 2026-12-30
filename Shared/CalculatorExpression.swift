import Foundation

/// Évaluation d'une saisie de calculatrice : + − × ÷, %, π, √, parenthèses et
/// multiplication implicite. Renvoie `nil` si la saisie est incomplète ou
/// invalide (`NSExpression` faisait planter l'app dans ce cas).
enum CalculatorExpression {
    static func evaluate(_ input: String) -> Double? {
        let characters = Array(input.filter { !$0.isWhitespace })
        guard !characters.isEmpty, characters.count <= 200 else { return nil }
        var parser = Parser(characters: characters)
        guard let value = parser.sum(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    private struct Parser {
        let characters: [Character]
        var index = 0

        init(characters: [Character]) { self.characters = characters }

        var isAtEnd: Bool { index >= characters.count }
        private var current: Character? { isAtEnd ? nil : characters[index] }

        private mutating func take(_ options: Set<Character>) -> Bool {
            guard let current, options.contains(current) else { return false }
            index += 1
            return true
        }

        mutating func sum() -> Double? {
            guard var value = product() else { return nil }
            while true {
                if take(["+"]) {
                    guard let next = product() else { return nil }
                    value += next
                } else if take(["-", "−"]) {
                    guard let next = product() else { return nil }
                    value -= next
                } else {
                    return value
                }
            }
        }

        private mutating func product() -> Double? {
            guard var value = signed() else { return nil }
            while let character = current {
                if take(["*", "×"]) {
                    guard let next = signed() else { return nil }
                    value *= next
                } else if take(["/", "÷"]) {
                    guard let next = signed() else { return nil }
                    value /= next
                } else if character == "(" || character == "π" || character == "√" || Self.isDigit(character) {
                    guard let next = signed() else { return nil }
                    value *= next
                } else {
                    break
                }
            }
            return value
        }

        private mutating func signed() -> Double? {
            if take(["-", "−"]) { return signed().map { -$0 } }
            if take(["+"]) { return signed() }
            guard var value = primary() else { return nil }
            while take(["%"]) { value /= 100 }
            return value
        }

        private mutating func primary() -> Double? {
            if take(["π"]) { return Double.pi }
            if take(["√"]) { return primary().map { $0.squareRoot() } }
            if take(["("]) {
                guard let value = sum() else { return nil }
                // Une parenthèse finale oubliée est fermée automatiquement.
                guard take([")"]) || isAtEnd else { return nil }
                return value
            }
            return number()
        }

        private mutating func number() -> Double? {
            var text = ""
            while let character = current, Self.isDigit(character) || character == "." || character == "," {
                text.append(character == "," ? "." : character)
                index += 1
            }
            guard !text.isEmpty else { return nil }
            // Un résultat précédent peut être réutilisé sous la forme 1.5e+20.
            if current == "e" {
                index += 1
                text.append("e")
                if let sign = current, sign == "+" || sign == "-" {
                    text.append(sign)
                    index += 1
                }
                while let character = current, Self.isDigit(character) {
                    text.append(character)
                    index += 1
                }
            }
            return Double(text)
        }

        private static func isDigit(_ character: Character) -> Bool {
            ("0"..."9").contains(character)
        }
    }
}
