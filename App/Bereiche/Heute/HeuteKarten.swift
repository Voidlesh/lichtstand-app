import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

// MARK: Hinweise

struct BriefingPager: View {
    let briefings: [Briefing]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: String?

    var body: some View {
        if !briefings.isEmpty {
            VStack(spacing: Theme.Space.m) {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Theme.Space.m) {
                        ForEach(briefings) { (item: Briefing) in
                            BriefingCard(briefing: item).containerRelativeFrame(.horizontal)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden).scrollClipDisabled()
                if briefings.count > 1 { dots }
            }
        }
    }

    private var index: Int { briefings.firstIndex { $0.id == current } ?? 0 }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(briefings.indices, id: \.self) { (i: Int) in
                Capsule().fill(i == index ? Theme.text : Theme.cardStrong).frame(width: i == index ? 16 : 6, height: 6)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hinweis \(index + 1) von \(briefings.count)")
    }
}

private struct BriefingCard: View {
    let briefing: Briefing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0

    /// Nur aufklappbar, wenn wirklich Text verborgen ist.
    private var canExpand: Bool { expanded || fullHeight > shownHeight + 1 }

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Image(systemName: symbol).font(.subheadline).foregroundStyle(color).accessibilityHidden(true)
                    Text(briefing.title).font(.headline).foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    if canExpand {
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.textFaint)
                            .rotationEffect(.degrees(expanded ? 180 : 0)).accessibilityHidden(true)
                    }
                }
                text
            }
            .multilineTextAlignment(.leading)
            .glassCard(interactive: canExpand)
        }
        .buttonStyle(.plain).allowsHitTesting(canExpand)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(briefing.title). \(briefing.text)")
    }

    private var text: some View {
        Text(briefing.text).font(.subheadline).foregroundStyle(Theme.textSoft)
            .lineLimit(expanded ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
            .background(alignment: .top) {
                Text(briefing.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    .hidden()
            }
    }

    private func toggle() {
        if reduceMotion { expanded.toggle() } else { withAnimation(.smooth(duration: 0.3)) { expanded.toggle() } }
    }

    private var symbol: String {
        switch briefing.topic {
        case .morning: "sun.horizon"
        case .sleep: "moon"
        case .recovery: "sun.max"
        case .load: "flame"
        case .stress: "waveform.path.ecg"
        case .vitals: "heart"
        case .training: "dumbbell"
        case .journal: "text.book.closed"
        }
    }
    private var color: Color {
        switch briefing.topic {
        case .sleep, .vitals: Theme.sleep
        case .load, .training: Theme.load
        case .morning, .recovery, .stress, .journal: Theme.recovery
        }
    }
}

// MARK: Stress und Energie

struct TodayPulseCards: View {
    let report: DayReport
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.m))
        layout {
            NavigationLink { StressView() } label: { stress }
            NavigationLink { EnergieView() } label: { energy }
        }
        .buttonStyle(.plain)
    }

    private var isToday: Bool { report.day == .today }
    /// Heute der letzte gemessene Wert, an vergangenen Tagen das Mittel.
    private var stressValue: Double? {
        guard let stress = report.stress else { return nil }
        return isToday ? stress.current ?? stress.curve.last?.value : stress.average
    }
    private var stressStamp: String {
        guard let stress = report.stress else { return "Noch keine Messung" }
        guard isToday, let updated = stress.updated else { return "Tagesmittel" }
        return "Stand \(Format.time(updated)) Uhr"
    }
    private var energyStamp: String {
        guard let last = report.energy?.curve.last else { return "Noch keine Messung" }
        return isToday ? "Stand \(Format.time(last.date)) Uhr" : "Am Tagesende"
    }

    private var stress: some View {
        PulseCard(title: "Stress", value: HeuteText.score(stressValue),
                  word: stressValue.map { StressLevel($0).name } ?? "keine Daten", stamp: stressStamp) {
            if let curve = report.stress?.curve, !curve.isEmpty { StressBlinds(curve: curve, day: report.day) } else { emptyChart }
        }
    }

    private var energy: some View {
        PulseCard(title: "Energie", value: HeuteText.score(report.energy?.current),
                  word: report.energy == nil ? "keine Daten" : "von 100",
                  stamp: energyStamp) {
            if let energy = report.energy, !energy.curve.isEmpty { EnergySpark(report: energy, day: report.day) } else { emptyChart }
        }
    }

    private var emptyChart: some View { Capsule().fill(Theme.line).frame(height: 1).frame(maxHeight: .infinity) }
}

private struct PulseCard<Graph: View>: View {
    let title: String, value: String, word: String, stamp: String
    @ViewBuilder let graph: () -> Graph

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textFaint)
            }
            graph().frame(height: 54).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).scaledFigure(30, relativeTo: .title).foregroundStyle(Theme.text)
                Text(word).font(.footnote).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(stamp)
                .font(.caption).foregroundStyle(Theme.textFaint).lineLimit(1).minimumScaleFactor(0.8)
        }
        .glassCard(interactive: true)
        .accessibilityElement(children: .combine)
    }
}

/// Feine senkrechte Lamellen, je halbe Stunde eine.
private struct StressBlinds: View {
    let curve: [Sample], day: DayKey

    private var slats: [Sample] {
        let groups = Dictionary(grouping: curve) { (s: Sample) -> Int in Int(s.date.timeIntervalSince1970 / 1800) }
        return groups.map { (key: Int, list: [Sample]) -> Sample in
            Sample(Date(timeIntervalSince1970: Double(key) * 1800 + 900), list.map(\.value).reduce(0, +) / Double(list.count))
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        Chart(slats, id: \.date) { (slat: Sample) in
            BarMark(x: .value("Zeit", slat.date), y: .value("Stress", max(slat.value, 4)), width: .fixed(1.8))
                .foregroundStyle(StressLevel(slat.value).color).cornerRadius(1)
        }
        .chartXScale(domain: day.interval).chartYScale(domain: 0...100)
        .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

private struct EnergySpark: View {
    let report: EnergyReport, day: DayKey
    var body: some View {
        Chart { EnergyMarks(report: report, lineWidth: 1.8) }
            .chartXScale(domain: day.interval).chartYScale(domain: 0...100)
            .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

/// Gemessene Energie als Fläche, Prognose gestrichelt. Auch auf der Energieseite benutzt.
struct EnergyMarks: ChartContent {
    let report: EnergyReport, lineWidth: CGFloat

    private var forecast: [Sample] {
        // Lückenlos anschließen, auch wenn die Prognose erst nach dem letzten Messpunkt beginnt.
        guard let first = report.forecast.first, let last = report.curve.last, first.date > last.date else { return report.forecast }
        return [last] + report.forecast
    }

    var body: some ChartContent {
        ForEach(report.curve, id: \.date) { (s: Sample) in
            AreaMark(x: .value("Zeit", s.date), y: .value("Energie", s.value))
                .foregroundStyle(LinearGradient(colors: [Theme.recovery.opacity(0.38), Theme.recovery.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
        }
        ForEach(report.curve, id: \.date) { (s: Sample) in
            LineMark(x: .value("Zeit", s.date), y: .value("Energie", s.value), series: .value("Reihe", "gemessen"))
                .foregroundStyle(Theme.recovery).lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .interpolationMethod(.monotone)
        }
        ForEach(forecast, id: \.date) { (s: Sample) in
            LineMark(x: .value("Zeit", s.date), y: .value("Energie", s.value), series: .value("Reihe", "Prognose"))
                .foregroundStyle(Theme.recovery.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [2, 5]))
                .interpolationMethod(.monotone)
        }
    }
}

// MARK: Vitalwerte

struct TodayVitals: View {
    let vitals: [VitalReport]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader("Vitalwerte")
            if vitals.contains(where: { $0.value != nil }) {
                NavigationLink { VitalwerteView() } label: { list }.buttonStyle(.plain)
            } else {
                EmptyNote(symbol: "heart", title: "Keine Vitalwerte", text: "Diese Werte misst die Apple Watch vor allem nachts. Trage sie im Schlaf.")
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(vitals) { (vital: VitalReport) in
                VitalRow(vital: vital)
                if vital.id != vitals.last?.id { Rectangle().fill(Theme.line).frame(height: 1) }
            }
        }
        .padding(.vertical, -Theme.Space.s)
        .glassCard(interactive: true)
    }
}

private struct VitalRow: View {
    let vital: VitalReport
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(vital.shortName).font(.subheadline).foregroundStyle(Theme.text)
                    valueText
                    positionText
                    if vital.scalePosition != nil { scale }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: Theme.Space.m) {
                    Text(vital.shortName).font(.subheadline).foregroundStyle(Theme.text)
                    Spacer(minLength: Theme.Space.s)
                    VStack(alignment: .trailing, spacing: 2) { valueText; positionText }
                    if vital.scalePosition != nil { scale.frame(width: 64) }
                }
                .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .padding(.vertical, Theme.Space.m)
        .accessibilityElement(children: .combine)
    }

    private var valueText: some View { Text(vital.valueText).font(.subheadline.weight(.medium).monospacedDigit()).foregroundStyle(Theme.text) }
    private var positionText: some View {
        Text(vital.positionWord).font(.caption).foregroundStyle(vital.standing == .okay ? Theme.textSoft : Theme.color(vital.standing))
    }
    private var scale: some View { RangeScale(vital: vital).frame(height: 12) }
}

/// Lage im persönlichen Bereich: Die helle Mitte ist normal, der Punkt ist heute.
private struct RangeScale: View {
    let vital: VitalReport

    var body: some View {
        GeometryReader { (geo: GeometryProxy) in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.card).frame(height: 4)
                if vital.low != nil, vital.high != nil {
                    Capsule().fill(Theme.textFaint.opacity(0.55)).frame(width: geo.size.width * 0.5, height: 4).offset(x: geo.size.width * 0.25)
                }
                if let position = vital.scalePosition {
                    Circle().fill(Theme.color(vital.standing)).frame(width: 10, height: 10).offset(x: (geo.size.width - 10) * CGFloat(position))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Heutige Nacht

struct TonightSection: View {
    let plan: TonightPlan?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader("Heutige Nacht")
            if let plan { card(plan) } else {
                EmptyNote(symbol: "moon.zzz", title: "Noch keine Empfehlung", text: "Nach einer aufgezeichneten Nacht steht hier, wann du ins Bett gehen solltest.")
            }
        }
    }

    private func card(_ plan: TonightPlan) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ins Bett gegen").font(.footnote).foregroundStyle(Theme.textSoft)
                Text("\(Format.time(plan.bedtime)) Uhr").scaledFigure(34, relativeTo: .largeTitle).foregroundStyle(Theme.text)
                Text("\(Format.duration(plan.needMinutes)) Schlafbedarf, Aufwachen um \(Format.time(plan.wakeTime)) Uhr")
                    .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if !plan.reasons.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(plan.reasons, id: \.self) { (reason: String) in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Circle().fill(Theme.sleep).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                            Text(reason).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .glassCard()
    }
}

// MARK: Ernährung

struct TodayNutrition: View {
    let report: NutritionReport?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader("Ernährung")
            NavigationLink { ErnaehrungView() } label: { card }.buttonStyle(.plain)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if let report {
                row("Energie", report.totals.kcal, report.goal.kcal, unit: "kcal", color: Theme.recovery)
                row("Protein", report.totals.protein, report.goal.protein, unit: "g", color: Theme.load)
                row("Wasser", report.waterMl / 1000, report.waterGoalMl / 1000, unit: "l", digits: 1, color: Theme.sleep)
            } else {
                Text("Noch nichts eingetragen. Tippe hier, um Mahlzeiten und Wasser festzuhalten.")
                    .font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.leading)
            }
        }
        .glassCard(interactive: true)
    }

    private func row(_ name: String, _ value: Double, _ goal: Double, unit: String, digits: Int = 0, color: Color) -> some View {
        let sum = Text(amount(value, goal, unit: unit, digits: digits)).monospacedDigit().foregroundStyle(Theme.textSoft)
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) { Text(name).foregroundStyle(Theme.text); Spacer(minLength: 0); sum }
                VStack(alignment: .leading, spacing: 2) { Text(name).foregroundStyle(Theme.text); sum }
            }
            .font(.subheadline)
            LevelBar(value: goal > 0 ? value / goal : 0, color: color)
        }
        .accessibilityElement(children: .combine)
    }

    private func amount(_ value: Double, _ goal: Double, unit: String, digits: Int) -> String {
        goal > 0 ? "\(Format.number(value, digits: digits)) von \(Format.number(goal, digits: digits)) \(unit)" : "\(Format.number(value, digits: digits)) \(unit)"
    }
}
