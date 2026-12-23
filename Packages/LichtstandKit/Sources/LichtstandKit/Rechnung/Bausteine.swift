import Foundation

extension ScorePart {
    /// Einordnung eines einzelnen Bestandteils.
    static func standing(points: Double) -> Standing { points >= 80 ? .good : points >= 55 ? .okay : .attention }

    init(_ id: String, _ name: String, points: Double, weight: Double, value: String, comparison: String? = nil, standing: Standing? = nil) {
        let p = Maths.clamp(points, 0, 100)
        self.init(id: id, name: name, points: p, weight: weight, valueText: value, comparison: comparison, standing: standing ?? Self.standing(points: p))
    }
}

extension [ScorePart] {
    /// Verteilt die Gewichte fehlender Teile anteilig auf die vorhandenen, Summe = 1.
    func balanced() -> [ScorePart] {
        let total = reduce(0) { $0 + $1.weight }
        guard total > 0 else { return [] }
        return map { var p = $0; p.weight /= total; return p }
    }
    /// Gewichteter Mittelwert, erwartet verteilte Gewichte.
    var score: Double { Maths.clamp(reduce(0) { $0 + $1.points * $1.weight }, 0, 100) }
}
