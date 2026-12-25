import Testing
@testable import LichtstandKit

struct WochenmittelTests {
    private let first = DayKey(year: 2026, month: 3, day: 9)
    private func line(_ offsets: [Int], to last: Int) -> [WeeklyMean.Point] {
        WeeklyMean.line(Dictionary(uniqueKeysWithValues: offsets.map { (first.adding($0), Double($0)) }), from: first, to: first.adding(last))
    }

    /// Ein einzelner fehlender Tag stört nicht, eine Woche ohne Werte trennt.
    @Test func reisstBeiZuWenigenWertenAb() {
        #expect(line(Array(-6...20), to: 20).count == 21)
        let bridged = line(Array(-6...20).filter { $0 != 8 }, to: 20)
        #expect(bridged.count == 21 && Set(bridged.map(\.part)) == [0])
        let torn = line(Array(-6...5) + Array(14...20), to: 20)
        // Am 8. Tag liegen noch 4 Werte im Fenster, am 17. wieder.
        #expect(torn.map(\.day) == (Array(0...8) + Array(17...20)).map { first.adding($0) })
        #expect(torn.filter { $0.part == 1 }.count == 4 && torn.first?.value == -3)
    }

    @Test func mindestensVierVonSieben() {
        #expect(line([0, 1, 2], to: 6).isEmpty)
        #expect(line([0, 1, 2, 3], to: 6).map(\.value) == [1.5, 1.5, 1.5, 1.5])
        #expect(line(Array(stride(from: 0, to: 60, by: 5)), to: 59).isEmpty, "Alle fünf Tage ein Wert trägt keine Linie")
        #expect(WeeklyMean.line([:], from: first, to: first.adding(-1)).isEmpty)
    }
}
