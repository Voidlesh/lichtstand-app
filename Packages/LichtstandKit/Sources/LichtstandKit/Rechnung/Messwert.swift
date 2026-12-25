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

/// Blutzucker und Blutdruck gehen an keine KI, auch nicht selbst getippt. Es zählt das Wort zusammen mit einem Messwert:
/// „Mein Blutdruck ist 130/85“ bleibt hier, „Wie senke ich meinen Blutdruck?“ geht hinaus. Im Zweifel bleibt es hier, Lücken hat auch diese Liste.
extension QuestionTopic {
    /// Wozu ein eigener Wert im Text steht. Leer: kein Wort oder kein Wert.
    static func readings(in text: String) -> [QuestionTopic] {
        var plain = text
        for (pattern, new) in [("(?<=[0-9])[.,](?=[0-9])", ""), ("(?<![0-9])[0-2]?[0-9]:[0-5][0-9](?![0-9])( Uhr)?", " "), ("(\\p{L})([0-9])", "$1 $2"), ("([0-9])(\\p{L})", "$1 $2"), ("%", " prozent "), ("[.,;!?()\n]", " \(gap) ")] {
            plain = plain.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        let raw = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init), found = raw.map(folded)
        let named = found.indices.map { measured(found, at: $0) }
        var topics: [QuestionTopic] = []
        for topic in named.compactMap({ $0 }) where !topics.contains(topic) { topics.append(topic) }
        guard !topics.isEmpty else { return [] }
        let hasValue = found.indices.contains { at in
            guard Int(found[at]) != nil || found[at].contains("hundert") else { return false }
            let last = at > 0 ? found[at - 1] : gap, next = at + 1 < found.count ? found[at + 1] : gap
            if next == "mmol" || next == "mmhg" || next == "mg" && at + 2 < found.count && found[at + 2] == "dl" { return true }
            // Steht das Wort im selben Satzteil davor, ist auch „240 mg“ ein Messwert.
            let clause = (found[..<at].lastIndex(of: gap) ?? -1) + 1
            if next == "mg", named[clause..<at].contains(where: { $0 != nil }) { return true }
            if ["letzte", "letzten", "letzter", "typ", "omega", "vitamin", "b", "d", "q"].contains(last) || foodUnits.contains(next) || otherUnits.contains(next) || foodUnitStarts.contains(where: next.hasPrefix) { return false }
            let before = found[..<at].lastIndex { !betweenNameAndValue.contains($0) }
            if let before, named[before] != nil { return true }
            // „2 Brötchen“, „3 Tipps“: Hinter der Zahl steht, was gezählt wird.
            return next == gap || named[at + 1] != nil || raw[at + 1].first?.isUppercase != true
        }
        return hasValue ? topics : []
    }

    private static let otherUnits: Set<String> = ["tag", "tage", "tagen", "stunde", "stunden", "minute", "minuten", "min", "woche", "wochen", "monat", "monate", "monaten", "jahr", "jahre", "jahren", "schritt", "schritte", "schritten", "km", "kilometer",
                                                  "euro", "januar", "februar", "marz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]

    /// Blutzucker oder Blutdruck, auch mit einem falschen Buchstaben. „Blutdruckmessgerät“ und „Glukosesirup“ sind keine Messwerte.
    private static func measured(_ found: [String], at index: Int) -> QuestionTopic? {
        let word = found[index]
        if ["gerat", "tablett", "mittel", "medikament", "senker", "sirup"].contains(where: word.contains) { return nil }
        if word.contains("blutdruck") || word.hasPrefix("systol") || word.hasPrefix("diastol") || Intake.distance(word, "blutdruck", limit: 1) <= 1 { return .bloodPressure }
        let isOwnSugar = word == "zucker" && index > 0 && found[index - 1].hasPrefix("mein")
        return isOwnSugar || word == "bz" || ["blutzucker", "zuckerwert", "zuckerspiegel", "glukose", "glucose", "nuchternzucker", "langzeitzucker"].contains(where: word.contains) || Intake.distance(word, "blutzucker", limit: 1) <= 1 ? .bloodGlucose : nil
    }
}
