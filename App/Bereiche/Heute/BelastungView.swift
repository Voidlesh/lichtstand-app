import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct BelastungView: View {
    @Environment(AppModel.self) private var model
    @State private var metric = LoadMetric.load

    var body: some View {
        let workouts = model.record(model.selectedDay)?.workouts ?? []
        let series = Dictionary(uniqueKeysWithValues: LoadMetric.allCases.map { ($0, $0.series(model)) })
        let hasValues = series.values.contains { $0.count > 0 }
        // Zur Auswahl steht nur, was es in den Daten gibt, dazu immer die gewählte Kennzahl.
        let shown = LoadMetric.allCases.filter { $0 == metric || (series[$0]?.count ?? 0) > 0 }
        DetailPage(title: "Belastung", look: .glow(Theme.load), about: about) {
            if !hasValues {
                EmptyNote(symbol: "flame", title: "Keine Belastung berechnet", text: "Dafür braucht Lichtstand Puls, Schritte oder ein Training von diesem Tag.")
            } else {
                if let line = series[metric] {
                    LoadOverview(load: model.selected?.load, day: model.selectedDay, shown: shown, series: line, metric: $metric)
                }
                cards(series)
            }
            if !workouts.isEmpty { workoutSection(workouts) }
            if let load = model.selected?.load {
                LoadCurve(load: load, day: model.selectedDay)
                ZoneSection(minutes: load.zoneMinutes, workouts: workouts)
                ShareSection(load: load)
            }
        }
    }

    private var about: [String] {
        ["Der Wert wächst über den Tag. Er zählt, was dein Herz, deine Muskeln und dein Alltag dir abverlangen.",
         "Je höher er steht, desto mehr Anstrengung braucht jeder weitere Punkt. 100 % erreichst du nur an außergewöhnlichen Tagen.",
         "Der Zielbereich richtet sich nach deiner Erholung und nach dem, was du zuletzt gewohnt warst. Bei niedriger Erholung oder mehreren auffälligen Nachtwerten gibt es nur eine Obergrenze.",
         "Das Band im Verlauf zeigt bei der Belastung den Zielbereich jedes Tags, bei den anderen Werten deinen üblichen Bereich aus den 60 Tagen davor."]
    }

    private func cards(_ series: [LoadMetric: DaySeries]) -> some View {
        VStack(spacing: Abstand.card) {
            ForEach(LoadMetric.allCases.filter { $0 != .load }, id: \.self) { (item: LoadMetric) in
                if let line = series[item], line.count > 0 {
                    NavigationLink { item.page } label: { LoadMetricCard(metric: item, series: line) }.buttonStyle(.card)
                }
            }
        }
    }

    private func workoutSection(_ workouts: [Workout]) -> some View {
        CardSection(title: "Trainings") {
            ForEach(workouts) { (workout: Workout) in
                NavigationLink { TrainingDetailView(workout: workout) } label: { WorkoutLine(workout: workout) }.buttonStyle(.card)
            }
        }
    }
}

// MARK: Kennzahlen

enum LoadMetric: CaseIterable, Hashable {
    case load, exercise, pulse, energy, steps

    /// `nil` beim Tagespuls: Er hat eine eigene Seite statt eines langen Verlaufs.
    var trend: TrendMetric? {
        switch self { case .load: .load; case .exercise: .exerciseMinutes; case .pulse: nil; case .energy: .activeEnergy; case .steps: .steps }
    }
    var name: String { trend?.name ?? "Puls am Tag" }
    var symbol: String { trend?.symbol ?? "heart.fill" }
    /// Diese Werte sammeln sich über den Tag an.
    var grows: Bool { self != .pulse }
    var unit: String? { switch self { case .load: "%"; case .pulse: "S/min"; case .energy: "kcal"; case .exercise, .steps: nil } }

    func number(_ value: Double) -> String { self == .exercise ? Format.duration(value) : Format.number(value) }
    func text(_ value: Double) -> String { number(value) + (unit.map { " \($0)" } ?? "") }

    @MainActor func series(_ model: AppModel) -> DaySeries {
        switch self {
        case .load:
            return model.series(grows: true) { model.report($0)?.load?.score } band: { model.report($0)?.load?.target.range }
        case .pulse: return model.series { model.dayPulse($0) }
        case .exercise, .energy, .steps:
            return model.series(grows: true) { (day: DayKey) in trend?.value(report: model.report(day), record: model.record(day)) } band: { trend?.usualRange(on: $0, model: model) }
        }
    }
    @MainActor @ViewBuilder var page: some View { if let trend { VerlaufView(metric: trend) } else { PulsView() } }
}

extension DaySeries {
    /// Lage des letzten Tags in Worten. Läuft der Tag noch, ist „darunter“ kein Befund.
    func position(_ metric: LoadMetric) -> (text: String, standing: Standing)? {
        guard let last = points.last else { return nil }
        guard let value = last.value else { return ("Keine Messung", .unknown) }
        guard let band = last.band else { return ("Dein Bereich entsteht noch", .unknown) }
        if value < band.lowerBound { return metric.grows && last.day == .today ? ("Der Tag läuft noch", .unknown) : ("Unter deinem Bereich", .okay) }
        if let trend = metric.trend { return trend.standing(value, in: band) }
        return value > band.upperBound ? ("Über deinem Bereich", .attention) : ("Üblicher Bereich", .good)
    }
}

private struct LoadMetricCard: View {
    let metric: LoadMetric, series: DaySeries
    var body: some View {
        let last = series.points.last, position = series.position(metric)
        MetricCard(symbol: metric.symbol, title: metric.name, value: last?.value.map { metric.number($0) } ?? "–", unit: last?.value == nil ? nil : metric.unit,
                   status: position?.text, standing: position?.standing ?? .unknown, values: series.points.map(\.value), band: last?.band, color: Theme.load)
    }
}

// MARK: Kopf

/// Großer Wert, Ziel, Auswahl der Kennzahl und der Verlauf über 14 Tage.
private struct LoadOverview: View {
    let load: LoadReport?, day: DayKey, shown: [LoadMetric], series: DaySeries
    @Binding var metric: LoadMetric
    @State private var selection: Date?

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: Theme.Space.m) { figure.fixedSize(); Spacer(minLength: 0); aim(.trailing).fixedSize() }
                VStack(alignment: .leading, spacing: Theme.Space.s) { figure; aim(.leading) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if shown.count > 1 {
                PillPicker(shown, selection: $metric) { $0.name }
            }
            if series.count > 0 {
                DayLine(name: metric.name, series: series, ramp: .load, bounds: bounds, marks: marks, surface: Theme.page, height: 236, namesMean: true,
                        text: { metric.text($0) }, selection: $selection)
            } else {
                Text.ganz("In diesen 14 Tagen gibt es dazu keine Werte.").font(.subheadline).foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, minHeight: 120)
            }
            NavigationLink { metric.page } label: {
                HStack(spacing: 6) { Text.ganz(metric.trend == nil ? "Verlauf des Tages öffnen" : "Längeren Verlauf öffnen"); Image(systemName: "arrow.right").accessibilityHidden(true) }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft)
            }
            .buttonStyle(TextButtonStyle(alignment: .trailing)).frame(maxWidth: .infinity, alignment: .trailing).padding(.vertical, -Theme.Space.s)
        }
        .onChange(of: metric) { selection = nil }
    }

    // MARK: Zahl und Ziel

    private var picked: DaySeries.Point? { series.point(at: selection) }

    private var figure: some View {
        let value = (picked ?? series.points.last)?.value
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text.ganz(value.map { metric.number($0) } ?? "–").scaledFigure(33, relativeTo: .largeTitle).foregroundStyle(Theme.text).contentTransition(.numericText())
                if value != nil, let unit = metric.unit { Text.ganz(unit).scaledFigure(20).foregroundStyle(Theme.text) }
            }
            Text.ganz(stamp).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
        .accessibilityElement(children: .combine)
    }
    private var stamp: String {
        if let picked { return HeuteText.shortDay(picked.date) }
        guard metric == .load, day == .today, let last = load?.curve.last else { return metric.name }
        return "Stand \(Format.clock(last.date))"
    }

    /// Rechts das Ziel der Belastung oder der übliche Bereich der Kennzahl.
    private func aim(_ side: HorizontalAlignment) -> some View {
        let position = metric == .load ? loadPosition : series.position(metric)
        return VStack(alignment: side, spacing: 2) {
            if let position {
                Text.ganz(position.text).font(.subheadline.weight(.semibold)).foregroundStyle(position.standing == .okay ? Theme.textSoft : Theme.color(position.standing))
            }
            if let range { Text.ganz(range).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
        }
        .accessibilityElement(children: .combine)
    }
    private var loadPosition: (text: String, standing: Standing)? {
        guard let load else { return ("Noch nicht berechnet", .unknown) }
        switch load.targetPosition {
        case .above: return (load.isLimitOnly ? "Über der Grenze" : "Über dem Ziel", .attention)
        case .within: return (load.isLimitOnly ? "Im Rahmen" : "Im Zielbereich", .good)
        case .below:
            guard day == .today else { return ("Unter dem Ziel", .okay) }
            let missing = Int(load.targetLow.rounded() - load.score.rounded())
            return (missing == 1 ? "Noch 1 Punkt" : "Noch \(missing) Punkte", .okay)
        }
    }
    private var range: String? {
        if metric == .load { return load.map { "\($0.target.text) %" } }
        guard let band = series.points.last?.band else { return nil }
        return "Üblich \(metric.number(band.lowerBound)) bis \(metric.text(band.upperBound))"
    }

    // MARK: Skala

    private var bounds: ClosedRange<Double> { metric == .load ? 0...100 : series.bounds(fromZero: metric.grows) }
    /// Bei der Belastung stehen rechts die Grenzen des Ziels, sonst glatte Werte.
    private var marks: [Double] {
        guard metric == .load else { return DaySeries.marks(bounds) }
        guard let target = load?.target else { return [0, 50, 100] }
        let edges = [target.low, target.high].filter { $0 > 0 && $0 < 90 }
        return (edges.count == 2 && edges[1] - edges[0] < 8 ? [edges[1]] : edges) + [100]
    }
}

private struct WorkoutLine: View {
    let workout: Workout

    private var detail: String {
        var parts = ["\(Format.clock(workout.start))", Format.duration(workout.minutes)]
        if let kcal = workout.energyKcal { parts.append("\(Format.number(kcal)) kcal") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ActivityDot(.done(symbol: workout.kind.symbol, color: workout.kind.isStrength ? Theme.strength : Theme.accent), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(workout.title ?? workout.kind.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz(detail).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Tageskurve mit dem Zielbereich als Band.
private struct LoadCurve: View {
    let load: LoadReport, day: DayKey
    @State private var selection: Date?

    var body: some View {
        CardSection(title: "Verlauf des Tages") {
            if load.curve.count < 2 {
                Text.ganz("Die Kurve erscheint, sobald der Tag ein paar Stunden Daten hat.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                let pick = load.curve.nearest(to: selection)
                ChartReadout(caption: pick.map { "Um \(Format.clock($0.date))" } ?? (day == .today ? "Stand \(Format.clock(load.curve.last?.date ?? day.start()))" : "Am Tagesende"),
                             value: "\(Format.number(pick?.value ?? load.score)) %")
                chart(pick)
                Text.ganz(load.isLimitOnly ? "Das helle Band endet an deiner Obergrenze." : "Das helle Band ist dein Zielbereich.").font(.footnote).foregroundStyle(Theme.textFaint)
            }
        }
    }

    private func chart(_ pick: Sample?) -> some View {
        Chart {
            RectangleMark(xStart: .value("Von", day.interval.lowerBound), xEnd: .value("Bis", day.interval.upperBound),
                          yStart: .value("Unten", load.targetLow), yEnd: .value("Oben", load.targetHigh))
                .foregroundStyle(Theme.load.opacity(0.14))
            ForEach(load.curve, id: \.date) { (s: Sample) in
                AreaMark(x: .value("Zeit", s.date), y: .value("Belastung", s.value))
                    .foregroundStyle(LinearGradient(colors: [Theme.load.opacity(0.26), Theme.load.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            ForEach(load.curve, id: \.date) { (s: Sample) in
                LineMark(x: .value("Zeit", s.date), y: .value("Belastung", s.value))
                    .foregroundStyle(LinearGradient(colors: Ramp.load.colors, startPoint: .bottom, endPoint: .top)).alignsMarkStylesWithPlotArea()
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
            }
            selectionMark(pick)
        }
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selection)
        .hourAxis(day.interval).valueAxis([0, 50, 100])
        .frame(height: 200)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("Belastung im Tagesverlauf, zuletzt \(Format.number(load.score)) Prozent, \(load.target.text) Prozent")
    }
}

/// Woher die Belastung kommt.
private struct ShareSection: View {
    let load: LoadReport

    private struct Share: Identifiable { let id: String, points: Double, color: Color, note: String }

    private var shares: [Share] {
        [Share(id: "Herz-Kreislauf", points: load.cardio, color: Ramp.load.end, note: "Training mit erhöhtem Puls"),
         Share(id: "Muskeln", points: load.muscular, color: Ramp.load.middle, note: "Sätze und Gewichte"),
         Share(id: "Alltag", points: load.everyday, color: Ramp.load.start, note: "Schritte und Bewegung nebenbei")]
    }

    var body: some View {
        let total = shares.reduce(0) { $0 + $1.points }
        CardSection(title: "So setzt sich der Wert zusammen") {
            if total <= 0 {
                Text.ganz("Bisher ist noch keine messbare Belastung dazugekommen.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                bar(total)
                ForEach(shares) { (share: Share) in row(share, total: total) }
            }
        }
    }

    private func bar(_ total: Double) -> some View {
        let visible = shares.filter { $0.points > 0 }
        return GeometryReader { (geo: GeometryProxy) in
            let room = geo.size.width - CGFloat(max(visible.count - 1, 0)) * 3
            HStack(spacing: 3) {
                ForEach(visible) { (share: Share) in
                    Capsule().fill(share.color).frame(width: max(0, room * CGFloat(share.points / total)))
                }
            }
        }
        .frame(height: 12).accessibilityHidden(true)
    }

    private func row(_ share: Share, total: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Circle().fill(share.color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(share.id).font(.subheadline).foregroundStyle(Theme.text)
                Text.ganz(share.note).font(.footnote).foregroundStyle(Theme.textFaint)
            }
            Spacer()
            Text.ganz(Format.percent(share.points / total)).font(.body.monospacedDigit()).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ZoneSection: View {
    let minutes: [Double], workouts: [Workout]

    /// Nennt den Grund, wenn es ein Training gab, aber keine Zonen.
    private var emptyText: String {
        guard !workouts.isEmpty, workouts.allSatisfy(\.heartRate.isEmpty) else { return "An diesem Tag ist keine Zeit in Pulszonen aufgezeichnet." }
        let single = workouts.count == 1
        if workouts.allSatisfy(\.isManual) {
            return "\(single ? "Dein Training wurde" : "Deine Trainings wurden") ohne Uhr eingetragen. Ohne Pulsmessung gibt es keine Zonen, für die Belastung zählen Dauer und Anstrengung."
        }
        if workouts.contains(where: { $0.recordedAverageHeartRate != nil }) { return "Dein Puls lag im Training unter Zone 1." }
        return "Zu \(single ? "deinem Training" : "deinen Trainings") gibt es keine Pulsmessung, deshalb fehlen die Zonen."
    }

    var body: some View {
        let longest = minutes.max() ?? 0
        CardSection(title: "Zeit in Pulszonen") {
            if longest <= 0 {
                Text.ganz(emptyText).font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                ForEach(Array(minutes.prefix(5).enumerated()), id: \.offset) { (index: Int, value: Double) in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text.ganz(TrainingText.zone(index + 1)).foregroundStyle(Theme.text)
                            Spacer()
                            Text.ganz(Format.duration(value)).foregroundStyle(Theme.textSoft)
                        }
                        .font(.subheadline.monospacedDigit())
                        LevelBar(value: value / longest, color: Theme.zone(index))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
