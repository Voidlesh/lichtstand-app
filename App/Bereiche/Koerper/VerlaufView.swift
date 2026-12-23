import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Verlauf eines Werts über 1, 3, 6 oder 12 Monate.
struct VerlaufView: View {
    enum Span: Int, CaseIterable, Identifiable {
        case month = 30, quarter = 91, half = 182, year = 365
        var id: Int { rawValue }
        var label: String { switch self { case .month: "1 M"; case .quarter: "3 M"; case .half: "6 M"; case .year: "12 M" } }
        var spoken: String { switch self { case .month: "1 Monat"; case .quarter: "3 Monate"; case .half: "6 Monate"; case .year: "12 Monate" } }
    }

    let metric: TrendMetric
    @Environment(AppModel.self) private var model
    @State private var span: Span = .month

    init(metric: TrendMetric) { self.metric = metric }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                title
                Picker("Zeitraum", selection: $span) {
                    ForEach(Span.allCases) { item in Text(item.label).accessibilityLabel(item.spoken).tag(item) }
                }
                .pickerStyle(.segmented)
                content
            }
            .padding(Theme.Space.l)
        }
        .nightBackground(metric.color)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh() }
    }

    /// Der Kurzname passt in eine Zeile, der volle Name steht darunter, wenn er mehr sagt.
    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(metric.shortName).font(.pageTitle).foregroundStyle(Theme.text).minimumScaleFactor(0.7)
            if metric.shortName != metric.name { Text(metric.name).font(.subheadline).foregroundStyle(Theme.textSoft) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore).accessibilityLabel(metric.name).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var content: some View {
        let series = TrendSeries(metric, days: span.rawValue, model: model)
        if case .failed(let reason) = model.phase, series.points.isEmpty {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Daten konnten nicht geladen werden", text: reason, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if series.points.isEmpty, model.isRefreshing {
            ProgressView("Daten werden geladen").foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, minHeight: 240)
        } else if series.points.isEmpty {
            EmptyNote(symbol: metric.symbol, title: "Keine Werte in diesem Zeitraum", text: metric.missingHint)
        } else {
            VerlaufChart(metric: metric, series: series, span: span).id(span)
            VerlaufKennzahlen(metric: metric, series: series)
            note
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(metric.explanation)
            if let medical = metric.medicalNote { Text(medical) }
            if metric.needsFullDay { Text("Der heutige Tag läuft noch und zählt erst ab morgen mit.") }
            if span.rawValue > model.data.settings.historyDays && !model.data.settings.demoMode {
                Text("Lichtstand liest zurzeit \(model.data.settings.historyDays) Tage aus Apple Health. Mehr kannst du in den Einstellungen wählen.")
            }
        }
        .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.Space.xs)
    }
}

/// Diagramm mit Auswahl per Finger. Eigene Ansicht, damit das Ziehen nur sie neu zeichnet.
private struct VerlaufChart: View {
    let metric: TrendMetric, series: TrendSeries, span: VerlaufView.Span
    @State private var touched: Date?

    private var selected: TrendPoint? {
        guard let touched else { return nil }
        return series.points.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            readout
            chart.frame(height: 240)
            legend
        }
        .glassCard()
    }

    @ViewBuilder private var readout: some View {
        if let point = selected ?? series.points.last {
            VStack(alignment: .leading, spacing: 2) {
                Text(KoerperText.weekdayDate(point.day)).font(.footnote).foregroundStyle(Theme.textSoft)
                Text(metric.text(point.value, lower: point.lower)).scaledFigure(30, relativeTo: .title).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                Text("7-Tage-Mittel \(metric.text(point.average, lower: point.lowerAverage))").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var bounds: ClosedRange<Double> {
        let low = series.points.compactMap(\.lower).min() ?? series.lowest?.value ?? 0, high = series.highest?.value ?? 1
        let room = max((high - low) * 0.15, metric.noticeableDifference)
        let floor = low >= 0 ? max(0, low - room) : low - room
        return floor...(high + room)
    }

    /// Der ganze gewählte Zeitraum, auch wenn am Anfang Werte fehlen. Mittag, weil die Punkte dort stehen.
    private var period: ClosedRange<Date> {
        let last = metric.needsFullDay ? DayKey.today.adding(-1) : DayKey.today
        let noon: TimeInterval = 43_200
        return last.adding(1 - span.rawValue).start().addingTimeInterval(noon)...last.start().addingTimeInterval(noon)
    }

    /// Der Blutdruck hat zwei Kurven, dafür keine Durchschnittslinie.
    private var hasPair: Bool { series.lowerMean != nil }

    @ChartContentBuilder private var lowerMarks: some ChartContent {
        ForEach(series.points) { point in
            if let lower = point.lower {
                PointMark(x: .value("Tag", point.date), y: .value("Unterer Wert", lower))
                    .symbolSize(span == .month ? 22 : 9).foregroundStyle(Theme.sleep.opacity(0.38))
            }
            if let average = point.lowerAverage {
                LineMark(x: .value("Tag", point.date), y: .value("7-Tage-Mittel", average), series: .value("Reihe", "Unterer Wert"))
                    .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.sleep)
            }
        }
    }

    private var chart: some View {
        Chart {
            if !hasPair, let mean = series.mean {
                RuleMark(y: .value("Durchschnitt", mean))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4])).foregroundStyle(Theme.textFaint)
            }
            ForEach(series.points) { point in
                PointMark(x: .value("Tag", point.date), y: .value("Wert", point.value))
                    .symbolSize(span == .month ? 22 : 9).foregroundStyle(metric.color.opacity(0.38))
            }
            ForEach(series.points) { point in
                LineMark(x: .value("Tag", point.date), y: .value("7-Tage-Mittel", point.average), series: .value("Reihe", "Wert"))
                    .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(metric.color)
            }
            lowerMarks
            if let selected {
                RuleMark(x: .value("Auswahl", selected.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.textSoft)
                PointMark(x: .value("Auswahl", selected.date), y: .value("Wert", selected.value)).symbolSize(70).foregroundStyle(Theme.text)
                if let lower = selected.lower {
                    PointMark(x: .value("Auswahl", selected.date), y: .value("Unterer Wert", lower)).symbolSize(70).foregroundStyle(Theme.text)
                }
            }
        }
        .chartYScale(domain: bounds)
        .chartXSelection(value: $touched)
        .dateAxis(period)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(metric.axisText(number)).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .chartLegend(.hidden)
        .accessibilityLabel("Verlauf \(metric.name), \(span.spoken)")
        .accessibilityValue(spokenSummary)
    }

    private var spokenSummary: String {
        guard let mean = series.mean, let low = series.lowest, let high = series.highest else { return "keine Werte" }
        return "Durchschnitt \(metric.text(mean, lower: series.lowerMean)), niedrigster Wert \(metric.text(low.value, lower: low.lower)), höchster Wert \(metric.text(high.value, lower: high.lower))"
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.l) { legendItems }
            VStack(alignment: .leading, spacing: Theme.Space.xs) { legendItems }
        }
        .font(.caption).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        HStack(spacing: 6) { Capsule().fill(metric.color).frame(width: 16, height: 3); Text(hasPair ? "Systolisch, 7-Tage-Mittel" : "7-Tage-Mittel") }
        if hasPair { HStack(spacing: 6) { Capsule().fill(Theme.sleep).frame(width: 16, height: 3); Text("Diastolisch, 7-Tage-Mittel") } }
        HStack(spacing: 6) { Circle().fill(metric.color.opacity(0.45)).frame(width: 6, height: 6); Text("Tageswert") }
        if !hasPair { HStack(spacing: 6) { Rectangle().fill(Theme.textFaint).frame(width: 14, height: 1); Text("Durchschnitt") } }
    }
}

private struct VerlaufKennzahlen: View {
    let metric: TrendMetric, series: TrendSeries

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            row("Durchschnitt", series.mean.map { metric.text($0, lower: series.lowerMean) } ?? "–")
            Divider().overlay(Theme.line)
            changeRow
            Divider().overlay(Theme.line)
            extremes
        }
        .glassCard()
    }

    private func row(_ label: String, _ value: String, detail: String? = nil, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ValueLine(label, value, color: color)
            if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.textFaint) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var changeRow: some View {
        if let change = series.change, let before = series.previousMean {
            let small = max(abs(change), abs(series.lowerChange ?? 0)) < metric.noticeableDifference
            row("Zum Zeitraum davor", small ? "unverändert" : metric.differenceText(change, lower: series.lowerChange),
                detail: "Davor im Schnitt \(metric.text(before, lower: series.previousLowerMean))" + (small ? "" : judgement(change)), color: small ? Theme.text : changeColor(change))
        } else {
            row("Zum Zeitraum davor", "–", detail: "Kein Vergleich möglich, dafür gibt es zu wenige Werte.")
        }
    }

    private func isBetter(_ change: Double) -> Bool? {
        switch metric.direction { case .higher: change > 0; case .lower: change < 0; case .none: nil }
    }
    private func judgement(_ change: Double) -> String { isBetter(change).map { $0 ? " · günstigere Richtung" : " · ungünstigere Richtung" } ?? "" }
    private func changeColor(_ change: Double) -> Color { isBetter(change).map { $0 ? Theme.good : Theme.attention } ?? Theme.text }

    @ViewBuilder private var extremes: some View {
        if let high = series.highest, let low = series.lowest {
            switch metric.direction {
            case .higher: row("Bestwert", metric.text(high.value), detail: KoerperText.date(high.day))
            case .lower: row("Bestwert", metric.text(low.value), detail: KoerperText.date(low.day))
            case .none:
                row("Höchster Wert", metric.text(high.value, lower: high.lower), detail: KoerperText.date(high.day))
                Divider().overlay(Theme.line)
                row("Niedrigster Wert", metric.text(low.value, lower: low.lower), detail: KoerperText.date(low.day))
            }
        }
    }
}

/// Kleiner Kurvenverlauf für Listen.
struct MiniVerlauf: View {
    let values: [Double], color: Color
    var body: some View {
        MiniVerlaufShape(values: values)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .accessibilityHidden(true)
    }
}

private struct MiniVerlaufShape: Shape {
    let values: [Double]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else { return path }
        let spread = high - low
        for (index, value) in values.enumerated() {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let y = spread > 0 ? rect.maxY - rect.height * CGFloat((value - low) / spread) : rect.midY
            if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}
