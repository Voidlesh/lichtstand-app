import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

// Der Durchschnitt im Diagramm, gemeinsam für Tageslinie, Verlauf und das Diagramm im Gespräch: eine Kapsel auf seiner Linie, aber nur, wo sie nichts verdeckt.

/// Wo der Durchschnitt steht.
enum MeanPlace: Equatable {
    /// `unknown`: noch nicht gemessen oder zu wenige Werte. `caption`: Im Diagramm ist kein Platz, die Zahl steht im Text daneben.
    case unknown, capsule(LabelSpot), caption
    var spot: LabelSpot? { if case .capsule(let spot) = self { spot } else { nil } }
}

/// Gemessene Größe der Zeichenfläche und der Kapsel, danach richtet sich ihr Platz.
struct MeanMeasure: Equatable {
    struct Sample { let date: Date, value: Double }
    var plot = CGSize.zero, capsule = CGSize.zero

    /// `curves`: je Abschnitt die Punkte, zwischen denen Striche liegen. In sehr großer Schrift verdeckte die Kapsel immer etwas.
    func place(_ mean: Double, in period: ClosedRange<Date>, _ bounds: ClosedRange<Double>, isLarge: Bool, points: [Sample], curves: [[Sample]]) -> MeanPlace {
        if isLarge { return .caption }
        let length: Double = period.upperBound.timeIntervalSince(period.lowerBound), span: Double = bounds.upperBound - bounds.lowerBound
        guard plot.width > 0, plot.height > 0, capsule.width > 0, length > 0, span > 0 else { return .unknown }
        let width = Double(plot.width), height = Double(plot.height)
        func point(_ sample: Sample) -> CGPoint {
            let x: Double = sample.date.timeIntervalSince(period.lowerBound) / length, y: Double = (bounds.upperBound - sample.value) / span
            return CGPoint(x: x * width, y: y * height)
        }
        let line = Double(point(Sample(date: period.lowerBound, value: mean)).y)
        return LabelSpot.first(label: capsule, width: width, height: line, points: points.map(point), curves: curves.map { $0.map(point) }).map(MeanPlace.capsule) ?? .caption
    }
}

struct MeanCapsule: View {
    let text: String, color: Color
    var body: some View {
        Text("Ø \(text)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 9).padding(.vertical, 2).background(color, in: .capsule).fixedSize()
    }
}

extension View {
    /// Misst Zeichenfläche und Kapsel. Gemessen wird eine unsichtbare Kopie: Die Kapsel selbst steht erst da, wenn ihr Platz feststeht.
    func measuresMean(_ text: String?, _ measure: Binding<MeanMeasure>) -> some View {
        chartPlotStyle { area in area.onGeometryChange(for: CGSize.self) { $0.size } action: { measure.wrappedValue.plot = $0 } }
            .background { if let text { MeanCapsule(text: text, color: .clear).onGeometryChange(for: CGSize.self) { $0.size } action: { measure.wrappedValue.capsule = $0 }.hidden() } }
    }
}

extension ChartContent {
    /// Die Kapsel auf der Linie des Durchschnitts, der einzige Weg dorthin (`Scripts/pruefe.sh`).
    func meanCapsule(_ spot: LabelSpot?, _ text: String, _ color: Color) -> some ChartContent {
        let alignment: Alignment = switch spot { case .left: .leading; case .right: .trailing; case .middle, nil: .center }
        return annotation(position: .overlay, alignment: alignment) { if spot != nil { MeanCapsule(text: text, color: color) } }
    }
}
