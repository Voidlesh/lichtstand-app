import Foundation

/// Fester Platz für eine Beschriftung auf einer waagerechten Linie im Diagramm. Mehr Plätze gibt es nicht, sonst spränge sie bei jedem neuen Wert.
public enum LabelSpot: CaseIterable, Sendable {
    case left, middle, right

    /// So weit bleiben Punkte und Kurven weg, gemessen von ihrer Mitte: Der letzte Punkt ist 12 breit.
    static let distance = 7.0

    /// Der erste Platz, unter dem weder ein Punkt noch eine Kurve liegt. `nil`: Der Wert gehört in die Zeile über dem Diagramm.
    /// - Parameters:
    ///   - label: Größe der Beschriftung, `width` die Breite der Zeichenfläche, `height` die Höhe der Linie darin.
    ///   - curves: je Abschnitt die Punkte, zwischen denen gerade Striche liegen.
    public static func first(label: CGSize, width: Double, height: Double, points: [CGPoint], curves: [[CGPoint]]) -> LabelSpot? {
        let labelWidth = Double(label.width), labelHeight = Double(label.height)
        guard labelWidth <= width else { return nil }
        return allCases.first { spot in
            let start: Double = switch spot { case .left: 0; case .middle: (width - labelWidth) / 2; case .right: width - labelWidth }
            let area = Area(left: start - distance, right: start + labelWidth + distance, top: height - labelHeight / 2 - distance, bottom: height + labelHeight / 2 + distance)
            if points.contains(where: { crosses(area, $0, $0) }) { return false }
            return !curves.contains { curve in zip(curve, curve.dropFirst()).contains { crosses(area, $0, $1) } }
        }
    }

    private struct Area { let left, right, top, bottom: Double }

    /// Ob der Strich von `a` nach `b` durch das Rechteck geht, auch wenn beide Enden draußen liegen.
    private static func crosses(_ area: Area, _ a: CGPoint, _ b: CGPoint) -> Bool {
        var from = 0.0, to = 1.0
        let sides: [(start: Double, step: Double, low: Double, high: Double)] = [
            (Double(a.x), Double(b.x - a.x), area.left, area.right), (Double(a.y), Double(b.y - a.y), area.top, area.bottom),
        ]
        for side in sides {
            if side.step == 0 {
                if side.start < side.low || side.start > side.high { return false }
                continue
            }
            let one = (side.low - side.start) / side.step, two = (side.high - side.start) / side.step
            from = max(from, min(one, two)); to = min(to, max(one, two))
            if from > to { return false }
        }
        return true
    }
}
