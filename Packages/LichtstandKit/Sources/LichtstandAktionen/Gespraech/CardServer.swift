import Foundation
import LichtstandKit

/// Holt die Karten über den Server.
public enum CardServer {
    /// Nur, was `CardCheck` bestanden hat. Eine leere Liste ist eine gültige Antwort, eine halbe nicht.
    public static func make(_ brief: CardBrief, on server: any ChatServer) async throws -> (cards: [AssistantCard], quota: Quota?) {
        var reader = AnswerReader()
        for try await chunk in try await server.open(.cards(brief)) { try Task.checkCancellation(); _ = reader.take(chunk) }
        try Task.checkCancellation()
        let answer = try reader.finish()
        switch answer.stop {
        case .refused: throw ServerProblem(.refused)
        case .finished:
            guard let cards = brief.cards(in: Data(answer.text.utf8)) else { throw ServerProblem(.unusable) }
            return (cards, answer.quota)
        case .cut, .schemaFailed, .tools: throw ServerProblem(.unusable)
        }
    }
}

extension AssistantCard: Identifiable {
    public var id: String { "\(page.rawValue)-\(title)" }
}

/// Die Karten eines Tages und wie oft dafür schon gefragt wurde: höchstens einmal von selbst und einmal nach dem Herunterziehen.
public struct CardStock: Codable, Sendable, Equatable {
    public enum Turn: String, Codable, Sendable { case automatic, pull }
    public private(set) var day: DayKey
    public private(set) var cards: [AssistantCard] = []
    /// Wann die gezeigten Karten entstanden sind.
    public private(set) var made: Date?
    private var used: Set<Turn> = []

    public init(day: DayKey) { self.day = day }

    /// Karten von gestern sagen nichts über heute.
    public mutating func move(to day: DayKey) { if day != self.day { self = CardStock(day: day) } }

    /// Womit jetzt gefragt werden darf. Von selbst erst, wenn die Nacht ausgewertet ist. Wer davor zieht, behält das eine Mal von selbst.
    public func next(isPulled: Bool, hasSleep: Bool) -> Turn? {
        if hasSleep, !used.contains(.automatic) { return .automatic }
        return isPulled && !used.contains(.pull) ? .pull : nil
    }
    /// Vor dem Senden: Endet die App mittendrin, zählt es trotzdem.
    public mutating func begin(_ turn: Turn) { used.insert(turn) }
    /// Die Karten verschwinden, die Zählung bleibt.
    public mutating func removeCards() { cards = []; made = nil }
    /// Eine leere Antwort lässt stehen, was da ist.
    public mutating func take(_ new: [AssistantCard], at date: Date) { if !new.isEmpty { cards = new; made = date } }
    /// Ging die Anfrage gar nicht hinaus, bleibt der Versuch übrig. Alles andere zählt, auch ein Fehler: Sonst fragte die App immer wieder.
    public mutating func fail(_ turn: Turn, _ problem: ServerProblem?) {
        if let problem, [.offline, .notLoaded, .noConsent, .unauthorized].contains(problem.code) { used.remove(turn) }
    }
}

/// Ein Hinweis auf Übersicht oder Fitness: fester Text der App oder Karte vom Assistenten.
public enum HintItem: Identifiable, Sendable {
    case fixed(Briefing), card(AssistantCard, made: Date)
    public var id: String { switch self { case .fixed(let briefing): briefing.id; case .card(let card, _): "assistent-\(card.id)" } }
    public var topic: Briefing.Topic { switch self { case .fixed(let briefing): briefing.topic; case .card(let card, _): card.topic } }

    /// Warnungen der App, Bitten um einen Eintrag und auffällige Vitalwerte stehen immer zuerst und werden nie ersetzt. Danach die Karten, dann, was sie nicht behandeln.
    public static func stack(_ fixed: [Briefing], _ cards: [AssistantCard], made: Date?) -> [HintItem] {
        guard let made, !cards.isEmpty else { return fixed.map(HintItem.fixed) }
        let covered = Set(cards.map(\.topic)), first = fixed.filter { $0.isWarning || $0.topic == .vitals }, rest = fixed.filter { !$0.isWarning && $0.topic != .vitals && !covered.contains($0.topic) }
        return first.map(HintItem.fixed) + cards.map { .card($0, made: made) } + rest.map(HintItem.fixed)
    }
}
