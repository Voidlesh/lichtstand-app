import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Diagramm, um das der Assistent gebeten hat. Die Werte liest es selbst, im Gespräch gespeichert ist nur, welche.
struct GespraechsDiagramm: View {
    let request: ChartRequest
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: Date?
    /// Gemessene Größe der Zeichenfläche und der Kapsel, danach richtet sich ihr Platz.
    @State private var plot = CGSize.zero
    @State private var capsule = CGSize.zero

    /// `touched`: Beispiel mit schon gewähltem Tag. Beim echten Antippen steht er nur da, solange der Finger liegt.
    init(request: ChartRequest, touched: Date? = nil) { self.request = request; _touched = State(initialValue: touched) }

    private var metric: TrendMetric { TrendMetric(request.metric) }
    /// Der laufende Tag stünde bei Tagessummen als Einbruch am Ende.
    private var last: DayKey { metric.needsFullDay ? min(request.to, model.day.adding(-1)) : request.to }
    private var days: Int { max(1, last.days(since: request.from) + 1) }

    var body: some View {
        let series = TrendSeries(metric, days: days, until: last, model: model), place = meanPlace(series)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(metric.name).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text.ganz(caption(series, place)).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            if series.points.count < ChartMetric.fewestDays {
                Text.ganz("Aus diesem Zeitraum gibt es zu wenige Werte für ein Diagramm.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            } else { chart(series, place).frame(height: 170) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard().accessibilityElement(children: .contain).accessibilityIdentifier("diagramm")
    }

    private func selected(_ series: TrendSeries) -> TrendPoint? {
        touched.flatMap { touched in series.points.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) } }
    }

    private enum MeanPlace: Equatable {
        /// `unknown`: noch nicht gemessen oder zu wenige Werte.
        case unknown, capsule(LabelSpot), caption
        var spot: LabelSpot? { if case .capsule(let spot) = self { spot } else { nil } }
    }

    /// Die Kapsel steht nur, wo sie nichts verdeckt. Sonst nennt die Zeile über dem Diagramm den Durchschnitt, in sehr großer Schrift immer.
    private func meanPlace(_ series: TrendSeries) -> MeanPlace {
        guard series.points.count >= ChartMetric.fewestDays, let mean = series.mean else { return .unknown }
        if typeSize.isAccessibilitySize { return .caption }
        guard plot.width > 0, plot.height > 0, capsule.width > 0 else { return .unknown }
        let period = self.period, bounds = self.bounds(series), width = Double(plot.width), height = Double(plot.height)
        let length: Double = period.upperBound.timeIntervalSince(period.lowerBound), span: Double = bounds.upperBound - bounds.lowerBound
        func point(_ date: Date, _ value: Double) -> CGPoint {
            let x: Double = date.timeIntervalSince(period.lowerBound) / length, y: Double = (bounds.upperBound - value) / span
            return CGPoint(x: x * width, y: y * height)
        }
        let points: [CGPoint] = series.points.map { point($0.date, $0.value) }
        let parts: [Int: [Mark]] = Dictionary(grouping: marks(series), by: \.part)
        let curves: [[CGPoint]] = parts.values.map { part in part.map { point($0.date, $0.value) } }
        let line = Double(point(period.lowerBound, mean).y)
        guard let spot = LabelSpot.first(label: capsule, width: width, height: line, points: points, curves: curves) else { return .caption }
        return .capsule(spot)
    }

    /// Zeitraum, beim Antippen der gewählte Tag. In sehr großer Schrift hat jede Angabe ihre eigene Zeile.
    private func caption(_ series: TrendSeries, _ place: MeanPlace) -> String {
        if let point = selected(series) { return "\(KoerperText.date(point.day)): \(metric.text(point.value))" }
        let period = "\(KoerperText.shortDate(request.from)) bis \(KoerperText.shortDate(last))"
        let count = series.points.count < days ? "Werte von \(series.points.count) der \(days) Tage" : nil
        let mean = place == .caption ? series.mean.map { "Ø \(metric.text($0))" } : nil
        return [period, count, mean].compactMap { $0 }.joined(separator: typeSize.isAccessibilitySize ? "\n" : " · ")
    }

    /// Bis fünf Wochen jeder Tag, sonst das 7-Tage-Mittel mit blassen Tageswerten dahinter.
    private var showsDays: Bool { days <= 35 }

    private func tone(_ value: Double) -> Color { metric.ramp?.color(at: value / 100) ?? metric.color }

    private struct Mark: Identifiable { let date: Date, value: Double, part: Int; var id: Date { date } }

    /// Fehlt ein Tag, beginnt ein neuer Abschnitt: Eine durchgezogene Linie sähe aus wie gemessen. Das 7-Tage-Mittel reißt ab, wo zu wenige Werte darunter liegen.
    private func marks(_ series: TrendSeries) -> [Mark] {
        guard showsDays else { return WeeklyMean.line(series.known, from: request.from, to: last).map { Mark(date: $0.day.start().addingTimeInterval(43_200), value: $0.value, part: $0.part) } }
        var part = 0, before: DayKey?
        return series.points.map { point in
            if let before, point.day.days(since: before) > 1 { part += 1 }
            before = point.day
            return Mark(date: point.date, value: point.value, part: part)
        }
    }

    private var period: ClosedRange<Date> {
        let noon: TimeInterval = 43_200
        return request.from.start().addingTimeInterval(noon)...max(last, request.from.adding(1)).start().addingTimeInterval(noon)
    }

    private func bounds(_ series: TrendSeries) -> ClosedRange<Double> {
        let low: Double = series.lowest?.value ?? 0, high: Double = series.highest?.value ?? 1
        let room: Double = max((high - low) * 0.12, metric.noticeableDifference)
        return (low >= 0 ? max(0, low - room) : low - room)...(high + room)
    }

    private func chart(_ series: TrendSeries, _ place: MeanPlace) -> some View {
        let period = self.period, bounds = self.bounds(series), line = marks(series), touchedPoint = selected(series)
        // Ohne Linie ist der letzte Tageswert das Ende.
        let end = line.last ?? series.points.last.map { Mark(date: $0.date, value: $0.value, part: 0) }
        return Chart {
            curve(line, series)
            mean(series, touchedPoint == nil ? place.spot : nil)
            if let end { ending(end) }
            if let touchedPoint { selection(touchedPoint) }
        }
        .chartYScale(domain: bounds).chartXSelection(value: $touched).dateAxis(period)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                // Abstand für den hervorgehobenen letzten Punkt, der sonst eine Zahl verdeckt.
                AxisValueLabel(horizontalSpacing: 10) { if let number = value.as(Double.self) { Text.ganz(metric.axisText(number, span: bounds.upperBound - bounds.lowerBound)).foregroundStyle(Theme.textFaint) } }
            }
        }
        .chartPlotStyle { area in area.onGeometryChange(for: CGSize.self) { $0.size } action: { plot = $0 } }
        // Gemessen wird eine unsichtbare Kopie: Die Kapsel selbst steht erst da, wenn ihr Platz feststeht.
        .background { if let mean = series.mean { meanCapsule(mean).onGeometryChange(for: CGSize.self) { $0.size } action: { capsule = $0 }.hidden() } }
        .chartLegend(.hidden).sensoryFeedback(.selection, trigger: touchedPoint?.day)
        .accessibilityLabel("Diagramm \(metric.name)").accessibilityValue(spoken(series))
    }

    // Dieselben Zeichen wie in `VerlaufView`: hohle Punkte, Durchschnitt als Linie, letzter Wert hervorgehoben.

    @ChartContentBuilder private func curve(_ line: [Mark], _ series: TrendSeries) -> some ChartContent {
        // Ohne Linie sind die Tageswerte alles, was da ist, dann stehen sie deutlich da.
        if !showsDays, line.isEmpty { ForEach(series.points) { point in PointMark(x: .value("Tag", point.date), y: .value("Wert", point.value)).symbol { HohlerPunkt(color: tone(point.value)) } } }
        if !showsDays, !line.isEmpty { ForEach(series.points) { point in PointMark(x: .value("Tag", point.date), y: .value("Wert", point.value)).symbolSize(8).foregroundStyle(tone(point.value).opacity(0.38)) } }
        let low: Double = line.map(\.value).min() ?? 0, high: Double = line.map(\.value).max() ?? 0
        let gradient = LinearGradient(colors: [tone(low), tone((low + high) / 2), tone(high)], startPoint: .bottom, endPoint: .top)
        ForEach(line) { mark in
            LineMark(x: .value("Tag", mark.date), y: .value("Wert", mark.value), series: .value("Abschnitt", mark.part))
                .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(gradient)
        }
        if showsDays { ForEach(line) { mark in PointMark(x: .value("Tag", mark.date), y: .value("Wert", mark.value)).symbol { HohlerPunkt(color: tone(mark.value)) } } }
    }

    private func alignment(_ spot: LabelSpot?) -> Alignment { switch spot { case .left: .leading; case .right: .trailing; case .middle, nil: .center } }

    private func meanCapsule(_ mean: Double) -> some View {
        Text("Ø \(metric.text(mean))").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 9).padding(.vertical, 2).background(tone(mean), in: .capsule).fixedSize()
    }

    @ChartContentBuilder private func mean(_ series: TrendSeries, _ spot: LabelSpot?) -> some ChartContent {
        if let mean = series.mean {
            RuleMark(y: .value("Durchschnitt", mean)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(tone(mean))
                .annotation(position: .overlay, alignment: alignment(spot)) { if spot != nil { meanCapsule(mean) } }
        }
    }

    @ChartContentBuilder private func ending(_ mark: Mark) -> some ChartContent {
        PointMark(x: .value("Tag", mark.date), y: .value("Letzter Wert", mark.value)).symbolSize(110).foregroundStyle(Theme.text)
        PointMark(x: .value("Tag", mark.date), y: .value("Letzter Wert", mark.value)).symbolSize(54).foregroundStyle(tone(mark.value))
    }

    @ChartContentBuilder private func selection(_ point: TrendPoint) -> some ChartContent {
        RuleMark(x: .value("Auswahl", point.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.textSoft)
        PointMark(x: .value("Auswahl", point.date), y: .value("Wert", point.value)).symbolSize(70).foregroundStyle(Theme.text)
    }

    private func spoken(_ series: TrendSeries) -> String {
        guard let low = series.lowest, let high = series.highest, let mean = series.mean else { return "" }
        let gaps = series.points.count < days ? "Werte von \(series.points.count) der \(days) Tage. " : ""
        return gaps + "Im Schnitt \(metric.text(mean)). Niedrigster Wert \(metric.text(low.value)) am \(KoerperText.date(low.day)), höchster \(metric.text(high.value)) am \(KoerperText.date(high.day))."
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
