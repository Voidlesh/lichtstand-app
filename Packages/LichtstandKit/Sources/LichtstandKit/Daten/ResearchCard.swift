import Foundation

/// Karte „Im Netz suchen“ in einer Antwort. Was in `question` steht, steht im Feld, und nur das geht beim Antippen von „Suchen“ hinaus.
public struct ResearchCard: Codable, Sendable, Equatable {
    public enum State: Codable, Sendable, Equatable {
        case open, searching
        /// Angefangen, aber ohne Ergebnis geblieben. Warum, weiß die App nicht: Sie wurde beendet, oder etwa die Zustimmung fiel weg.
        case cut
        case declined
        /// Kennung des Fehlers, bei einem aufgebrauchten Kontingent mit dem Ende der Sperre.
        case failed(String, until: Date?)
        /// Gesucht, aber ohne eine Quelle, die sich zeigen lässt.
        case nothing
        case found(WebFindings)
    }
    /// Was der Assistent vorgeschlagen hat.
    public let proposed: String
    public private(set) var question: String
    public private(set) var state = State.open
    /// Claude verwies bei der letzten Suche auf die 112 oder die TelefonSeelsorge. Fehlt in älteren Karten.
    private var help: Bool?
    public var needsHelp: Bool { help ?? false }

    public init(_ proposed: String) { self.proposed = proposed; question = proposed }

    /// Die Frage klingt klar nach einem Notfall. Dann ist der Notruf der auffällige Knopf, nicht „Suchen“.
    /// „Was hilft gegen Schmerzen bei der Periode?“ ist keiner: Dort stehen dieselben Nummern als kleine Knöpfe.
    public var emergency: Priority? {
        guard let first = QuestionTopic.priority(question, calendarOn: false), first.isEmergency else { return nil }
        return first.mainLines(for: question).isEmpty ? nil : first
    }
    /// Die Nummern, die dann groß dastehen.
    public var mainLines: [HelpLine] { emergency?.mainLines(for: question) ?? [] }
    /// Der Hinweis über der Karte, vor der Suche und danach. `nil`: Weder klingt die Frage danach, noch verwies Claude auf Hilfe.
    public var helpNote: String? {
        let own = QuestionTopic.needsHelpFirst(question) ? QuestionTopic.helpNote(for: question) : nil
        return needsHelp ? QuestionTopic.helpNote(afterRefusal: own) : own
    }
    /// Darunter steht nichts, was ablenkt.
    public var isUrgent: Bool { needsHelp || emergency != nil }

    public var isSearching: Bool { state == .searching }
    public var isEdited: Bool { question != proposed }
    /// Das Feld ist da. Während der Suche und danach steht fest, wonach gesucht wurde.
    public var isEditable: Bool { switch state { case .open, .cut, .failed, .nothing: true; case .searching, .declined, .found: false } }

    public mutating func type(_ text: String) { if isEditable { question = text } }
    /// Liefert `false`, wenn es gerade nichts zu suchen gibt, etwa beim zweiten Tipp auf „Suchen“.
    public mutating func begin(_ sent: String) -> Bool {
        guard isEditable else { return false }
        question = sent; state = .searching
        return true
    }
    public mutating func stop() { if isSearching { state = .open } }
    /// Nur, solange gesucht wird: Nach „Abbrechen“ kommt nichts mehr an. Eine gescheiterte Suche nimmt einen früheren Verweis auf Hilfe nicht weg.
    public mutating func end(_ new: State, needsHelp: Bool = false) {
        guard isSearching else { return }
        state = new
        switch new { case .found, .nothing: help = needsHelp ? true : nil; case .open, .searching, .cut, .declined, .failed: break }
    }
    public mutating func decline() { if isEditable { state = .declined } }
    public mutating func reopen() { if state == .declined { state = .open } }

    /// Wie sie nach dem Laden dasteht. Von selbst sucht niemand noch einmal.
    public var loaded: ResearchCard { var card = self; if isSearching { card.state = .cut }; return card }
}
