import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

extension VitalReport {
    /// Wert in der Einheit, in der er im Diagramm steht: Sauerstoff in Prozent, Schlaf in Stunden.
    func plotted(_ raw: Double) -> Double {
        switch kind {
        case .oxygenSaturation: raw <= 1.5 ? raw * 100 : raw
        case .sleepDuration: raw / 60
        default: raw
        }
    }
    func text(_ raw: Double) -> String {
        switch kind {
        case .sleepDuration: Format.duration(raw)
        case .oxygenSaturation: "\(Format.number(plotted(raw), digits: 0)) %"
        case .respiratoryRate, .wristTemperature: "\(Format.number(raw, digits: 1)) \(unit)"
        case .restingHeartRate, .hrv: "\(Format.number(raw)) \(unit)"
        }
    }
    func axisText(_ plottedValue: Double) -> String {
        switch kind {
        case .sleepDuration, .respiratoryRate, .wristTemperature: Format.number(plottedValue, digits: 1)
        default: Format.number(plottedValue)
        }
    }
    /// Kurzform für die Liste auf der Startseite.
    var shortName: String {
        switch kind {
        case .hrv: "Variabilität (HRV)"
        case .oxygenSaturation: "Sauerstoff"
        case .wristTemperature: "Temperatur"
        default: name
        }
    }
    var valueText: String { value.map { text($0) } ?? "–" }

    /// Lage in Worten, passend zur Bewertung aus dem Rechenkern.
    var positionWord: String {
        guard let value else { return "keine Messung" }
        if let low, value < low { return "darunter" }
        if let high, value > high { return "darüber" }
        switch standing {
        case .attention: return "niedrig"      // Sauerstoff unter der festen Grenze, auch wenn das für dich üblich ist
        case .good, .okay: return "im Bereich"
        case .unknown: return "Bereich entsteht noch"
        }
    }
    /// 0…1 auf der kleinen Skala; der Normalbereich liegt zwischen 0,25 und 0,75.
    var scalePosition: Double? {
        guard let value, let low, let high, high > low else { return nil }
        return min(max(0.25 + (value - low) / (high - low) * 0.5, 0), 1)
    }
    var rangeText: String? {
        guard let low, let high else { return nil }
        return "Dein Bereich: \(text(low)) bis \(text(high))"
    }
    var trend: TrendMetric {
        switch kind {
        case .restingHeartRate: .restingHeartRate
        case .hrv: .hrv
        case .respiratoryRate: .respiratoryRate
        case .oxygenSaturation: .oxygenSaturation
        case .wristTemperature: .wristTemperature
        case .sleepDuration: .sleepDuration
        }
    }
    var explanation: String {
        switch kind {
        case .restingHeartRate: "So oft schlägt dein Herz in Ruhe. Liegt der Wert mehrere Tage höher als sonst, können Anstrengung, Alkohol, Hitze oder ein Infekt dahinterstecken."
        case .hrv: "Die Herzfrequenzvariabilität beschreibt, wie stark die Abstände zwischen Herzschlägen schwanken. Aussagekräftig ist nur der Vergleich mit dir selbst."
        case .respiratoryRate: "Atemzüge pro Minute im Schlaf. Der Wert ist sonst sehr gleichmäßig, deshalb fallen schon kleine Änderungen auf."
        case .oxygenSaturation: "Anteil des Blutfarbstoffs, der Sauerstoff trägt. Ein lockeres Armband oder eine ungünstige Schlafposition verfälschen die Messung."
        case .wristTemperature: "Hauttemperatur am Handgelenk im Schlaf. Sie reagiert auf Raumwärme, Zyklus, Alkohol und Infekte."
        case .sleepDuration: "Zeit, die du wirklich geschlafen hast, ohne Wachphasen im Bett."
        }
    }
}

/// Karte eines Vitalwerts: 30 Tage gegen den persönlichen Bereich.
struct VitalCard: View {
    let vital: VitalReport, color: Color
    var showsExplanation = false
    @State private var selection: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header
            if vital.history.count >= 2 { chart } else {
                Text("Ab zwei gemessenen Tagen erscheint hier dein Verlauf.").font(.subheadline).foregroundStyle(Theme.textSoft)
            }
            if let range = vital.rangeText {
                Text(range).font(.footnote).foregroundStyle(Theme.textSoft)
            } else {
                Text("Dein persönlicher Bereich entsteht, sobald genug Messungen da sind.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            if showsExplanation {
                Text(vital.explanation).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard()
    }

    private var picked: Sample? { vital.history.nearest(to: selection) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(vital.name).font(.headline).foregroundStyle(Theme.text)
                Spacer()
                NavigationLink { VerlaufView(metric: vital.trend) } label: {
                    HStack(spacing: Theme.Space.xs) { Text("Mehr"); Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
                        .font(.subheadline).foregroundStyle(Theme.textSoft)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Längeren Verlauf öffnen: \(vital.name)")
            }
            Text(picked.map { vital.text($0.value) } ?? vital.valueText)
                .scaledFigure(28, relativeTo: .title).foregroundStyle(Theme.text).contentTransition(.numericText())
            Text(picked.map { HeuteText.shortDay($0.date) } ?? vital.positionWord)
                .font(.footnote).foregroundStyle(picked == nil && vital.standing != .okay ? Theme.color(vital.standing) : Theme.textSoft)
        }
    }

    private var points: [Sample] { vital.history.map { Sample($0.date, vital.plotted($0.value)) } }

    private var days: ClosedRange<Date> {
        let last = DayKey(vital.history.map(\.date).max() ?? Date())
        return last.adding(-29).start()...last.adding(1).start()
    }

    private var scale: ClosedRange<Double> {
        var values = points.map(\.value)
        if let low = vital.low { values.append(vital.plotted(low)) }
        if let high = vital.high { values.append(vital.plotted(high)) }
        let bottom = values.min() ?? 0, top = values.max() ?? 1
        let margin = max((top - bottom) * 0.15, 0.2)
        return (bottom - margin)...(top + margin)
    }

    private var chart: some View {
        let points = points, days = days, scale = scale
        let pick = picked.map { Sample($0.date, vital.plotted($0.value)) }
        return Chart {
            band(days)
            ForEach(points, id: \.date) { (s: Sample) in
                LineMark(x: .value("Tag", s.date), y: .value(vital.name, s.value))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(points, id: \.date) { (s: Sample) in
                PointMark(x: .value("Tag", s.date), y: .value(vital.name, s.value)).foregroundStyle(color).symbolSize(14)
            }
            selectionMark(pick)
        }
        .chartYScale(domain: scale)
        .chartXSelection(value: $selection)
        .dayAxis(days, every: 7, atNoon: false)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(vital.axisText(number)).font(.caption2).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .frame(height: 150)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("\(vital.name), Verlauf über 30 Tage. Aktuell \(vital.valueText), \(vital.positionWord). \(vital.rangeText ?? "")")
    }

    @ChartContentBuilder private func band(_ days: ClosedRange<Date>) -> some ChartContent {
        if let low = vital.low, let high = vital.high {
            RectangleMark(xStart: .value("Von", days.lowerBound), xEnd: .value("Bis", days.upperBound),
                          yStart: .value("Unten", vital.plotted(low)), yEnd: .value("Oben", vital.plotted(high)))
                .foregroundStyle(color.opacity(0.13))
        }
    }
}
