import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct EnergieView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DetailPage(title: "Energie", look: .glow(Theme.energy), about: [
            "Stell dir einen Vorrat vor: Schlaf und ruhige Phasen füllen ihn, Bewegung und Anspannung leeren ihn.",
            "Die durchgezogene Kurve beruht auf deinen Messungen. Der gestrichelte Teil schätzt, wie der Tag ohne weiteres Training ausklingt.",
            "Es ist eine Rechengröße für deine Tagesplanung, keine gemessene Energie in Kalorien.",
        ]) {
            if let energy = model.selected?.energy {
                hero(energy)
                EnergyCurve(energy: energy, day: model.selectedDay)
                balance(energy)
            } else {
                EmptyNote(symbol: "bolt", title: "Keine Energiekurve", text: "Sie beginnt mit einer aufgezeichneten Nacht. Trage deine Apple Watch im Schlaf und am Tag.")
            }
            TwoWeekSection(title: "Beim Aufwachen, 14 Tage", ramp: .energy, metric: .energy) { $0.energy?.atWake }
        }
    }

    private func hero(_ energy: EnergyReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text.ganz(Format.number(energy.current)).scaledFigure(44, relativeTo: .largeTitle).foregroundStyle(Theme.text).contentTransition(.numericText())
                Text("von 100").font(.headline).foregroundStyle(Theme.textSoft)
            }
            TickBar(energy.current / 100, height: 44)
            Text.ganz(energy.headline).font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
    }

    /// Ganze Punkte, die sich nachrechnen lassen: Start + geladen − verbraucht = Stand.
    private func balance(_ energy: EnergyReport) -> some View {
        let balance = energy.balance
        return CardSection(title: "So setzt sich der Wert zusammen") {
            TileGrid {
                StatTile("Um Mitternacht", value: "\(balance.start)")
                StatTile("Geladen", value: Self.change(balance.charged, sign: "+"))
                StatTile("Verbraucht", value: Self.change(balance.drained, sign: "−"))
                StatTile(model.selectedDay == .today ? "Jetzt" : "Am Tagesende", value: "\(balance.current)")
            }
            Text.ganz(model.selected?.sleep == nil ? "Geladen und verbraucht zählen ab Mitternacht."
                : "Geladen und verbraucht zählen ab Mitternacht. Beim Aufwachen lag der Wert bei \(Format.number(energy.atWake)).")
                .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func change(_ points: Int, sign: String) -> String { points == 0 ? "0" : "\(sign)\(points)" }
}

private struct EnergyCurve: View {
    let energy: EnergyReport, day: DayKey
    @State private var selection: Date?

    private var isForecast: Bool {
        guard let selection, let last = energy.curve.last, !energy.forecast.isEmpty else { return false }
        return selection > last.date
    }

    var body: some View {
        CardSection(title: "Verlauf des Tages") {
            if energy.curve.count < 2 {
                Text.ganz("Die Kurve erscheint, sobald nach dem Aufwachen etwas Zeit vergangen ist.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                let pick = (isForecast ? energy.forecast : energy.curve).nearest(to: selection)
                ChartReadout(caption: caption(pick), value: Format.number(pick?.value ?? energy.current))
                chart(pick)
                if !energy.forecast.isEmpty {
                    Text.ganz("Gestrichelt: Schätzung für den Rest des Tages.").font(.footnote).foregroundStyle(Theme.textFaint)
                }
            }
        }
    }

    private func caption(_ pick: Sample?) -> String {
        if let pick { return "\(isForecast ? "Schätzung für" : "Um") \(Format.clock(pick.date))" }
        return day == .today ? "Stand \(Format.clock(energy.curve.last?.date ?? day.start()))" : "Am Tagesende"
    }

    private func chart(_ pick: Sample?) -> some View {
        Chart {
            EnergyMarks(report: energy, lineWidth: 2.5)
            selectionMark(pick)
        }
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selection)
        .hourAxis(day.interval).valueAxis([0, 50, 100])
        .frame(height: 200)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("Energie im Tagesverlauf, beim Aufwachen \(Format.number(energy.atWake)), zuletzt \(Format.number(energy.current))")
    }
}
