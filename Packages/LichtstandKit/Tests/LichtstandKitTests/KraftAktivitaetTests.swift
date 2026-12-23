import Foundation
import Testing
@testable import LichtstandKit

@Suite struct KraftAktivitaetTests {
    private func block(_ done: [Bool], group: Int? = nil) -> ExerciseBlock {
        ExerciseBlock(exerciseID: "x", sets: done.map { StrengthSet(reps: 8, done: $0) }, supersetGroup: group)
    }
    private func next(_ blocks: [ExerciseBlock], after last: (Int, Int)? = nil) -> [Int]? {
        let id = last.map { blocks[$0.0].sets[$0.1].id }
        return StrengthSession(title: "Test", blocks: blocks).nextSet(after: id).map { [$0.block, $0.set] }
    }

    @Test func ohneLetztenSatzDerErsteOffene() {
        #expect(next([block([true, true]), block([true, false])]) == [1, 1])
        #expect(next([]) == nil)
        #expect(next([block([true])], after: (0, 0)) == nil)
    }

    @Test func bleibtBeiDerUebungUndGehtDannWeiter() {
        // Die zweite Übung wurde vorgezogen: Es geht dort weiter, nicht bei der ersten.
        #expect(next([block([false, false]), block([true, false])], after: (1, 0)) == [1, 1])
        #expect(next([block([false]), block([true]), block([false])], after: (1, 0)) == [2, 0])
        #expect(next([block([false]), block([true])], after: (1, 0)) == [0, 0])
        // Ausgelassener Satz kommt nach den späteren.
        #expect(next([block([false, true, false])], after: (0, 1)) == [0, 2])
        #expect(next([block([false, true])], after: (0, 1)) == [0, 0])
        // Wieder geöffneter Satz ist selbst dran.
        #expect(next([block([true, false, false])], after: (0, 1)) == [0, 1])
    }

    @Test func supersatzWechseltRundeFuerRunde() {
        #expect(next([block([true, false], group: 1), block([false, false], group: 1)], after: (0, 0)) == [1, 0])
        #expect(next([block([true, false], group: 1), block([true, false], group: 1)], after: (1, 0)) == [0, 1])
        #expect(next([block([true], group: 1), block([true], group: 1), block([false])], after: (1, 0)) == [2, 0])
    }

    @Test func pauseBrauchtEinEndeNachDemBeginn() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(KraftStand(restStart: now, restEnd: now.addingTimeInterval(90)).rest == now...now.addingTimeInterval(90))
        #expect(KraftStand(restStart: now, restEnd: now).rest == nil)
        #expect(KraftStand(restStart: now).rest == nil)
    }
}
