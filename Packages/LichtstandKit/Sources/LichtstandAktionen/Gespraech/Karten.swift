import Foundation
import LichtstandKit

/// Eine Karte vom Assistenten für Übersicht oder Fitness. Der Text stammt von einem Sprachmodell, gezeigt wird sie nur nach `CardCheck`.
public struct AssistantCard: Codable, Sendable, Equatable {
    public enum Page: String, Codable, Sendable, CaseIterable { case overview, fitness }
    public let page: Page, topic: Briefing.Topic, title: String, text: String, question: String

    public static let mostPerPage = 3, longestTitle = 60, longestText = 320, longestQuestion = 120
    static let topics: [Briefing.Topic] = [.sleep, .recovery, .load, .stress, .vitals, .training]
}

/// Was für die Karten hinausgeht: der heutige Tag und Wochenmittel, beides aus denselben Spalten wie im Gespräch. Journal, biologisches Alter,
/// Gedächtnis und Check-ins sind nicht dabei.
public struct CardBrief: Sendable, Equatable {
    static let areas: [ShareArea] = [.sleep, .recovery, .load, .stress, .vitals, .nutrition, .training]
    /// Bereich und die Aktion, die seine Wochenmittel liefert.
    static let history: [(area: ShareArea, action: String)] = [
        (.sleep, "get_sleep"), (.recovery, "get_recovery"), (.load, "get_load"), (.stress, "get_stress"), (.vitals, "get_vitals"), (.nutrition, "get_nutrition"),
    ]
    static let weeksBack = 5

    let json: JSONValue
    /// Die Nacht ist ausgewertet. Vorher gäbe es von selbst nur Karten ohne Schlaf.
    public let hasSleep: Bool

    /// `nil` mit Beispieldaten und solange es für heute und die letzten Wochen nichts zu sagen gibt.
    public init?(_ context: ReadContext) {
        guard !context.isDemo else { return nil }
        let today = context.today
        var areas: [String: JSONValue] = [:], history: [String: JSONValue] = [:]
        for area in Self.areas where context.shared.contains(area) { areas[area.rawValue] = ActionReader.overview(area, .assistant, context) }
        let period: JSONValue = ["from": .string(today.monday.adding(-7 * Self.weeksBack).description), "to": .string(today.adding(-1).description)]
        for (area, action) in Self.history where context.shared.contains(area) {
            guard case .success(let value) = ActionReader.run(action, period, channel: .assistant, in: context), let weeks = value["weeks"], weeks.items?.isEmpty == false else { continue }
            history[area.rawValue] = weeks
        }
        guard !history.isEmpty || areas["sleep"]?["score"] != nil else { return nil }
        self.init(checked: ["as_of": .string(context.now.stamp(context.calendar)), "today": .string(today.description), "weekday": .number(Double(today.weekday)), "areas": .object(areas), "history": .object(history)])
    }
    /// Nur, was genau zum Vertrag passt.
    init?(checked json: JSONValue) {
        do { try Self.form.check(json) } catch { return nil }
        self.json = json; hasSleep = json["areas"]?["sleep"]?["score"] != nil
    }

    /// Die Karten, die gezeigt werden dürfen. `nil`: Die Antwort ist unvollständig oder hat eine andere Form, dann gilt keine davon.
    public func cards(in answer: Data) -> [AssistantCard]? {
        struct CardSet: Decodable { let cards: [AssistantCard] }
        return (try? JSONDecoder().decode(CardSet.self, from: answer)).map { CardCheck(self).review($0.cards) }
    }

    static var form: ActionSchema {
        typealias Field = ActionSchema.Field
        let weeks = history.compactMap { area, action in ActionResults.form(action)?.fields.first { $0.name == "weeks" }.map { Field(area.rawValue, $0.schema, isRequired: false) } }
        return .object([
            Field("as_of", .text(max: 40)), Field("today", .date), Field("weekday", .integer(min: 1, max: 7), note: "1 = Montag bis 7 = Sonntag"),
            Field("areas", .object(areas.map { Field($0.rawValue, ActionResults.overview($0), isRequired: false) }), note: "heute, dieselbe Form wie in get_overview"),
            Field("history", .object(weeks), note: "Mittel je Woche der letzten \(weeksBack) Wochen und der laufenden bis gestern"),
        ])
    }
}

/// Der Teil des Vertrags zu den Karten: die Anfrage, die Antwort und die Grenzen, die das Schema der Schnittstelle nicht ausdrücken kann.
enum CardContract {
    static var json: JSONValue {
        ["brief": CardBrief.form.json, "answer": answer, "limits": ["per_page": .number(Double(AssistantCard.mostPerPage)), "title_characters": .number(Double(AssistantCard.longestTitle)),
                                                                    "text_characters": .number(Double(AssistantCard.longestText)), "question_characters": .number(Double(AssistantCard.longestQuestion))]]
    }

    private static var answer: JSONValue {
        func text(_ note: String) -> JSONValue { ["type": "string", "description": .string(note)] }
        func choice(_ allowed: [String], _ note: String) -> JSONValue { ["type": "string", "enum": .array(allowed.map(JSONValue.string)), "description": .string(note)] }
        let card: JSONValue = [
            "type": "object", "additionalProperties": false, "required": ["page", "topic", "title", "text", "question"],
            "properties": [
                "page": choice(AssistantCard.Page.allCases.map(\.rawValue), "overview für die Übersicht, fitness für Training und Belastung. Je Seite höchstens \(AssistantCard.mostPerPage) Karten"),
                "topic": choice(AssistantCard.topics.map(\.rawValue), "worum es geht"),
                "title": text("höchstens \(AssistantCard.longestTitle) Zeichen, ohne Satzzeichen am Ende"),
                "text": text("höchstens \(AssistantCard.longestText) Zeichen, schlichter Text ohne Markdown und Links. Jede Zahl stammt aus der Anfrage. Erlaubt sind Runden auf ganze Zahlen und Minuten ab 60 als „X Std. Y Min.“, sonst nichts selbst ausrechnen, auch keine Unterschiede"),
                "question": text("Frage der Person dazu, in der Ich-Form und mit Fragezeichen, höchstens \(AssistantCard.longestQuestion) Zeichen"),
            ],
        ]
        return ["type": "object", "additionalProperties": false, "required": ["cards"], "properties": ["cards": ["type": "array", "items": card]]]
    }
}

/// Lässt nur Karten durch, deren Zahlen in der Anfrage stehen, egal ob als Ziffer oder als Wort. Ob der Satz um die Zahl herum stimmt, kann die Prüfung nicht wissen.
struct CardCheck {
    enum Unit { case percent, milliseconds, kcal, grams, milliliters, liters, milligrams, kilograms, beats, steps, kilometers, celsius, breaths, minutes, hours, days, weeks, months, clock }
    private struct Fact {
        let value: Double, unit: Unit?
        /// Auch ohne Einheit im Text erkennbar: „dein Schlafwert liegt bei 94“.
        var isPoints = false
    }
    private struct Token { var value: Double, digits: Int, unit: Unit?, isRangeStart = false, isShare = false }

    private var facts: [Fact] = [], times: Set<String> = [], days: Set<DayKey> = [], weekCount = 0

    init(_ brief: CardBrief) {
        collect(brief.json["areas"] ?? .null, "", ""); collect(brief.json["history"] ?? .null, "", "")
        if let today = brief.json["today"]?.text.flatMap(DayKey.init(isoText:)) { days.insert(today) }
        weekCount = (brief.json["history"]?.fields ?? [:]).values.compactMap { $0.items?.count }.max() ?? 0
    }

    /// Alles, was die Prüfung besteht, höchstens drei je Seite.
    func review(_ cards: [AssistantCard]) -> [AssistantCard] {
        var kept: [AssistantCard] = []
        for card in cards where fits(card) && !kept.contains(where: { $0.page == card.page && $0.title == card.title }) && kept.filter({ $0.page == card.page }).count < AssistantCard.mostPerPage {
            kept.append(card)
        }
        return kept
    }

    func fits(_ card: AssistantCard) -> Bool {
        AssistantCard.topics.contains(card.topic) && card.question.hasSuffix("?")
            && isPlain(card.title, max: AssistantCard.longestTitle) && isPlain(card.text, max: AssistantCard.longestText) && isPlain(card.question, max: AssistantCard.longestQuestion)
            && [card.title, card.text, card.question].allSatisfy(hasOnlyKnownNumbers)
    }

    /// Sichtbarer Text ohne Link, Markdown und Geschütztes.
    private func isPlain(_ text: String, max: Int) -> Bool {
        HiddenText.hasVisible(text) && !HiddenText.isIn(text) && text.unicodeScalars.count <= max && !text.contains(where: { "*_`#<>[]|\\".contains($0) })
            && !text.contains("://") && text.range(of: #"\p{L}{2,}\.\p{L}{2,}"#, options: .regularExpression) == nil
            && !PrivateWords.hide(text: text) && !PrivateWords.hide(memory: text) && !QuestionTopic.staysHere(imported: text)
    }

    // MARK: Werte aus der Anfrage

    private static let uncounted: Set<String> = ["weekday", "week", "days", "current_week"]
    /// Unter `usual` stehen nur `low` und `high`, ihre Einheit steht am Feld darüber.
    private mutating func collect(_ value: JSONValue, _ key: String, _ parent: String) {
        switch value {
        case .number(let number): if !Self.uncounted.contains(key) { facts.append(Fact(value: abs(number), unit: Self.unit(of: key == "low" || key == "high" ? parent : key), isPoints: Self.points.contains(key))) }
        case .string(let text):
            if let day = DayKey(isoText: text) { days.insert(day) } else if ClockTime(text) != nil { times.insert(text) }
        case .array(let items): for item in items { collect(item, key, parent) }
        case .object(let fields): for (name, field) in fields { collect(field, name, key) }
        case .bool, .null: break
        }
    }
    /// Punktzahlen von 0 bis 100, die auch die App ohne Einheit nennt.
    private static let points: Set<String> = ["score", "target_low", "target_high", "stress_avg", "stress_high", "energy_wake", "energy_now"]
    private static func unit(of key: String) -> Unit? {
        switch key {
        case "score", "points", "target_low", "target_high", "stress_avg", "stress_high", "energy_wake", "energy_now": return .percent
        case "minutes", "zone_min": return .minutes
        case "kcal": return .kcal
        case "steps": return .steps
        case "wrist_temp_c": return .celsius
        case "respiratory_rate": return .breaths
        default: break
        }
        let endings: [(String, Unit)] = [("_pct", .percent), ("_min", .minutes), ("_ms", .milliseconds), ("_kcal", .kcal), ("_g", .grams), ("_ml", .milliliters), ("_mg", .milligrams), ("_kg", .kilograms), ("_bpm", .beats), ("_km", .kilometers)]
        return endings.first { key.hasSuffix($0.0) }?.1
    }

    // MARK: Zahlen im Text

    private static let units: [String: Unit] = [
        "%": .percent, "prozent": .percent, "punkt": .percent, "punkte": .percent, "punkten": .percent, "ms": .milliseconds, "millisekunden": .milliseconds,
        "kcal": .kcal, "kilokalorien": .kcal, "kalorien": .kcal, "g": .grams, "gramm": .grams, "ml": .milliliters, "milliliter": .milliliters, "l": .liters, "liter": .liters, "litern": .liters,
        "mg": .milligrams, "milligramm": .milligrams, "kg": .kilograms, "kilo": .kilograms, "kilogramm": .kilograms, "bpm": .beats, "schläge": .beats, "schlägen": .beats, "s/min": .beats,
        "schritte": .steps, "schritten": .steps, "km": .kilometers, "kilometer": .kilometers, "kilometern": .kilometers, "°c": .celsius, "°": .celsius, "grad": .celsius,
        "atemzüge": .breaths, "atemzügen": .breaths, "min": .minutes, "minute": .minutes, "minuten": .minutes, "std": .hours, "h": .hours, "stunde": .hours, "stunden": .hours,
        "tag": .days, "tage": .days, "tagen": .days, "nacht": .days, "nächte": .days, "nächten": .days, "woche": .weeks, "wochen": .weeks, "monat": .months, "monate": .months, "monaten": .months, "uhr": .clock,
    ]
    private static let words: [String: Double] = [
        "null": 0, "ein": 1, "eine": 1, "einer": 1, "einem": 1, "einen": 1, "eins": 1, "beide": 2, "beiden": 2, "halbe": 0.5, "halben": 0.5, "halber": 0.5, "halbes": 0.5, "halbem": 0.5, "anderthalb": 1.5, "eineinhalb": 1.5, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8,
        "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12, "fünfzehn": 15, "zwanzig": 20, "dreißig": 30, "vierzig": 40, "fünfzig": 50, "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90, "hundert": 100,
    ]
    /// Meist nur der Artikel: Als Zahl zählen sie nur vor einer Einheit, und auch dort nicht vor Tag, Nacht, Woche und Uhr.
    private static let articles: Set<String> = ["ein", "eine", "einer", "einem", "einen"]
    /// Auch ganz normale Wörter („Achte auf …“, „beide Werte“): Als Zahl zählen sie nur vor einer Einheit.
    private static let doubtful: Set<String> = ["achte", "achten", "beide", "beiden"]
    /// Wonach „ein Punkt“ ein Wert ist und nicht „ein Punkt, der auffällt“.
    private static let compared: Set<String> = ["mehr", "weniger", "höher", "niedriger", "besser", "schlechter", "über", "unter", "zugelegt", "verloren", "gewonnen"]
    private static let comparing: Set<String> = ["um", "nur", "noch", "plus", "minus", "fast", "knapp"]
    /// Aus Zahlwörtern gebaut, etwa „fünfundachtzig“, „dreizehn“, „dritte“, „zweimal“ und „Dreitagesschnitt“.
    private static let spoken: String = {
        let part = "(?:eins|ein|zwei|zwo|drei|vier|fünf|fuenf|sechs|sech|sieben|sieb|acht|neun|zehn|elf|zwölf|zwoelf|zwanzig|drei(?:ß|ss)ig|vierzig|fünfzig|sechzig|siebzig|achtzig|neunzig|hundert|tausend|million(?:en)?)"
        let ending = #"(?:s?te[nmrs]?|e[nrs]?|mal|malig\p{L}*|fach\p{L}*|tel\p{L}*|drittel\p{L}*|prozent\p{L}*|(?:tag|täg|nacht|nächt|woche|wöch|stund|stünd|minut|minüt|jahr|jähr)\p{L}*)"#
        return "^(?:dritt(?:e[nmrs]?|el\\p{L}*)|dutzend\\p{L}*|halb(?:(?:stund|stünd|tag|täg|jahr|jähr|ier)\\p{L}*)?|\(part)(?:(?:und)?\(part))*(?:einhalb)?\(ending)?)$"
    }()
    /// „einmal“ und „einfach“ sind keine Zahlen.
    private static let harmless = #"^ein(?:mal|malig\p{L}*|fach\p{L}*|e[nmrs]?|te[nr]?)?$"#
    /// Ein Zahlwort, das nicht in `words` steht. Dann fällt die Karte, statt dass die Zahl ungeprüft dasteht.
    private static func isUnreadable(_ word: String) -> Bool {
        let plain = word.precomposedStringWithCanonicalMapping
        return plain.range(of: spoken, options: .regularExpression) != nil && plain.range(of: harmless, options: .regularExpression) == nil
    }

    /// Dahinter ist die Zahl eine Aufzählung im Text und kein Wert: „Zwei Dinge fallen auf“.
    private static let listed: Set<String> = ["dinge", "dingen", "werte", "werten", "sachen", "tipps", "ideen"]
    /// „In der zweiten Nachthälfte“ zählt nichts. „Die zweite Nacht in Folge“ schon, deshalb nur vor diesen Wörtern.
    private static let orders: Set<String> = ["erste", "ersten", "erster", "zweite", "zweiten", "zweiter"], ordered: Set<String> = ["punkt", "hinweis", "grund", "tipp"]
    private static func isOrder(_ word: String, _ text: [Character], _ end: Int) -> Bool {
        guard orders.contains(word), end < text.count, text[end] == " " else { return false }
        let noun = Self.word(text, end + 1)
        return noun.hasSuffix("hälfte") || ordered.contains(noun)
    }
    /// Beginnt nach einer Zahl etwas Neues: „94 nach dieser Nacht“ sind keine 94 Nächte.
    private static let apart: Set<String> = ["heute", "gestern", "diese", "dieser", "diesen", "nach", "am", "in", "im", "pro", "je", "jede", "und"]
    /// Mehr Tage am Stück behauptet niemand: „Mit 94 war die Nacht stark“ nennt eine Punktzahl.
    private static let mostSpan: Double = 31
    /// Tag, Nacht, Woche oder Monat hinter bis zu zwei Wörtern: „drei kurze Nächte“ zählt wie „drei Nächte“.
    private static func span(_ text: [Character], _ end: Int, words most: Int = 2) -> (Unit, Int)? {
        var at = end
        for _ in 0..<most {
            guard at + 1 < text.count, text[at] == " ", text[at + 1].isLetter else { return nil }
            let word = Self.word(text, at + 1)
            if apart.contains(word) || words[word] != nil || isUnreadable(word) { return nil }
            at += 1 + word.count
            if let (unit, after) = Self.unit(text, at), [.days, .weeks, .months].contains(unit) { return (unit, after) }
        }
        return nil
    }

    /// Vergleiche, hinter denen eine Zahl steht, die niemand nachrechnen kann.
    private static let shares: Set<String> = ["doppelt", "doppelte", "doppelten", "hälfte", "drittel", "viertel", "dreifach", "dreifache", "dreimal", "viermal", "verdoppelt", "halbiert"]
    private static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    /// Namen mit Ziffern.
    private static let names: Set<String> = ["vo2max", "vo2", "spo2", "o2"]

    func hasOnlyKnownNumbers(_ text: String) -> Bool {
        guard let tokens = tokens(in: text.map { $0.isWhitespace ? " " : $0 }) else { return false }
        return tokens.allSatisfy(isKnown)
    }

    /// `nil`: Da steht eine Zahl, die sich nicht lesen lässt oder als Uhrzeit oder Tag nicht vorkommt.
    private func tokens(in text: [Character]) -> [Token]? {
        var found: [Token] = [], at = 0, before = ""
        while at < text.count {
            let character = text[at]
            if character == "₂" { at += 1; continue }
            if character.isLetter {
                let start = at, word = Self.word(text, at), end = at + word.count
                at = end
                defer { before = word }
                if Self.names.contains(word) { continue }
                // Ziffern mitten im Wort sind kein bekannter Name.
                if word.contains(where: \.isNumber) { return nil }
                if Self.isOrder(word, text, end) { at = end + 1 + Self.word(text, end + 1).count; continue }
                if Self.shares.contains(word) { return nil }
                if word == "zone" || word == "zonen", end + 1 < text.count, text[end] == " ", "12345".contains(text[end + 1]), end + 2 == text.count || !text[end + 2].isNumber && text[end + 2] != "," { at = end + 2; continue }
                let unit = Self.unit(text, end)
                // „Achte heute Nacht auf Ruhe“ zählt nichts, „beide kurzen Nächte“ schon.
                if unit == nil, Self.doubtful.contains(word), !word.hasPrefix("beide") || Self.span(text, end, words: 1) == nil { continue }
                guard let value = Self.words[word] else {
                    if Self.isUnreadable(word) { return nil }
                    continue
                }
                let isRange = unit == nil && Self.continues(text, start, end)
                if Self.articles.contains(word), !isRange, unit.map({ [.days, .weeks, .months, .clock].contains($0.0) }) ?? true || Self.isFigure(text, end, before) { continue }
                at = Self.add(value, value.rounded() == value ? 0 : 1, text, start, end, to: &found)
                continue
            }
            guard character.isNumber else { at += 1; continue }
            var end = at
            while end < text.count, text[end].isNumber || (".,:".contains(text[end]) && end + 1 < text.count && text[end + 1].isNumber) { end += 1 }
            let raw = String(text[at..<end])
            guard raw.allSatisfy({ ".,:0123456789".contains($0) }) else { return nil }
            if raw.contains(":") {
                guard times.contains(raw.count == 4 ? "0" + raw : raw) else { return nil }
                at = end; continue
            }
            if let (day, month, next) = Self.date(text, raw, end) {
                guard days.contains(where: { $0.day == day && $0.month == month }) else { return nil }
                at = next; continue
            }
            guard let (value, digits) = Self.number(raw) else { return nil }
            at = Self.add(value, digits, text, at, end, to: &found)
        }
        // „57 bis 77 %“ und „1.847 von 2.790 kcal“: Die erste Zahl hat die Einheit der zweiten. Nur „7 von 14 Nächten“ zählt etwas Eigenes.
        for index in found.indices.dropLast().reversed() where found[index].isRangeStart && found[index].unit == nil {
            let unit = found[index + 1].unit, isCount = unit == .days || unit == .weeks || unit == .months
            if !found[index].isShare || !isCount { found[index].unit = unit }
        }
        return found
    }

    /// Ziffern und Zahlwörter gehen denselben Weg. Liefert, wo es im Text weitergeht.
    private static func add(_ value: Double, _ digits: Int, _ text: [Character], _ start: Int, _ end: Int, to found: inout [Token]) -> Int {
        var token = Token(value: value, digits: digits, unit: nil), next = end
        if let (unit, after) = Self.unit(text, end) { token.unit = unit; next = after } else if continues(text, start, end) { token.isRangeStart = true; token.isShare = Self.word(text, min(end + 1, text.count)) == "von" } else if end + 1 < text.count, text[end] == " ", listed.contains(word(text, end + 1)) { return end } else if value <= mostSpan, let (unit, after) = span(text, end) { token.unit = unit; next = after }
        // „8 Std. 5 Min.“ ist eine Angabe.
        if token.unit == .minutes, let last = found.last, last.unit == .hours, last.digits == 0, isJoined(text, before: start), value < 60 {
            found[found.count - 1] = Token(value: last.value * 60 + value, digits: digits, unit: .minutes)
        } else { found.append(token) }
        return next
    }

    /// „Ein Punkt fällt auf“: das Wort, nicht der Wert. „Um einen Punkt“ und „ein Punkt mehr“ bleiben Werte.
    private static func isFigure(_ text: [Character], _ end: Int, _ before: String) -> Bool {
        guard end + 1 < text.count, text[end] == " " else { return false }
        let noun = word(text, end + 1), next = end + 1 + noun.count
        guard noun == "punkt", !comparing.contains(before) else { return false }
        return next + 1 >= text.count || text[next] != " " || !compared.contains(word(text, next + 1))
    }

    /// Buchstaben und direkt anschließende Ziffern, klein geschrieben.
    private static func word(_ text: [Character], _ start: Int) -> String { String(text[start...].prefix { $0.isLetter || $0.isNumber && $0 != "₂" }).lowercased() }

    private static func unit(_ text: [Character], _ start: Int) -> (Unit, Int)? {
        var at = start
        if at < text.count, text[at] == " " || text[at] == "-" { at += 1 }
        let word = String(text[min(at, text.count)...].prefix { $0.isLetter || "%°/".contains($0) }), end = at + word.count
        guard let unit = units[word.lowercased()] else { return nil }
        return (unit, end < text.count && text[end] == "." && ["std", "min"].contains(word.lowercased()) ? end + 1 : end)
    }
    /// „57 bis 77 %“, „zwischen 57 und 77 %“ und „1.847 von 2.790 kcal“.
    private static func continues(_ text: [Character], _ start: Int, _ end: Int) -> Bool {
        let isBetween = String(text[..<start]).lowercased().hasSuffix("zwischen ")
        let marks: [String] = isBetween ? [" und "] : [" bis ", " von ", " – ", "–", "-"]
        return marks.contains { mark in
            let next = end + mark.count
            guard next < text.count, String(text[end..<next]) == mark else { return false }
            return text[next].isNumber || words[word(text, next)] != nil
        }
    }
    /// Steht vor dieser Stelle nur ein Leerzeichen oder „und“, gehört die Zahl zur Angabe davor.
    private static func isJoined(_ text: [Character], before at: Int) -> Bool {
        let before = String(text[..<at]).lowercased()
        return ["std. ", "std ", "h ", "stunden ", "stunde ", "stunden und ", "stunde und "].contains(where: before.hasSuffix)
    }

    /// „17.06.“, „17.06.2026“ und „17. Juni“.
    private static func date(_ text: [Character], _ raw: String, _ end: Int) -> (day: Int, month: Int, next: Int)? {
        let parts = raw.split(separator: ".").compactMap { Int($0) }, hasDot = end < text.count && text[end] == "."
        guard !raw.contains(",") else { return nil }
        if parts.count == 3, parts[2] > 999, (1...12).contains(parts[1]) { return (parts[0], parts[1], end) }
        if parts.count == 2, hasDot, (1...31).contains(parts[0]), (1...12).contains(parts[1]) { return (parts[0], parts[1], end + 1) }
        guard parts.count == 1, !raw.contains("."), hasDot, end + 2 < text.count, text[end + 1] == " " else { return nil }
        let name = word(text, end + 2)
        return months.firstIndex(of: name).map { (parts[0], $0 + 1, end + 2 + name.count) }
    }

    /// Deutsche Schreibweise. Ein einzelner Punkt vor drei Ziffern trennt Tausender, sonst ist er ein Komma.
    private static func number(_ raw: String) -> (Double, Int)? {
        let halves = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard halves.count <= 2 else { return nil }
        let groups = halves[0].split(separator: ".", omittingEmptySubsequences: false)
        let isGrouped = groups.count > 1 && groups.dropFirst().allSatisfy { $0.count == 3 } && (1...3).contains(groups[0].count)
        if halves.count == 2 {
            guard groups.count == 1 || isGrouped else { return nil }
            return Double(groups.joined() + "." + halves[1]).map { ($0, halves[1].count) }
        }
        if groups.count == 1 || isGrouped { return Double(groups.joined()).map { ($0, 0) } }
        guard groups.count == 2 else { return nil }
        return Double(raw).map { ($0, groups[1].count) }
    }

    // MARK: Vergleichen

    private func isKnown(_ token: Token) -> Bool {
        func matches(_ unit: Unit?, _ scale: Double = 1, tolerance: Double = .infinity) -> Bool {
            facts.contains { fact in
                // Ohne Einheit im Text darf kein Wert mit Einheit gemeint sein, sonst wären „3 kurze Pausen“ durch drei Minuten gedeckt.
                guard unit == nil ? fact.unit == nil || fact.isPoints : fact.unit == unit else { return false }
                let value = fact.value / scale
                return abs(Format.rounded(value, token.digits) - token.value) < 1e-6 && abs(value - token.value) <= tolerance
            }
        }
        switch token.unit {
        case .days: return token.value == 7 || token.value == 14
        case .weeks: return token.digits == 0 && token.value >= 1 && Int(token.value) <= weekCount
        case .months: return false
        case .clock: return token.digits == 0 && times.contains(String(format: "%02d:00", Int(token.value)))
        // Ganze Stunden und Liter sind grob, deshalb nur nah am Wert.
        case .hours: return matches(.minutes, 60, tolerance: 0.17)
        case .liters: return matches(.milliliters, 1000, tolerance: 0.06)
        case .steps: return matches(.steps) || token.value >= 1000 && token.value.truncatingRemainder(dividingBy: 100) == 0 && facts.contains { $0.unit == .steps && abs($0.value - token.value) <= 50 }
        default: return matches(token.unit)
        }
    }
}
