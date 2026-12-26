import Foundation

/// Eigene Messwerte in einem Text. Laborwerte, Blutzucker und Blutdruck gehen an keine KI, auch nicht selbst getippt. Im Zweifel bleibt zu viel
/// hier: Bei einer Essensbeschreibung hilft „Trotzdem schätzen“. Eine Wortliste hat trotzdem immer Lücken.
extension QuestionTopic {
    /// Nur für Text, der Essen beschreibt. Im freien Gespräch gilt `mentionsBloodReport`.
    static func mentionsReport(inMeal text: String) -> Bool {
        // Diese Einheiten stehen auf keiner Packung.
        if hasReportUnit(text) || mentionsNamedReport(words(text)) || hasReportValue(text) { return true }
        let found = MeasuredText(text), named = found.reportNames
        return named.contains(true) && (found.words.contains(where: isMedical) || named.indices.dropFirst().contains { named[$0] && found.words[$0 - 1].hasPrefix("mein") })
    }

    /// Name eines Laborwerts und eine Zahl im selben Satz: „Mein Cholesterin ist 240, was kann ich essen?“, aber nicht „Müsli mit 14 mg Eisen“.
    static func hasReportValue(_ text: String) -> Bool {
        guard text.contains(where: \.isNumber) || text.localizedCaseInsensitiveContains("hundert") else { return false }
        let sentences = text.replacingOccurrences(of: "[!?;\n]|\\.(?=\\s+\\p{Lu}|\\s*$)", with: "\u{1}", options: .regularExpression).components(separatedBy: "\u{1}")
        return sentences.contains { sentence in
            let found = MeasuredText(sentence), named = found.reportNames
            // „mg/l“ steht auch auf Mineralwasser, zusammen mit so einem Namen bleibt es trotzdem hier.
            return named.contains(true) && (hasReportUnit(sentence) || hasUnit("(m?g|[µμu]g|mcg) ?(/|pro|je) ?(ml|l|liter)", in: sentence) || found.hasValue(named))
        }
    }

    /// Wozu ein eigener Wert im Text steht, Blutzucker oder Blutdruck. „Wie senke ich meinen Blutdruck?“ hat keinen und geht hinaus.
    public static func readings(in text: String) -> [QuestionTopic] {
        let found = MeasuredText(text), named = found.words.indices.map { reading(found.words, at: $0) }
        var topics: [QuestionTopic] = []
        for topic in named.compactMap({ $0 }) where !topics.contains(topic) { topics.append(topic) }
        if topics.isEmpty || !found.hasValue(named.map { $0 != nil }, isReading: true) { topics = [] }
        // „RR 130/85“ und „150 zu 95“ sind auch ohne ein Wort davor ein Blutdruck.
        if !topics.contains(.bloodPressure), PrivateWords.hasPressure(text) { topics.append(.bloodPressure) }
        return topics
    }

    /// Text aus einer anderen KI, Satz für Satz: So lässt `MemoryImport` weg, was hierbleibt, und so prüft `priority` den Rest. Als Ganzes geprüft
    /// hielte ein Wort aus einem Satz mit einer Zahl aus einem anderen den ganzen Text an.
    public static func staysHere(imported text: String) -> Bool { sentences(text).contains { mentionsBloodReport($0) || !readings(in: $0).isEmpty } }

    public static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            var current = ""
            for word in line.split(separator: " ") {
                current += (current.isEmpty ? "" : " ") + word
                // „am 3. März“ ist kein Satzende.
                let isOrdinal = word.last == "." && word.count > 1 && word.dropLast().allSatisfy(\.isNumber)
                if let end = word.last, ".!?;".contains(end), !isOrdinal { result.append(current); current = "" }
            }
            if !current.isEmpty { result.append(current) }
        }
        return result
    }

    /// Blutzucker oder Blutdruck, auch mit einem falschen Buchstaben. „Blutdruckmessgerät“ und „Glukosesirup“ sind keine Messwerte.
    private static func reading(_ found: [String], at index: Int) -> QuestionTopic? {
        let word = found[index]
        if ["gerat", "tablett", "mittel", "medikament", "senker", "sirup"].contains(where: { word.contains($0) }) { return nil }
        if word.contains("blutdruck") || word.hasPrefix("systol") || word.hasPrefix("diastol") || Intake.distance(word, "blutdruck", limit: 1) <= 1 { return .bloodPressure }
        if word == "bz" || word == "zucker" && index > 0 && found[index - 1].hasPrefix("mein") { return .bloodGlucose }
        let names = ["blutzucker", "zuckerwert", "zuckerspiegel", "glukose", "glucose", "nuchternzucker"]
        return names.contains(where: { word.contains($0) }) || Intake.distance(word, "blutzucker", limit: 1) <= 1 ? .bloodGlucose : nil
    }

    private static func hasReportUnit(_ text: String) -> Bool {
        hasUnit("(mmol|[µμu]mol|nmol|pmol|mval)", in: text) || hasUnit("(m?g|[µμu]g|ng) ?(/|pro|je) ?(dl|deziliter)", in: text) || hasUnit("(ng|pg|m?ie|m?iu|m?u) ?(/|pro|je) ?(ml|l|liter)", in: text)
    }
    private static func hasUnit(_ unit: String, in text: String) -> Bool { folded(text).range(of: "(?<!\\p{L})\(unit)(?!\\p{L})", options: .regularExpression) != nil }

    /// Wörter eines Befunds. Nur neben dem Namen eines Laborwerts gefragt.
    private static func isMedical(_ word: String) -> Bool {
        if word.contains("blut") { return !["blutwurst", "blutorange"].contains { word.hasPrefix($0) } }
        if ["wert", "werte", "werten", "werts", "wertes"].contains(where: { word.hasSuffix($0) }) { return !["nahr", "brennwert", "preiswert"].contains { word.hasPrefix($0) } }
        return word.hasSuffix("spiegel") || word.hasSuffix("spiegels") || word.contains("mangel") || word.hasPrefix("niedrig") || word.hasPrefix("erhoh") || ["hoch", "hoher", "hohe", "hohem", "hohen", "hohes"].contains(word)
    }
}

/// Text, zerlegt für die Suche nach Messwerten. „5,8“ ist eine Zahl, „240mg“ sind zwei Wörter, und jedes Satzzeichen ist eine Lücke.
struct MeasuredText {
    /// `raw` in der Schreibweise der Person, `words` wie bei `QuestionTopic.words`.
    let raw: [String], words: [String]
    private static let gap = "trenner"

    init(_ text: String) {
        var plain = text
        for (pattern, new) in [("(?<=[0-9])[.,](?=[0-9])", ""), ("(?<![0-9])[0-2]?[0-9]:[0-5][0-9](?![0-9])( Uhr)?", " "), ("(?<=[0-9])x(?=[0-9])", " x "), ("(\\p{L}{2})([0-9])", "$1 $2"), ("([0-9])(\\p{L})", "$1 $2"),
                               ("%", " prozent "), ("[.,;!?()\n]", " \(Self.gap) ")] {
            plain = plain.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        raw = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        words = raw.map(QuestionTopic.folded)
    }

    /// Welche Wörter zum Namen eines Laborwerts gehören, nach der Laborliste der App.
    var reportNames: [Bool] {
        var named = words.map { $0.contains("cholesterin") && !Self.isProduct($0) }
        for name in QuestionTopic.reportNames {
            for start in words.indices where start + name.words.count <= words.count {
                let isHere = name.words.indices.allSatisfy { at in
                    let word = words[start + at]
                    if let exact = name.exact { return raw[start + at] == exact[at] }
                    // „Kaliumspiegel“ zählt wie „Kalium“, „eisenreich“ nicht.
                    return word == name.words[at] || at == name.words.count - 1 && name.words[at].count >= 5 && word.hasPrefix(name.words[at]) && !Self.isProduct(word)
                }
                if isHere { for at in name.words.indices { named[start + at] = true } }
            }
        }
        return named
    }

    /// Ob außerhalb der Namen eine Zahl steht, die ein Messwert sein kann, keine Menge, Zeit oder Anzahl.
    /// Bei einem Laborwert zählt eine Zahl davor nur direkt vor dem Namen: „Ich bin 30, wie viel Eisen brauche ich?“ hat keinen.
    /// `isReading`: Bei Blutzucker und Blutdruck zählt sie überall, und hinter dem Namen ist auch „240 mg“ ein Messwert, viele lassen das „/dl“ weg.
    func hasValue(_ named: [Bool], isReading: Bool = false) -> Bool {
        words.indices.contains { at in
            guard isReading || named[..<at].contains(true) || at + 1 < words.count && named[at + 1] else { return false }
            guard !named[at], Int(words[at]) != nil || words[at].contains("hundert") else { return false }
            let last = at > 0 ? words[at - 1] : Self.gap, next = at + 1 < words.count ? words[at + 1] : Self.gap
            if next == "mmol" || next == "mmhg" || next == "mg" && at + 2 < words.count && words[at + 2] == "dl" { return true }
            let clause = (words[..<at].lastIndex(of: Self.gap) ?? -1) + 1
            if isReading, next == "mg", named[clause..<at].contains(true) { return true }
            // Bei „2 Zink-Tabletten“ steht die Einheit hinter dem Namen.
            let unit = words.indices.first { $0 > at && !named[$0] }.map { words[$0] } ?? Self.gap
            if Self.notMeasured.contains(last) && !named[at - 1] || Self.isAmount(next) || Self.isAmount(unit) && at + 1 < words.count && named[at + 1] { return false }
            if let before = words[..<at].lastIndex(where: { !Self.fillers.contains($0) }), named[before] { return true }
            guard at + 1 < words.count, next != Self.gap else { return true }
            // „240 Cholesterin“, aber nicht „1 Magnesium“. „2 Brötchen“, „3 Tipps“: Hinter der Zahl steht, was gezählt wird.
            return named[at + 1] ? (Int(words[at]) ?? 100) > 9 : raw[at + 1].first?.isUppercase != true
        }
    }

    private static func isProduct(_ word: String) -> Bool { ["arm", "frei", "reich", "haltig", "bewusst", "tablett", "kapsel", "pulver"].contains { word.contains($0) } }
    private static func isAmount(_ word: String) -> Bool { units.contains(word) || unitStarts.contains { word.hasPrefix($0) } }

    /// Zwischen Name und Wert.
    private static let fillers: Set<String> = ["ist", "war", "liegt", "lag", "betragt", "betrug", "bei", "auf", "von", "jetzt", "heute", "gestern", QuestionTopic.folded("aktuell"), "derzeit", "zuletzt", "etwa", "ca", "rund", "nur", "noch", "knapp", "uber",
                                               "unter", "gesamt", "gemessen", "wieder", "immer", "schon", "leider"]
    /// Davor: „die letzten 7“, „Typ 2“, „Omega 3“, „5x5“.
    private static let notMeasured: Set<String> = ["letzte", "letzten", "letzter", "typ", "omega", "vitamin", "b", "x"]
    private static let units: Set<String> = ["g", "mg", "kg", "µg", "μg", "ug", "mcg", "gramm", "milligramm", "mikrogramm", "ie", "iu", "ml", "cl", "l", "liter", "el", "tl", "prozent", "kcal", "x", "mal", "uhr", "glas", "glaser", "becher", "riegel",
                                             "h", "std", "min", "km", "kilometer", "euro", "januar", "februar", "marz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    private static let unitStarts = ["scheibe", "tasse", "portion", "packung", "tablette", "brausetablette", "kapsel", "dose", "loffel", "essloffel", "teeloffel", "stuck", "einheit", "beutel", "flasche", "schale",
                                     "tropfen", "tag", "stunde", "minute", "woche", "monat", "jahr", "schritt"]
}
