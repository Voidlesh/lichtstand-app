import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

// Karten der Übersicht unter den Ringen.

// MARK: Stress und Energie

struct StressAndEnergy: View {
    let report: DayReport

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Stress und Energie")
            VStack(spacing: Abstand.card) {
                NavigationLink { StressView() } label: { StressCard(stress: report.stress, isToday: report.day == .today) }
                NavigationLink { EnergieView() } label: { EnergyCard(energy: report.energy, isToday: report.day == .today) }
            }
            .buttonStyle(.card)
        }
    }
}

private struct StressCard: View {
    let stress: StressReport?, isToday: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var value: Double? { stress?.shown }
    private var stamp: String {
        guard let stress else { return "Noch keine Messung" }
        guard !stress.showsAverage, let updated = stress.updated else { return "Mittel des Tages" }
        return "Zuletzt aktualisiert um \(Format.time(updated))"
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.l)) : AnyLayout(HStackLayout(spacing: Theme.Space.m))
        layout {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: Theme.Space.s) {
                        Circle().fill(value.map { StressLevel($0).color } ?? Theme.textFaint).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text.ganz(isToday ? "Heutiger Stress" : "Stress").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    }
                    Text.ganz(stamp).font(.footnote).foregroundStyle(Theme.textFaint)
                }
                numbers
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TickGauge(value: value, word: value.map { StressLevel($0).title } ?? "Offen").frame(width: 89 * typeSize.frameScale, height: 89 * typeSize.frameScale)
        }
        .multilineTextAlignment(.leading)
        .glassCard()
        .accessibilityElement(children: .combine)
    }

    private var numbers: some View {
        HStack(spacing: Theme.Space.m) {
            number(stress?.highest, "Höchster", spoken: "Höchster Wert")
            divider
            number(stress?.lowest, "Tiefster", spoken: "Tiefster Wert")
            divider
            number(stress?.average, "Schnitt", spoken: "Durchschnitt")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    private var divider: some View { Rectangle().fill(Theme.line).frame(width: 1) }

    private func number(_ value: Double?, _ label: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text.ganz(HeuteText.score(value)).scaledFigure(21).foregroundStyle(value.map { Ramp.stress.color(at: $0 / 100) } ?? Theme.textFaint)
            Text.ganz(label).font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(spoken) \(value.map { Format.number($0) } ?? "keine Daten")")
    }
}

private struct EnergyCard: View {
    let energy: EnergyReport?, isToday: Bool

    private var note: String {
        guard let energy else { return "Die Kurve beginnt mit einer aufgezeichneten Nacht." }
        guard isToday, let last = energy.curve.last else { return energy.headline }
        return "\(energy.headline), Stand \(Format.time(last.date))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "bolt.fill").font(.footnote).foregroundStyle(Theme.energy).accessibilityHidden(true)
                Text("Energie").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: Theme.Space.s)
                Text.ganz(HeuteText.score(energy?.current)).scaledFigure(21).foregroundStyle(Theme.text)
                Text("von 100").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            TickBar((energy?.current ?? 0) / 100)
            Text.ganz(note).font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}

/// Gemessene Energie als Fläche, Prognose gestrichelt.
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
                .foregroundStyle(LinearGradient(colors: [Theme.energy.opacity(0.38), Theme.energy.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
        }
        ForEach(report.curve, id: \.date) { (s: Sample) in
            LineMark(x: .value("Zeit", s.date), y: .value("Energie", s.value), series: .value("Reihe", "gemessen"))
                .foregroundStyle(Theme.energy).lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .interpolationMethod(.monotone)
        }
        ForEach(forecast, id: \.date) { (s: Sample) in
            LineMark(x: .value("Zeit", s.date), y: .value("Energie", s.value), series: .value("Reihe", "Prognose"))
                .foregroundStyle(Theme.energy.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [2, 5]))
                .interpolationMethod(.monotone)
        }
    }
}

// MARK: Ernährung

struct TodayNutrition: View {
    let report: NutritionReport?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Ernährung")
            NavigationLink { ErnaehrungView() } label: { card }.buttonStyle(.card)
        }
    }

    @ViewBuilder private var card: some View {
        if let report {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.l)) : AnyLayout(HStackLayout(spacing: Theme.Space.xl))
                layout {
                    calories(report)
                    VStack(spacing: Theme.Space.m) {
                        row("Protein", report.totals.protein, report.goal.protein, unit: "g", color: Theme.protein)
                        row("Kohlenhydrate", report.totals.carbs, report.goal.carbs, unit: "g", color: Theme.carbs)
                        row("Fett", report.totals.fat, report.goal.fat, unit: "g", color: Theme.fat)
                    }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                row("Wasser", report.waterMl / 1000, report.waterGoalMl / 1000, unit: "l", digits: 1, color: Theme.water)
            }
            .glassCard()
        } else {
            HStack(spacing: Theme.Space.m) {
                IconRing("fork.knife", color: Theme.food, fraction: 0).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz("Noch nichts eingetragen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text.ganz("Halte hier Mahlzeiten und Wasser fest.").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).glassCard()
        }
    }

    private func calories(_ report: NutritionReport) -> some View {
        let eaten = report.totals.kcal, goal = report.goal.kcal, left = goal - eaten
        let number = goal > 0 ? abs(left) : eaten, word = goal > 0 ? (left >= 0 ? "kcal übrig" : "kcal darüber") : "kcal"
        let scale = typeSize.frameScale
        return ZStack {
            MiniRing(goal > 0 ? eaten / goal : 0, color: Theme.food, lineWidth: 9 * scale)
            VStack(spacing: 0) {
                Text.ganz(Format.number(number)).font(.figure(22 * scale)).foregroundStyle(Theme.text)
                Text.ganz(word).font(.system(size: 11.5 * scale, weight: .medium)).foregroundStyle(Theme.textSoft)
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14 * scale)
        }
        .frame(width: 104 * scale, height: 104 * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Format.number(number)) \(word)\(goal > 0 ? ", \(Format.number(eaten)) von \(Format.number(goal)) gegessen" : "")")
    }

    private func row(_ name: String, _ value: Double, _ goal: Double, unit: String, digits: Int = 0, color: Color) -> some View {
        let sum = goal > 0 ? "\(Format.number(value, digits: digits)) von \(Format.number(goal, digits: digits)) \(unit)" : "\(Format.number(value, digits: digits)) \(unit)"
        return VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) { label(name); Spacer(minLength: 0); amount(sum) }
                VStack(alignment: .leading, spacing: 1) { label(name); amount(sum) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            LevelBar(value: goal > 0 ? value / goal : 0, color: color)
        }
        .accessibilityElement(children: .combine)
    }
    private func label(_ text: String) -> some View { Text.ganz(text).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text) }
    private func amount(_ text: String) -> some View { Text.ganz(text).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft) }
}

// MARK: Vitalwerte

struct TodayVitals: View {
    let vitals: [VitalReport]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Vitalwerte")
            if vitals.contains(where: { $0.value != nil }) {
                NavigationLink { VitalwerteView() } label: { card }.buttonStyle(.card)
            } else {
                EmptyNote(symbol: "heart", title: "Keine Vitalwerte", text: "Diese Werte misst die Apple Watch vor allem nachts. Trage sie im Schlaf.")
            }
        }
    }

    private var card: some View {
        let state = VitalState(vitals)
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.s) {
                StandingLabel(state.headline, state.standing)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.m) { ForEach(vitals) { (vital: VitalReport) in ValueLine(vital.shortName, vital.valueText) } }
            } else {
                HStack(alignment: .bottom, spacing: 0) { ForEach(vitals) { (vital: VitalReport) in VitalColumn(vital: vital).frame(maxWidth: .infinity) } }
            }
        }
        .multilineTextAlignment(.leading).glassCard()
    }
}

/// Gesamturteil über die Vitalwerte einer Nacht.
struct VitalState {
    let headline: String, standing: Standing
    /// Werte außerhalb des Bereichs, auffällige zuerst.
    let outside: [VitalReport]

    init(_ vitals: [VitalReport]) {
        let judged = vitals.filter { $0.value != nil && $0.standing != .unknown }
        let striking = judged.filter { $0.standing == .attention }, harmless = judged.filter { $0.standing == .okay }
        outside = striking + harmless
        if judged.isEmpty { headline = "Dein Bereich entsteht noch"; standing = .unknown }
        else if !striking.isEmpty { headline = "\(striking.count) von \(judged.count) auffällig"; standing = .attention }
        else { headline = harmless.isEmpty ? "Alles im üblichen Bereich" : "Nichts auffällig"; standing = .good }
    }
}

/// Schmale Säule: Wert, Lage im persönlichen Bereich, Name.
struct VitalColumn: View {
    let vital: VitalReport

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Text.ganz(vital.compactValue).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(vital.value == nil ? Theme.textFaint : Theme.text)
            scale.frame(width: 14, height: 64)
            Text.ganz(vital.tinyName).font(.caption2.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(vital.name) \(vital.valueText), \(vital.positionWord)")
    }

    /// Die helle Mitte ist dein Bereich, der Punkt der gewählte Tag.
    private var scale: some View {
        GeometryReader { (geo: GeometryProxy) in
            ZStack(alignment: .top) {
                Capsule().fill(Theme.track).frame(width: 6)
                if vital.low != nil, vital.high != nil {
                    Capsule().fill(Theme.textFaint.opacity(0.5)).frame(width: 6, height: geo.size.height * 0.5).offset(y: geo.size.height * 0.25)
                }
                if let position = vital.scalePosition {
                    Circle().fill(Theme.color(vital.standing)).overlay { Circle().strokeBorder(Theme.card, lineWidth: 2) }
                        .frame(width: 14, height: 14).offset(y: (geo.size.height - 14) * CGFloat(1 - position))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Heute Nacht

struct TonightSection: View {
    let plan: TonightPlan?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Heute Nacht")
            if let plan { card(plan) } else {
                EmptyNote(symbol: "moon.zzz", title: "Noch keine Empfehlung", text: "Nach einer aufgezeichneten Nacht steht hier, wann du ins Bett gehen solltest.")
            }
        }
    }

    private func card(_ plan: TonightPlan) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.m) { bed(plan).fixedSize(); Spacer(minLength: 0); wake(plan).fixedSize(); Spacer(minLength: 0); need(plan).fixedSize() }
                VStack(alignment: .leading, spacing: Theme.Space.m) { bed(plan); wake(plan); need(plan) }
            }
            // Ob der Wecker zur geplanten Zeit klingelt, weiß nur `WakeDisplay`.
            let lage = model.wecker
            let reasons = plan.reasons.map { WakeLine($0, .soft) } + [lage.display.tonight(plan, now: lage.now(Date()))].compactMap { $0 }
            if !reasons.isEmpty {
                Rectangle().fill(Theme.textFaint.opacity(0.25)).frame(height: 1)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(reasons, id: \.text) { (reason: WakeLine) in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Circle().fill(Theme.sleep).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                            WeckerText(reason.text).font(.footnote).foregroundStyle(reason.tone.color).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .glassCard()
    }

    private func bed(_ plan: TonightPlan) -> some View { time("moon.fill", Theme.sleep, "Ins Bett gegen", Format.time(plan.bedtime)) }
    private func wake(_ plan: TonightPlan) -> some View { time("sun.max.fill", Theme.load, "Aufwachen", Format.time(plan.wakeTime)) }
    private func need(_ plan: TonightPlan) -> some View { time("zzz", Theme.textSoft, "Bedarf", HeuteText.compactDuration(plan.needMinutes)) }

    private func time(_ symbol: String, _ color: Color, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) { Image(systemName: symbol).imageScale(.small).foregroundStyle(color).accessibilityHidden(true); Text.ganz(label).foregroundStyle(Theme.textSoft) }.font(.footnote)
            Text.ganz(value).scaledFigure(21).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}
