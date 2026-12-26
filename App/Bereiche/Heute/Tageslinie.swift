import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Ein Wert je Tag samt persönlichem Bereich, fertig für `DayLine`. Der letzte Punkt ist der gewählte Tag.
struct DaySeries {
    struct Point: Identifiable {
        let day: DayKey, value: Double?, band: ClosedRange<Double>?
        var id: DayKey { day }
        /// Mittag, damit Punkte mittig über ihrem Tag stehen.
        var date: Date { day.start().addingTimeInterval(43_200) }
    }
    struct Known: Identifiable { let day: DayKey, date: Date, value: Double; var id: DayKey { day } }

    let points: [Point]
    /// Mittel der gezeigten Tage. Wächst der Wert über den Tag, zählt der laufende Tag nicht mit.
    let average: Double?

    var known: [Known] { points.compactMap { (p: Point) -> Known? in p.value.map { Known(day: p.day, date: p.date, value: $0) } } }
    var count: Int { points.filter { $0.value != nil }.count }

    func point(at date: Date?) -> Point? {
        guard let date else { return nil }
        let key = DayKey(date)
        return points.first { $0.day == key }
    }

    /// So viele Tage davor bestimmen den üblichen Bereich, wie bei den Vitalwerten.
    static let window = 60

    /// Üblicher Bereich aus früheren Tagen: Mittel ± 1,5 Streuungen, ab 5 Werten. `limit` ist das Ende der Skala.
    static func usual(_ values: [Double], limit: Double? = nil) -> ClosedRange<Double>? {
        guard values.count >= 5 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        let spread = 1.5 * variance.squareRoot()
        let low = max(0, mean - spread), high = min(limit ?? .infinity, mean + spread)
        return high > low ? low...high : nil
    }

    /// Passende Skala für Werte ohne feste Grenzen.
    func bounds(fromZero: Bool) -> ClosedRange<Double> {
        let bands = points.compactMap(\.band)
        let all = known.map(\.value) + bands.map(\.lowerBound) + bands.map(\.upperBound)
        guard let low = all.min(), let high = all.max(), high > 0 else { return 0...1 }
        let room = max((high - low) * 0.12, high * 0.02)
        return (fromZero ? 0 : max(0, low - room))...(high + room)
    }

    /// Zwei bis vier glatte Marken.
    static func marks(_ bounds: ClosedRange<Double>) -> [Double] {
        let raw = (bounds.upperBound - bounds.lowerBound) / 3
        guard raw > 0 else { return [] }
        let power = pow(10, floor(log10(raw)))
        let step = [1.0, 2.0, 5.0, 10.0].map { $0 * power }.first { $0 >= raw } ?? raw
        let first = (bounds.lowerBound / step).rounded(.up) * step
        return Array(stride(from: first, through: bounds.upperBound, by: step))
    }
}

extension AppModel {
    /// Die letzten `count` Tage bis zum gewählten. Ohne `band` entsteht der Bereich aus den 60 Tagen davor.
    func series(_ count: Int = 14, grows: Bool = false, value: (DayKey) -> Double?, band: ((DayKey) -> ClosedRange<Double>?)? = nil) -> DaySeries {
        let window = DaySeries.window, history = (0..<(count + (band == nil ? window : 0))).reversed().map { (offset: Int) -> DayValue in
            let day = selectedDay.adding(-offset)
            return DayValue(day: day, value: value(day))
        }
        let points = ((history.count - count)..<history.count).map { (index: Int) -> DaySeries.Point in
            let item = history[index], range: ClosedRange<Double>?
            if let band { range = band(item.day) } else { range = DaySeries.usual(history[(index - window)..<index].compactMap(\.value)) }
            return DaySeries.Point(day: item.day, value: item.value, band: range)
        }
        let settled = points.filter { !(grows && $0.day == .today) }.compactMap(\.value)
        return DaySeries(points: points, average: settled.isEmpty ? nil : settled.reduce(0, +) / Double(settled.count))
    }
}

/// Linie im Farbverlauf mit Punkten, Bereich als Band und gestricheltem Durchschnitt.
struct DayLine: View {
    let name: String, series: DaySeries, ramp: Ramp
    var bounds: ClosedRange<Double> = 0...100
    var marks: [Double] = [0, 50, 100]
    /// Fläche hinter dem Diagramm, füllt die hohlen Punkte.
    var surface = Theme.card
    var height: CGFloat = 170
    /// Nennt den Durchschnitt über dem Diagramm, wenn darin kein Platz ist. Nur nötig, wo ihn die Seite nicht ohnehin nennt.
    var namesMean = false
    let text: (Double) -> String
    @Binding var selection: Date?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var measure = MeanMeasure()

    private var mean: Double? { series.count > 2 ? series.average : nil }

    private var picked: DaySeries.Known? {
        let known = series.known
        guard let point = series.point(at: selection) else { return known.last }
        return known.first { $0.day == point.day }
    }
    private func tone(_ value: Double) -> Color { ramp.color(at: (value - bounds.lowerBound) / max(bounds.upperBound - bounds.lowerBound, 0.001)) }
    private var domain: ClosedRange<Date> {
        let first = series.points.first?.day ?? .today, last = series.points.last?.day ?? .today
        return first.start()...last.adding(1).start()
    }

    var body: some View {
        let known = series.known, pick = picked, samples = known.map { MeanMeasure.Sample(date: $0.date, value: $0.value) }
        let place = mean.map { measure.place($0, in: domain, bounds, isLarge: typeSize.isAccessibilitySize, points: samples, curves: [samples]) } ?? .unknown
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if namesMean, place == .caption, let mean { Text.ganz("Durchschnitt \(text(mean))").font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
            chart(known, pick, selection == nil ? place.spot : nil)
        }
    }

    private func chart(_ known: [DaySeries.Known], _ pick: DaySeries.Known?, _ spot: LabelSpot?) -> some View {
        Chart {
            band
            if selection != nil, let pick {
                RuleMark(x: .value("Auswahl", pick.date)).foregroundStyle(Theme.textFaint).lineStyle(StrokeStyle(lineWidth: 1))
            }
            averageLine
            line(known)
            dots(known.filter { $0.day != pick?.day })
            if let pick { bigDot(pick) }
            averageLabel(spot)
        }
        .chartYScale(domain: bounds)
        .chartXSelection(value: $selection)
        .dayAxis(domain, every: 4).valueAxis(marks)
        .measuresMean(mean.map(text), $measure)
        .frame(height: height)
        .sensoryFeedback(.selection, trigger: series.point(at: selection)?.day)
        .chartSummary("\(name), \(known.count) von \(series.points.count) Tagen mit Werten\(series.average.map { ", Durchschnitt \(text($0))" } ?? "")")
    }

    @ChartContentBuilder private var band: some ChartContent {
        ForEach(series.points) { (point: DaySeries.Point) in
            if let range = point.band {
                AreaMark(x: .value("Tag", point.date), yStart: .value("Von", range.lowerBound), yEnd: .value("Bis", range.upperBound))
                    .foregroundStyle(ramp.middle.opacity(0.13)).interpolationMethod(.monotone)
            }
        }
    }

    @ChartContentBuilder private func line(_ known: [DaySeries.Known]) -> some ChartContent {
        ForEach(known) { (point: DaySeries.Known) in
            LineMark(x: .value("Tag", point.date), y: .value(name, point.value))
                .foregroundStyle(LinearGradient(colors: ramp.colors, startPoint: .bottom, endPoint: .top))
                .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .alignsMarkStylesWithPlotArea()
        }
    }

    @ChartContentBuilder private func dots(_ known: [DaySeries.Known]) -> some ChartContent {
        ForEach(known) { (point: DaySeries.Known) in
            PointMark(x: .value("Tag", point.date), y: .value(name, point.value))
                .symbol { Circle().fill(surface).overlay { Circle().strokeBorder(tone(point.value), lineWidth: 1.8) }.frame(width: 8, height: 8) }
        }
    }

    private func bigDot(_ point: DaySeries.Known) -> some ChartContent {
        PointMark(x: .value("Tag", point.date), y: .value(name, point.value))
            .symbol { Circle().fill(tone(point.value)).overlay { Circle().strokeBorder(Theme.text, lineWidth: 2) }.frame(width: 13, height: 13) }
    }

    @ChartContentBuilder private var averageLine: some ChartContent {
        if let average = mean {
            RuleMark(y: .value("Durchschnitt", average)).foregroundStyle(ramp.end).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
    }

    /// Eigene Marke ganz vorn, damit Linie und Punkte die Kapsel nicht schneiden.
    @ChartContentBuilder private func averageLabel(_ spot: LabelSpot?) -> some ChartContent {
        if let average = mean { RuleMark(y: .value("Durchschnitt", average)).foregroundStyle(Color.clear).meanCapsule(spot, text(average), ramp.middle) }
    }
}

/// 14 Tage eines Werts mit Auswahl per Finger und Verweis auf den langen Verlauf.
struct TwoWeekSection: View {
    let title: String, ramp: Ramp
    var metric: TrendMetric?
    /// Wächst der Wert über den Tag, zählt der laufende Tag nicht zum Durchschnitt.
    var grows = false
    var text: (Double) -> String = { Format.number($0) }
    let value: (DayReport) -> Double?
    @Environment(AppModel.self) private var model
    @Environment(\.cardSurface) private var surface
    @State private var selection: Date?

    var body: some View {
        let own = metric.map { (metric: TrendMetric) in { (day: DayKey) -> ClosedRange<Double>? in metric.usualRange(on: day, model: model) } }
        let series = model.series(grows: grows, value: { (day: DayKey) in model.report(day).flatMap(value) }, band: own)
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader(title) { if let metric { TrendLink(metric: metric) } }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if series.count < 2 {
                    Text.ganz("Ab dem zweiten Tag mit Werten siehst du hier deinen Verlauf.").font(.subheadline).foregroundStyle(Theme.textSoft)
                } else {
                    readout(series)
                    DayLine(name: title, series: series, ramp: ramp, surface: surface.fill, text: text, selection: $selection)
                    if series.points.last?.band != nil {
                        Text.ganz("Das Band zeigt deinen üblichen Bereich.").font(.footnote).foregroundStyle(Theme.textFaint)
                    }
                }
            }
            .glassCard()
        }
    }

    private func readout(_ series: DaySeries) -> some View {
        guard let pick = series.point(at: selection) else {
            return ChartReadout(caption: "Durchschnitt", value: series.average.map(text) ?? "–")
        }
        return ChartReadout(caption: HeuteText.shortDay(pick.date), value: pick.value.map(text) ?? "keine Daten")
    }
}
