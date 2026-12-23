import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct StressView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DetailPage(title: "Stress", look: .glow(tint), about: [
            "Gemeint ist körperliche Anspannung, abgelesen an Puls und Herzfrequenzvariabilität. Über deine Gefühle sagt der Wert nichts aus.",
            "Auch Kaffee, Hitze, eine Mahlzeit oder Vorfreude können ihn heben. Zeiten mit Training sind ausgelassen, weil ein hoher Puls dort gewollt ist.",
            "Wichtiger als einzelne Spitzen ist, ob dein Körper zwischendurch wieder zur Ruhe kommt.",
        ]) {
            if let stress = model.selected?.stress {
                hero(stress)
                StressCurve(stress: stress, day: model.selectedDay)
                levels(stress)
            } else {
                EmptyNote(symbol: "waveform.path.ecg", title: "Kein Stresswert", text: waitsForToday ? "Für heute gibt es noch keine ruhige Pulsmessung. Der Wert erscheint, sobald deine Apple Watch im Alltag gemessen hat." : "Dafür braucht Lichtstand Pulsmessungen über den Tag sowie zwei Nächte und zwei Tage zum Vergleich. Trage deine Apple Watch auch im Alltag.")
            }
            TwoWeekSection(title: "Tagesmittel, 14 Tage", ramp: .stress, metric: .stress, grows: true) { $0.stress?.average }
        }
    }

    private var tint: Color { model.selected?.stress.map { StressLevel($0.current ?? $0.average).color } ?? Ramp.stress.start }

    /// Ohne frische Messung steht hier das Tagesmittel statt eines veralteten Werts.
    private func hero(_ stress: StressReport) -> some View {
        let value = stress.current ?? stress.average
        return VStack(spacing: Theme.Space.l) {
            TickGauge(value: value, word: StressLevel(value).title).frame(width: 190, height: 190)
                .accessibilityLabel(stress.current == nil ? "Stress, Tagesmittel" : "Stress, jetzt")
            VStack(spacing: Theme.Space.xs) {
                Text(stress.headline).font(.headline).foregroundStyle(Theme.text)
                Text(stamp(stress)).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
    private func stamp(_ stress: StressReport) -> String {
        guard let updated = stress.updated else { return "Mittel des Tages" }
        return stress.current == nil ? "Mittel des Tages, letzte Messung um \(Format.time(updated)) Uhr" : "Zuletzt aktualisiert um \(Format.time(updated)) Uhr"
    }

    /// Heute fehlt nur die Messung, zum Vergleich ist schon genug da.
    private var waitsForToday: Bool {
        model.selectedDay == .today && model.output.days[model.selectedDay.adding(-1)]?.stress != nil
    }

    private func levels(_ stress: StressReport) -> some View {
        let total = stress.minutesLow + stress.minutesMedium + stress.minutesHigh
        return CardSection(title: "Zeit je Stufe") {
            if total <= 0 {
                Text("Es gibt noch zu wenige Messungen für eine Aufteilung.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                level(.low, stress.minutesLow, total)
                level(.medium, stress.minutesMedium, total)
                level(.high, stress.minutesHigh, total)
            }
        }
    }

    private func level(_ level: StressLevel, _ minutes: Double, _ total: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Theme.Space.s) {
                Circle().fill(level.color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(level.title).foregroundStyle(Theme.text)
                Spacer()
                Text(Format.duration(minutes)).foregroundStyle(Theme.textSoft)
            }
            .font(.subheadline.monospacedDigit())
            LevelBar(value: minutes / total, color: level.color)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StressCurve: View {
    let stress: StressReport, day: DayKey
    @State private var selection: Date?

    var body: some View {
        CardSection(title: "Verlauf des Tages") {
            if stress.curve.isEmpty {
                Text("An diesem Tag gibt es noch keine Messpunkte.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                let pick = stress.curve.nearest(to: selection)
                ChartReadout(caption: pick.map { "Um \(Format.time($0.date)) Uhr" } ?? "Tagesmittel",
                             value: pick.map { "\(Format.number($0.value)), \(StressLevel($0.value).name)" } ?? Format.number(stress.average))
                chart(pick)
                TileGrid {
                    StatTile("Durchschnitt", value: Format.number(stress.average))
                    StatTile("Höchster Wert", value: Format.number(stress.highest), unit: time(of: stress.curve.max { $0.value < $1.value }))
                    StatTile("Niedrigster Wert", value: Format.number(stress.lowest), unit: time(of: stress.curve.min { $0.value < $1.value }))
                }
            }
        }
    }

    private func time(of sample: Sample?) -> String? { sample.map { "um \(Format.time($0.date))" } }

    private func chart(_ pick: Sample?) -> some View {
        Chart {
            ForEach([StressLevel.mediumStart, StressLevel.highStart], id: \.self) { (limit: Double) in
                RuleMark(y: .value("Stufe", limit)).foregroundStyle(Theme.line).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            ForEach(stress.curve, id: \.date) { (s: Sample) in
                BarMark(x: .value("Zeit", s.date), y: .value("Stress", max(s.value, 2)), width: .fixed(2.6))
                    .foregroundStyle(Ramp.stress.color(at: s.value / 100).opacity(pick == nil || pick?.date == s.date ? 1 : 0.4)).cornerRadius(1)
            }
        }
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selection)
        .hourAxis(day.interval)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [20.0, 55.0, 85.0]) { value in
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(StressLevel(number).title).font(.caption2).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .frame(height: 200)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("Stress im Tagesverlauf. Mittel \(Format.number(stress.average)), höchster Wert \(Format.number(stress.highest)), niedrigster \(Format.number(stress.lowest))")
    }
}
