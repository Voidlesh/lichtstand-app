import LichtstandKit
import LichtstandUI
import SwiftUI
import WatchKit

// Die drei Lese-Seiten: Stand, Energie und Stress, heutige Nacht.

/// Uhrzeit des Stands oder, bei einem anderen Tag, das Datum mit Hinweis.
private struct StandNote: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model
    var body: some View {
        if model.isStale {
            Label("Stand von \(WatchText.day(snapshot.day))", systemImage: "clock.arrow.circlepath")
                .font(.caption2).foregroundStyle(Theme.attention).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityHint("Öffne Lichtstand am iPhone, um die Werte zu erneuern.")
        }
    }
}

struct StandPage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PageTitle(model.isStale ? "Zuletzt" : "Heute", detail: "Stand \(Format.time(snapshot.updated))")
            StandNote(snapshot: snapshot)
            HStack(alignment: .bottom, spacing: 5) {
                window("Belastung", snapshot.load, Theme.load, target: target)
                window("Erholung", snapshot.recovery, Theme.recovery)
                window("Schlaf", snapshot.sleep, Theme.sleep)
            }
            .opacity(model.isStale ? 0.55 : 1)
            BalancedLine(text: footer)
        }
        .pageInset()
    }

    private var target: ClosedRange<Double>? {
        guard let low = snapshot.targetLow, let high = snapshot.targetHigh, low <= high else { return nil }
        return low...high
    }
    private var footer: String {
        if model.isStale { return "Öffne Lichtstand am iPhone." }
        if !snapshot.headline.isEmpty { return snapshot.headline }
        return target.map { "Belastungsziel \(Int($0.lowerBound.rounded())) bis \(Int($0.upperBound.rounded()))" } ?? "Werte vom iPhone"
    }

    /// Eine Größe für alle drei Namen, passend zur Breite der Uhr. Einzeln verkleinert wären die Fenster verschieden hoch.
    private static let nameSize: CGFloat = (WKInterfaceDevice.current().screenBounds.width * 0.059).rounded(.down)

    private func window(_ name: String, _ value: Double?, _ color: Color, target: ClosedRange<Double>? = nil) -> some View {
        VStack(spacing: 4) {
            LightWindow(value: value, color: color, target: target).frame(maxHeight: 104)
            Text(name).font(.system(size: Self.nameSize)).foregroundStyle(Theme.textSoft).lineLimit(1).fixedSize()
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct EnergiePage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            StandNote(snapshot: snapshot)
            row("Energie", snapshot.energy, snapshot.energyCurve, Theme.recovery)
            row("Stress", snapshot.stress, snapshot.stressCurve, Theme.sleep)
        }
        .pageInset()
    }

    private func row(_ name: String, _ value: Double?, _ curve: [Sample], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.footnote).foregroundStyle(Theme.textSoft)
                Spacer()
                Text(WatchText.score(value)).font(.figure(26)).foregroundStyle(color)
            }
            .accessibilityElement(children: .combine)
            if curve.count > 1 {
                DayCurve(name: name, samples: curve, color: color).frame(maxHeight: .infinity)
            } else {
                Text("Noch zu wenige Messungen für eine Kurve.").font(.caption2).foregroundStyle(Theme.textFaint).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .opacity(model.isStale ? 0.55 : 1)
    }
}

struct NachtPage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PageTitle("Heute Nacht")
            if let bedtime = model.bedtime {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Ins Bett um").font(.footnote).foregroundStyle(Theme.textSoft)
                    Text(Format.time(bedtime)).font(.figure(46)).foregroundStyle(Theme.sleep).minimumScaleFactor(0.7).lineLimit(1)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    lines(.footnote)
                    lines(.system(size: 12))
                    lines(.system(size: 11)).minimumScaleFactor(0.7)
                }
            } else {
                Spacer(minLength: 0)
                WatchNote(symbol: "moon.zzz", title: "Noch keine Empfehlung", text: model.isStale ? "Öffne Lichtstand am iPhone für den Plan dieser Nacht." : "Sie entsteht, sobald eine Nacht mit der Uhr aufgezeichnet ist.")
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pageInset()
    }

    /// Beide Zeilen in derselben Größe.
    private func lines(_ font: Font) -> some View {
        VStack(spacing: 6) {
            line("Schlafbedarf", snapshot.tonightNeedMinutes.map { Format.duration($0) } ?? "–")
            line("Letzte Nacht", snapshot.sleepMinutes.map { Format.duration($0) } ?? "–")
        }.font(font)
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.textSoft)
            Spacer(minLength: 6)
            Text(value).foregroundStyle(Theme.text)
        }
        .lineLimit(1).accessibilityElement(children: .combine)
    }
}
