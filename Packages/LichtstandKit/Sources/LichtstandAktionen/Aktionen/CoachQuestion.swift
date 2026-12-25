import Foundation
import LichtstandKit

/// Text einer Frage, der an ein Sprachmodell gehen darf. Entsteht nur in `CoachQuestion`, die Anbieter nehmen nichts anderes.
public struct OutgoingText: Sendable, Equatable {
    public let text: String
    /// Enthält Text, den die Person nicht selbst geschrieben hat. Was der Assistent sich daraus merken will, legt die App immer erst vor.
    public let isForeign: Bool
    /// Gemerktes, das im mitgenommenen Ende eines früheren Gesprächs stehen kann.
    let memories: [Memory]
    fileprivate init(_ text: String, isForeign: Bool = false, memories: [Memory] = []) { self.text = text; self.isForeign = isForeign; self.memories = memories }
}

/// Das Ende der letzten Antwort von Claude, das ein neues Gespräch mitbekommt. Es steht nie im Text der Frage: Die Notfallprüfung
/// liest nur, was der Nutzer geschrieben hat.
public struct ChatCarry: Sendable, Equatable {
    public let text: String
    /// Stammt aus einem Gespräch mit fremdem Text. Der Schutz geht dann mit.
    let isForeign: Bool, memories: [Memory]
    /// Stammt aus einem vertraulichen Gespräch und darf nur in ein vertrauliches.
    let isConfidential: Bool
    init?(_ reply: ChatReply?, from chat: ChatRecord? = nil, plan: ConversationStage.Plan) {
        isConfidential = plan.lifetime != nil
        isForeign = chat?.asksFirst ?? false; memories = chat?.memories ?? []
        guard let reply, reply.state == .done, !reply.text.isEmpty else { return nil }
        let plain = reply.text.replacingOccurrences(of: "**", with: "")
        text = plain.count > 300 ? plain.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines) + " …" : plain
    }
    /// Ob ein Gespräch mit diesen Einstellungen es mitnehmen darf. Ein normales bliebe dauerhaft. `shared`: das Gemerkte, das gerade
    /// hinausdarf. Kann eine andere Zeile darin stehen, oder kennt das Gespräch kein Gemerktes, bleibt es weg.
    public func isAllowed(in plan: ConversationStage.Plan, sharing shared: [Memory]) -> Bool {
        (!isConfidential || plan.lifetime != nil) && !memories.isOutdated(by: plan.usesMemory ? shared : [])
    }
}
extension OutgoingText {
    /// `plan`: die Einstellungen des Gesprächs, in dem die Frage gestellt wird.
    public func following(_ carry: ChatCarry?, in plan: ConversationStage.Plan, sharing shared: [Memory]) -> OutgoingText {
        guard let carry, carry.isAllowed(in: plan, sharing: shared) else { return self }
        return OutgoingText("Zuletzt hast du geschrieben: „\(carry.text)“\n\(text)", isForeign: isForeign || carry.isForeign, memories: carry.memories)
    }
}

/// Eine Frage an den Assistenten. Sie weiß, ob sie das iPhone verlassen darf.
public struct CoachQuestion: Sendable, Equatable {
    public let text: String
    /// `nil`: Der Text stammt aus nicht freigegebenen Einträgen. Dann antwortet der feste Coach, und kein Sprachmodell sieht die Frage, auch später im Verlauf nicht.
    public let outgoing: OutgoingText?

    /// Vom Nutzer selbst geschrieben. Bereitet die App den Text vor, ist es nie dieser Weg.
    public init(typed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Aus einem gespeicherten Gespräch. Was damals auf dem iPhone blieb, bleibt es auch jetzt.
    public init(stored text: String, staysHere: Bool, isForeign: Bool) {
        self.text = text; outgoing = staysHere ? nil : isForeign ? Self.sent(foreign: text) : OutgoingText(text)
    }

    /// Was im Eingabefeld steht, nachdem die App `old` dorthin zurückgelegt hat. Unverändert bleibt es dieselbe Frage. Überarbeitet bleibt
    /// fremder Text fremd, und was das iPhone nicht verlassen darf, bleibt hier.
    public init(typed text: String, over old: CoachQuestion?) {
        guard let old else { self.init(typed: text); return }
        if old.text == text { self = old } else { self.init(stored: text, staysHere: old.outgoing == nil, isForeign: old.isForeign) }
    }

    /// Von einer anderen KI geschrieben, nur für `MemoryImport`.
    init(foreign text: String) { self.text = text; outgoing = Self.sent(foreign: text) }
    /// Im Gespräch steht nur die Überschrift und der Text. Den Auftrag dazu schreibt die App erst beim Senden davor.
    private static func sent(foreign text: String) -> OutgoingText {
        OutgoingText(text.hasPrefix(MemoryImport.heading) ? MemoryImport.request + text.dropFirst(MemoryImport.heading.count) : text, isForeign: true)
    }
    public var isForeign: Bool { outgoing?.isForeign ?? false }

    /// Feste Frage der App, ohne Namen und Werte aus eigenen Einträgen.
    public init(fixed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Rückfrage zu einem Hinweis, mit seinem ganzen Text, damit die Antwort genau zu ihm passt. `tags`: der Stand der Freigaben von jetzt.
    public init(about briefing: Briefing, dated day: String? = nil, tags: [JournalTag]) {
        text = "Was bedeutet der Hinweis „\(briefing.title)“\(day.map { " vom \($0)" } ?? "") für mich? \(briefing.text)"
        outgoing = Self.isShareable(briefing, tags) ? OutgoingText(text) : nil
    }

    /// Derselbe Filter wie für `CoachValues`. Ein Journal-Hinweis ohne bekannte Herkunft bleibt hier.
    private static func isShareable(_ briefing: Briefing, _ tags: [JournalTag]) -> Bool {
        // Ein Hinweis zum Training kann den Namen einer Einheit oder eines Plans tragen.
        guard !PrivateWords.hide(text: "\(briefing.title) \(briefing.text)") else { return false }
        guard let insight = briefing.insight else { return briefing.topic != .journal }
        return !ShareableJournal(tags: tags, entries: [], insights: [insight]).readable(in: .assistant).insights.isEmpty
    }
}

/// Was „Nochmal versuchen“ und „Antwort ohne Claude“ fragen. Für beide gilt dasselbe: Steht die Frage wieder im Eingabefeld, zählt, was
/// dort jetzt steht. Ein leeres Feld füllt sich nur wieder, gefragt wird nur, was zu lesen ist.
public enum QuestionAgain: Sendable, Equatable {
    /// Sie steht im Gespräch, dort geht es weiter.
    case inConversation
    case refill(CoachQuestion), ask(CoachQuestion)

    /// `returned`: die zurückgekommene Frage. `origin`: was die App ins Feld gelegt hat, `nil` sobald es leer war.
    public init(returned: CoachQuestion?, field: String, over origin: CoachQuestion?) {
        guard let returned else { self = .inConversation; return }
        self = field.isEmpty ? .refill(returned) : .ask(CoachQuestion(typed: field, over: origin))
    }
}

/// Eine frühere Frage samt Antwort, wie sie ein Sprachmodell bekommt.
public struct CoachRound: Sendable {
    public let question: OutgoingText, answer: String
    /// `nil`, wenn die Frage das iPhone nicht verlassen darf.
    public init?(_ question: CoachQuestion, answer: String) {
        guard let outgoing = question.outgoing else { return nil }
        self.question = outgoing; self.answer = answer
    }
}
