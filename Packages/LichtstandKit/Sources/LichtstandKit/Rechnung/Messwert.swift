import Foundation

/// Laborwert oder Essen? „Eisen“ steht beim Essen meist auf der Packung, „Eisen 45 µg/l“ aber im Befund. Laborwerte gehen an keine KI,
/// deshalb bleibt im Zweifel zu viel hier. Eine Wortliste hat immer Lücken.
extension QuestionTopic {
    /// Nur für Text, der Essen beschreibt. Im freien Gespräch gilt `mentionsBloodReport`.
    static func mentionsReport(inMeal text: String) -> Bool {
        let plain = folded(text).replacingOccurrences(of: "(?<=[0-9])[.,](?=[0-9])", with: "", options: .regularExpression)
        // Diese Einheiten stehen auf keiner Packung.
        if has("(mmol|[µμu]mol|nmol|pmol|mval)", in: plain) || has("(m?g|[µμu]g|ng) ?(/|pro|je) ?(dl|deziliter)", in: plain) || has("(ng|pg|m?ie|m?iu|m?u) ?(/|pro|je) ?(ml|l|liter)", in: plain) { return true }

        let found = words(plain.replacingOccurrences(of: "%", with: " prozent ").replacingOccurrences(of: "[,;\n•]", with: " \(gap) ", options: .regularExpression))
        if mentionsNamedReport(found) { return true }
        let named = found.indices.filter { isNutrient(found[$0]) }
        guard !named.isEmpty else { return false }
        // Auf Mineralwasser steht das auch, zusammen mit so einem Wort bleibt es trotzdem hier.
        if has("(mg|[µμu]g|mcg) ?(/|pro|je) ?(ml|l|liter)", in: plain) || found.contains(where: isMedical) { return true }
        return named.contains { at in
            if at > found.startIndex, found[at - 1].hasPrefix("mein") { return true }
            guard let end = endOfName(at, in: found) else { return false }
            // „240 Cholesterin“, aber nicht „1 Vitamin D“.
            if at > found.startIndex, found[at] != "vitamin", Int(found[at - 1]) != nil { return true }
            return isMeasured(found, after: end)
        }
    }

    private static let gap = "trenner"
    private static let nutrients: Set<String> = ["eisen", "kalium", "natrium", "magnesium", "calcium", "kalzium", "zink", "selen", "jod", "kupfer", "phosphat", "folsaure", "folat", "harnsaure", "b12", "vitamin"]
    /// „Eisen“ und „Kaliumspiegel“, aber nicht „cholesterinarm“.
    private static func isNutrient(_ word: String) -> Bool {
        if word.contains("cholesterin") { return !["cholesterinarm", "cholesterinfrei", "cholesterinbewusst"].contains(where: word.hasPrefix) }
        return nutrients.contains(word) || nutrients.contains(where: word.hasPrefix) && (isMedical(word) || word.contains("mangel"))
    }

    /// Wörter eines Befunds. Nur neben einem Nährstoff gefragt.
    private static func isMedical(_ word: String) -> Bool {
        if word.contains("blut") { return !["blutwurst", "blutorange"].contains(where: word.hasPrefix) }
        if ["wert", "werte", "werten", "werts", "wertes"].contains(where: word.hasSuffix) { return !["nahrwert", "brennwert", "preiswert"].contains(where: word.hasPrefix) }
        return ["spiegel", "spiegels"].contains(where: word.hasSuffix) || word.contains("mangel") || ["niedrig", "erhoht", "hoher", "hohe", "hohem", "hohen", "hohes", "hoch"].contains { $0 == word || $0 == "niedrig" && word.hasPrefix($0) }
    }

    /// Das letzte Wort des Namens: „Vitamin B 12“ ist ein Name, kein Messwert.
    private static func endOfName(_ at: Int, in found: [String]) -> Int? {
        guard found[at] == "vitamin" else { return at }
        guard at + 1 < found.count, found[at + 1] != gap else { return nil }
        return found[at + 1] == "b" && at + 2 < found.count && Int(found[at + 2]) != nil ? at + 2 : at + 1
    }

    private static let betweenNameAndValue: Set<String> = ["ist", "war", "liegt", "lag", "betragt", "betrug", "bei", "auf", "von", "jetzt", "heute", "gestern", "aktuell", "derzeit", "zuletzt", "etwa", "ca", "rund", "nur", "noch", "knapp", "uber",
                                                           "unter", "gesamt", "gemessen", "wieder", "immer", "schon", "leider"]
    private static let foodUnits: Set<String> = ["g", "mg", "kg", "µg", "μg", "ug", "mcg", "gramm", "milligramm", "mikrogramm", "ie", "iu", "ml", "cl", "l", "liter", "el", "tl", "prozent", "kcal", "x", "mal", "uhr", "stuck", "tropfen", "glas", "glaser",
                                                 "becher", "riegel"]
    private static let foodUnitStarts = ["scheibe", "tasse", "portion", "packung", "tablette", "kapsel", "dose", "loffel", "essloffel", "teeloffel"]

    /// Hinter dem Namen steht eine Zahl ohne Einheit vom Essen. „Mit Eisen, 2 Bananen“ zählt die nächste Zutat.
    private static func isMeasured(_ found: [String], after end: Int) -> Bool {
        var at = end + 1, isSeparate = false, isSentence = false
        while at < found.count, found[at] == gap || betweenNameAndValue.contains(found[at]) {
            if found[at] == gap { isSeparate = true } else { isSentence = true }
            at += 1
        }
        guard at < found.count, Int(found[at]) != nil else { return false }
        guard at + 1 < found.count, found[at + 1] != gap else { return true }
        let next = found[at + 1]
        return !foodUnits.contains(next) && !foodUnitStarts.contains(where: next.hasPrefix) && (isSentence || !isSeparate)
    }

    private static func has(_ unit: String, in plain: String) -> Bool { plain.range(of: "(?<!\\p{L})\(unit)(?!\\p{L})", options: .regularExpression) != nil }
}
