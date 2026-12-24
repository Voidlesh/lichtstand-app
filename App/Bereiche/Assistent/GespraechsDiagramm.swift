import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Diagramm, um das der Assistent gebeten hat. Die Werte liest es selbst, im Gespräch gespeichert ist nur, welche.
struct GespraechsDiagramm: View {
    let request: ChartRequest
    @Environment(AppModel.self) private var model
    @State private var touched: Date?

    private var metric: TrendMetric { TrendMetric(request.metric) }
    /// Der laufende Tag stünde bei Tagessummen als Einbruch am Ende.
    private var last: DayKey { metric.needsFullDay ? min(request.to, DayKey.today.adding(-1)) : request.to }
    private var days: Int { max(1, last.days(since: request.from) + 1) }

    var body: some View {
        let series = TrendSeries(metric, days: days, until: last, model: model)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.name).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(caption(series)).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            if series.points.count < ChartMetric.fewestDays {
                Text("Aus diesem Zeitraum gibt es zu wenige Werte für ein Diagramm.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            } else { chart(series).frame(height: 170) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard().accessibilityElement(children: .contain).accessibilityIdentifier("diagramm")
    }

    private func selected(_ series: TrendSeries) -> TrendPoint? {
        touched.flatMap { touched in series.points.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) } }
    }

    /// Zeitraum und Durchschnitt, beim Antippen der gewählte Tag.
    private func caption(_ series: TrendSeries) -> String {
        if let point = selected(series) { return "\(KoerperText.date(point.day)): \(metric.text(point.value))" }
        let period = "\(KoerperText.shortDate(request.from)) bis \(KoerperText.shortDate(last))"
        return series.mean.map { "\(period) · Ø \(metric.text($0))" } ?? period
    }

    /// Bis fünf Wochen jeder Tag, sonst das 7-Tage-Mittel mit blassen Tageswerten dahinter.
    private func chart(_ series: TrendSeries) -> some View {
        let showsDays = days <= 35, noon: TimeInterval = 43_200
        let period: ClosedRange<Date> = request.from.start().addingTimeInterval(noon)...max(last, request.from.adding(1)).start().addingTimeInterval(noon)
        let low: Double = series.lowest?.value ?? 0, high: Double = series.highest?.value ?? 1
        let room: Double = max((high - low) * 0.12, metric.noticeableDifference)
        let bounds: ClosedRange<Double> = (low >= 0 ? max(0, low - room) : low - room)...(high + room)
        return Chart {
            ForEach(series.points) { point in
                LineMark(x: .value("Tag", point.date), y: .value("Wert", showsDays ? point.value : point.average))
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(metric.color)
            }
            ForEach(series.points) { point in
                PointMark(x: .value("Tag", point.date), y: .value("Wert", point.value)).symbolSize(showsDays ? 22 : 8).foregroundStyle(metric.color.opacity(showsDays ? 1 : 0.38))
            }
            if let mean = series.mean { RuleMark(y: .value("Durchschnitt", mean)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(Theme.textSoft) }
            if let point = selected(series) {
                RuleMark(x: .value("Auswahl", point.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.textSoft)
                PointMark(x: .value("Auswahl", point.date), y: .value("Wert", point.value)).symbolSize(70).foregroundStyle(Theme.text)
            }
        }
        .chartYScale(domain: bounds).chartXSelection(value: $touched).dateAxis(period)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let number = value.as(Double.self) { Text(metric.axisText(number)).foregroundStyle(Theme.textFaint) } }
            }
        }
        .chartLegend(.hidden).sensoryFeedback(.selection, trigger: selected(series)?.day)
        .accessibilityLabel("Diagramm \(metric.name)").accessibilityValue(spoken(series))
    }

    private func spoken(_ series: TrendSeries) -> String {
        guard let low = series.lowest, let high = series.highest, let mean = series.mean else { return "" }
        return "Im Schnitt \(metric.text(mean)). Niedrigster Wert \(metric.text(low.value)) am \(KoerperText.date(low.day)), höchster \(metric.text(high.value)) am \(KoerperText.date(high.day))."
    }
}

private extension TrendMetric {
    /// Blutdruck und Blutzucker kennt `ChartMetric` nicht, deshalb gibt es sie hier auch nicht.
    init(_ metric: ChartMetric) {
        self = switch metric {
        case .sleepScore: .sleepScore
        case .recovery: .recovery
        case .load: .load
        case .energy: .energy
        case .stress: .stress
        case .restingHeartRate: .restingHeartRate
        case .hrv: .hrv
        case .walkingHeartRate: .walkingHeartRate
        case .vo2Max: .vo2Max
        case .sleepDuration: .sleepDuration
        case .respiratoryRate: .respiratoryRate
        case .oxygenSaturation: .oxygenSaturation
        case .wristTemperature: .wristTemperature
        case .steps: .steps
        case .distance: .distance
        case .walkingSpeed: .walkingSpeed
        case .exerciseMinutes: .exerciseMinutes
        case .activeEnergy: .activeEnergy
        case .standHours: .standHours
        case .daylight: .daylight
        case .weight: .weight
        case .bodyFat: .bodyFat
        case .leanMass: .leanMass
        }
    }
}
