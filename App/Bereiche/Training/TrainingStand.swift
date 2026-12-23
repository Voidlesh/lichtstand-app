import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Fitness gegen Ermüdung und Verteilung der Intensität.
struct TrainingStandKarte: View {
    let report: TrainingStatusReport?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SectionHeader("Trainingsstand")
        if let report {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Label(report.phase.trainingName, systemImage: report.phase.trainingSymbol).font(.sectionTitle).foregroundStyle(report.phase == .overreaching ? Theme.attention : Theme.text)
                    Text(report.headline).font(.subheadline).foregroundStyle(Theme.textSoft)
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.m)) : AnyLayout(HStackLayout(alignment: .top))
                layout {
                    StatTile("Fitness", value: Format.number(report.fitness), unit: "Pkt.")
                    StatTile("Ermüdung", value: Format.number(report.fatigue), unit: "Pkt.")
                    StatTile("Verhältnis", value: report.ratio.map { Format.number($0, digits: 2) } ?? "–")
                }
                chart(report)
                Text("Fitness ist deine Last der letzten 42 Tage, Ermüdung die der letzten 7. Ein Verhältnis von 1 heißt: so viel wie gewohnt.").font(.footnote).foregroundStyle(Theme.textFaint)
                focus(report)
            }
            .glassCard()
        } else {
            EmptyNote(symbol: "chart.xyaxis.line", title: "Noch kein Trainingsstand", text: "Dafür braucht es mindestens 14 Tage mit Daten und drei Trainings. Eingetragene Einheiten zählen mit.")
        }
    }

    private func chart(_ report: TrainingStatusReport) -> some View {
        let from = DayKey.today.adding(-90).start(), until = max(report.fitnessCurve.last?.date ?? from, DayKey.today.start())
        let fitness = report.fitnessCurve.filter { $0.date >= from }, fatigue = report.fatigueCurve.filter { $0.date >= from }
        return Chart {
            ForEach(fitness, id: \.date) { sample in line(sample, series: "Fitness") }
            ForEach(fatigue, id: \.date) { sample in line(sample, series: "Ermüdung") }
        }
        .chartForegroundStyleScale(["Fitness": Theme.load, "Ermüdung": Theme.sleep])
        .chartLegend(position: .top, alignment: .leading)
        .dateAxis(from...until).trainingValueAxis()
        .frame(height: 200)
        .accessibilityLabel("Fitness und Ermüdung der letzten 90 Tage")
        .accessibilityValue("Fitness von \(Int(fitness.first?.value ?? 0)) auf \(Int(report.fitness)), Ermüdung zuletzt \(Int(report.fatigue))")
    }

    private func line(_ sample: Sample, series: String) -> some ChartContent {
        LineMark(x: .value("Tag", sample.date), y: .value("Punkte", sample.value), series: .value("Reihe", series))
            .foregroundStyle(by: .value("Reihe", series)).interpolationMethod(.monotone)
    }

    @ViewBuilder private func focus(_ report: TrainingStatusReport) -> some View {
        if report.focusLow + report.focusHigh + report.focusAnaerobic > 0 {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("Ausdauer nach Intensität, 28 Tage").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                share("Locker (bis Zone 2)", report.focusLow, color: Theme.zone(1))
                share("Zügig bis hart (Zone 3 und 4)", report.focusHigh, color: Theme.zone(2))
                share("Maximal (Zone 5)", report.focusAnaerobic, color: Theme.zone(4))
            }
        }
    }

    private func share(_ name: String, _ value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack { Text(name).foregroundStyle(Theme.textSoft); Spacer(); Text(Format.percent(value)).monospacedDigit().foregroundStyle(Theme.text) }.font(.subheadline)
            LevelBar(value: value, color: color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Meistbeanspruchte Muskeln, dahinter die ganze Liste.
struct TrainingMuskelKarte: View {
    let report: StrengthReport?

    var body: some View {
        SectionHeader("Muskeln") { if let report { NavigationLink("Alle") { TrainingMuskelnView(report: report) } } }
        if let report, !report.weeklySets.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                ForEach(TrainingMuskelZeile.sorted(report).prefix(5)) { muscle in TrainingMuskelZeile(muscle: muscle, report: report) }
            }
            .glassCard()
        } else {
            EmptyNote(symbol: "dumbbell", title: "Diese Woche noch keine Sätze", text: "Starte oben eine Routine. Jeder abgehakte Satz zählt für die beteiligten Muskeln.")
        }
    }
}

struct TrainingMuskelnView: View {
    let report: StrengthReport
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Sätze der letzten 7 Tage ohne Aufwärmen. Nebenmuskeln zählen halb. Die Frische ist eine Schätzung aus Sätzen, Anstrengung und Zeit.")
                    .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    ForEach(TrainingMuskelZeile.sorted(report)) { muscle in TrainingMuskelZeile(muscle: muscle, report: report) }
                }
                .glassCard()
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationTitle("Muskeln").navigationBarTitleDisplayMode(.inline)
    }
}

private struct TrainingMuskelZeile: View {
    let muscle: Muscle, report: StrengthReport

    static func sorted(_ report: StrengthReport) -> [Muscle] { Muscle.allCases.sorted { (report.weeklySets[$0] ?? 0) > (report.weeklySets[$1] ?? 0) } }

    var body: some View {
        let sets = report.weeklySets[muscle] ?? 0, most = max(report.weeklySets.values.max() ?? 0, 10), freshness = report.muscleFreshness[muscle]
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(muscle.name).foregroundStyle(Theme.text)
            HStack(alignment: .top, spacing: Theme.Space.l) {
                bar("Sätze", TrainingText.sets(sets), fill: sets / most, color: Theme.load)
                bar("Frische", freshness.map { Format.percent($0) } ?? "–", fill: freshness ?? 0, color: Theme.recovery)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ label: String, _ value: String, fill: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack { Text(label).foregroundStyle(Theme.textFaint); Spacer(); Text(value).monospacedDigit().foregroundStyle(Theme.textSoft) }.font(.footnote)
            LevelBar(value: fill, color: color)
        }
    }
}

/// Bewegtes Gewicht je Woche.
struct TrainingVolumenKarte: View {
    let report: StrengthReport?

    /// Mitte der Woche, damit Balken und Beschriftung übereinander stehen.
    private func middle(_ week: Sample) -> Date { week.date.addingTimeInterval(3.5 * 86_400) }

    /// Jede vierte Woche mit ihrem Montag, von der laufenden aus zurückgezählt.
    private func marks(_ weeks: [Sample], isLarge: Bool) -> [Achsenmarke] {
        let step = isLarge ? max(weeks.count - 1, 1) : 4
        let chosen = weeks.reversed().enumerated().filter { $0.offset % step == 0 }.map(\.element)
        return chosen.reversed().map { Achsenmarke(date: middle($0), text: TrainingText.shortDate($0.date)) }
    }

    var body: some View {
        let weeks = Array((report?.weeklyVolume ?? []).suffix(12))
        SectionHeader("Kraftvolumen") { if let last = weeks.last { Text("Diese Woche \(Format.number(last.value)) kg") } }
        if weeks.contains(where: { $0.value > 0 }) { chart(weeks).glassCard() } else {
            EmptyNote(symbol: "chart.bar", title: "Noch kein Volumen", text: "Gewicht mal Wiederholungen aller Arbeitssätze, Woche für Woche. Es erscheint nach deinem ersten Krafttraining mit Gewicht.")
        }
    }

    private func chart(_ weeks: [Sample]) -> some View {
        let first = weeks.first?.date ?? Date(), last = weeks.last?.date ?? first
        return Chart(weeks, id: \.date) { (week: Sample) in
            BarMark(x: .value("Woche", middle(week)), y: .value("Kilogramm", week.value), width: .fixed(15)).foregroundStyle(Theme.load).cornerRadius(5)
        }
        .markAxis(first...last.addingTimeInterval(7 * 86_400)) { isLarge in marks(weeks, isLarge: isLarge) }
        .trainingValueAxis()
        .frame(height: 180)
        .accessibilityLabel("Kraftvolumen der letzten 12 Wochen")
        .accessibilityValue("Zuletzt \(Format.number(weeks.last?.value ?? 0)) Kilogramm, höchstens \(Format.number(weeks.map(\.value).max() ?? 0))")
    }
}
