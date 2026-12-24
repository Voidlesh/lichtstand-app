import Foundation
import Testing
@testable import LichtstandKit

/// Das Band an einem Punkt gehört immer zum Befund dieses Punkts.
struct LaborBandTests {
    private func point(_ day: Int, _ low: Double?, _ high: Double?) -> LabPoint {
        LabPoint(id: UUID(), day: DayKey(year: 2026, month: 1, day: 1).adding(day), value: 1, low: low, high: high, bound: .exact, position: nil)
    }

    private func check(_ points: [LabPoint]) -> [LabBand] {
        let end = points.last!.date
        let period = end.addingTimeInterval(-400 * 86_400)...end.addingTimeInterval(86_400)
        let bands = LabHistory.bands(points, in: period)
        for point in points {
            let latest = points.last { $0.day == point.day }!
            let here = bands.filter { $0.from <= point.date && point.date <= $0.to }
            if latest.low == nil, latest.high == nil { #expect(here.isEmpty) }
            else {
                #expect(here.map(\.id) == [latest.id])
                #expect(here.first?.low == latest.low && here.first?.high == latest.high)
            }
            #expect(bands.allSatisfy { $0.from < $0.to })
        }
        return bands
    }

    @Test func einEintragFuelltDieBreite() {
        let bands = check([point(0, 1, 2)])
        #expect(bands.count == 1)
    }

    @Test func zweiEintraege() {
        let bands = check([point(0, 20, 300), point(180, 30, 400)])
        #expect(bands.count == 2 && bands[0].to == bands[1].from)
    }

    @Test func dreiMitWechsel() { #expect(check([point(0, 1, 2), point(100, 3, nil), point(200, nil, 9)]).count == 3) }

    @Test func eintragOhneBereichDazwischen() {
        let bands = check([point(0, 1, 2), point(100, nil, nil), point(200, 3, 4)])
        #expect(bands.count == 2 && bands[0].to < bands[1].from)
    }

    @Test func zweiAmSelbenTag() {
        #expect(check([point(0, 1, 2), point(100, 3, 4), point(100, 5, 6)]).count == 2)
    }

    @Test func kuerzelNichtDoppelt() {
        #expect(LabCatalog.find("vitamin-d")?.printedCode == nil)
        #expect(LabCatalog.find("crp")?.printedCode == "CRP")
    }
}
