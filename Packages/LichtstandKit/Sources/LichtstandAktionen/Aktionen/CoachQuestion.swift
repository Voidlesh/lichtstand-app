import Foundation
import LichtstandKit

/// Text einer Frage, der an ein Sprachmodell gehen darf. Entsteht nur in `CoachQuestion`, die Anbieter nehmen nichts anderes.
public struct OutgoingText: Sendable, Equatable {
    public let text: String
    fileprivate init(_ text: String) { self.text = text }
}

/// Das Ende der letzten Antwort von Claude, das ein neues Gespräch mitbekommt. Es steht nie im Text der Frage: Die Notfallprüfung
/// liest nur, was der Nutzer geschrieben hat.
public struct ChatCarry: Sendable, Equatable {
    public let text: String
    init?(_ reply: ChatReply?) {
        guard let reply, reply.state == .done, !reply.text.isEmpty else { return nil }
        let plain = reply.text.replacingOccurrences(of: "**", with: "")
        text = plain.count > 300 ? plain.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines) + " …" : plain
    }
}
extension OutgoingText {
    public func following(_ carry: ChatCarry?) -> OutgoingText { carry.map { OutgoingText("Zuletzt hast du geschrieben: „\($0.text)“\n\(text)") } ?? self }
}

/// Eine Frage an den Assistenten. Sie weiß, ob sie das iPhone verlassen darf.
public struct CoachQuestion: Sendable, Equatable {
    public let text: String
    /// `nil`: Der Text stammt aus nicht freigegebenen Einträgen. Dann antwortet der feste Coach, und kein Sprachmodell sieht die Frage, auch später im Verlauf nicht.
    public let outgoing: OutgoingText?

    /// Vom Nutzer selbst geschrieben. Bereitet die App den Text vor, ist es nie dieser Weg.
    public init(typed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Aus einem gespeicherten Gespräch. Was damals auf dem iPhone blieb, bleibt es auch jetzt.
    public init(stored text: String, staysHere: Bool) { self.text = text; outgoing = staysHere ? nil : OutgoingText(text) }

    /// Feste Frage der App, ohne Namen und Werte aus eigenen Einträgen.
    public init(fixed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Rückfrage zu einem Hinweis, mit seinem ganzen Text, damit die Antwort genau zu ihm passt. `tags`: der Stand der Freigaben von jetzt.
    public init(about briefing: Briefing, dated day: String? = nil, tags: [JournalTag]) {
        text = "Was bedeutet der Hinweis „\(briefing.title)“\(day.map { " vom \($0)" } ?? "") für mich? \(briefing.text)"
        outgoing = Self.isShareable(briefing, tags) ? OutgoingText(text) : nil
    }

    /// Derselbe Filter wie für `CoachValues`. Ein Journal-Hinweis ohne bekannte Herkunft bleibt hier.
    private static func isShareable(_ briefing: Briefing, _ tags: [JournalTag]) -> Bool {
        guard let insight = briefing.insight else { return briefing.topic != .journal }
        return !ShareableJournal(tags: tags, entries: [], insights: [insight]).readable(in: .assistant).insights.isEmpty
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
