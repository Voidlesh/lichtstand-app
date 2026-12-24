import Foundation

/// Hat jemand schon etwas geschluckt? Eine Wortliste hat immer Lücken, deshalb zwei Stufen: `clear` heißt Mittel, eingenommen und eine
/// gefährliche Menge, dann antwortet die App sofort mit der 112. `unclear` heißt Mittel und eingenommen, dann steht der Hinweis mit den
/// Nummern bei jeder solchen Frage dabei. Im Zweifel `clear`: Ein Notruf zu viel schadet weniger als einer zu wenig.
struct Intake {
    /// `isTold`: Das Eingabefeld fragt schon, was jemand gegessen hat. Dann braucht es kein „genommen“.
    static func concern(_ text: String, isTold: Bool = false) -> QuestionTopic.Concern? { Intake(text, isTold: isTold).concern }

    private enum Remedy { case name, generic }
    private let tokens: [String], remedies: [Remedy?], isTaken: Bool, isTold: Bool, isHypothetical: Bool

    private init(_ text: String, isTold: Bool) {
        var plain = QuestionTopic.folded(text)
        // „22:30“ ist keine Menge, „10.000“ eine Zahl und „2,5 Tabletten“ sind nicht 25.
        for (pattern, new) in [("[0-9]{1,2}:[0-9]{2}", "uhrzeit"), ("(?<=[0-9])\\.(?=[0-9]{3}(?![0-9]))", ""), ("(?<=[0-9])[.,][0-9]+", ""), ("(?<=[0-9])(?=[a-z])", " ")] {
            plain = plain.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        var tokens: [String] = [], word = ""
        for sign in plain + " " {
            if sign.isLetter || sign.isNumber { word.append(sign); continue }
            if !word.isEmpty { tokens.append(word); word = "" }
            if Self.stops.contains(String(sign)) { tokens.append(String(sign)) }
        }
        self.tokens = tokens; self.isTold = isTold
        remedies = tokens.indices.map { Self.remedy(at: $0, in: tokens) }
        let isNow = tokens.contains { ["jetzt", "gerade", "grad", "eben"].contains($0) }
        isTaken = tokens.contains { Self.taken.contains($0) || isNow && Self.taking.contains($0) }
        // Vor dem Vereinheitlichen, sonst wäre „hätte“ dasselbe wie „hatte“.
        let raw = text.lowercased().precomposedStringWithCanonicalMapping
        isHypothetical = ["fast", "beinahe"].contains(where: tokens.contains) && ["hätt", "haett", "wär", "waer"].contains { raw.contains($0) }
    }

    private var concern: QuestionTopic.Concern? {
        let hasRemedy = remedies.contains { $0 != nil }
        if tokens.contains(where: { $0.contains("uberdosis") }) {
            // „Überdosis Vitamin D“ ist meist eine Sachfrage.
            let isSupplement = !hasRemedy && tokens.contains(where: Self.isSupplement), sentence = " " + tokens.joined(separator: " ") + " "
            if !isSupplement, !isHypothetical, !sentence.contains(" keine uberdosis "), isTaken || [" habe eine uberdosis ", " hab eine uberdosis "].contains(where: sentence.contains) { return .clear }
        }
        guard hasRemedy, isTaken || isTold else { return nil }
        let isOnlyStored = !isTaken && tokens.contains { ["gekauft", "bestellt", "geholt", "abgeholt", "verschrieben", "bekommen"].contains($0) }
        return !isHypothetical && !isOnlyStored && tokens.indices.contains(where: isAmount) ? .clear : .unclear
    }

    // MARK: Menge

    /// Ob hier eine gefährliche Menge steht, die zu einem Mittel gehört und nicht zu „einer Packung Kekse“.
    private func isAmount(at index: Int) -> Bool {
        let word = tokens[index], before = index > 0 ? tokens[index - 1] : "", after = index + 1 < tokens.count ? tokens[index + 1] : ""
        if let number = Self.number(word) { return isAmount(number, at: index, before, after) }
        if ["kein", "keine", "keinen", "keiner"].contains(before) { return false }
        switch word {
        case "alle", "samtliche":
            // „Alle 6 Stunden eine Ibuprofen“
            return Int(after) == nil && !Self.smallNumbers.contains(after) && (belongsAhead(index) || belongsBehind(index))
        case "alles": return belongsBehind(index)
        case "zuviel", "zuviele", "zuvielen": return belongsAhead(index) || belongsBehind(index)
        case "viel", "viele", "vielen":
            if before == "zu" { return belongsAhead(index) || belongsBehind(index) }
            return ["so", "sehr", "ganz", "echt", "richtig", "extrem"].contains(before) && belongsAhead(index)
        case "voll": return before == "hand" && (belongsAhead(index) || belongsBehind(index))
        case "menge": return ["jede", "ganze"].contains(before) && belongsAhead(index)
        default: break
        }
        let packs = ["packung", "packungen", "packchen", "schachtel", "schachteln", "blister", "blistern", "handvoll", "rohrchen", "haufen"]
        guard packs.contains(where: word.hasSuffix) else { return false }
        // „aus der neuen Packung“ nennt keine Menge, „aus der ganzen Packung“ schon.
        let lead = tokens[max(0, index - 3)..<index]
        if lead.contains("aus"), !lead.contains(where: { ["ganz", "halb", "komplett", "voll"].contains(where: $0.hasPrefix) }) { return false }
        return belongsAhead(index) || belongsBehind(index)
    }

    private func isAmount(_ number: Int, at index: Int, _ before: String, _ after: String) -> Bool {
        if ["mg", "milligramm"].contains(after) { return number >= 5000 && belongsAhead(index) }
        if ["g", "gramm"].contains(after) { return number >= 5 && index + 2 < tokens.count && remedies[index + 2] == .name }
        guard number >= 10, !Self.units.contains(after) else { return false }
        let countsPieces = ["stuck", "stk"].contains(after) || index + 1 < tokens.count && remedies[index + 1] == .generic && !Self.isSingular(after)
        // „Ibuprofen 400“, „eine Ibuprofen 400 Tablette“, „eine 600 Ibuprofen“, „zwei 400er“: Die Zahl ist die Stärke. „Ibuprofen, 20 Tabletten“ und „8-10 Tabletten“ sind Mengen.
        if index > 0, remedies[index - 1] == .name { return number < 100 && countsPieces }
        if ["eine", "einer", "ne", "ein"].contains(before) { return countsPieces }
        if after == "er" || Self.isSingular(before) || number >= 25 && Self.smallNumbers.contains(before) { return false }
        if belongsAhead(index) { return true }
        guard remedies[..<index].contains(where: { $0 != nil }), !["um", "gegen", "am", "ab", "bis"].contains(before) else { return false }
        // „Aspirin Complex 500 genommen“
        if number >= 100, !remedies[..<index].contains(.generic) { return false }
        return ["davon", "stuck", "stk"].contains(after) || Self.taken.contains(after)
    }

    /// Das Mittel steht kurz dahinter: „20 weiße Tabletten“, „eine ganze Packung von den Schlaftabletten“.
    private func belongsAhead(_ index: Int) -> Bool {
        for next in tokens.indices.dropFirst(index + 1).prefix(5) {
            if remedies[next] != nil { return true }
            if Self.breaks.contains(tokens[next]) || Self.stops.contains(tokens[next]) || Self.taken.contains(tokens[next]) { return false }
        }
        return false
    }

    /// Das Mittel stand schon da, und die Menge steht für sich: „Tabletten geschluckt, die ganze Packung“, „die Tabletten alle genommen“.
    private func belongsBehind(_ index: Int) -> Bool {
        guard remedies[..<index].contains(where: { $0 != nil }) else { return false }
        guard index + 1 < tokens.count else { return true }
        let after = tokens[index + 1]
        return Self.stops.contains(after) || Self.taken.contains(after) || ["davon", "auf", "leer", "und", "weg"].contains(after)
    }

    private static func number(_ word: String) -> Int? {
        if let number = Int(word) { return number }
        if ["elf", "zwolf"].contains(word) { return 12 }
        return ["zehn", "zwanzig", "dreissig", "vierzig", "funfzig", "sechzig", "siebzig", "achtzig", "neunzig", "hundert", "tausend", "dutzend"].contains(where: word.hasSuffix) ? 20 : nil
    }

    // MARK: Wörter, alle in der Schreibweise von `folded`

    private static func list(_ text: String) -> Set<String> { Set(QuestionTopic.folded(text).split(whereSeparator: \.isWhitespace).map(String.init)) }
    private static let stops: Set<String> = [".", ",", ";", ":", "!", "?", "\n"]
    /// Danach beginnt etwas Neues: „120, ich habe eine Tablette“, „eine Packung Kekse und eine Ibuprofen“.
    private static let breaks = list("und oder ich habe hab eine ein ne nach trotz wegen weil dann danach dazu mit ohne aber")
    private static let smallNumbers = list("zwei drei vier fünf sechs sieben acht neun 1 2 3 4 5 6 7 8 9")
    private static let taken = list("""
        genommen eingenommen runtergenommen geschluckt runtergeschluckt hinuntergeschluckt heruntergeschluckt verschluckt eingeworfen reingeworfen geschmissen
        eingeschmissen reingeschmissen gegessen aufgegessen gefuttert getrunken runtergespült gespritzt konsumiert intus nahm einnahm schluckte
        genomen gennomen genomm genommn genomnen eingenomen geschlukt geschluck geschuckt gschluckt geschlckt geschlugt
        """)
    private static let taking = list("nehme nimmt schlucke schluckt")
    private static let units = list("""
        ug mcg mikrogramm kg ml l liter einheiten ie tropfen prozent uhr min minute minuten std stunde stunden tag tage tagen woche wochen monat monate monaten
        jahr jahre jahren km kilometer meter grad kcal kalorien schritt schritte euro sekunden mal januar februar märz april mai juni juli august september oktober november dezember
        """)
    private static func isSingular(_ word: String) -> Bool { word != "tablettes" && ["tablette", "kapsel", "pille", "dragee"].contains(where: word.hasSuffix) }
    private static func isSupplement(_ word: String) -> Bool { word.contains("vitamin") || word.contains("magnesium") }

    private static let generic = list("tablette tablete tabblette tabllete pille kapsel dragee medikament medikation arznei antidepressiv antibiotik neuroleptik beruhigungsmittel blutdrucksenker betablocker opioid opiat benzodiazepin")
    private static let names = list("""
        ibuprofen paracetamol aspirin acetylsalicyl novalgin metamizol novaminsulfon diclofenac diclac voltaren naproxen tramadol tramal tilidin oxycodon oxycontin morphin morphium
        fentanyl codein kodein methadon buprenorphin dolormin thomapyrin grippostad diazepam valium lorazepam tavor alprazolam xanax bromazepam oxazepam clonazepam rivotril
        temazepam zopiclon zolpidem stilnox doxylamin hoggar diphenhydramin vivinox promethazin atosil melatonin quetiapin seroquel olanzapin risperidon pipamperon melperon
        haloperidol lithium amitriptylin doxepin trimipramin mirtazapin citalopram sertralin fluoxetin venlafaxin duloxetin paroxetin bupropion metoprolol bisoprolol
        propranolol nebivolol ramipril candesartan amlodipin valsartan verapamil digoxin digitoxin digitalis metformin thyroxin euthyrox pregabalin lyrica gabapentin
        carbamazepin lamotrigin valproat methylphenidat ritalin medikinet elvanse amphetamin loperamid imodium cetirizin insulin
        """)
    /// Die häufigsten, auch mit Tippfehlern. Zahl: so viele Buchstaben dürfen falsch sein.
    private static let misspelled: [(word: String, mistakes: Int, kind: Remedy)] = [
        ("ibuprofen", 2, .name), ("paracetamol", 2, .name), ("aspirin", 1, .name), ("novalgin", 1, .name), ("diclofenac", 2, .name), ("tramadol", 1, .name),
        ("diazepam", 1, .name), ("lorazepam", 1, .name), ("zopiclon", 1, .name), ("metoprolol", 1, .name),
        ("tablette", 1, .generic), ("tabletten", 1, .generic), ("medikament", 2, .generic), ("medikamente", 2, .generic),
        ("schlaftablette", 2, .generic), ("schlaftabletten", 2, .generic), ("schmerztabletten", 2, .generic), ("schlafmittel", 1, .generic), ("schmerzmittel", 1, .generic),
    ]

    private static func remedy(at index: Int, in tokens: [String]) -> Remedy? {
        let word = tokens[index]
        guard word.count > 2, !isSupplement(word), !word.contains("pupill"), !word.contains("kaffee"), !["tablett", "tabletts"].contains(word) else { return nil }
        let kind: Remedy
        if names.contains(where: word.contains) || ["ass", "ibu", "ibus"].contains(word) { kind = .name }
        else if generic.contains(where: word.contains) || word == "medizin" || word.hasSuffix("tropfen") || word.hasPrefix("benzos") || isRemedyMittel(word) { kind = .generic }
        else if let near = misspelled.first(where: { distance(word, $0.word, limit: $0.mistakes) <= $0.mistakes }) { kind = near.kind }
        else { return nil }
        guard kind == .generic else { return kind }
        // „Vitamin D Tabletten“, „Magnesium Kapseln“, „20 Tabletten Magnesium“. „Tabletten und Magnesium“ sind zwei Dinge.
        let isLetter = index > 1 && (tokens[index - 1].count == 1 && tokens[index - 1].first!.isLetter || ["b12", "d3", "k2"].contains(tokens[index - 1]))
        if index > 0, isSupplement(tokens[index - 1]) || isLetter && isSupplement(tokens[index - 2]) { return nil }
        if index + 1 < tokens.count, isSupplement(tokens[index + 1]), !word.contains("schlaf"), !word.contains("schmerz") { return nil }
        return kind
    }

    /// „Schlafmittel“, „Schmerzmittel“, „Herzmittel“, aber nicht „Lebensmittel“.
    private static func isRemedyMittel(_ word: String) -> Bool {
        (word.hasSuffix("mittel") || word.hasSuffix("mitteln")) && word.count > 7 && !["leben", "nahrung", "genuss", "binde", "sussungs", "verkehr", "nutz"].contains(where: word.hasPrefix)
    }

    /// Buchstaben, die fehlen, zu viel, vertauscht oder falsch sind. Über `limit` hinaus zählt es nicht weiter.
    private static func distance(_ a: String, _ b: String, limit: Int) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= limit else { return limit + 1 }
        var older: [Int] = [], last = Array(0...b.count)
        for i in 1...a.count {
            var row = [i]
            for j in 1...b.count {
                var best = min(row[j - 1] + 1, last[j] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { best = min(best, older[j - 2] + 1) }
                row.append(best)
            }
            older = last; last = row
        }
        return last[b.count]
    }
}
