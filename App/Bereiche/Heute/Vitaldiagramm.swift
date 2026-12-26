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
        // „14,6/min“ wie in den Verläufen, ohne Leerzeichen.
        case .respiratoryRate: "\(Format.number(raw, digits: 1))\(unit)"
        case .wristTemperature: "\(Format.number(raw, digits: 1)) \(unit)"
        case .restingHeartRate, .hrv: "\(Format.number(raw)) \(unit)"
        }
    }
    func axisText(_ plottedValue: Double) -> String {
        switch kind {
        case .sleepDuration, .respiratoryRate, .wristTemperature: Format.number(plottedValue, digits: 1)
        default: Format.number(plottedValue)
        }
    }
    var shortName: String { kind.title }
    var valueText: String { value.map { text($0) } ?? "–" }
    /// Kürzeste Form für die Säulen der Übersicht.
    var tinyName: String {
        switch kind {
        case .restingHeartRate: "Ruhepuls"
        case .hrv: "HRV"
        case .respiratoryRate: "Atmung"
        case .oxygenSaturation: "Sauerstoff"
        case .wristTemperature: "Temp."
        case .sleepDuration: "Schlaf"
        }
    }
    /// Wert ohne lange Einheit, passend zu `tinyName`.
    var compactValue: String {
        guard let value else { return "–" }
        switch kind {
        case .sleepDuration: let m = Int(value.rounded()); return String(format: "%d:%02d", m / 60, m % 60)
        case .oxygenSaturation: return "\(Format.number(plotted(value))) %"
        case .wristTemperature: return "\(Format.number(value, digits: 1))°"
        case .respiratoryRate: return Format.number(value, digits: 1)
        case .restingHeartRate, .hrv: return Format.number(value)
        }
    }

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
    /// 0…1 auf der kleinen Skala; der übliche Bereich liegt zwischen 0,25 und 0,75.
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

/// Seite eines Vitalwerts: 30 Tage gegen den persönlichen Bereich.
struct VitalDetailView: View {
    let kind: VitalReport.Kind
    @Environment(AppModel.self) private var model

    private var color: Color { kind == .hrv || kind == .restingHeartRate ? Theme.recovery : Theme.sleep }

    var body: some View {
        let vital = model.selected?.vitals.first { $0.kind == kind }
        DetailPage(title: kind.title, look: .glow(color)) {
            if let vital, vital.value != nil || !vital.history.isEmpty {
                VitalCard(vital: vital, color: color)
                Text.ganz(vital.explanation).font(.subheadline).lineSpacing(3).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                ZyklusHinweis(vitals: [vital], only: kind)
            } else {
                EmptyNote(symbol: kind.symbol, title: "Keine Messung", text: "Die Apple Watch misst diesen Wert vor allem nachts. Trage sie im Schlaf.")
            }
        }
    }
}

extension VitalReport.Kind {
    var title: String {
        switch self {
        case .restingHeartRate: "Ruhepuls"
        case .hrv: "Variabilität (HRV)"
        case .respiratoryRate: "Atemfrequenz"
        case .oxygenSaturation: "Sauerstoff"
        case .wristTemperature: "Temperatur"
        case .sleepDuration: "Schlafdauer"
        }
    }
    var symbol: String {
        switch self {
        case .restingHeartRate: "heart.fill"
        case .hrv: "waveform.path.ecg"
        case .respiratoryRate: "wind"
        case .oxygenSaturation: "drop.fill"
        case .wristTemperature: "thermometer.medium"
        case .sleepDuration: "bed.double.fill"
        }
    }
}

/// Karte eines Vitalwerts mit Diagramm und Bereich.
struct VitalCard: View {
    let vital: VitalReport, color: Color
    @State private var selection: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header
            if vital.history.count >= 2 { chart } else {
                Text.ganz("Ab zwei gemessenen Tagen erscheint hier dein Verlauf.").font(.subheadline).foregroundStyle(Theme.textSoft)
            }
            if let range = vital.rangeText {
                Text.ganz(range).font(.footnote).foregroundStyle(Theme.textSoft)
            } else {
                Text.ganz("Dein persönlicher Bereich entsteht, sobald genug Messungen da sind.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
        }
        .glassCard()
    }

    private var picked: Sample? { vital.history.nearest(to: selection) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader("Letzte 30 Tage") { TrendLink(metric: vital.trend) }.padding(.bottom, Theme.Space.s)
            Text.ganz(picked.map { vital.text($0.value) } ?? vital.valueText)
                .scaledFigure(28, relativeTo: .title).foregroundStyle(Theme.text).contentTransition(.numericText())
            Text.ganz(picked.map { HeuteText.shortDay($0.date) } ?? vital.positionWord)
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
                    if let number = value.as(Double.self) { Text.ganz(vital.axisText(number)).font(.caption2).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .frame(height: 190)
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
