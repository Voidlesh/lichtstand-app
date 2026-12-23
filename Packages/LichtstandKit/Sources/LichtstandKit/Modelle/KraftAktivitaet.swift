import Foundation

/// Was die Live-Aktivität über ein laufendes Krafttraining zeigt.
public struct KraftStand: Codable, Sendable, Hashable {
    /// Aktuelle Übung; `nil`, wenn es keine gibt oder alles erledigt ist.
    public var exercise: String?
    /// Nummer des nächsten Satzes und Zahl der Sätze dieser Übung.
    public var set: Int, sets: Int
    public var doneSets: Int, totalSets: Int
    /// Laufende Pause.
    public var restStart: Date?, restEnd: Date?

    public init(exercise: String? = nil, set: Int = 0, sets: Int = 0, doneSets: Int = 0, totalSets: Int = 0, restStart: Date? = nil, restEnd: Date? = nil) {
        self.exercise = exercise; self.set = set; self.sets = sets; self.doneSets = doneSets; self.totalSets = totalSets
        self.restStart = restStart; self.restEnd = restEnd
    }

    public var rest: ClosedRange<Date>? {
        guard let restStart, let restEnd, restStart < restEnd else { return nil }
        return restStart...restEnd
    }
}

public extension StrengthSession {
    /// Der Satz, der als Nächstes dran ist, ausgehend vom zuletzt abgehakten. Supersätze wechseln Runde für Runde zwischen ihren Übungen.
    func nextSet(after last: UUID? = nil) -> (block: Int, set: Int)? {
        func open(_ b: Int) -> (block: Int, set: Int)? { blocks[b].sets.firstIndex { !$0.done }.map { (b, $0) } }
        let anyOpen = blocks.indices.lazy.compactMap(open).first
        guard let last, let b = blocks.firstIndex(where: { $0.sets.contains { $0.id == last } }),
              let s = blocks[b].sets.firstIndex(where: { $0.id == last }) else { return anyOpen }
        if !blocks[b].sets[s].done { return (b, s) }      // wieder geöffnet
        if let group = blocks[b].supersetGroup {
            let members = blocks.indices.filter { blocks[$0].supersetGroup == group }
            let others = members.filter { $0 > b } + members.filter { $0 < b }
            if let next = others.first(where: { blocks[$0].sets.indices.contains(s) && !blocks[$0].sets[s].done }) { return (next, s) }
            // Runde fertig: die nächste beginnt bei der Übung mit dem frühesten offenen Satz.
            if let next = members.compactMap(open).min(by: { ($0.set, $0.block) < ($1.set, $1.block) }) { return next }
        }
        if let later = blocks[b].sets.indices.first(where: { $0 > s && !blocks[b].sets[$0].done }) { return (b, later) }
        return open(b) ?? blocks.indices.filter { $0 > b }.lazy.compactMap(open).first ?? anyOpen
    }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Live-Aktivität eines Krafttrainings. App und Widget-Erweiterung benutzen denselben Typ.
public struct KraftAktivitaetAttribute: ActivityAttributes {
    public typealias ContentState = KraftStand
    public var sessionID: UUID, title: String, start: Date
    public init(sessionID: UUID, title: String, start: Date) { self.sessionID = sessionID; self.title = title; self.start = start }
}
#endif
