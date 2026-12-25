import Foundation
import LichtstandKit

/// Ablauf eines Krafttrainings: welcher Satz ist dran, was kommt danach, wie lange ist Pause.
struct StrengthFlow: Codable, Equatable {
    struct Cursor: Codable, Hashable { var block: Int, set: Int }

    private(set) var session: StrengthSession
    /// `nil`, wenn alle Sätze erledigt sind.
    private(set) var cursor: Cursor?

    init(routine: Routine, start: Date) {
        let blocks: [ExerciseBlock] = routine.blocks.map { template in
            var block = template
            block.id = UUID()
            let sets = template.sets.isEmpty ? [StrengthSet()] : template.sets
            block.sets = sets.map { StrengthSet(kind: $0.kind, weightKg: $0.weightKg, reps: $0.reps, seconds: $0.seconds) }
            return block
        }
        // Der Name kann von einer verbundenen KI sein. Der Vermerk geht mit, denn bis das Training ankommt, kann es die Routine nicht mehr geben.
        session = StrengthSession(routineID: routine.id, title: routine.name, start: start, blocks: blocks).keepingOrigin(from: Set(routine.foreignTexts))
        cursor = order.first
    }

    /// Reihenfolge der Sätze. Blöcke eines Supersatzes wechseln sich ab.
    var order: [Cursor] {
        var result: [Cursor] = [], index = 0
        let blocks = session.blocks
        while index < blocks.count {
            var end = index + 1
            if let group = blocks[index].supersetGroup {
                while end < blocks.count, blocks[end].supersetGroup == group { end += 1 }
            }
            let rounds = blocks[index..<end].map(\.sets.count).max() ?? 0
            for round in 0..<rounds {
                for block in index..<end where round < blocks[block].sets.count { result.append(Cursor(block: block, set: round)) }
            }
            index = end
        }
        return result
    }

    var currentBlock: ExerciseBlock? { cursor.map { session.blocks[$0.block] } }
    var currentSet: StrengthSet? { cursor.map { session.blocks[$0.block].sets[$0.set] } }
    var doneCount: Int { session.blocks.flatMap(\.sets).filter(\.done).count }
    var totalCount: Int { session.blocks.reduce(0) { $0 + $1.sets.count } }

    /// Hakt den aktuellen Satz ab und rückt weiter. Ergebnis: Pause in Sekunden, `nil` ohne Pause.
    mutating func complete(weightKg: Double, reps: Int, seconds: Int?) -> Int? {
        guard let at = cursor else { return nil }
        let planned = session.blocks[at.block].sets[at.set]
        session.blocks[at.block].sets[at.set].weightKg = weightKg
        session.blocks[at.block].sets[at.set].reps = reps
        session.blocks[at.block].sets[at.set].seconds = seconds
        session.blocks[at.block].sets[at.set].done = true
        // Geändertes Gewicht gilt auch für die folgenden gleich geplanten Sätze.
        for i in session.blocks[at.block].sets.indices where i > at.set {
            let set = session.blocks[at.block].sets[i]
            if !set.done, set.kind == planned.kind, set.weightKg == planned.weightKg { session.blocks[at.block].sets[i].weightKg = weightKg }
        }
        cursor = nextOpen(after: at)
        guard let next = cursor, !planned.done else { return nil }
        let block = session.blocks[at.block]
        let sameRound = block.supersetGroup != nil && session.blocks[next.block].supersetGroup == block.supersetGroup
            && next.block > at.block && next.set == at.set
        return sameRound || block.restSeconds <= 0 ? nil : block.restSeconds
    }

    /// Springt zum ersten offenen Satz einer Übung, sonst zu ihrem letzten.
    mutating func select(block: Int) {
        guard session.blocks.indices.contains(block), !session.blocks[block].sets.isEmpty else { return }
        let sets = session.blocks[block].sets
        cursor = Cursor(block: block, set: sets.firstIndex { !$0.done } ?? sets.count - 1)
    }

    /// Hängt der Übung einen Satz mit den letzten Werten an und springt dorthin.
    mutating func addSet(block: Int) {
        guard session.blocks.indices.contains(block) else { return }
        let last = session.blocks[block].sets.last ?? StrengthSet()
        session.blocks[block].sets.append(StrengthSet(kind: .work, weightKg: last.weightKg, reps: last.reps, seconds: last.seconds))
        select(block: block)
    }

    /// Setzt das Ende der Sitzung.
    mutating func close(at end: Date) { session.end = end }

    private func nextOpen(after at: Cursor) -> Cursor? {
        let all = order
        let open = { (c: Cursor) -> Bool in !session.blocks[c.block].sets[c.set].done }
        let position = all.firstIndex(of: at) ?? -1
        return all.dropFirst(position + 1).first(where: open) ?? all.first(where: open)
    }
}
