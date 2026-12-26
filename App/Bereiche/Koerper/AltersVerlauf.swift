import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI
import UniformTypeIdentifiers

/// Biologisches Alter Woche für Woche neben dem Kalenderalter.
struct AltersVerlaufView: View {
    let report: BioAgeReport
    @State private var touched: Date?

    private var selected: Sample? {
        guard let touched else { return nil }
        return report.history.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) }
    }
    /// Kalenderalter an einem früheren Tag.
    private func calendarAge(_ date: Date) -> Double { report.chronological - report.asOf.start().timeIntervalSince(date) / (365.2425 * 86_400) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let shown = selected ?? report.history.last { header(shown) }
                chart.frame(height: 260)
                legend
                Text.ganz("Lichtstand rechnet jeden Montag neu und schaut dabei auf die vier Wochen davor. Kleine Sprünge sind normal, achte auf die Richtung über mehrere Wochen.")
                    .font(.subheadline).lineSpacing(3).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).glassCard()
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.accent)
        .navigationTitle("Biologisches Alter").navigationBarTitleDisplayMode(.inline)
    }

    private func header(_ sample: Sample) -> some View {
        let delta = sample.value - calendarAge(sample.date)
        return HStack(alignment: .bottom, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text.ganz(Format.number(sample.value, digits: 1)).scaledFigure(32, relativeTo: .largeTitle).foregroundStyle(Theme.text)
                Text.ganz(KoerperText.date(DayKey(sample.date))).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            Spacer(minLength: 0)
            Text.ganz(AltersText.sentence(delta)).font(.subheadline.weight(.semibold)).foregroundStyle(AltersText.color(delta)).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var period: ClosedRange<Date> {
        let first = report.history.first?.date ?? report.asOf.start(), last = report.history.last?.date ?? report.asOf.start()
        return first...max(last, first.addingTimeInterval(86_400))
    }

    private var bounds: ClosedRange<Double> {
        let values = report.history.map(\.value) + [calendarAge(period.lowerBound), calendarAge(period.upperBound)]
        return (values.min() ?? 0) - 1...(values.max() ?? 1) + 1
    }

    private var chart: some View {
        Chart {
            ForEach([period.lowerBound, period.upperBound], id: \.self) { date in
                LineMark(x: .value("Woche", date), y: .value("Alter", calendarAge(date)), series: .value("Reihe", "Kalenderalter"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4])).foregroundStyle(Theme.textSoft)
            }
            ForEach(report.history, id: \.date) { sample in
                LineMark(x: .value("Woche", sample.date), y: .value("Alter", sample.value), series: .value("Reihe", "Biologisches Alter"))
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(Theme.accent)
            }
            if let shown = selected ?? report.history.last {
                PointMark(x: .value("Woche", shown.date), y: .value("Alter", shown.value)).symbolSize(110).foregroundStyle(Theme.text)
                PointMark(x: .value("Woche", shown.date), y: .value("Alter", shown.value)).symbolSize(54).foregroundStyle(Theme.accent)
            }
        }
        .chartYScale(domain: bounds)
        .chartXSelection(value: $touched)
        .dateAxis(period)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let number = value.as(Double.self) { Text.ganz(Format.number(number)).foregroundStyle(Theme.textFaint) } }
            }
        }
        .chartLegend(.hidden)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityLabel("Verlauf des biologischen Alters über \(report.history.count) Wochen")
        .accessibilityValue("Zuerst \(Format.number(report.history.first?.value ?? report.biological, digits: 1)), zuletzt \(Format.number(report.biological, digits: 1))")
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.l) { legendItems }
            VStack(alignment: .leading, spacing: Theme.Space.xs) { legendItems }
        }
        .font(.caption).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
    }
    @ViewBuilder private var legendItems: some View {
        HStack(spacing: 6) { Capsule().fill(Theme.accent).frame(width: 16, height: 3); Text.ganz("Biologisches Alter") }
        HStack(spacing: 6) { HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(Theme.textSoft).frame(width: 4, height: 1.5) } }; Text.ganz("Kalenderalter") }
    }
}

// MARK: Teilen

/// Fertig gezeichnete Karte zum Weitergeben. Enthält nur Zahl, Unterschied, Datum und den Namen der App.
struct AltersBild: Transferable {
    let png: Data, image: Image

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }.suggestedFileName("Biologisches Alter.png")
    }

    @MainActor init?(_ report: BioAgeReport, isDemo: Bool) {
        let renderer = ImageRenderer(content: AltersBildKarte(report: report, isDemo: isDemo).environment(\.colorScheme, .dark))
        renderer.scale = 3
        guard let picture = renderer.uiImage, let data = picture.pngData() else { return nil }
        png = data; image = Image(uiImage: picture)
    }
}

private struct AltersBildKarte: View {
    let report: BioAgeReport, isDemo: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text.ganz("Biologisches Alter").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.text)
            Text.ganz("Zum \(KoerperText.date(report.asOf))").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textSoft)
            Text.ganz(Format.number(report.biological, digits: 1)).font(.figure(76)).foregroundStyle(Theme.text).padding(.top, 26)
            Text.ganz(AltersText.sentence(report.delta)).font(.system(size: 18, weight: .semibold)).foregroundStyle(AltersText.color(report.delta))
            Spacer(minLength: 0)
            Text.ganz(isDemo ? "Lichtstand, Beispieldaten" : "Lichtstand").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textSoft)
        }
        .padding(.vertical, 34).frame(width: 390, height: 460)
        .background(alignment: .bottom) { AltersBogen(chronological: report.chronological, biological: report.biological).padding(.bottom, 66) }
        .background { BioHimmel() }
    }
}
