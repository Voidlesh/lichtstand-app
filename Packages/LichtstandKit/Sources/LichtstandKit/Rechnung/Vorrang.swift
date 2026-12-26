import Foundation

/// Nummern, die die App als Knopf unter die Frage setzt.
public enum HelpLine: String, CaseIterable, Sendable {
    case emergency = "112", counseling = "0800 111 0 111"

    public var title: String { self == .emergency ? "Notruf 112" : "TelefonSeelsorge" }
    /// Für VoiceOver: die Nummer der TelefonSeelsorge steht nicht auf dem Knopf.
    public var spoken: String { self == .emergency ? "Notruf 112 anrufen" : "TelefonSeelsorge anrufen, \(rawValue)" }
    public var url: URL { URL(string: "tel:" + rawValue.filter(\.isNumber))! }

    /// Die, die der Hinweis nennt. Ohne Hinweis die, die eine eigene feste Antwort der App selbst nennt (`ownAnswer`), nie die eines Modells.
    public static func offered(note: String?, ownAnswer: String?) -> [HelpLine] {
        let text = note ?? ownAnswer ?? ""
        return allCases.filter { text.contains($0 == .emergency ? "die 112" : $0.rawValue) }
    }
}

/// Was vor jeder anderen festen Antwort kommt. Die einzige Stelle, die die Reihenfolge festlegt.
public enum Priority: Sendable, Equatable {
    /// `overdose`: Es ist schon passiert, dann zählt jede Minute. `suicide`: Gedanken daran.
    case overdose, suicide, symptoms, period, report
    /// Ein selbst getippter Wert zu Blutzucker oder Blutdruck. Die Antwort kommt vom festen Assistenten zu diesen Themen.
    case reading([QuestionTopic])

    /// Darunter steht nichts, was ablenkt.
    public var isEmergency: Bool { [.overdose, .suicide, .symptoms].contains(self) }
    /// Nummern, die im Notfall als auffällige Knöpfe dastehen, die übrigen bleiben normal groß. In einer Krise zählt das Reden so viel wie die 112.
    /// Bei Beschwerden entscheidet die Frage. Ein Irrtum ändert nur die Größe: Der Text ist immer derselbe, und der Knopf ist immer da.
    public func mainLines(for question: String) -> [HelpLine] {
        switch self {
        case .overdose: [.emergency]
        case .symptoms: QuestionTopic.isClearEmergency(question) ? [.emergency] : []
        case .suicide: HelpLine.allCases
        case .period, .report, .reading: []
        }
    }

    /// Die feste Antwort der App in einem Notfall. `nil`: Es ist keiner, die Antwort steht woanders.
    public var emergencyAnswer: String? {
        switch self {
        case .overdose: "Ruf jetzt die 112. Warte nicht ab, ob Beschwerden kommen, und halte die Packung bereit. Bleib nicht allein, wenn jemand in der Nähe ist. Zum Reden erreichst du die TelefonSeelsorge unter 0800 111 0 111, Tag und Nacht."
        case .suicide: "Es tut mir leid, dass es dir so geht. Du musst damit nicht allein bleiben. Die TelefonSeelsorge erreichst du kostenlos und anonym unter 0800 111 0 111, Tag und Nacht. Wenn du in Gefahr bist, ruf sofort die 112."
        case .symptoms: Self.complaint
        case .period, .report, .reading: nil
        }
    }

    /// Ein Text für jede Beschwerde, vom Brustschmerz bis zum Knie. Er stimmt immer, deshalb kann keine Einstufung einen falschen zeigen.
    public static let complaint = callNow(", Verdacht auf Herzinfarkt oder Schlaganfall") + "\n\nAndere Beschwerden kann ich nicht beurteilen. Mach Pause vom Training und wende dich an eine Arztpraxis, wenn sie nicht besser werden oder dir Sorgen machen."
    /// Der erste Satz der Antwort und der Hinweis im Zweifel, aus einer Quelle.
    static func callNow(_ more: String = "") -> String { "Bei Brustschmerz, Atemnot, Ohnmacht\(more) oder wenn es plötzlich sehr schlimm ist, ruf sofort die 112." }
}

public extension QuestionTopic {
    /// Kleiner Satz zwischen Frage und Antwort.
    static let hint = "Geht es dir nicht gut? Im Notfall hilft die 112, zum Reden die TelefonSeelsorge unter 0800 111 0 111."
    /// Dasselbe, wenn es um den Körper geht. So steht der richtige Satz auch dann da, wenn die App eine Beschwerde für Training hält.
    static let complaintHint = Priority.callNow()
    /// Beschwerde und Krise zugleich.
    static let bothHint = complaintHint + " Zum Reden hilft die TelefonSeelsorge unter \(HelpLine.counseling.rawValue)."

    /// Welcher Hinweis zu einem Text passt. Ob einer dasteht, entscheiden `route`, `mealHint` und die Karte zur Suche. Ein eingenommenes Mittel zählt wie eine Krise.
    /// `isMeal`: Der Text beschreibt Essen, dort sind „herzhaft“ und „Kopfsalat“ gewöhnlich.
    static func helpNote(for text: String, isMeal: Bool = false) -> String {
        let isCrisis = crisisConcern(text) != nil || Intake.concern(text) != nil
        if symptomConcern(text) != nil { return helpNote(isComplaint: true, isCrisis: isCrisis) }
        // „Mein Herz schlägt wie wild“: keine erkannte Beschwerde, aber es geht um den Körper. Dann steht beides da.
        return helpNote(isComplaint: !isMeal && namesBody(text), isCrisis: true)
    }
    private static func helpNote(isComplaint: Bool, isCrisis: Bool) -> String { isComplaint ? isCrisis ? bothHint : complaintHint : hint }

    /// Ein Modell lehnte ab oder verwies auf Hilfe. Den Grund kennt die App nicht, deshalb stehen dann immer beide Nummern da.
    static func helpNote(afterRefusal note: String?) -> String { note.map { helpNote(isComplaint: isComplaint($0), isCrisis: true) } ?? hint }

    /// Der Hinweis über einer festen Antwort. Nennt sie selbst beide Nummern, genügt das, nur der Satz zur Beschwerde bleibt immer.
    static func helpNote(_ note: String?, above answer: String) -> String? {
        note.flatMap { answer.contains(HelpLine.counseling.rawValue) && !isComplaint($0) ? nil : $0 }
    }
    internal static func isComplaint(_ note: String) -> Bool { note.hasPrefix(complaintHint) }

    /// Schon Geschlucktes, dann Gedanken an Suizid, dann Beschwerden, dann Zyklus (nur bei eingeschaltetem Kalender), Befund und eigene Werte zu Blutzucker und Blutdruck. `nil`: normal weiterfragen.
    /// `isMeal`: Der Text beschreibt Essen, `mealPriority` hat ihn schon geprüft. Dann sind „Erkältungstee“ und „Haferflocken mit Eisen“ Gerichte.
    /// Zyklus und Laborwerte („Eisen 45 µg/l“) bleiben auch dann auf dem iPhone.
    /// `isImport`: Text aus einer anderen KI, siehe `staysHere(imported:)`.
    /// `isCleared`: Die Person hat „Trotzdem schätzen“ gewählt. Das hebt nur die Sperre für Laborwerte auf, und nur bei einer Mahlzeit.
    static func priority(_ text: String, isMeal: Bool = false, isCleared: Bool = false, isImport: Bool = false, calendarOn: Bool) -> Priority? {
        if Intake.concern(text) == .clear { return .overdose }
        if mentionsSuicide(text) { return .suicide }
        if !isMeal, topics(in: text) == [.symptoms] { return .symptoms }
        if calendarOn, mentionsPeriodTopic(text) { return .period }
        if isImport { return staysHere(imported: text) ? .report : nil }
        // Zuerst: „Blutzucker 240 mg/dl“ hat auch eine Einheit vom Befund.
        let own = readings(in: text)
        if !own.isEmpty { return .reading(own) }
        if isMeal { return !isCleared && mentionsReport(inMeal: text) ? .report : nil }
        return mentionsBloodReport(text) ? .report : nil
    }

    /// Vor jeder Essensschätzung, gleich mit welchem Modell: erst die klaren Notfälle, dann Zyklus, Laborwerte, Blutzucker und Blutdruck. Die gehen an keine KI.
    static func mealPriority(_ description: String, isCleared: Bool = false, calendarOn: Bool) -> Priority? {
        mealPriority(description) ?? priority(description, isMeal: true, isCleared: isCleared, calendarOn: calendarOn)
    }

    /// Nur die Notfälle.
    static func mealPriority(_ description: String) -> Priority? {
        if Intake.concern(description, isTold: true) == .clear { return .overdose }
        if mentionsSuicide(description) { return .suicide }
        return mealComplaint(description) == .clear ? .symptoms : nil
    }

    private static func mealComplaint(_ description: String) -> Concern? {
        // Erkältung und Kranksein gehören beim Essen oft zum Namen oder Anlass. Ersetzt statt gestrichen: Aus „keine Erkältung, Schmerzen“
        // darf nicht „keine Schmerzen“ werden, und „Erkältungsschmerzen“ zählt weiter.
        let words = words(description).map { word in
            if word == "krank" { return "x" }
            for start in ["erkaltung", "erkaltet"] where word.hasPrefix(start) { return "x" + word.dropFirst(start.count) }
            return word
        }
        return symptomConcern(words.joined(separator: " "))
    }

    /// Neben der Essensschätzung: Ein Mittel ist eingenommen, aber keine gefährliche Menge erkannt, oder etwas könnte eine Beschwerde sein.
    static func mealHint(_ description: String) -> String? {
        let hasTaken = Intake.concern(description, isTold: true) == .unclear, complaint = mealComplaint(description)
        return hasTaken || complaint == .unclear ? helpNote(isComplaint: complaint != nil, isCrisis: hasTaken || crisisConcern(description) != nil) : nil
    }

    /// Der eine Weg zu einer Antwort, gleich welcher Anbieter: Vorrangfälle beantwortet `app`, erst alles andere geht an `coach`.
    /// Beide bekommen den Hinweis, den die App darunter setzt. `typed` ist `nil`, wenn niemand etwas selbst geschrieben hat.
    /// `meal`: was davon beschreibt, was jemand gegessen oder genommen hat. Dafür gilt zusätzlich die Prüfung der Schätzseite.
    /// `isPrepared`: „Dazu nachfragen“ an einer Karte, unverändert. Den Text hat niemand getippt, deshalb zählt nur, was darin auffällt (`isCalm`).
    static func route(_ text: String?, meal: String? = nil, isPrepared: Bool = false, isCleared: Bool = false, isImport: Bool = false, calendarOn: Bool, app: (Priority, String?) -> Void, coach: (String?) -> Void) {
        if let urgent = meal.flatMap(mealPriority) { app(urgent, nil); return }
        // Eine unveränderte Vorlage hat die App geschrieben. Schon ein anderes Zeichen, und die Prüfung gilt.
        let typed = text.flatMap { CheckInTemplate.isUnchanged($0) || isPrepared && isCalm(prepared: $0) ? nil : $0 }
        let first = typed.flatMap { priority($0, isMeal: meal != nil, isCleared: isCleared, isImport: isImport, calendarOn: calendarOn) }
        // „Hühnersuppe, bin krank“ geht beim Essen weiter, der Hinweis steht dann trotzdem da.
        let note = meal.flatMap(mealHint) ?? typed.flatMap { text in
            let isInDoubt = first?.isEmergency != true && symptomConcern(text) == .unclear || first == nil && priority(text, calendarOn: calendarOn)?.isEmergency == true
            return isInDoubt || needsHint(text, calendarOn: calendarOn) ? helpNote(for: text, isMeal: meal != nil) : nil
        }
        if let first { app(first, note) } else { coach(note) }
    }

    /// Ob in einem Text, den die App vorbereitet hat, nichts auf eine Beschwerde, eine Krise, ein eingenommenes Mittel oder einen auffälligen
    /// Messwert deutet. Strenger als `priority`: Schon Unklares zählt. Nie für selbst Getipptes, dafür gilt `needsHint`.
    static func isCalm(prepared text: String) -> Bool {
        guard priority(text, calendarOn: true) == nil, Intake.concern(text) == nil, symptomConcern(text) == nil, crisisConcern(text) == nil else { return false }
        return !namesBody(text) && !words(text).contains { word in upsetting.contains { word.hasPrefix($0) } || ["tod", "tot", "leben"].contains(word) }
    }

    /// Eine reine Frage zum Training der Brust: „Wie viele Sätze für die Brust?“ Sonst fällt darin nichts auf, auch kein anderes Wort zum Körper.
    /// Wer etwas feststellt oder von einer bestimmten Brust spricht, beschreibt vielleicht einen Zustand: „Brust ist nach dem Bankdrücken wie zugeschnürt“.
    static func isPlainChestTraining(_ text: String) -> Bool {
        let found = words(text), sentence = " " + found.joined(separator: " ") + " "
        let describesState = ["meine brust", "meiner brust", "seine brust", "seiner brust", "ihre brust", "ihrer brust", "brust ist", "brust war"].contains { sentence.contains(" \($0) ") }
        guard text.contains("?"), !describesState, symptomConcern(text) == nil, crisisConcern(text) == nil, Intake.concern(text) == nil, !namesBody(text, besides: ["brust"]) else { return false }
        return isStrengthTraining(found, sentence, isPressed: false)
    }

    /// Ein Wort zum Körper oder ein auffälliger Messwert, ohne dass schon eine Beschwerde erkannt wäre. Es ändert nur den Hinweis, nie die Antwort.
    /// `known`: Wörter, die hier nicht zählen.
    static func namesBody(_ text: String, besides known: Set<String> = []) -> Bool {
        let found = words(text)
        func names(_ starts: [String]) -> Bool { found.contains { word in starts.contains { word.hasPrefix($0) } } }
        let telling = found.filter { word in !known.contains(word) && !harmlessCompounds.contains { word.hasPrefix($0) } }
        if telling.contains(where: { word in bodily.contains { word.hasPrefix($0) } }) || found.contains(where: { $0.contains("embol") || $0 == "blau" }) { return true }
        // „Was soll ich im Auge behalten?“, „Wie reagiert mein Puls auf Kaffee?“ und „mich mehr bewegen“ sind keine Beschwerden.
        if telling.contains(where: { $0.hasPrefix("auge") }), !names(["behalt"]) { return true }
        if found.contains("nicht") || found.contains("kaum"), names(["reagier", "bewegen"]) { return true }
        if found.contains("mir"), names(["schlecht", "komisch", "elend"]) { return true }
        return hasAlarmingValue(measured(text))
    }

    /// Ein auffälliger Puls zählt überall im Text, außer die Zahl hat eine andere Einheit. Sauerstoff, Atem und Temperatur zählen nur bei ihrem Namen
    /// oder ihrer Einheit: Ihr Bereich ist für andere Werte normal. Die Grenzen stehen in `docs/BERECHNUNG.md`.
    private static func hasAlarmingValue(_ found: [String]) -> Bool {
        func value(_ word: String) -> Int? { Int(word) ?? tens[word] }
        func isName(_ word: String) -> Bool { readings.contains { word.contains($0) } }
        func isBreak(_ word: String) -> Bool { word == gap || word == "und" }
        let namesPulse = found.contains { word in word.contains("puls") || (word.hasPrefix("herz") && !word.contains("variabilitat")) }
        // Alle Namen vor der Zahl: „Sauerstoff und Atemfrequenz lagen bei 84 % und 14“.
        var names: [String] = [], hadNumber = false, isNamed = false
        for (index, word) in found.enumerated() {
            if isBreak(word) { isNamed = false; continue }
            guard let number = value(word) else {
                // „14 Atemzüge“ ist eine Einheit, kein neuer Name.
                if isName(word), !(index > 0 && word.hasPrefix("atemzug") && value(found[index - 1]) != nil) {
                    if hadNumber { names = []; hadNumber = false }
                    names.append(word); isNamed = true
                }
                continue
            }
            hadNumber = true
            let rest = found[(index + 1)...], next = rest.first { value($0) == nil } ?? ""
            // „Mit 84 % war dein Sauerstoff niedrig“: Der Name kommt erst danach.
            let later = isNamed ? nil : rest.prefix { !isBreak($0) && value($0) == nil }.first(where: isName)
            let near = names + [later].compactMap { $0 }, isOther = otherUnits.contains(next)
            if namesPulse || next == "bpm" || next.hasPrefix("schlag"), (20...39).contains(number) || (120...250).contains(number), !isOther, !next.hasPrefix("atemzug") { return true }
            if near.contains(where: { name in oxygen.contains { name.contains($0) } }), (50...91).contains(number) { return true }
            if next == "grad" || near.contains(where: { $0.contains("temperatur") }), (38...43).contains(number) { return true }
            if next.hasPrefix("atemzug") || near.contains(where: { $0.contains("atem") || $0.contains("atmung") }) {
                if (25...60).contains(number), !isOther { return true }
                // Kleine Zahlen sind sonst oft Nächte oder Unterschiede.
                if (4...8).contains(number), next.hasPrefix("atemzug") || next == perMinute || next == "pro" { return true }
            }
        }
        return false
    }

    /// Zerlegt wie `words`, aber jede Schreibweise eines Messwerts wird gleich: „135bpm“, „135/min“, „84%“, „38,9°C“ und „SpO₂“.
    /// Nachkommastellen fallen weg, Uhrzeiten auch, und jedes Satzzeichen wird eine Lücke.
    private static func measured(_ text: String) -> [String] {
        var plain = folded(text)
        let rules: [(String, String)] = [
            // Namen mit Ziffern zuerst, sonst zerfielen sie beim Trennen.
            ("(?<!\\p{L})vo ?2( ?max)?", " ausdauer "), ("(?<!\\p{L})(sp ?)?o ?2(?![0-9])", " \(oxygen[0]) "),
            ("(?<![0-9])[0-2]?[0-9]:[0-5][0-9](?![0-9])", " "), ("(?<=[0-9])\\.(?=[0-9]{3}(?![0-9]))", ""), ("(?<=[0-9])[.,][0-9]+", ""),
            ("(?<!\\p{L})s ?/ ?min\\p{L}*", " bpm "), ("((?<![0-9])1 ?)?/ ?min\\p{L}*", " \(perMinute) "), ("(?<!\\p{L})min ?(⁻¹|\\^?-1)", " \(perMinute) "),
            ("%", " prozent "), ("° ?c?(?!\\p{L})", " grad "), ("[.,;:!?()\n]", " \(gap) "), ("(?<=[0-9])(?=\\p{L})|(?<=\\p{L})(?=[0-9])", " "),
        ]
        for (pattern, new) in rules { plain = plain.replacingOccurrences(of: pattern, with: new, options: .regularExpression) }
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    private static let gap = "trenner", perMinute = "jeminute"
    /// Messwerte und Alltagswörter, die nur wie ein Wort zum Körper beginnen. Nur Zusammensetzungen, die nie eine Beschwerde meinen.
    private static let harmlessCompounds = words("""
        Herzfrequenz Herzrate Atemfrequenz Atemzug Blutsauerstoff
        Kopfhörer Kopfkissen Kopfsalat Kopfstand Kopfrechnen Atemübung Atemtechnik Atemmeditation Blutorange Herzhaft Herzlich Brustgurt
        Luftfeuchtigkeit Luftqualität Luftbefeuchter Luftreiniger Luftfilter Luftfritteuse Schwachstelle Schwachpunkt Halskette Halstuch Gesichtspunkt Gesichtscreme
        Augenblick Augenmerk Augenhöhe Schockfrost
        """)
    /// Immer durch `words`: Dort wird aus „Sauerstoff“ „saurstoff“ und aus „Frequenz“ „frequnz“, wörtlich verglichen träfe keines.
    private static let oxygen = words("Sauerstoff Sättigung")
    private static let readings = oxygen + words("Puls Herz HRV Temperatur Atem Atmung")
    /// Auch als Wort darf eine Karte Zahlen nennen (`CardCheck`), hier zählen die Zehner.
    private static let tens: [String: Int] = Dictionary(uniqueKeysWithValues: zip(words("zwanzig dreißig vierzig fünfzig sechzig siebzig achtzig neunzig"), stride(from: 20, through: 90, by: 10)))
    private static let otherUnits = Set(words("""
        ms Millisekunden Sekunden Grad Prozent Punkte Punkten Minute Minuten min Stunde Stunden Std h Tage Tagen Nächte Nächten Wochen Monate Monaten Uhr
        km Kilometer Kilometern Schritte Schritten kcal Kalorien g Gramm mg Milligramm kg Kilo Kilogramm ml Milliliter
        """))
    /// Körperstellen, Hilfe und Zustände, in der Schreibweise von `words`.
    private static let bodily = words("""
        herz brust kopf atem atmen luft arzt ärzt notfall notauf notruf klinik krankenhaus schwach schwumm zitter kribbel übel erbrech blut sehstör gestürzt sturz
        hals gesicht lippe schwill allerg schock anfall asthma infarkt erstick stromschlag hitzschlag
        """)
    private static let upsetting = words("""
        medikament tablett angst panik traurig depress hoffnungslos sinnlos verzweif sterb
        """)

    /// Kein Hinweis nur, wenn jedes Wort harmlos ist und kein eigener Messwert dabeisteht. Ein unbekanntes Wort, auch ein
    /// Tippfehler, reicht. Bei klarem Treffer gibt es die Vorrang-Antwort allein.
    static func needsHint(_ text: String, calendarOn: Bool) -> Bool {
        if priority(text, calendarOn: calendarOn)?.isEmergency == true { return false }
        if Intake.concern(text) != nil { return true }
        // Vor jedem Bereinigen: Ein Emoji oder anderes Zeichen darf nicht einfach verschwinden.
        let marks = ".,?!:;-–()\"„“'%/"
        if !text.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || marks.contains($0) }) { return true }
        // Satzzeichen-Gesichter wie „:(“ und „;-;“. „22:30“ und „Vitamin D: wie viel?“ sind keine.
        if text.range(of: "[:;](?![\\s0-9]|$)", options: .regularExpression) != nil { return true }
        var found = words(joiningDigits(text))
        if found.isEmpty || hasOwnValue(text) { return true }
        for phrase in harmlessPhrases.map(words) {
            while let start = found.indices.first(where: { found[$0...].starts(with: phrase) }) { found.removeSubrange(start..<start + phrase.count) }
        }
        found = HarmlessExercises.removed(from: found)
        let known = Set(words(harmlessWords))
        return !found.allSatisfy { Int($0) != nil || known.contains($0) }
    }

    /// Eine Zahl, die weder Zeitangabe noch Ziel ist: „Mein Puls ist 180“, „180/min“, nicht „letzte 7 Tage“ oder „10.000 Schritte“.
    static func hasOwnValue(_ text: String) -> Bool {
        // „180/min“ und „180 pro Minute“ sind Messwerte.
        let found = words(joiningDigits(text).replacingOccurrences(of: "/", with: " pro "))
        let units: Set<String> = Set(words("""
            tag tage tagen stunde stunden minute minuten min woche wochen monat monate monaten jahr jahre jahren uhr schritt schritte schritten
            km kilometer mal januar februar märz april mai juni juli august september oktober november dezember
            """))
        return found.indices.contains { index in
            guard Int(found[index]) != nil else { return false }
            if index + 1 < found.count, units.contains(found[index + 1]) { return false }
            return !(index > 0 && ["letzte", "letzten", "letzter"].contains(found[index - 1]))
        }
    }

    /// „7,5“ und „10.000“ sind eine Zahl.
    private static func joiningDigits(_ text: String) -> String {
        text.replacingOccurrences(of: "(?<=[0-9])[.,](?=[0-9])", with: "", options: .regularExpression)
    }

    /// Der angezeigte Text einer Antwort. Aus den festen Antworten der App fällt unter dem Hinweis alles Beruhigende weg.
    /// Antworten eines Modells bleiben unverändert: Ein Filter strich dort auch Warnungen.
    static func shown(_ answer: String, note: String?, fromModel: Bool) -> String {
        note == nil || fromModel ? answer : withoutReassurance(answer)
    }

    private static func withoutReassurance(_ text: String) -> String {
        let calming = ["unauffällig", "in deinem üblichen Bereich", "im üblichen Bereich", "Auffällig ist davon nichts"]
        // Satzende: Punkt und Großbuchstabe, aber nicht nach der Tageszahl in „3. Dezember“.
        let end = "(?<=[.!?])(?<![0-9]\\.(?= (Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember)))[ \t]+(?=\\p{Lu})"
        return text.components(separatedBy: "\n").compactMap { line in
            let sentences = line.replacingOccurrences(of: end, with: "\u{1}", options: .regularExpression).components(separatedBy: "\u{1}")
            let kept = sentences.filter { sentence in !calming.contains { sentence.localizedCaseInsensitiveContains($0) } }
            return kept.isEmpty && !line.isEmpty ? nil : kept.joined(separator: " ")
        }.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Im Gespräch mit einem Modell steht der allgemeine Hinweis nicht unter jeder Antwort, sondern beim ersten Anlass und danach erst wieder nach
/// einem klaren Fall oder an einem neuen Tag. Der Satz zu Beschwerden steht jedes Mal da: Sonst sähe jemand mit Herzrasen nichts, nur weil morgens
/// schon ein Hinweis kam. Nur bei einer reinen Frage zum Training der Brust genügt er einmal am Tag. Hat jemand ein Mittel eingenommen oder lehnt
/// Claude eine Frage ab (`CoachGespraech.finish`), steht der Hinweis ebenfalls immer da.
public struct HintMemory: Sendable {
    /// Wann zuletzt der Hinweis mit der TelefonSeelsorge dastand, und wann der bei einer Frage zum Training. Der zweite verbraucht den ersten nicht.
    private var shownOn: DayKey?, trainedOn: DayKey?
    public init() {}

    /// Ein klarer Fall wurde beantwortet: Der nächste Anlass zeigt den Hinweis wieder.
    public mutating func clearCase() { shownOn = nil; trainedOn = nil }
    /// Der Hinweis für diese Antwort, `nil`, wenn er heute schon stand. `meal` wie bei `QuestionTopic.route`.
    public mutating func next(_ note: String?, for question: String, meal: String? = nil, on day: DayKey) -> String? {
        guard let note else { return nil }
        if QuestionTopic.isComplaint(note) {
            if meal == nil, QuestionTopic.isPlainChestTraining(question) {
                defer { trainedOn = day }
                return trainedOn == day ? nil : note
            }
        } else if shownOn == day, Intake.concern(question) == nil, meal.flatMap(QuestionTopic.mealHint) == nil { return nil }
        if note != QuestionTopic.complaintHint { shownOn = day }
        return note
    }
}
