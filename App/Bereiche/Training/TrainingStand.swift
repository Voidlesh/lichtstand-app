import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Fitness gegen Ermüdung und Verteilung der Intensität.
struct TrainingStandKarte: View {
    let report: TrainingStatusReport?

    var body: some View {
        TrainingAbschnitt("Trainingsstand") {
            TrainingInfo(title: "Trainingsstand", text: "Fitness ist deine Last der letzten 42 Tage, Ermüdung die der letzten 7. Ein Verhältnis von 1 heißt: so viel wie gewohnt. Liegt es deutlich darüber, steigerst du dich schneller, als dein Körper es kennt.")
        } content: {
            if let report {
                curves(report).glassCard()
                if report.focusLow + report.focusHigh + report.focusAnaerobic > 0 { focus(report).glassCard() }
            } else {
                EmptyNote(symbol: "chart.xyaxis.line", title: "Noch kein Trainingsstand", text: "Dafür braucht es mindestens 14 Tage mit Daten und drei Trainings. Eingetragene Einheiten zählen mit.")
            }
        }
    }

    private func curves(_ report: TrainingStatusReport) -> some View {
        let isTooMuch = report.phase == .overreaching, ratio = report.ratio.map { Format.number($0, digits: 2) } ?? "–"
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: 14) {
                TrainingSymbol(report.phase.trainingSymbol, color: isTooMuch ? Theme.attention : Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(report.phase.trainingName).font(.headline).foregroundStyle(isTooMuch ? Theme.attention : Theme.text)
                    Text.ganz(report.headline).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            TrainingWerte(values: [TrainingWerte.Wert("Fitness", Format.number(report.fitness), unit: "Pkt."), TrainingWerte.Wert("Ermüdung", Format.number(report.fatigue), unit: "Pkt."),
                                   TrainingWerte.Wert("Verhältnis", ratio)])
            chart(report)
        }
    }

    private func chart(_ report: TrainingStatusReport) -> some View {
        let from = DayKey.today.adding(-90).start(), until = max(report.fitnessCurve.last?.date ?? from, DayKey.today.start())
        let fitness = report.fitnessCurve.filter { $0.date >= from }, fatigue = report.fatigueCurve.filter { $0.date >= from }
        return Chart {
            ForEach(fitness, id: \.date) { sample in line(sample, series: "Fitness") }
            ForEach(fatigue, id: \.date) { sample in line(sample, series: "Ermüdung") }
        }
        .chartForegroundStyleScale(["Fitness": Theme.accent, "Ermüdung": Theme.load])
        .chartLegend(position: .top, alignment: .leading)
        .dateAxis(from...until).trainingValueAxis()
        .frame(height: 190)
        .accessibilityLabel("Fitness und Ermüdung der letzten 90 Tage")
        .accessibilityValue("Fitness von \(Int(fitness.first?.value ?? 0)) auf \(Int(report.fitness)), Ermüdung zuletzt \(Int(report.fatigue))")
    }

    private func line(_ sample: Sample, series: String) -> some ChartContent {
        LineMark(x: .value("Tag", sample.date), y: .value("Punkte", sample.value), series: .value("Reihe", series))
            .foregroundStyle(by: .value("Reihe", series)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    // MARK: Intensität

    private struct Share: Identifiable {
        let name: String, note: String, value: Double, color: Color
        var id: String { name }
    }

    private func focus(_ report: TrainingStatusReport) -> some View {
        let shares = [Share(name: "Locker", note: "bis Zone 2", value: report.focusLow, color: Theme.zone(1)), Share(name: "Zügig bis hart", note: "Zone 3 und 4", value: report.focusHigh, color: Theme.zone(2)),
                      Share(name: "Maximal", note: "Zone 5", value: report.focusAnaerobic, color: Theme.zone(4))]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz("Ausdauer nach Intensität").font(.headline).foregroundStyle(Theme.text)
                Text.ganz("Letzte 28 Tage").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(shares.filter { $0.value > 0.005 }) { share in Capsule().fill(share.color).frame(width: max(8, (geo.size.width - 6) * share.value)) }
                }
            }
            .frame(height: 12).clipShape(.capsule).accessibilityHidden(true)
            ForEach(shares) { share in
                HStack(spacing: Theme.Space.s) {
                    Circle().fill(share.color).frame(width: 9, height: 9).accessibilityHidden(true)
                    Text.ganz(share.name).foregroundStyle(Theme.text)
                    Text.ganz(share.note).font(.footnote).foregroundStyle(Theme.textFaint)
                    Spacer(minLength: Theme.Space.s)
                    Text.ganz(Format.percent(share.value)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
                }
                .font(.subheadline).accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Muskeln

/// Meistbeanspruchte Muskeln, dahinter die ganze Liste.
struct TrainingMuskelKarte: View {
    let report: StrengthReport?

    var body: some View {
        TrainingAbschnitt("Muskeln") {
            if let report { NavigationLink { TrainingMuskelnView(report: report) } label: { LinkText("Alle anzeigen") } }
        } content: {
            if let report, !report.weeklySets.isEmpty {
                NavigationLink { TrainingMuskelnView(report: report) } label: { TrainingMuskelTafel(report: report, limit: 5) }.buttonStyle(.card)
            } else {
                EmptyNote(symbol: "dumbbell", title: "Diese Woche noch keine Sätze", text: "Starte oben eine Routine. Jeder abgehakte Satz zählt für die beteiligten Muskeln.")
            }
        }
    }
}

struct TrainingMuskelnView: View {
    let report: StrengthReport
    var body: some View {
        TrainingSeite {
            TrainingAbschnitt("Letzte 7 Tage") {
                TrainingInfo(title: "Sätze und Frische", text: "Gezählt werden die Sätze der letzten 7 Tage ohne Aufwärmen, Nebenmuskeln zählen halb. Die Frische ist eine Schätzung aus Sätzen, Anstrengung und Zeit: 100 % heißt wieder ganz erholt.")
            } content: { TrainingMuskelTafel(report: report, limit: nil) }
        }
        .trainingScreen(Theme.strength)
        .navigationTitle("Muskeln").navigationBarTitleDisplayMode(.inline)
    }
}

/// Balken je Muskel: Länge für die Sätze, Ring für die Frische.
private struct TrainingMuskelTafel: View {
    let report: StrengthReport, limit: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var muscles: [Muscle] {
        let sorted = Muscle.allCases.sorted { (report.weeklySets[$0] ?? 0) > (report.weeklySets[$1] ?? 0) }
        return Array(sorted.prefix(limit ?? sorted.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Sätze", systemImage: "chart.bar.fill").foregroundStyle(Theme.strength)
                Spacer()
                Label("Frische", systemImage: "circle.circle").foregroundStyle(Theme.recovery)
            }
            .font(.footnote.weight(.semibold)).accessibilityHidden(true)
            ForEach(muscles) { muscle in row(muscle) }
        }
        .glassCard()
    }

    private func row(_ muscle: Muscle) -> some View {
        let sets = report.weeklySets[muscle] ?? 0, most = max(report.weeklySets.values.max() ?? 0, 10), freshness = report.muscleFreshness[muscle]
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Text.ganz(muscle.name).font(.subheadline).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.85)
                .frame(width: typeSize.isAccessibilitySize ? nil : 138, alignment: .leading)
            HStack(spacing: 10) {
                LevelBar(value: sets / most, color: Theme.strength, height: 8)
                Text.ganz(TrainingText.sets(sets)).frame(minWidth: 26, alignment: .trailing).foregroundStyle(Theme.text)
                MiniRing(freshness ?? 0, color: Theme.recovery, lineWidth: 4).frame(width: 20, height: 20)
                Text.ganz(freshness.map { Format.percent($0) } ?? "–").frame(minWidth: 44, alignment: .trailing).foregroundStyle(Theme.textSoft)
            }
            .font(.footnote.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(muscle.name)
        .accessibilityValue("\(TrainingText.sets(sets)) Sätze, Frische \(freshness.map { Format.percent($0) } ?? "unbekannt")")
    }
}

// MARK: Volumen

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
        TrainingAbschnitt("Kraftvolumen") {
            if weeks.contains(where: { $0.value > 0 }) { card(weeks).glassCard() } else {
                EmptyNote(symbol: "chart.bar", title: "Noch kein Volumen", text: "Gewicht mal Wiederholungen aller Arbeitssätze, Woche für Woche. Es erscheint nach deinem ersten Krafttraining mit Gewicht.")
            }
        }
    }

    private func card(_ weeks: [Sample]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz("Diese Woche").font(.footnote).foregroundStyle(Theme.textSoft)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text.ganz(Format.number(weeks.last?.value ?? 0)).scaledFigure(28).foregroundStyle(Theme.text)
                    Text("kg").font(.body.weight(.medium)).foregroundStyle(Theme.textSoft)
                }
            }
            .accessibilityElement(children: .combine)
            chart(weeks)
        }
    }

    private func chart(_ weeks: [Sample]) -> some View {
        let first = weeks.first?.date ?? Date(), last = weeks.last?.date ?? first
        return Chart {
            ForEach(weeks, id: \.date) { week in
                BarMark(x: .value("Woche", middle(week)), y: .value("Kilogramm", week.value), width: .fixed(16))
                    .foregroundStyle(Theme.strength.opacity(week.date == last ? 1 : 0.45)).cornerRadius(6)
            }
        }
        .markAxis(first...last.addingTimeInterval(7 * 86_400)) { isLarge in marks(weeks, isLarge: isLarge) }
        .trainingValueAxis()
        .frame(height: 170)
        .accessibilityLabel("Kraftvolumen der letzten 12 Wochen")
        .accessibilityValue("Zuletzt \(Format.number(weeks.last?.value ?? 0)) Kilogramm, höchstens \(Format.number(weeks.map(\.value).max() ?? 0))")
    }
}
