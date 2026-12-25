import Foundation
import LichtstandKit

/// Sucht im Netz. Der einzige Weg dorthin, und er kennt nur die Frage. Zurück kommt etwas zum Anzeigen, nie etwas für ein Gespräch.
public enum ResearchServer {
    static let longestAnswer = 262_144

    /// `findings` ist `nil`, wenn nichts mit einer Quelle dabei war, die sich zeigen lässt. `needsHelp`: Claude verwies auf die 112 oder die TelefonSeelsorge.
    public static func search(_ question: ResearchQuestion, on server: any ChatServer) async throws -> (findings: WebFindings?, needsHelp: Bool, quota: Quota?) {
        var events = EventReader(), last: JSONValue?, size = 0
        for try await chunk in try await server.open(.research(question)) {
            try Task.checkCancellation()
            size += chunk.count
            guard size <= longestAnswer else { throw ServerProblem(.unusable) }
            for event in events.take(chunk) where event.name == "lichtstand" && last == nil { last = try? JSONValue(data: Data(event.data.utf8)) }
        }
        try Task.checkCancellation()
        // Ohne das Schlussereignis ist die Verbindung abgerissen.
        guard let last else { throw ServerProblem(.interrupted) }
        guard last["type"]?.text == "done" else { throw ServerProblem(last) }
        guard let answer = last["answer"], let paragraphs = answer["paragraphs"]?.items, let sources = answer["sources"]?.items else { throw ServerProblem(.unusable) }
        let shown = sources.compactMap { source in
            source["url"]?.text.flatMap { WebAddress($0) }.map { WebSource(title: source["title"]?.text, address: $0) }
        }
        return (WebFindings(paragraphs: paragraphs.compactMap(\.text), sources: shown, hidden: sources.count - shown.count, isCut: answer["is_cut"]?.flag ?? false), answer["needs_help"]?.flag ?? false, Quota(last["quota"]))
    }
}

public extension ResearchCard {
    /// Der Fehler, wie er auf der Karte steht.
    var problem: ServerProblem? {
        guard case .failed(let code, let until) = state else { return nil }
        return ServerProblem(ServerProblem.Code(rawValue: code) ?? .unavailable, resetsAt: until)
    }
}
public extension ResearchCard.State {
    init(_ problem: ServerProblem) { self = .failed(problem.code.rawValue, until: problem.resetsAt) }
}

public extension ServerProblem {
    /// Eigene Sätze, wo die für das Gespräch nicht zur Suche passen.
    func researchText(calendar: Calendar = .current) -> String {
        switch code {
        case .refused: "Zu dieser Frage sucht Claude nicht. Stell sie anders."
        case .invalidRequest, .empty, .cut, .schemaFailed, .unusable, .modelNotAllowed: "Die Suche hat nichts Brauchbares geliefert. Versuche es noch einmal oder frag anders."
        case .timeout: "Die Suche hat zu lange gedauert."
        case .interrupted: "Die Verbindung ist mitten in der Suche abgebrochen."
        default: text(calendar: calendar)
        }
    }
}
