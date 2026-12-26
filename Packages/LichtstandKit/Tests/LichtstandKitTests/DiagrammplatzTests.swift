import Foundation
import Testing
@testable import LichtstandKit

struct DiagrammplatzTests {
    private let label = CGSize(width: 100, height: 20)

    private func spot(_ points: [(Double, Double)] = [], _ curves: [[(Double, Double)]] = [], width: Double = 340) -> LabelSpot? {
        func place(_ point: (Double, Double)) -> CGPoint { CGPoint(x: point.0, y: point.1) }
        return LabelSpot.first(label: label, width: width, height: 80, points: points.map(place), curves: curves.map { $0.map(place) })
    }

    @Test func ersterFreierPlatz() {
        #expect(spot() == .left)
        #expect(spot([(50, 80)]) == .middle)
        #expect(spot([(50, 80), (170, 85)]) == .right)
        #expect(spot([(50, 80), (170, 85), (300, 75)]) == nil)
        // Weit genug darüber oder darunter stört nichts.
        #expect(spot([(50, 20), (60, 140)]) == .left)
        // Der hervorgehobene Punkt am Rand darf auch nicht angeschnitten sein.
        #expect(spot([(106, 80)]) == .middle && spot([(108, 80)]) == .left)
    }

    /// Eine Kurve verdeckt auch dann, wenn ihre Punkte daneben liegen.
    @Test func kurveZwischenDenPunkten() {
        #expect(spot([(50, 20), (50, 140)], [[(50, 20), (50, 140)]]) == .middle)
        #expect(spot([], [[(0, 10), (340, 150)]]) == .left)
        #expect(spot([], [[(0, 80), (340, 80)]]) == nil)
        // Zwei Abschnitte: Dazwischen ist nichts gezeichnet.
        #expect(spot([], [[(0, 80), (20, 80)], [(320, 80), (340, 80)]]) == .middle)
    }

    @Test func zuBreitPasstNirgends() { #expect(spot(width: 90) == nil) }
}
