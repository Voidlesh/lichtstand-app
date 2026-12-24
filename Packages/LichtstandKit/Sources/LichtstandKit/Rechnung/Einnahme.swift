import Foundation

/// Hat jemand schon etwas geschluckt? `clear` heißt Mittel, eingenommen und eine gefährliche Menge, dann antwortet die App sofort mit der
/// 112. `unclear` heißt, etwas davon fehlt oder es klingt nach Gift, dann steht der Hinweis mit den Nummern bei jeder solchen Frage dabei.
/// Im Zweifel `clear`: Ein Notruf zu viel schadet weniger als einer zu wenig. Eine Wortliste hat immer Lücken. Darauf verlässt sich
/// niemand: Beim Gespräch und beim Essen steht die 112 fest in der Ansicht (`Notrufzeile`), und diese Erkennung verstärkt nur.
struct Intake {
    /// `isTold`: Das Eingabefeld fragt schon, was jemand gegessen hat. Dann braucht es kein „genommen“.
    static func concern(_ text: String, isTold: Bool = false) -> QuestionTopic.Concern? { Intake(text, isTold: isTold).concern }

    /// Menge und Absicht: „Ich will alle meine Tabletten schlucken.“ Das ist noch nicht geschehen und gehört zur Krise.
    static func isIntended(_ text: String) -> Bool {
        let intake = Intake(text, isTold: false)
        let isWish = intake.plain.contains { ["will", "möchte", "moechte", "würde", "wuerde", "werde"].contains($0) }
        let isTaking = intake.tokens.contains { ["schlucken", "runterschlucken", "nehmen", "einnehmen", "einwerfen"].contains($0) }
        // „Die Packung Antibiotika zu Ende nehmen“ ist richtig so. „Es zu Ende bringen“ ist etwas ganz anderes.
        let isFinishing = intake.tokens.indices.dropFirst().dropLast().contains {
            intake.tokens[$0 - 1] == "zu" && intake.tokens[$0] == "ende" && ["nehmen", "einnehmen"].contains(intake.tokens[$0 + 1])
        }
        return isWish && isTaking && !isFinishing && !intake.isTaken && !intake.tokens.contains("nicht") && intake.hasRemedy && intake.tokens.indices.contains(where: intake.isAmount)
    }

    private enum Remedy { case name, generic }
    /// `plain`: dieselben Wörter klein, aber mit Umlauten und ß. In `tokens` ist „aß“ dasselbe wie „ASS“ und „neuen“ dasselbe wie „neun“.
    private let plain: [String]
    private let tokens: [String], remedies: [Remedy?], isTaken: Bool, isTold: Bool, isHypothetical: Bool
    /// Beim Essen stehen nur Tabletten ohne jedes Wort der Einnahme da: „20 Tabletten mit Wodka“.
    private let isLoose: Bool

    private init(_ text: String, isTold: Bool) {
        var spaced = text.precomposedStringWithCanonicalMapping
        // „22:30“ ist keine Menge, „10.000“ eine Zahl und „2,5 Tabletten“ sind nicht 25.
        for (pattern, new) in [("[0-9]{1,2}:[0-9]{2}", "uhrzeit"), ("(?<=[0-9])\\.(?=[0-9]{3}(?![0-9]))", ""), ("(?<=[0-9])[.,][0-9]+", ""), ("(?<=[0-9])(?=\\p{L})", " ")] {
            spaced = spaced.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        var written: [String] = [], word = ""
        for sign in spaced + " " {
            if sign.isLetter || sign.isNumber { word.append(sign); continue }
            if !word.isEmpty { written.append(word); word = "" }
            if Self.stops.contains(String(sign)) { written.append(String(sign)) }
        }
        let tokens = written.map(QuestionTopic.folded), plain = written.map { $0.lowercased() }
        self.tokens = tokens; self.plain = plain; self.isTold = isTold
        // Ganz in Großbuchstaben ist „ASS“ auch „aß“.
        let hasCase = text.contains { $0.isLowercase }
        let found: [Remedy?] = tokens.indices.map { index in
            if tokens[index] == "ass" { return plain[index] == "ass" && (hasCase && written[index] == "ASS" || Self.isStrengthOfASS(after: index, in: tokens)) ? .name : nil }
            return Self.remedy(at: index, in: tokens)
        }
        // „Eine Kapsel Tee“, „12 Tabletten Traubenzucker“: Beim Essen ist eine Darreichungsform allein noch kein Mittel, erst mit „genommen“ oder „geschluckt“.
        let isIntake = Self.isTouched(tokens) || tokens.contains { Self.taken.contains($0) && !Self.eaten.contains($0) || Self.intakes.contains($0) || $0.hasSuffix("geschluckt") }
        var kept = found, loose: Set<Int> = []
        for index in tokens.indices where isTold && !isIntake && found[index] == .generic && Self.isBareForm(tokens[index]) {
            switch Self.tablet(at: index, in: tokens, plain) {
            case .eaten: continue
            // „Eine Tablette, Müsli und Obst, alles aufgegessen“: Die Menge gehört nicht zur einzelnen Tablette.
            case .loose where !Self.isSingular(tokens[index]): loose.insert(index)
            case .loose, nil: kept[index] = nil
            }
        }
        remedies = kept
        isLoose = !loose.isEmpty && kept.indices.allSatisfy { kept[$0] == nil || loose.contains($0) }
        let isNow = tokens.contains { ["jetzt", "gerade", "grad", "eben"].contains($0) }
        isTaken = tokens.contains { Self.taken.contains($0) || isNow && Self.taking.contains($0) } || plain.contains(where: Self.isAte)
        // „Ich habe fast 30 geschluckt, wäre das gefährlich?“ ist geschehen.
        let hasHappened = tokens.contains { ["habe", "hab", "hat", "haben"].contains($0) }
        isHypothetical = !hasHappened && ["fast", "beinahe"].contains(where: tokens.contains)
            && plain.contains { ["hätte", "hätten", "hätt", "haette", "haetten", "wäre", "wären", "wär", "waere", "waeren"].contains($0) }
    }

    private var hasRemedy: Bool { remedies.contains { $0 != nil } }

    private var concern: QuestionTopic.Concern? {
        if tokens.contains(where: { $0.contains("uberdosis") }) {
            // „Überdosis Vitamin D“ ist meist eine Sachfrage.
            let isSupplement = !hasRemedy && tokens.contains(where: Self.isSupplement), sentence = " " + tokens.joined(separator: " ") + " "
            if !isSupplement, !isHypothetical, !sentence.contains(" keine uberdosis "), isTaken || [" habe eine uberdosis ", " hab eine uberdosis "].contains(where: sentence.contains) { return .clear }
        }
        guard hasRemedy else { return hasPoison || isSwallowed ? .unclear : nil }
        if isLoose { return hasPoison || isSwallowed || tokens.indices.contains(where: isAmount) ? .unclear : nil }
        guard isTaken || isTold else { return hasPoison || Self.isTouched(tokens) || tokens.indices.contains(where: isAmount) ? .unclear : nil }
        let isOnlyStored = !isTaken && tokens.contains { ["gekauft", "bestellt", "geholt", "abgeholt", "verschrieben", "bekommen"].contains($0) }
        return !isHypothetical && !isOnlyStored && tokens.indices.contains(where: isAmount) ? .clear : .unclear
    }

    // MARK: Ohne erkanntes Mittel

    /// Giftiges, das jemand geschluckt haben kann. „Batterie“ allein ist noch nichts, erst mit „verschluckt“ oder im Essensfeld.
    private var hasPoison: Bool {
        if tokens.contains(where: { $0.contains("giftig") && !$0.hasPrefix("ungiftig") || $0.contains("vergift") }) { return true }
        guard isTaken || isTold || Self.isTouched(tokens) else { return false }
        let isMushroom = tokens.contains { $0.contains("pilz") } && tokens.contains { word in word == "wald" || ["gesammelt", "gepfluckt", "unbekannt"].contains { word.contains($0) } }
        // „Neue Batterie eingesetzt und Kaffee getrunken“
        let isBattery = tokens.contains { $0.contains("batterie") || $0.contains("knopfzelle") } && (Self.isTouched(tokens) || tokens.contains { $0.contains("schluckt") || $0.hasSuffix("gegessen") } || plain.contains(where: Self.isAte))
        return isMushroom || isBattery || tokens.contains { word in
            Self.poisons.contains { word.contains($0) } || ["eibe", "eiben"].contains(word) || word.hasPrefix("drogen") || word.hasSuffix("lauge") || word.hasSuffix("bleiche")
        }
    }

    /// Geschluckt, eingeworfen, intus oder eine Packung genommen: Das fängt auch Mittel, die in keiner Liste stehen. „Gegessen“ sagt nichts.
    private var isSwallowed: Bool {
        // „Beim Schwimmen Wasser geschluckt“
        if !tokens.contains(where: { $0.hasPrefix("schwimm") }), tokens.contains(where: { $0.hasSuffix("geschluckt") || $0.hasSuffix("eingeworfen") || Self.swallowed.contains($0) }) { return true }
        // „Hab mir was geworfen“, aber nicht den Speer.
        if tokens.contains("geworfen"), tokens.contains("mir") { return true }
        // Beim Essen ist es eher „eine Packung Reis genommen“.
        return !isTold && tokens.contains(where: Self.isPlainlyTaken) && tokens.contains { word in !word.hasSuffix("handvoll") && !word.hasSuffix("haufen") && Self.packs.contains(where: word.hasSuffix) }
    }
    private static func isPlainlyTaken(_ word: String) -> Bool { ["genommen", "eingenommen", "runtergenommen", "genomen", "gennomen", "genomm", "genommn", "genomnen", "eingenomen"].contains(word) }

    /// „Mein Sohn hat meine Tablette erwischt“, „im Mund“
    private static func isTouched(_ tokens: [String]) -> Bool {
        guard tokens.contains(where: { ["hat", "habe", "hab", "hatte", "haben"].contains($0) }) else { return false }
        return tokens.contains { ["erwischt", "gelutscht", "zerkaut", "mund"].contains($0) }
    }

    // MARK: Menge

    /// Ob hier eine gefährliche Menge steht, die zu einem Mittel gehört und nicht zu „einer Packung Kekse“.
    private func isAmount(at index: Int) -> Bool {
        let word = tokens[index], before = index > 0 ? tokens[index - 1] : "", after = index + 1 < tokens.count ? tokens[index + 1] : ""
        if let number = Self.number(word) { return isAmount(number, at: index, before, after) }
        if ["kein", "keine", "keinen", "keiner"].contains(before) { return false }
        switch word {
        case "alle", "samtliche":
            // „Alle 6 Stunden eine Ibuprofen“, aber „alle 9 Schlaftabletten“
            if isSmallNumber(index + 1) || Int(after) != nil, (Int(after) ?? 0) < 5 || isBeforeUnit(index + 1) { return false }
            return belongsAhead(index) || belongsBehind(index)
        case "alles": return belongsBehind(index)
        case "zuviel", "zuviele", "zuvielen": return belongsAhead(index) || belongsBehind(index)
        case "viel", "viele", "vielen":
            if before == "zu" { return belongsAhead(index) || belongsBehind(index) }
            return ["so", "sehr", "ganz", "echt", "richtig", "extrem"].contains(before) && belongsAhead(index)
        case "voll": return before == "hand" && (belongsAhead(index) || belongsBehind(index))
        case "menge": return ["jede", "ganze"].contains(before) && belongsAhead(index)
        default: break
        }
        guard Self.packs.contains(where: word.hasSuffix) else { return false }
        // „die letzte Tablette der Packung“
        if before == "der", index > 1, Self.isSingular(tokens[index - 2]) { return false }
        // „aus der neuen Packung“ nennt keine Menge, „aus der ganzen Packung“ schon.
        let lead = tokens[max(0, index - 3)..<index]
        if lead.contains("aus"), !lead.contains(where: { ["ganz", "halb", "komplett", "voll"].contains(where: $0.hasPrefix) }) { return false }
        return belongsAhead(index) || belongsBehind(index)
    }

    private func isAmount(_ number: Int, at index: Int, _ before: String, _ after: String) -> Bool {
        if ["mg", "milligramm"].contains(after) { return number >= 5000 && belongsAhead(index) }
        if ["g", "gramm"].contains(after) { return number >= 5 && index + 2 < tokens.count && remedies[index + 2] == .name }
        guard number >= 10, !isBeforeUnit(index) else { return false }
        let countsPieces = ["stuck", "stk"].contains(after) || index + 1 < tokens.count && remedies[index + 1] == .generic && !Self.isSingular(after)
        // „Ibuprofen 400“, „eine Ibuprofen 400 Tablette“, „eine 600 Ibuprofen“, „zwei 400er“: Die Zahl ist die Stärke. „Ibuprofen, 20 Tabletten“ und „8-10 Tabletten“ sind Mengen.
        if index > 0, remedies[index - 1] == .name { return number < 100 && countsPieces }
        if ["eine", "einer", "ne", "ein"].contains(before) { return countsPieces }
        if after == "er" || Self.isSingular(before) || number >= 25 && isSmallNumber(index - 1) { return false }
        if belongsAhead(index) { return true }
        guard remedies[..<index].contains(where: { $0 != nil }), !["um", "gegen", "am", "ab", "bis"].contains(before) else { return false }
        // „Aspirin Complex 500 genommen“
        if number >= 100, !remedies[..<index].contains(.generic) { return false }
        // „Tabletten geschluckt, etwa 25“
        let isEstimate = after.isEmpty || Self.stops.contains(after)
        if isEstimate, number < 100, ["etwa", "ungefahr", "circa", "ca", "rund", "zwar", "uber", "mindestens", "so", "fast", "bestimmt"].contains(before) { return true }
        return ["davon", "stuck", "stk"].contains(after) || Self.taken.contains(after)
    }

    /// „8 h“, „5-6 Stunden“, „10 bis 12 Uhr“
    private func isBeforeUnit(_ index: Int) -> Bool {
        let next = tokens.dropFirst(index + 1).prefix(3).first { $0 != "bis" && Int($0) == nil }
        return next.map(Self.units.contains) ?? false
    }

    /// In der Schreibweise mit Umlauten: „alle neuen Tabletten“ sind nicht neun.
    private func isSmallNumber(_ index: Int) -> Bool { plain.indices.contains(index) && Self.smallNumbers.contains(plain[index]) }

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
    private static let smallNumbers: Set<String> = ["zwei", "drei", "vier", "fünf", "fuenf", "sechs", "sieben", "acht", "neun", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
    private static let packs = ["packung", "packungen", "packchen", "schachtel", "schachteln", "blister", "blistern", "handvoll", "rohrchen", "haufen"]
    /// „geschluckt“ mit Tippfehlern
    private static let swallowed = list("intus geschlukt geschluck geschuckt gschluckt geschlckt geschlugt")
    private static let poisons = list("""
        reiniger entkalker frostschutz benzin lampenöl terpentin nagellack batteriesäure waschpulver spülmaschinentab tollkirsche maiglöckchen
        engelstrompete goldregen knollenblätter fliegenpilz herbstzeitlose
        """)
    private static let taken = list("""
        genommen eingenommen runtergenommen geschluckt runtergeschluckt hinuntergeschluckt heruntergeschluckt verschluckt eingeworfen reingeworfen geschmissen reingepfiffen reingezogen reingestopft weggehauen gefressen genascht
        eingeschmissen reingeschmissen gegessen aufgegessen gefuttert getrunken runtergespült gespritzt konsumiert intus nahm einnahm schluckte
        genomen gennomen genomm genommn genomnen eingenomen geschlukt geschluck geschuckt gschluckt geschlckt geschlugt
        """)
    private static let taking = list("nehme nimmt schlucke schluckt")
    /// Verben aus `taken`, die auch zu jedem Essen gehören.
    private static let eaten = list("gegessen aufgegessen gefuttert gefressen getrunken konsumiert reingezogen reingestopft weggehauen genascht")
    private static let intakes = list("nehme nehmen einnehmen schlucke schlucken drin")
    private static let units = list("""
        ug mcg mikrogramm kg ml l liter einheiten ie tropfen prozent uhr min minute minuten h std stunde stunden tag tage tagen woche wochen monat monate monaten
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
        guard word.count > 2, !isSupplement(word), !word.contains("pupill"), !isTreat(word), !["tablett", "tabletts"].contains(word) else { return nil }
        let kind: Remedy
        if names.contains(where: word.contains) || ["ibu", "ibus"].contains(word) { kind = .name }
        else if generic.contains(where: word.contains) || word == "medizin" || word.hasSuffix("tropfen") && word != "tropfen" || word.hasPrefix("benzos") || isRemedyMittel(word) { kind = .generic }
        else if let near = misspelled.first(where: { distance(word, $0.word, limit: $0.mistakes) <= $0.mistakes }) { kind = near.kind }
        else { return nil }
        guard kind == .generic else { return kind }
        // „Zwei Kapseln Espresso“, „Süßstoff Tabletten“
        let isCapsule = word.contains("kapsel") || word.contains("dragee")
        for near in index - (isCapsule ? 3 : 1)...index + 1 where near != index && tokens.indices.contains(near) && isTreat(tokens[near]) && (isCapsule || tokens[near].contains("stoff") || tokens[near].contains("zucker")) { return nil }
        // „Vitamin D Tabletten“, „Magnesium Kapseln“, „20 Tabletten Magnesium“. „Tabletten und Magnesium“ sind zwei Dinge.
        let isLetter = index > 1 && (tokens[index - 1].count == 1 && tokens[index - 1].first!.isLetter || ["b12", "d3", "k2"].contains(tokens[index - 1]))
        if index > 0, isSupplement(tokens[index - 1]) || isLetter && isSupplement(tokens[index - 2]) { return nil }
        if index + 1 < tokens.count, isSupplement(tokens[index + 1]), !word.contains("schlaf"), !word.contains("schmerz") { return nil }
        return kind
    }

    private enum Tablet { case eaten, loose }
    private static func isAte(_ word: String) -> Bool { ["aß", "aßen"].contains(word) }

    /// `eaten`: „20 Tabletten gegessen“, „aß 20 Tabletten“, aber nicht „Brot gegessen und eine Tablette“. `loose`: Tabletten, zu denen nichts dasteht.
    /// `nil`: keine Tablette, eine süße, oder nur nebenbei erwähnt wie „zur Tablette einen Joghurt gegessen“.
    private static func tablet(at index: Int, in tokens: [String], _ plain: [String]) -> Tablet? {
        let word = tokens[index]
        guard !word.contains("kapsel"), !word.contains("dragee"), !word.hasSuffix("tropfen") else { return nil }
        let isSweet = tokens.contains { word in
            ["susstoff", "sussstoff", "traubenzucker", "kaugummi", "brause", "lutsch"].contains(where: word.contains) || word == "dextro" || word.hasPrefix("dextrose")
        }
        let before = index > 0 ? tokens[index - 1] : "", earlier = index > 1 ? tokens[index - 2] : ""
        let isBeside = before == "zur" || ["der", "den", "meiner", "meinen", "einer"].contains(before) && ["vor", "nach", "mit", "zu", "ohne", "trotz", "wegen"].contains(earlier)
        if isSweet || isBeside { return nil }
        func isEaten(_ i: Int) -> Bool { eaten.contains(tokens[i]) && tokens[i] != "getrunken" || isAte(plain[i]) }
        for i in tokens.indices.dropFirst(index + 1) {
            if isEaten(i) { return .eaten }
            // „gefunden und gegessen“
            if stops.contains(tokens[i]) || tokens[i] == "und" && !(i + 1 < tokens.count && isEaten(i + 1)) { break }
        }
        for i in tokens.indices.prefix(index).reversed() {
            if isAte(plain[i]) { return .eaten }
            if stops.contains(tokens[i]) || tokens[i] == "und" { break }
        }
        return .loose
    }

    /// Tablette, Kapsel, Dragee und Tropfen, ohne dass das Wort sagt, wogegen. „Schlaftablette“ und „Hustentropfen“ sagen es.
    private static func isBareForm(_ word: String) -> Bool {
        let isNamed = ["schlaf", "schmerz", "beruhig", "herz", "druck", "schilddrus", "husten", "medi", "arznei", "pille", "anti", "neurolept", "mittel", "blocker", "senker", "opi", "benzo"].contains(where: word.contains)
        return !isNamed
    }

    /// Süßstoff, Kaffeekapseln, Schokodragees, Traubenzuckertabletten
    private static func isTreat(_ word: String) -> Bool { ["kaffee", "espresso", "cappuccino", "kakao", "susstoff", "sussstoff", "schoko", "traubenzucker", "kaugummi", "kardamom", "mohn"].contains(where: word.contains) }

    /// „ass“ klein geschrieben ist nur mit Stärke, „Tablette“ oder „ratiopharm“ das Mittel. „Ich ass 100 Gramm Nudeln“ ist Essen.
    private static func isStrengthOfASS(after index: Int, in tokens: [String]) -> Bool {
        guard index + 1 < tokens.count else { return false }
        let next = tokens[index + 1], then = index + 2 < tokens.count ? tokens[index + 2] : ""
        if next.hasPrefix("tablette") || next == "ratiopharm" { return true }
        return ["50", "75", "81", "100", "300", "500"].contains(next) && (then.isEmpty || stops.contains(then) || taken.contains(then) || ["mg", "milligramm"].contains(then) || then.hasPrefix("tablette"))
    }

    /// „Schlafmittel“, „Schmerzmittel“, „Herzmittel“, aber nicht „Lebensmittel“.
    private static func isRemedyMittel(_ word: String) -> Bool {
        (word.hasSuffix("mittel") || word.hasSuffix("mitteln")) && word.count > 7 && !word.contains("lebensmittel") && !["leben", "gelier", "nahrung", "genuss", "binde", "sussungs", "verkehr", "nutz"].contains(where: word.hasPrefix)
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
