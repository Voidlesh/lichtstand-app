import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Verlauf eines Werts über 1, 3, 6 oder 12 Monate.
struct VerlaufView: View {
    enum Span: Int, CaseIterable, Identifiable {
        case month = 30, quarter = 91, half = 182, year = 365
        var id: Int { rawValue }
        var label: String { switch self { case .month: "1 Monat"; case .quarter: "3 Monate"; case .half: "6 Monate"; case .year: "12 Monate" } }
    }

    let metric: TrendMetric
    @Environment(AppModel.self) private var model
    @State private var span: Span = .month
    @State private var showsInfo = false

    init(metric: TrendMetric) { self.metric = metric }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) { content }.padding(Theme.Space.l)
        }
        .pageBackground(metric.color)
        .navigationTitle(metric.shortName).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Erklärung", systemImage: "info") { showsInfo = true } } }
        .sheet(isPresented: $showsInfo) { VerlaufErklaerung(metric: metric) }
        .refreshable { await model.refresh() }
    }

    @ViewBuilder private var content: some View {
        let series = TrendSeries(metric, days: span.rawValue, model: model)
        if case .failed(let reason) = model.phase, series.points.isEmpty {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Daten konnten nicht geladen werden", text: reason, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        } else if series.points.isEmpty, model.isRefreshing {
            ProgressView(ganz: "Daten werden geladen").foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, minHeight: 240)
        } else if let last = series.points.last {
            LoadFailureNote()
            VerlaufDiagramm(metric: metric, series: series, last: last, range: metric.usualRange(on: last.day, model: model), span: $span)
            VerlaufKennzahlen(metric: metric, series: series)
            note
        } else {
            PillPicker(Span.allCases, selection: $span) { $0.label }
            EmptyNote(symbol: metric.symbol, title: "Keine Werte in diesem Zeitraum", text: metric.missingHint)
        }
    }

    @ViewBuilder private var note: some View {
        let isShort = span.rawValue > model.data.settings.historyDays && !model.data.settings.demoMode
        if metric.medicalNote != nil || metric.needsFullDay || isShort {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                if let medical = metric.medicalNote { Text.ganz(medical) }
                if metric.needsFullDay { Text.ganz("Der heutige Tag läuft noch und zählt erst ab morgen mit.") }
                if isShort { Text.ganz("Lichtstand liest zurzeit \(model.data.settings.historyDays) Tage aus Apple Health. Mehr kannst du in den Einstellungen wählen.") }
            }
            .font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.Space.xs)
        }
    }
}

/// Was der Wert bedeutet und woher der Bereich kommt.
private struct VerlaufErklaerung: View {
    let metric: TrendMetric

    var body: some View {
        KoerperBlatt(title: metric.shortName) {
            part(metric.name, metric.explanation)
            if let medical = metric.medicalNote { part("Keine Bewertung", medical) } else {
                part("Üblicher Bereich", "Die farbige Fläche zeigt, wo deine Werte in den 60 Tagen davor meistens lagen. Sie entsteht ab fünf Werten und vergleicht dich nur mit dir selbst.")
            }
            part("7-Tage-Mittel", "Der Schnitt aus dem Tag und den sechs davor. Ab drei Monaten folgt ihm die Linie, damit einzelne Ausreißer nicht ablenken.")
        }
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text.ganz(title).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text.ganz(text).font(.subheadline).lineSpacing(3).foregroundStyle(Theme.textSoft)
        }
    }
}

/// Großer Wert, Zeitraum und Diagramm mit Auswahl per Finger. Eigene Ansicht, damit das Ziehen nur sie neu zeichnet.
private struct VerlaufDiagramm: View {
    let metric: TrendMetric, series: TrendSeries, last: TrendPoint, range: ClosedRange<Double>?
    @Binding var span: VerlaufView.Span
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: Date?
    @State private var measure = MeanMeasure()

    private var selected: TrendPoint? {
        guard let touched else { return nil }
        return series.points.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header
            PillPicker(VerlaufView.Span.allCases, selection: $span) { $0.label }
            chart.frame(height: 250)
            legend
        }
        .onChange(of: span) { touched = nil }
    }

    // MARK: Kopf

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: Theme.Space.m))
        let point = selected ?? last
        return layout {
            figure(point).frame(maxWidth: .infinity, alignment: .leading)
            side(point)
        }
    }

    private func figure(_ point: TrendPoint) -> some View {
        let shown = metric.parts(point.value, lower: point.lower)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text.ganz(shown.figure).scaledFigure(32, relativeTo: .largeTitle).foregroundStyle(Theme.text)
                if let unit = shown.unit { Text.ganz(unit).font(.title3.weight(.semibold)).foregroundStyle(Theme.textSoft) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            Text.ganz(dayText(point.day)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
        .accessibilityElement(children: .combine)
    }

    /// Rechts die Einordnung. Beim Ziehen steht dort das Mittel des gewählten Tags.
    @ViewBuilder private func side(_ point: TrendPoint) -> some View {
        if selected != nil {
            sideText("7-Tage-Mittel", metric.text(point.average, lower: point.lowerAverage))
        } else if let range {
            let place = metric.standing(point.value, in: range)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                StandingLabel(place.text, place.standing)
                Text.ganz("\(metric.parts(range.lowerBound, lower: nil).figure) bis \(metric.text(range.upperBound))").font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func sideText(_ title: String, _ value: String) -> some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text.ganz(value).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.text)
            Text.ganz(title).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
        .accessibilityElement(children: .combine)
    }

    private func dayText(_ day: DayKey) -> String { day == .today ? "Heute, \(KoerperText.date(day))" : KoerperText.weekdayDate(day) }

    // MARK: Diagramm

    private var bounds: ClosedRange<Double> {
        let low = min(series.points.compactMap(\.lower).min() ?? series.lowest?.value ?? 0, range?.lowerBound ?? .infinity)
        let high = max(series.highest?.value ?? 1, range?.upperBound ?? 0)
        let room = max((high - low) * 0.12, metric.noticeableDifference)
        return (low >= 0 ? max(0, low - room) : low - room)...(high + room)
    }

    /// Der ganze gewählte Zeitraum, auch wenn am Anfang Werte fehlen. Mittag, weil die Punkte dort stehen.
    private var period: ClosedRange<Date> {
        let end = metric.needsFullDay ? DayKey.today.adding(-1) : DayKey.today
        let noon: TimeInterval = 43_200
        return end.adding(1 - span.rawValue).start().addingTimeInterval(noon)...end.start().addingTimeInterval(noon)
    }

    /// Der Blutdruck hat zwei Kurven, dafür keine Durchschnittslinie.
    private var hasPair: Bool { series.lowerMean != nil }
    /// Ein Monat zeigt jeden Tag, längere Zeiträume das 7-Tage-Mittel mit blassen Tageswerten dahinter.
    private var showsDays: Bool { span == .month }

    private func tone(_ value: Double) -> Color { metric.ramp?.color(at: value / 100) ?? metric.color }

    private var chart: some View {
        Chart {
            bandMark
            if hasPair { curve(\.lower, \.lowerAverage, name: "Unterer Wert") { _ in Theme.sleep } }
            curve(\.shownValue, \.shownAverage, name: "Wert") { tone($0) }
            meanMark
            endMark
            selectionMarks
        }
        .chartYScale(domain: bounds)
        .chartXSelection(value: $touched)
        .dateAxis(period)
        .measuresMean(mean.map { metric.text($0) }, $measure)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text.ganz(metric.axisText(number)).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .chartLegend(.hidden)
        .sensoryFeedback(.selection, trigger: selected?.day)
        .accessibilityLabel("Verlauf \(metric.name), \(span.label)")
        .accessibilityValue(spokenSummary)
    }

    @ChartContentBuilder private var bandMark: some ChartContent {
        if let range {
            RectangleMark(xStart: .value("Von", period.lowerBound), xEnd: .value("Bis", period.upperBound),
                          yStart: .value("Unten", range.lowerBound), yEnd: .value("Oben", range.upperBound))
                .foregroundStyle(metric.color.opacity(0.12))
        }
    }

    @ChartContentBuilder
    private func curve(_ day: KeyPath<TrendPoint, Double?>, _ average: KeyPath<TrendPoint, Double?>, name: String, tone: @escaping (Double) -> Color) -> some ChartContent {
        let line: KeyPath<TrendPoint, Double?> = showsDays ? day : average
        if !showsDays { ForEach(marks(day)) { mark in PointMark(x: .value("Tag", mark.date), y: .value(name, mark.value)).symbolSize(8).foregroundStyle(tone(mark.value).opacity(0.38)) } }
        let shown: [Mark] = marks(line)
        let low: Double = shown.map(\.value).min() ?? 0, high: Double = shown.map(\.value).max() ?? 0
        let gradient = LinearGradient(colors: [tone(low), tone((low + high) / 2), tone(high)], startPoint: .bottom, endPoint: .top)
        ForEach(shown) { mark in
            LineMark(x: .value("Tag", mark.date), y: .value(name, mark.value), series: .value("Reihe", name))
                .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(gradient)
        }
        if showsDays {
            ForEach(marks(day)) { mark in
                PointMark(x: .value("Tag", mark.date), y: .value(name, mark.value)).symbol { HohlerPunkt(color: tone(mark.value)) }
            }
        }
    }

    private struct Mark: Identifiable { let date: Date, value: Double; var id: Date { date } }
    private func marks(_ path: KeyPath<TrendPoint, Double?>) -> [Mark] {
        series.points.compactMap { point in point[keyPath: path].map { Mark(date: point.date, value: $0) } }
    }

    private var mean: Double? { hasPair ? nil : series.mean }

    /// Ist im Diagramm kein Platz, bleibt die Linie. Die Zahl steht immer unter dem Diagramm in den Kennzahlen.
    private func meanPlace(_ mean: Double) -> MeanPlace {
        func samples(_ marks: [Mark]) -> [MeanMeasure.Sample] { marks.map { .init(date: $0.date, value: $0.value) } }
        let line: KeyPath<TrendPoint, Double?> = showsDays ? \.shownValue : \.shownAverage
        return measure.place(mean, in: period, bounds, isLarge: typeSize.isAccessibilitySize, points: samples(marks(\.shownValue)), curves: [samples(marks(line))])
    }

    @ChartContentBuilder private var meanMark: some ChartContent {
        if let mean {
            RuleMark(y: .value("Durchschnitt", mean))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(tone(mean))
                .meanCapsule(selected == nil ? meanPlace(mean).spot : nil, metric.text(mean), tone(mean))
        }
    }

    @ChartContentBuilder private var endMark: some ChartContent {
        let value = showsDays ? last.value : last.average
        PointMark(x: .value("Tag", last.date), y: .value("Letzter Wert", value)).symbolSize(110).foregroundStyle(Theme.text)
        PointMark(x: .value("Tag", last.date), y: .value("Letzter Wert", value)).symbolSize(54).foregroundStyle(tone(value))
    }

    @ChartContentBuilder private var selectionMarks: some ChartContent {
        if let selected {
            RuleMark(x: .value("Auswahl", selected.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.textSoft)
            PointMark(x: .value("Auswahl", selected.date), y: .value("Wert", selected.value)).symbolSize(70).foregroundStyle(Theme.text)
            if let lower = selected.lower {
                PointMark(x: .value("Auswahl", selected.date), y: .value("Unterer Wert", lower)).symbolSize(70).foregroundStyle(Theme.text)
            }
        }
    }

    private var spokenSummary: String {
        guard let mean = series.mean, let low = series.lowest, let high = series.highest else { return "keine Werte" }
        return "Durchschnitt \(metric.text(mean, lower: series.lowerMean)), niedrigster Wert \(metric.text(low.value, lower: low.lower)), höchster Wert \(metric.text(high.value, lower: high.lower))"
    }

    // MARK: Legende

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.l) { legendItems }
            VStack(alignment: .leading, spacing: Theme.Space.xs) { legendItems }
        }
        .font(.caption).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
    }

    @ViewBuilder private var legendItems: some View {
        let kind = showsDays ? "Tageswert" : "7-Tage-Mittel"
        key(metric.color, hasPair ? "Systolisch, \(kind)" : kind)
        if hasPair { key(Theme.sleep, "Diastolisch, \(kind)") }
        if range != nil { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(metric.color.opacity(0.25)).frame(width: 16, height: 10); Text.ganz("Üblicher Bereich") } }
    }
    private func key(_ color: Color, _ text: String) -> some View { HStack(spacing: 6) { Capsule().fill(color).frame(width: 16, height: 3); Text.ganz(text) } }
}

private extension TrendPoint {
    /// Dieselbe Kurvenfunktion zeichnet Pflichtwerte und den unteren Blutdruckwert.
    var shownValue: Double? { value }
    var shownAverage: Double? { average }
}

/// Punkt mit dunkler Mitte auf der Linie.
struct HohlerPunkt: View {
    let color: Color
    var body: some View { Circle().fill(Theme.page).overlay { Circle().strokeBorder(color, lineWidth: 1.8) }.frame(width: 7.5, height: 7.5) }
}

private struct VerlaufKennzahlen: View {
    let metric: TrendMetric, series: TrendSeries

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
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
            ValueLine(label, value, color: color).font(.subheadline.weight(.medium))
            if let detail { Text.ganz(detail).font(.footnote).foregroundStyle(Theme.textFaint) }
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
                row("Tiefster Wert", metric.text(low.value, lower: low.lower), detail: KoerperText.date(low.day))
            }
        }
    }
}
