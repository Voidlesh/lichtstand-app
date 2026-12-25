import Foundation
import LichtstandKit

/// Versteht „300 ml Wasser“, „0,5 l Wasser eingetragen“ und „Trag bitte 80 mg Koffein ein“. Alles andere bleibt eine Frage.
public enum DrinkSentence {
    /// Argumente für `log_drink`, oder `nil`.
    public static func arguments(_ text: String) -> JSONValue? {
        guard text.count <= 80, !text.contains("?") else { return nil }
        var words = text.lowercased().split { $0.isWhitespace || $0 == "!" }.map(String.init)
        // Satzzeichen am Wortende gehören nicht dazu, in „0,5“ schon.
        words = words.map { String($0.reversed().drop { ".,;:".contains($0) }.reversed()) }.filter { !$0.isEmpty }
        guard let index = words.firstIndex(where: { $0.first?.isNumber == true }) else { return nil }
        let digits = String(words[index].prefix { $0.isNumber || $0 == "," || $0 == "." })
        var unit = String(words[index].dropFirst(digits.count))
        words.remove(at: index)
        if unit.isEmpty {
            guard index < words.count else { return nil }
            unit = words.remove(at: index)
        }
        guard index < words.count, let drink = ["wasser": "water", "koffein": "caffeine"][words[index]] else { return nil }
        words.remove(at: index)
        guard Set(words).isSubset(of: fillers), let amount = amount(digits, unit: unit, drink: drink) else { return nil }
        return ["kind": .string(drink), "amount": .number(amount)]
    }

    private static let fillers: Set<String> = ["trag", "trage", "bitte", "ein", "mir", "noch", "eingetragen", "eintragen"]

    private static func amount(_ digits: String, unit: String, drink: String) -> Double? {
        let isLitre = ["l", "liter"].contains(unit)
        guard drink == "water" ? isLitre || ["ml", "milliliter"].contains(unit) : ["mg", "milligramm"].contains(unit) else { return nil }
        var plain = digits.replacingOccurrences(of: ",", with: ".")
        // „1.000 ml“ sind tausend, „0.500 l“ ein halber Liter.
        if !isLitre, digits.range(of: "^[1-9][0-9]{0,2}\\.[0-9]{3}$", options: .regularExpression) != nil { plain = digits.replacingOccurrences(of: ".", with: "") }
        return Double(plain).map { isLitre ? $0 * 1000 : $0 }
    }
}
