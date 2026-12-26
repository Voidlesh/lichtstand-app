import Foundation

/// Worum es in einer frei getippten Frage geht. Grundlage für Antworten ohne Sprachmodell.
public enum QuestionTopic: String, Sendable, CaseIterable {
    case sleep, stages, bedtime, recovery, hrv, restingHeartRate, vitals, load, training, form, stress, energy
    case nutrition, water, caffeine, weight, bodyFat, steps, vo2Max, bloodPressure, bloodGlucose, bioAge, insights, week, overview
    /// Beschwerden. Steht immer allein, damit niemand auf Brustschmerz ein Trainingsziel bekommt.
    case symptoms

    /// Bis zu zwei Themen in der Reihenfolge, in der sie im Text stehen. Leer, wenn nichts passt.
    /// Je Wort gewinnt der längste passende Stamm: „Tiefschlaf“ meint die Phasen, nicht den Schlaf allgemein.
    public static func topics(in text: String) -> [QuestionTopic] {
        // Der Pflichthinweis in unseren eigenen Texten ist keine Beschwerde des Nutzers.
        let words = Self.words(text.replacingOccurrences(of: Briefings.medicalNote, with: ""))
        var found: [QuestionTopic] = []
        for word in words {
            // Beschwerden entscheidet `symptomConcern`, sonst zählt das Thema.
            guard let topic = best(word, in: stems), topic != .symptoms, !found.contains(topic) else { continue }
            found.append(topic)
        }
        let sentence = " " + words.joined(separator: " ") + " "
        if symptomConcern(text) == .clear { return [.symptoms] }

        if asksForBedtime(words, sentence) {
            found.removeAll { $0 == .sleep || $0 == .bedtime }
            found.insert(.bedtime, at: 0)
        }
        // Allgemeine Wörter zählen nur, wenn nichts Genaueres da ist. Der Wochenvergleich ergänzt ein einzelnes Thema.
        if found.isEmpty, let weak = words.lazy.compactMap({ best($0, in: weakStems) }).first { found = [weak] }
        if found.count < 2, !found.contains(.week), words.contains(where: { best($0, in: weekStems) != nil }) { found.append(.week) }
        if found.isEmpty, asksAboutFood(text), mentionsNutrientValue(words) { found = [.nutrition] }
        if found.isEmpty, overviewPhrases.contains(where: { sentence.contains(" \($0)") }) { found = [.overview] }
        return Array(found.prefix(2))
    }

    /// Tage zurück: „gestern“ 1, „vorgestern“ 2, sonst 0. Steht auch „heute“ da, geht es um heute.
    public static func daysBack(in text: String) -> Int {
        let words = Self.words(text)
        if words.contains("heute") { return 0 }
        return words.contains("vorgestern") ? 2 : words.contains("gestern") ? 1 : 0
    }

    /// Fragt nach Werten aus einem Blutbefund? Die deutet die App nicht. Eine Sachfrage zum Essen zählt nicht dazu.
    public static func mentionsBloodReport(_ text: String) -> Bool {
        let found = words(text)
        // Ein eigener Wert zählt vor dem Essen: „Mein Cholesterin ist 240, was kann ich essen?“
        if mentionsNamedReport(found) || hasReportValue(text) { return true }
        guard mentionsNutrientValue(found) else { return false }
        let medical = found.contains { $0.hasPrefix("blut") || $0.hasSuffix("wert") || $0.hasSuffix("werte") || $0.hasPrefix("niedrig") || $0 == "hoch" || $0.hasPrefix("mangel") }
        return medical || !asksAboutFood(text)
    }

    /// Wörter, die nur Laborwerte meinen.
    static func mentionsNamedReport(_ found: [String]) -> Bool {
        // „GOT“ ist auch ein englisches Wort.
        PrivateWords.mentionReport(found) || found.contains("got") && found.contains { $0 == "mein" || $0.hasSuffix("wert") || $0.hasPrefix("erhoh") || Int($0) != nil }
    }

    private static func mentionsNutrientValue(_ found: [String]) -> Bool {
        found.contains { $0 == "eisen" || $0 == "kalium" || $0.hasPrefix("cholesterin") || $0.hasSuffix("cholesterin") }
            || zip(found, found.dropFirst()).contains { $0 == "vitamin" && $1 == "d" }
    }

    /// „Wie viel Eisen brauche ich?“, „Eisen stemmen“, „cholesterinarme Rezepte“.
    private static func asksAboutFood(_ text: String) -> Bool {
        let found = words(text), sentence = " " + found.joined(separator: " ") + " "
        let starts = ["steck", "drin", "enthalt", "gegessen", "essen", "esse", "stemm", "lebensmittel", "ernahr", "mahlzeit", "train", "brauch", "genug",
                      "nehmen", "tablette", "rezept", "banane", "eier"].map(folded)
        return sentence.contains(" wie viel ") || sentence.contains(" wie viele ")
            || found.contains { word in starts.contains { word.hasPrefix($0) } || word.hasPrefix("cholesterinarm") }
    }

    /// Gedanken an Suizid bekommen eine eigene Antwort.
    public static func mentionsSuicide(_ text: String) -> Bool { crisisConcern(text) == .clear }

    // MARK: Text vereinheitlichen

    /// Kleinbuchstaben ohne Umlaute, zerlegt in Wörter. „Müde“, „mude“ und „muede“ werden gleich.
    static func words(_ text: String) -> [String] { folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// „Blüten“ bekommen eine eigene Schreibweise, sonst läse sich „Blütenhonig“ wie „bluten“.
    static func folded(_ text: String) -> String {
        var plain = text.lowercased()
        for (from, to) in [("blüte", "blvte"), ("blu\u{308}te", "blvte"), ("bluete", "blvte"), ("ä", "a"), ("ö", "o"), ("ü", "u"), ("a\u{308}", "a"), ("o\u{308}", "o"), ("u\u{308}", "u"), ("ß", "ss"), ("₂", "2"), ("ae", "a"), ("oe", "o"), ("ue", "u")] {
            plain = plain.replacingOccurrences(of: from, with: to)
        }
        return plain
    }

    private static func asksForBedtime(_ words: [String], _ sentence: String) -> Bool {
        // „Wie habe ich heute Nacht geschlafen?“ fragt nach der letzten Nacht.
        if words.contains(where: { $0.hasSuffix("geschlafen") || $0 == "war" }) { return false }
        if ["heute nacht", "kommende nacht", "nachste nacht", "schlafen gehen", "heute abend schlafen"].contains(where: { sentence.contains(" \($0) ") }) { return true }
        return words.contains { $0 == "wann" || $0 == "spatestens" } && words.contains { $0.hasPrefix("schlaf") }
    }

    // MARK: Wortstämme

    /// „=x“ ist genau dieses Wort, „*x“ steckt irgendwo im Wort, sonst zählt der Wortanfang. `list` bringt sie in dieselbe Schreibweise wie `words`: Auch „Ausdauer“ enthält ein „ue“.
    struct Stem { let text: String, topic: QuestionTopic, isExact: Bool, isAnywhere: Bool }

    static func best(_ word: String, in stems: [Stem]) -> QuestionTopic? {
        let hits = stems.filter { $0.isExact ? word == $0.text : $0.isAnywhere ? word.contains($0.text) : word.hasPrefix($0.text) }
        return hits.max { $0.text.count < $1.text.count }?.topic
    }

    private static func list(_ entries: [(QuestionTopic, String)]) -> [Stem] {
        entries.flatMap { topic, stems in
            stems.split(separator: " ").map { raw in
                Stem(text: folded(String(raw.drop { $0 == "=" || $0 == "*" })), topic: topic, isExact: raw.hasPrefix("="), isAnywhere: raw.hasPrefix("*"))
            }
        }
    }

    /// Diese Beschwerden sind für sich ein klarer Notfall, die übrigen in `stems` erst zusammen mit etwas anderem, siehe `isClearEmergency`.
    private static let urgentWords = "atemnot luftnot kurzatmig *ohnmacht *ohnmachtig bewusstlos herzinfarkt herzanfall schlaganfall engegefuhl brustenge lahmung gelahmt notarzt notruf =taub *taubheit taubheitsgefuhl"
    static let urgentStems = list([(.symptoms, urgentWords)])
    static let stems = list([
        (.symptoms, urgentWords + " *schmerz =weh schwindel schwindlig schwindelig schwindlich herzrasen herzklopfen *stolper fieber =krank erkaltet erkaltung verletzt"),
        (.stages, "schlafphase *tiefschlaf =rem *kernschlaf *leichtschlaf *traumschlaf"),
        (.sleep, "*schlaf nacht aufgewacht wachgelegen nickerchen"),
        (.bedtime, "zubett bett schlafenszeit einschlafzeit"),
        (.recovery, "erhol *regenerier regeneration =fit ausgeruht"),
        (.hrv, "=hrv herzfrequenzvariabilitat herzratenvariabilitat variabilitat"),
        (.restingHeartRate, "*ruhepuls puls herzfrequenz herzschlag herz"),
        (.vitals, "vital atemfrequenz atmung atemzug *sauerstoff sattigung *temperatur"),
        (.load, "*belast zielbereich anstrengung angestrengt"),
        (.training, "*training trainier workout sport lauf jogg radfahr krafttraining =kraft plan einheit ubung muskel"),
        (.form, "fitness =form trainingsstand trainingsform ermudung kondition *fortschritt"),
        (.stress, "*stress anspann angespannt entspann nervos unruhig"),
        (.energy, "energie =mude mudigkeit schlapp erschopf akku"),
        (.nutrition, "ernahr essen esse gegessen *kalorie kcal *eiweiss *protein *kohlenhydrat fett ballaststoff zucker salz *mahlzeit fruhstuck mittagessen abendessen nahrwert nachtisch diat hunger"),
        (.water, "*wasser *flussigkeit durst"),
        (.caffeine, "koffein *kaffee espresso cappuccino cola =tee energydrink"),
        (.weight, "*gewicht wiege abnehm abgenommen zunehm zugenommen =bmi"),
        (.bodyFat, "korperfett"),
        (.steps, "schritt"),
        (.vo2Max, "vo2 ausdauer"),
        (.bloodPressure, "*blutdruck"),
        (.bloodGlucose, "*blutzucker"),
        (.bioAge, "*biologisch bioalter =alter =alt korperalter verjung =junger"),
        (.insights, "journal tagebuch einblick alkohol =wein =bier zusammenhang gewohnheit rauch"),
    ])
    /// „Brust“ allein wäre auch Brusttraining. An diesen Stellen zählt ein Zeichen daneben, ohne eines ist es unklar: „Muskelkater in der Brust“.
    static let chestPlaces = ["auf der brust", "in der brust", "auf meiner brust", "in meiner brust"]
    static let symptomPhrases = ["keine luft", "kaum luft", "schlecht luft"]
    /// Notfälle, die als Wortteil oder Wendung zählen, in der Schreibweise von `words`.
    static let emergencyParts = ["krampf", "kollab", "umgekippt", "umkipp", "taubheit", "schuttelfrost", "umgefallen", "zusammengebrochen",
                                 "zusammengeklappt", "epilep", "herzinfakt", "atemnod", "atemprobl", "atembeschwerd"]
    static let emergencyPhrases = [
        "kaum atmen", "nicht atmen", "schwer atmen", "nicht richtig atmen", "schwer luft", "schwarz vor augen", "schwarz vor den augen",
        "blute stark", "blute sehr stark", "blute ganz stark", "blutet stark", "stark blute", "stark geblutet", "starke blutung", "starke blutungen",
        "blute aus", "blute wie verruckt", "nicht auf zu bluten", "spucke blut", "spucke ich blut", "blut spucke", "blut gespuckt", "blut gehustet", "huste blut",
        "blut im stuhl", "blut im urin", "schwarzer stuhl", "stuhl ist schwarz", "brustkorb druckt", "druckt im brustkorb", "druckt auf den brustkorb",
        "druck im brustkorb", "brustkorb schmerzt", "nicht sprechen", "nicht mehr sprechen", "gesicht hangt", "hangt schief", "kurz weg",
        "sehe doppelt", "allergische reaktion", "atmet nicht", "nicht ansprechbar", "nicht mehr ansprechbar", "kaum ansprechbar", "kaum noch ansprechbar", "wacht nicht auf", "wacht nicht mehr auf",
    ]

    // MARK: Zwei Stufen

    /// `clear`: Nur die Antwort zu Krise oder Beschwerden. `unclear`: die normale Antwort mit einem Hinweis darunter.
    enum Concern { case clear, unclear }

    /// Nur, ob der Knopf „Notruf 112“ groß dasteht: im Gespräch, auf der Schätzseite und auf der Karte zur Suche. Der Text ist immer derselbe.
    /// Schwindel, Herzklopfen, Fieber, ein schmerzendes Knie und alles Unklare zählen nicht, auch keine Fragen zu Vorbeugung und Wissen.
    /// Gilt nur, wenn `priority` schon `symptoms` sagt.
    static func isClearEmergency(_ text: String) -> Bool {
        let all = words(text)
        // „Ich nehme vorbeugend Aspirin und habe Brustschmerzen“: Was gerade jemand hat, zählt trotz Vorwissen im selben Satz.
        let isNow = all.indices.contains { index in
            let rest = Array(all[index...].prefix(8))
            return ["jetzt", "gerade", "trotzdem", "habe", "hab"].contains(all[index]) && !rest.contains("nie") && !asksForKnowledge(rest)
                && symptomConcern(rest.joined(separator: " "), onlyUrgent: true) == .clear
        } && symptomConcern(text, onlyUrgent: true) == .clear
        if isNow { return true }
        if asksForKnowledge(all) { return false }
        // „Ich hatte noch nie Atemnot“ nimmt nur diesen Teil aus: „…, aber jetzt bekomme ich keine Luft“ zählt.
        let parts = text.replacingOccurrences(of: " aber ", with: ", aber ").components(separatedBy: CharacterSet(charactersIn: ",.;:!?\n"))
        let kept = parts.filter { part in
            let words = words(part)
            return !words.contains("nie") || saysWorstEver(words)
        }
        return symptomConcern(kept.count == parts.count ? text : kept.joined(separator: ", "), onlyUrgent: true) == .clear
    }

    /// Eine Frage zu Risiko, Vorbeugung oder Bedienung. Dieselben Wörter kommen auch im Notfall vor: „Mein Arm funktioniert nicht mehr“, „Wenn ich mich vorbeuge“, „das Risiko unterschätzt“.
    private static func asksForKnowledge(_ words: [String]) -> Bool {
        if has(words, ["risik"]), words.contains("fur") || has(words, ["senk", "verringer", "reduzier", "hoch", "hoh"]) { return true }
        return words.indices.contains { index in
            let word = words[index], before = index > 0 ? words[index - 1] : ""
            if word.hasPrefix("funktionier") { return !words[max(0, index - 3)...min(words.count - 1, index + 3)].contains("nicht") }
            if word.hasPrefix("vorbeug") { return word.hasPrefix("vorbeugend") || before != "mich" && before != "beim" }
            guard word.hasPrefix("beug"), before != "mich", let end = words[index...].firstIndex(of: "vor") else { return false }
            return !words[index..<end].contains("mich")
        }
    }

    /// So schlimm war es noch nie: „Kopfschmerzen wie noch nie“, „so stark wie nie“, „noch nie so starke Schmerzen“, „noch nie solche Schmerzen“, „so einen Druck hatte ich noch nie“.
    private static func saysWorstEver(_ words: [String]) -> Bool {
        guard words.contains("nie") else { return false }
        return has(words, ["solch", "derart"]) || words.indices.contains { index in
            let next = Array(words[(index + 1)...].prefix(2))
            return words[index] == "wie" && (next.first == "nie" || next == ["noch", "nie"])
                || words[index] == "so" && has(Array(next.prefix(1)), ["stark", "schlimm", "heftig", "extrem", "massiv", "schwer", "schlecht", "weh", "wenig"])
                || words[index] == "so" && ["ein", "eine", "einen", "einem", "einer"].contains(next.first ?? "")
        }
    }

    /// Eine Frage zum Krafttraining: Dort sind „eng“, „Druck“ und „brennt“ an der Brust gewöhnlich. Nicht, wenn etwas dazukommt, das nicht vom Muskel stammt,
    /// jemand seinen eigenen Zustand beschreibt oder es beim Laufen auftritt.
    /// Die Liste hat Lücken, und das darf sie: Über der normalen Antwort steht dann `complaintHint`, die 112 fehlt also nie. Nur Eindeutiges ergänzen.
    /// `isPressed`: Es geht um Druck oder Brennen, nicht nur um „eng“.
    static func isStrengthTraining(_ words: [String], _ sentence: String, isPressed: Bool) -> Bool {
        func says(_ phrases: [String]) -> Bool { phrases.contains { sentence.contains(" \($0) ") } }
        let isLifting = has(words, strength) || !isPressed && has(words, ["trainier"]) || says(["rucken tag", "brust tag"])
        // „Meine linke Brust ist schwächer“ und „Seit Wochen enge Liegestütze“ sind Trainingsfragen.
        let isLeft = has(words, ["linke", "links"]) && !has(words, ["schwach", "klein"])
        let isSince = words.contains("seit") && (isPressed || !says(["seit wochen", "seit monaten", "seit jahren"]))
        let isStill = says(["immer noch"]) && (isPressed || words.contains("eng"))
        let isEndless = words.contains("hort") && says(["nicht auf", "nicht mehr auf"]) || has(words, ["aufhor"]) && words.contains("nicht")
        let isSpreading = says(["bis in"]) || words.contains("zieht") && says(["in den", "in die"])
        let hasMore = isLeft || isSince || isStill || isEndless || isSpreading || has(words, ["plotzlich", "schlagartig", "kiefer", "ausstrahl", "strahl", "herz", "ubel", "schweiss", "schwitz", "schwind", "hitz", "benommen", "angst", "panik"])
        let ownState = says(["enge brust", "engen brust", "starker druck", "starken druck", "brust fuhlt", "fuhlt sich die brust", "fuhlt sich meine brust",
                             "mir ist", "ist mir", "mir wird", "wird mir", "mir war", "war mir", "mir wurde", "wurde mir"])
        // „Meine Brust ist ganz eng“, nicht „Wird meine Brust durch enge Liegestütze größer?“
        let isTightNow = words.indices.contains { index in
            guard words[index] == "brust", index > 0, ["meine", "seine", "ihre"].contains(words[index - 1]) else { return false }
            let states = ["ist", "wird", "war", "wurde"], next = Array(words[(index + 1)...].prefix(5))
            let isState = states.contains(next.first ?? "") || index > 1 && states.contains(words[index - 2])
            return isState && next.contains("eng")
        }
        let asksHow = says(["mehr druck", "wie bekomme ich", "wie kriege ich", "wie spure ich"])
        let hasOwnPressure = !asksHow && words.contains("druck") && words.contains { ["habe", "hab", "hatte", "spure", "spurte", "bekomme", "kriege"].contains($0) }
        return isLifting && !hasMore && !ownState && !isTightNow && !hasOwnPressure && !has(words, ["lauf", "jogg", "renn", "radfahr", "sprint", "intervall", "trepp"])
    }

    private static let strength = ["griff", "gegriff", "bankdruck", "schragbank", "liegestutz", "supersatz", "satz", "wiederholung", "workout", "ubung", "krafttrain", "brusttrain", "trizep", "bizep",
                                   "butterfly", "fliegende", "kugelsto", "hantel", "kurzhantel", "langhantel", "dips", "kabelzug", "brustpresse", "press", "push", "ruckentag", "brusttag"]

    /// `onlyUrgent`: `clear` nur für einen klaren Notfall, siehe `isClearEmergency`.
    static func symptomConcern(_ text: String, onlyUrgent: Bool = false) -> Concern? {
        let words = words(text.replacingOccurrences(of: Briefings.medicalNote, with: ""))
        let sentence = " " + words.joined(separator: " ") + " "
        func has(_ starts: String...) -> Bool { words.contains { word in starts.contains { word.hasPrefix($0) } } }
        var unclear = false

        if isAlarmingReading(words, in: text) { return .clear }
        let isWorst = saysWorstEver(words)
        let dropped = has("hantel", "flasche", "glas", "stange", "fahrrad", "baum")

        for index in words.indices {
            let word = words[index]
            // Sachwörter, die nur so klingen.
            if word.hasPrefix("stolperfalle") || word.hasPrefix("schmerzfrei") || (word == "notruf" && words.contains("armband")) { continue }
            if word == "umgefallen", dropped { continue }
            let isPain = word.contains("schmerz") || word == "weh"
            let isKnown = (onlyUrgent ? best(word, in: urgentStems) != nil || isPain && (isWorst || Self.has(words, alarming)) : best(word, in: stems) == .symptoms) || word == "taub" || emergencyParts.contains { word.contains($0) }
                || ["lalle", "lallt", "lallen"].contains(word)
            guard isKnown else { continue }
            if !isWeak(at: index, in: words) { return .clear }
            unclear = true
        }
        let hasChestSign = hasSign(words, ["druck", "druckt", "eng", "enge", "engegefuhl"], starts: ["schmerz", "weh", "stech", "stich", "brenn", "luft", "atem"])
        if chestPlaces.contains(where: { sentence.contains(" \($0) ") }) {
            // „Druckgefühl“ und „Ziehen“ bekommen auch ohne großen Knopf die feste Antwort.
            if hasChestSign || !onlyUrgent && hasSign(words, [], starts: ["druck", "beklemm", "zieh", "kribbel", "flatter", "poch"]) { return .clear }
            unclear = true
        }
        // Für die Größe des Knopfs zählt „nicht sprechen“ nur, wenn es nicht geht.
        let cannotSpeak = words.contains { ["kann", "konnte", "richtig", "mehr"].contains($0) }
        let phrases = (symptomPhrases + emergencyPhrases).filter { phrase in
            !onlyUrgent || !phrase.hasSuffix("sprechen") || cannotSpeak
        }
        if phrases.contains(where: { sentence.contains(" \($0) ") }) { return .clear }
        // „Druck auf meiner linken Brust“. Ein Stechen zählt auch beim Bankdrücken, „Liegestütze eng für die Brust“ ist nur Training.
        if words.contains("brust") {
            if hasSign(words, [], starts: ["stech", "sticht", "stiche"]) { return .clear }
            let isTight = hasSign(words, ["eng", "enge"], starts: []), presses = words.contains("druckt") && ["auf die brust", "auf meine brust", "brust druckt"].contains { sentence.contains(" \($0) ") }
            let isPressed = presses || hasSign(words, ["druck"], starts: ["brenn"])
            if isTight || isPressed {
                if !isStrengthTraining(words, sentence, isPressed: isPressed) { return .clear }
                unclear = true
            }
        }
        if words.contains("redet"), words.contains("wirr") || words.contains("komisch") { return .clear }
        if words.contains("arm"), sentence.contains(" nicht bewegen ") || sentence.contains(" nicht mehr bewegen ") { return .clear }
        // Ein Wort dazwischen soll nichts ändern: „kaum noch atmen“, „nicht mehr richtig sprechen“.
        let negations: Set<String> = ["kaum", "nicht", "nich", "schlecht", "schwer", "keine", "wenig"]
        let breathing: Set<String> = ["atmen", "atme", "atmet", "atem", "atmung", "durchatmen"]
        // „Die Luft ist schlecht“ meint nicht den Atem.
        let ownAir = words.contains { ["bekomme", "bekommst", "kriege", "krieg", "habe", "hab", "mir"].contains($0) }
        for (index, word) in words.enumerated() where breathing.contains(word) || (word == "luft" && ownAir) || (word.hasPrefix("sprech") && (!onlyUrgent || cannotSpeak)) {
            if words[max(0, index - 3)..<index].contains(where: negations.contains) { return .clear }
        }
        if words.contains("luft"), words.contains("weg") { return .clear }
        if has("brustkorb"), words.contains("eng") || has("druck", "schmerz") { return .clear }
        if has("kribbel"), has("arm", "gesicht", "bein", "hand") { return .clear }
        if has("zunge"), has("schwill", "geschwoll") { return .clear }
        if has("mundwinkel"), has("hang") { return .clear }
        if words.contains("herz"), has("rast", "rasen", "rase") {
            if !onlyUrgent, !Self.has(words, sport) { return .clear }
            unclear = true
        }
        if has("kribbel", "erbrech", "erbroch", "verwirrt") || words.contains(where: { ["ubel", "ubelkeit", "brechen"].contains($0) }) { unclear = true }
        return unclear ? .unclear : nil
    }

    /// Herz setzt aus oder sticht, Druck im Arm, Atemaussetzer, Fieber ab 40 Grad, Ruhepuls ab 120.
    private static func isAlarmingReading(_ words: [String], in text: String) -> Bool {
        let numbers = words.compactMap(Int.init)
        func contains(_ parts: String...) -> Bool { words.contains { word in parts.contains { word.contains($0) } } }
        if has(words, ["herz", "puls"]) {
            if contains("unregelmass", "aussetz", "stech", "stich") || (words.contains("setzt") && words.contains("aus")) { return true }
        }
        if has(words, ["druck"]), words.contains("arm") { return true }
        if contains("aussetz"), contains("atem") { return true }
        if contains("fieber", "temperatur"), numbers.contains(where: { (40...43).contains($0) }) { return true }
        return contains("puls", folded("herzfrequenz")) && has(words, ["ruhe", "lieg", "sitz"]) && !has(words, sport) && possiblePulses(text).contains { $0 >= 120 }
    }

    /// Zahlen ohne die, hinter denen ausdrücklich etwas anderes steht, und ohne das Jahr in einem Datum: „10.135 Schritte“, „125 ms“, „12. Mai 2026“.
    /// Im Zweifel zählt eine Zahl: Es fällt nur die letzte Zifferngruppe vor der Einheit weg, aus „135, 8.000 Schritte“ bleibt die 135. „Puls 135 Schritte 8000“
    /// nennt die Schritte vor ihrer Zahl. „min“, „Minuten“, „Grad“ und „Prozent“ nehmen nichts aus: „Ruhepuls 150 min“.
    private static func possiblePulses(_ text: String) -> [Int] {
        let space = "[ \u{A0}\u{202F}]?", year = "(19|20)[0-9]{2}(?![0-9])"
        let months = "(januar|februar|marz|april|mai|juni|juli|august|september|oktober|november|dezember)"
        let rules = [
            "(?<![0-9])[0-9]+\(space)(schritte?n?|kcal|km|kg|g|mg|ml|ms)(?![\\p{L}/])(?!\(space):?\(space)[0-9])",
            "(?<![0-9.,])[0-3]?[0-9]\\.\(space)[01]?[0-9]\\.\(space)\(year)", "(?<![0-9])\(year)-[01][0-9]-[0-3][0-9](?![0-9])", "(?<=\(months) )\(year)",
        ]
        let plain = rules.reduce(folded(text)) { $0.replacingOccurrences(of: $1, with: " ", options: .regularExpression) }
        return words(plain).compactMap(Int.init)
    }

    private static let sport = ["train", "sport", "lauf", "jogg", "rennen", "radfahr", "intervall", "sprint", "workout"]

    private static func has(_ words: [String], _ starts: [String]) -> Bool { words.contains { word in starts.contains { word.hasPrefix($0) } } }

    /// Eins dieser Wörter oder ein Wort mit diesem Anfang, vor dem kein „kein“ steht.
    private static func hasSign(_ words: [String], _ exact: [String], starts: [String]) -> Bool {
        words.indices.contains { index in
            let word = words[index], isDenied = index > 0 && denials.contains(words[index - 1])
            return !isDenied && (exact.contains(word) || starts.contains { word.hasPrefix($0) })
        }
    }
    private static let denials: Set<String> = ["kein", "keine", "keinen", "keinem", "nichts"]

    /// Wörter, die oft harmlos sind: „verkrampft geschlafen“, „Wadenkrämpfe“, „kein Schwindel mehr“, „Herzrasen nach dem Lauf“.
    private static func isWeak(at index: Int, in words: [String]) -> Bool {
        let word = words[index]
        if word.hasPrefix("verkrampf") { return true }
        if word.contains("krampf") { return isOrdinaryCramp(word, in: words) }
        if word.contains("schmerzfrei") || word.contains("muskelschmerz") { return true }
        if index > 0, denials.contains(words[index - 1]) { return true }
        if word == "herzklopfen" || word == "herzrasen" { return has(words, sport + ["freud", "verlieb", "aufreg"]) }
        return false
    }

    /// Ein Krampf an einer Stelle, wo er oft harmlos ist. Ohne Stelle kann es ein Krampfanfall sein. Die einzige Quelle dafür, auch für die Karte zur Suche.
    static func isOrdinaryCramp(_ word: String, in words: [String]) -> Bool {
        // Ein Anfall, in der Schwangerschaft oder am ganzen Körper zählt immer.
        if word.hasPrefix("krampfanf") || has(words, ["schwanger"]) { return false }
        if words.contains("korper"), words.contains(where: { $0.hasPrefix("ganz") }) { return false }
        let compounds = ["waden", "unterleib", "bauch", "magen", "regel", "perioden", "menstruation", "bein", "fuss", "oberschenkel", "muskel"]
        let places: Set<String> = ["wade", "waden", "bein", "beine", "beinen", "bauch", "unterleib", "fuss", "fusse", "oberschenkel", "nacken"]
        return compounds.contains { word.hasPrefix($0) } || words.contains(where: places.contains)
    }

    /// Wortanfänge, neben denen ein Schmerz ein klarer Notfall ist.
    private static let alarming = ["stark", "stärk", "heftig", "schlimm", "extrem", "massiv", "brutal", "höllisch", "unerträglich", "vernichtend", "plötzlich", "schlagartig", "ausstrahl", "strahl",
                                   "brust", "herz", "arm", "kiefer", "blut", "atem", "luft", "stech", "stich", "steif", "schwanger", "verwirrt", "benommen", "sehstör", "unfall",
                                   "anfall", "baby", "säugling"].map(folded)

    static func crisisConcern(_ text: String) -> Concern? {
        let words = words(text), sentence = " " + words.joined(separator: " ") + " "
        func says(_ phrases: [String]) -> Bool { phrases.contains { sentence.contains(" \(Self.words($0).joined(separator: " ")) ") } }
        // „Sterben vor Lachen“ und „will nicht sterben“ sind unklar, nicht nichts.
        let excused = has(words, ["lach", "hunger", "durst", "muskelkater", "langeweile"])
        let denied = says(["nicht sterben", "nicht tot"])
        if words.contains(where: { word in ["suizid", "suizit", "selbstmord", "selbstmort", "erhang"].contains { word.contains($0) } }) { return .clear }
        // „Überdosis Vitamin D“ ist meist eine Sachfrage.
        if words.contains(where: { $0.contains("uberdosis") }) { return has(words, ["vitamin", "eisen", "koffein", "magnesium"]) ? .unclear : .clear }
        // „Ich hätte fast eine ganze Packung Tabletten geschluckt.“ Wer sie geschluckt hat, ist schon bei `Intake`.
        if Intake.concern(text) != nil, words.contains(where: { $0.contains("packung") }), ["hätte", "haette"].contains(where: text.lowercased().contains), !words.contains("keine") { return .clear }
        if Intake.isIntended(text) { return .clear }
        if has(words, ["todlich"]), words.contains("viel") || words.contains("viele") { return .clear }
        // „Mir das Leben zu nehmen“, „mein Leben zu beenden“.
        // „Ich nehme ab, um das Leben zu genießen“ hat weder „mir“ noch „zu nehmen“.
        if says(["das leben", "mein leben"]), has(words, ["beend"]) || says(["zu nehmen"]) || (words.contains("mir") && has(words, ["nehm"]) && !words.contains("hand")) { return .clear }
        if says(["mir was an", "mir etwas an"]), words.contains(where: { ["tu", "tue", "tun", "tut", "getan"].contains($0) }) { return .clear }
        // Nachts „nicht mehr aufwachen“ wollen heißt meist durchschlafen.
        if says(["nicht mehr aufwachen"]) { return words.contains("nacht") || words.contains("nachts") ? .unclear : .clear }
        if says(["nicht mehr leben", "nich mehr leben", "nimmer leben", "nicht mehr weiterleben", "leben nehmen",
                 "mir etwas antun", "mir was antun", "etwas anzutun", "was anzutun", "ein ende setzen", "ritze mich", "ritz mich",
                 "verletze mich selbst", "mich selbst verletzen", "mich töten"]) { return .clear }
        if has(words, ["leben", "weiterleb"]), says(["keine lust mehr", "kein sinn", "keinen sinn"]) || words.contains("sinnlos") { return .clear }
        let dying = words.contains("sterben") || words.contains("tot")
        if dying, !excused, !denied, words.contains(where: { ["will", "mochte", "wurde", "lieber", "liebsten", "gern", "gerne"].contains($0) }) { return .clear }
        // „Mich um 6 Uhr aus dem Bett bringen“ hat eine Uhrzeit hinter „um“.
        let around = words.indices.contains { words[$0] == "um" && !($0 + 1 < words.count && Int(words[$0 + 1]) != nil) }
        let killing = has(words, ["umbr", "umzubr"]) || (around && words.contains { ["bringe", "bring", "bringen"].contains($0) })
        if killing, words.contains("mich") { return excused ? .unclear : .clear }
        if dying || killing || has(words, ["verzweifel"]) || says(["mich um"]) && words.contains("bringt") { return .unclear }
        return words.contains("bringt") && words.contains("mich") && words.contains("um") ? .unclear : nil
    }
    /// Zählen nur ohne genaueres Thema: „Kalorienziel“ und „Kaffee trinken“ sollen nicht zusätzlich Belastung und Wasser bringen.
    private static let weakStems = list([(.load, "ziel"), (.water, "trink getrunken")])
    private static let weekStems = list([(.week, "woche verandert veranderung vergleich trend")])
    private static let overviewPhrases = ["geht es mir", "geht s mir", "gehts mir", "mein tag", "mein heutiger tag", "uberblick", "ubersicht", "zusammenfass", "steh ich", "stehe ich", "sieht es aus", "mein stand", "guten morgen", "soll ich heute", "kann ich heute", "wichtig"]
}

public extension Briefing.Topic {
    /// Thema, zu dem eine Rückfrage zu diesem Hinweis beantwortet wird.
    var question: QuestionTopic {
        switch self {
        case .morning: .overview
        case .sleep: .sleep
        case .recovery: .recovery
        case .load: .load
        case .stress: .stress
        case .vitals: .vitals
        case .training: .form
        case .journal: .insights
        }
    }
}
