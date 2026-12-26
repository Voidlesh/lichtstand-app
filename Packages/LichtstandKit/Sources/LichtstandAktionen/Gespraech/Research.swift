import Foundation
import LichtstandKit

/// Vertrag der Recherche im Netz. Eine eigene Anfrage, getrennt vom Gespräch: Hinaus geht nur die Frage, zurück kommen Absätze und Quellen
/// in einem einzigen Ereignis am Ende. Was davor abreißt, ist kein Ergebnis.
enum ResearchForm {
    private typealias Field = ActionSchema.Field
    static let longestQuestion = 200, mostSources = 5, longestTitle = 200, longestAddress = 2048
    static let mostParagraphs = 20, longestParagraph = 1500

    static let question = ActionSchema.text(max: longestQuestion)
    static let request: ActionSchema = .object([Field("kind", .choice(["research"])), Field("contract", .integer(min: 1, max: nil)), Field("question", question)])

    /// Steht im Schlussereignis unter `answer`, wenn dessen `type` `done` ist.
    static let answer: ActionSchema = .object([
        Field("paragraphs", .list(.text(max: longestParagraph), min: 0, max: mostParagraphs),
              note: "Textblöcke von Claude hinter dem letzten web_search_tool_result, aneinandergehängt und an Zeilenumbrüchen geteilt, ohne leere. Leer, wenn sources leer ist"),
        Field("sources", .list(.object([
            Field("title", .text(max: longestTitle), isRequired: false, note: "fehlt, wenn die Seite keinen hat"),
            Field("url", .text(max: longestAddress), note: "nur https"),
        ]), min: 0, max: mostSources),
              note: "citations dieser Textblöcke vom Typ web_search_result_location, je Adresse einmal, in der Reihenfolge im Text. Treffer, die der Text nicht zitiert, gehören nicht dazu"),
        Field("is_cut", .boolean, note: "true bei stop_reason max_tokens oder wenn etwas über den Grenzen hier wegfiel"),
        Field("needs_help", .boolean, isRequired: false,
              note: "true, wenn in irgendeinem Textblock von Claude, auch vor der letzten Suche, die 112 oder die TelefonSeelsorge steht, auch wenn sources leer ist. Sonst weglassen, nie false"),
    ])
    static var json: JSONValue { ["request": request.json, "answer": answer.json] }
}

/// Die Frage, wie sie im Feld steht. Ein Zeilenumbruch oder unsichtbares Zeichen wird zum Leerzeichen, alles Sichtbare bleibt.
public struct ResearchQuestion: Sendable, Equatable {
    public static let longest = ResearchForm.longestQuestion
    public let text: String

    /// Warum eine Frage nicht hinausgeht. Dieselben Sperren wie im Gespräch, nur hält der Notrufblock hier nichts auf, er steht darüber.
    /// `.report` hebt der Nutzer mit „Trotzdem suchen“ auf, die anderen nur, indem er die Frage ändert.
    public enum Hold: Sendable { case period, reading, report }
    public static func hold(_ typed: String, calendarOn: Bool) -> Hold? {
        if calendarOn, QuestionTopic.mentionsPeriodTopic(typed) { return .period }
        if !QuestionTopic.readings(in: typed).isEmpty { return .reading }
        return QuestionTopic.mentionsBloodReport(typed) ? .report : nil
    }

    /// Der einzige Weg aus der App hinaus. `isCleared`: Der Nutzer hat bei einem Laborwort „Trotzdem suchen“ angetippt.
    public init?(_ typed: String, isCleared: Bool, calendarOn: Bool) {
        switch Self.hold(typed, calendarOn: calendarOn) {
        case nil: break
        case .report where isCleared: break
        case .period, .reading, .report: return nil
        }
        self.init(typed)
    }

    /// `nil`, wenn nichts dasteht oder es zu lang ist. Gekürzt wird nie: Es ginge sonst etwas anderes hinaus, als dasteht.
    init?(_ typed: String) {
        text = Self.tidied(typed)
        guard (try? ResearchForm.question.check(.string(text))) != nil else { return nil }
    }

    /// So viele Zeichen sind zu viel, gezählt wie in der Prüfung: Ein Emoji kann mehrere sein.
    public static func excess(_ typed: String) -> Int { max(0, tidied(typed).unicodeScalars.count - longest) }
    private static func tidied(_ typed: String) -> String { HiddenText.blanked(typed).trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Ob sich gerade suchen lässt, und was dazu über und unter dem Feld steht. Nur einer der Fälle gilt, deshalb widersprechen sich nie zwei Sätze.
public enum ResearchProspect: Sendable, Equatable {
    case demo
    /// Das Gespräch geht nicht weiter, etwa nach dem Zurückziehen der Zustimmung.
    case ended
    /// Die Frage selbst bleibt hier, bis jemand sie ändert.
    case period, reading
    case personal, open

    public init(isDemo: Bool, canContinue: Bool, hold: ResearchQuestion.Hold?, soundsPersonal: Bool) {
        if isDemo { self = .demo; return }
        guard canContinue else { self = .ended; return }
        switch hold {
        case .period: self = .period
        case .reading: self = .reading
        case .report: self = .personal
        case nil: self = soundsPersonal ? .personal : .open
        }
    }

    /// Die Frage darf hinaus.
    public var isPossible: Bool { self == .open || self == .personal }
    /// Es liegt höchstens an der Frage. Nur dann hilft es, sie zu ändern.
    public var canContinue: Bool { self != .demo && self != .ended }
    /// Über dem Feld.
    public var warning: String? {
        switch self {
        case .period: "Fragen zum Zyklus gehen an keine KI. Ändere die Frage, dann kannst du suchen."
        case .reading: "Werte zu Blutzucker und Blutdruck gehen an keine KI. Nimm sie aus der Frage, dann kannst du suchen."
        case .personal: "Das klingt nach einer persönlichen Angabe. Nimm sie heraus, wenn sie hierbleiben soll."
        case .demo, .ended, .open: nil
        }
    }
    /// Unter dem Feld, vor dem Knopf.
    public var text: String? {
        switch self {
        case .demo: "Mit Beispieldaten geht nichts ins Netz."
        case .ended: "Dieses Gespräch geht nicht weiter, deshalb lässt sich hier nicht mehr suchen."
        case .period, .reading: nil
        case .personal: "Die Frage geht genau so an die Suche, wie sie hier steht."
        case .open: "Nur diese Frage geht an die Suche, ohne deine Werte. Lies sie vorher durch."
        }
    }
}
