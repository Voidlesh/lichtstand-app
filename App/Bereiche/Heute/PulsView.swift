import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

extension AppModel {
    /// Puls eines Tags ohne die Nacht.
    func pulseSamples(_ day: DayKey) -> [Sample] {
        guard let record = record(day) else { return [] }
        guard let night = record.sleep else { return record.heartRate }
        let start = night.start, end = night.end
        return record.heartRate.filter { $0.date < start || $0.date >= end }
    }
    /// Mittel des Tagespulses, erst ab acht Messwerten.
    func dayPulse(_ day: DayKey) -> Double? {
        let values = pulseSamples(day)
        return values.count < 8 ? nil : values.reduce(0) { $0 + $1.value } / Double(values.count)
    }
}

/// Puls eines Tags mit Verlauf und Vergleich über 14 Tage.
struct PulsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Date?

    var body: some View {
        let samples = model.record(model.selectedDay)?.heartRate ?? []
        DetailPage(title: "Puls am Tag", look: .glow(Theme.load), about: [
            "Der Durchschnitt zählt deinen Puls außerhalb des Schlafs, auch während eines Trainings.",
            "Ein aktiver Tag hebt den Wert. Liegt er ohne mehr Bewegung über deinem Bereich, können Hitze, Koffein, Stress oder ein Infekt dahinterstecken.",
        ]) {
            if samples.count < 2 {
                EmptyNote(symbol: "heart", title: "Kein Puls aufgezeichnet", text: "Trage deine Apple Watch tagsüber, dann steht hier dein Verlauf.")
            } else {
                day(samples)
            }
            weeks
        }
    }

    private func day(_ samples: [Sample]) -> some View {
        let pick = samples.nearest(to: selection), awake = model.pulseSamples(model.selectedDay).map(\.value)
        return CardSection(title: "Verlauf des Tages") {
            ChartReadout(caption: pick.map { "Um \(Format.time($0.date)) Uhr" } ?? "Durchschnitt ohne Schlaf",
                         value: (pick?.value ?? model.dayPulse(model.selectedDay)).map { "\(Format.number($0)) S/min" } ?? "–")
            chart(samples, pick)
            if let high = awake.max(), let low = awake.min() {
                TileGrid {
                    StatTile("Höchster, wach", value: Format.number(high), unit: "S/min")
                    StatTile("Niedrigster, wach", value: Format.number(low), unit: "S/min")
                }
            }
        }
    }

    private func chart(_ samples: [Sample], _ pick: Sample?) -> some View {
        let values = samples.map(\.value)
        let low = max(((values.min() ?? 40) / 10).rounded(.down) * 10 - 10, 0), high = ((values.max() ?? 100) / 10).rounded(.up) * 10 + 10
        return Chart {
            ForEach(samples, id: \.date) { (s: Sample) in
                LineMark(x: .value("Zeit", s.date), y: .value("Puls", s.value))
                    .foregroundStyle(LinearGradient(colors: Ramp.load.colors, startPoint: .bottom, endPoint: .top)).alignsMarkStylesWithPlotArea()
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
            selectionMark(pick)
        }
        .chartYScale(domain: low...high)
        .chartXSelection(value: $selection)
        .hourAxis(model.selectedDay.interval).valueAxis(DaySeries.marks(low...high))
        .frame(height: 200)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("Puls im Tagesverlauf, zwischen \(Format.number(values.min() ?? 0)) und \(Format.number(values.max() ?? 0)) Schlägen pro Minute")
    }

    @ViewBuilder private var weeks: some View {
        let series = LoadMetric.pulse.series(model)
        if series.count > 1 { PulseWeeks(series: series) }
    }
}

private struct PulseWeeks: View {
    let series: DaySeries
    @State private var selection: Date?
    var body: some View {
        let pick = series.point(at: selection), bounds = series.bounds(fromZero: false)
        CardSection(title: "14 Tage") {
            ChartReadout(caption: pick.map { HeuteText.shortDay($0.date) } ?? "Durchschnitt", value: text(pick == nil ? series.average : pick?.value))
            DayLine(name: "Puls am Tag", series: series, ramp: .load, bounds: bounds, marks: DaySeries.marks(bounds), text: { Format.number($0) }, selection: $selection)
        }
    }
    private func text(_ value: Double?) -> String { value.map { "\(Format.number($0)) S/min" } ?? "keine Daten" }
}
