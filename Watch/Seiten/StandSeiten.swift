import LichtstandKit
import LichtstandUI
import SwiftUI
import WatchKit

// Die Lese-Seiten: Stand, Energie, Stress, heutige Nacht.

/// Titel mit Uhrzeit des Stands. Ist er von einem anderen Tag, steht dort auffällig das Datum.
private struct StandTitle: View {
    let title: String, snapshot: Snapshot
    /// Der Wert ist das Mittel des Tages, keine frische Messung.
    var isAverage = false
    @Environment(WatchModel.self) private var model
    var body: some View {
        WatchTitle(title, detail: detail, color: model.isStale ? Theme.attention : Theme.textFaint)
            .accessibilityHint(model.isStale ? "Öffne Lichtstand am iPhone, um die Werte zu erneuern." : "")
    }
    private var detail: String {
        let day = WatchText.day(snapshot.day)
        let lead = isAverage ? "Mittel · " : ""
        if snapshot.isDemo { return lead + (model.isStale ? "Beispiel, \(day)" : "Beispiel") }
        return lead + (model.isStale ? day : isAverage ? Format.time(snapshot.updated) : "Stand \(Format.time(snapshot.updated))")
    }
}

struct StandPage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            StandTitle(title: model.isStale ? "Zuletzt" : "Heute", snapshot: snapshot)
            HStack(alignment: .top, spacing: 6) {
                ring("Belastung", snapshot.load, .load, target: snapshot.target?.range)
                ring("Erholung", snapshot.recovery, .recovery)
                ring("Schlaf", snapshot.sleep, .sleep)
            }
            .opacity(model.isStale ? 0.55 : 1)
            Spacer(minLength: 0)
            HStack(spacing: Theme.Space.s) {
                LightOrb().frame(width: 24, height: 24)
                Text.ganz(footer).font(.footnote).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pageInset()
    }

    private var footer: String {
        if model.isStale { return "Öffne Lichtstand am iPhone für heute." }
        if !snapshot.headline.isEmpty { return snapshot.headline }
        return snapshot.target.map { "Belastung: \($0.text)" } ?? "Werte vom iPhone"
    }

    /// Eine Größe für alle drei Namen, passend zur Breite der Uhr. Einzeln verkleinert wären sie verschieden groß.
    private static let nameSize: CGFloat = (WKInterfaceDevice.current().screenBounds.width * 0.059).rounded(.down)
    private static let ringSize: CGFloat = ((WKInterfaceDevice.current().screenBounds.width - 32) / 3).rounded(.down)

    private func ring(_ name: String, _ value: Double?, _ ramp: Ramp, target: ClosedRange<Double>? = nil) -> some View {
        VStack(spacing: 4) {
            RingMeter(fraction: (value ?? 0) / 100, ramp: ramp, target: target) {
                Text(WatchText.score(value)).font(.figure(Self.ringSize * 0.36)).foregroundStyle(Theme.text).lineLimit(1)
            }.frame(width: Self.ringSize, height: Self.ringSize)
            Text(name).font(.system(size: Self.nameSize, weight: .medium)).foregroundStyle(Theme.textSoft).lineLimit(1).fixedSize()
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(spoken(value, target))
    }

    private func spoken(_ value: Double?, _ target: ClosedRange<Double>?) -> String {
        guard let value else { return "keine Daten" }
        let base = "\(Int(value.rounded())) Prozent"
        return target == nil ? base : "\(base), \(snapshot.target?.text ?? "")"
    }
}

/// Kurve einer Seite oder der Grund, warum sie fehlt.
private struct CurveOrNote: View {
    let name: String, samples: [Sample], color: Color
    var body: some View {
        if samples.count > 1 {
            DayCurve(name: name, samples: samples, color: color).frame(maxHeight: .infinity)
        } else {
            Text.ganz("Noch zu wenige Messungen für eine Kurve.").font(.caption2).foregroundStyle(Theme.textFaint).lineLimit(2).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct EnergiePage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            StandTitle(title: "Energie", snapshot: snapshot)
            Group {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text.ganz(WatchText.score(snapshot.energy)).font(.figure(42)).foregroundStyle(Theme.text)
                        Text("von 100").font(.footnote).foregroundStyle(Theme.textSoft)
                        Spacer(minLength: 0)
                        Image(systemName: "bolt.fill").font(.title3).foregroundStyle(Theme.energy).accessibilityHidden(true)
                    }.lineLimit(1)
                    TickBar((snapshot.energy ?? 0) / 100, height: 16)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Energie")
                .accessibilityValue(snapshot.energy.map { "\(Int($0.rounded())) von 100" } ?? "keine Daten")
                CurveOrNote(name: "Energie", samples: snapshot.energyCurve, color: Theme.energy)
            }.opacity(model.isStale ? 0.55 : 1)
        }
        .pageInset()
    }
}

struct StressPage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model
    private static let gaugeSize: CGFloat = (WKInterfaceDevice.current().screenBounds.width * 0.45).rounded()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            StandTitle(title: "Stress", snapshot: snapshot, isAverage: snapshot.stressIsAverage)
            Group {
                HStack(spacing: Theme.Space.s) {
                    TickGauge(value: snapshot.stress, word: snapshot.stress.map(WatchText.stress) ?? "Kein Wert")
                        .frame(width: Self.gaugeSize, height: Self.gaugeSize).accessibilityLabel(snapshot.stressIsAverage ? "Stress, Tagesmittel" : "Stress")
                    VStack(alignment: .leading, spacing: 3) {
                        stat("Höchster", values.max())
                        stat("Tiefster", values.min())
                        stat("Schnitt", values.isEmpty ? nil : values.reduce(0, +) / Double(values.count))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                CurveOrNote(name: "Stress", samples: snapshot.stressCurve, color: Theme.neutral)
            }.opacity(model.isStale ? 0.55 : 1)
        }
        .pageInset()
    }

    private var values: [Double] { snapshot.stressCurve.map(\.value) }

    private func stat(_ name: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text.ganz(WatchText.score(value)).font(.figure(17)).foregroundStyle(value.map { Ramp.stress.color(at: $0 / 100) } ?? Theme.textFaint)
            Text.ganz(name).font(.system(size: 10)).foregroundStyle(Theme.textSoft)
        }
        .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
    }
}

struct NachtPage: View {
    let snapshot: Snapshot
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WatchTitle("Heute Nacht", detail: snapshot.isDemo ? "Beispiel" : nil)
            if let bedtime = model.bedtime {
                VStack(alignment: .leading, spacing: -2) {
                    Text.ganz("Ins Bett um").font(.footnote).foregroundStyle(Theme.textSoft)
                    HStack(spacing: 6) {
                        Text(Format.time(bedtime)).font(.figure(42)).foregroundStyle(Theme.sleep).minimumScaleFactor(0.7).lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "moon.fill").font(.title2).foregroundStyle(Theme.sleep).accessibilityHidden(true)
                    }
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    lines(.footnote)
                    lines(.system(size: 12))
                    lines(.system(size: 11)).minimumScaleFactor(0.7)
                }
            } else {
                Spacer(minLength: 0)
                WatchNote(symbol: "moon.fill", title: "Noch keine Empfehlung", text: model.isStale ? "Öffne Lichtstand am iPhone für den Plan dieser Nacht." : "Sie entsteht, sobald eine Nacht mit der Uhr aufgezeichnet ist.", color: Theme.sleep)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pageInset()
    }

    /// Beide Zeilen in derselben Größe, dazwischen der Anteil der letzten Nacht an ihrem Bedarf.
    private func lines(_ font: Font) -> some View {
        VStack(spacing: 5) {
            line("Bedarf", snapshot.tonightNeedMinutes.map { Format.duration($0) } ?? "–")
            line(model.isStale ? "Zuletzt" : "Letzte Nacht", snapshot.sleepMinutes.map { Format.duration($0) } ?? "–")
            if let slept = snapshot.sleepMinutes, let need = snapshot.needMinutes, need > 0 { SleepBar(fraction: slept / need) }
        }.font(font)
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text.ganz(name).foregroundStyle(Theme.textSoft)
            Spacer(minLength: 6)
            Text.ganz(value).monospacedDigit().foregroundStyle(Theme.text)
        }
        .lineLimit(1).accessibilityElement(children: .combine)
    }
}

/// Geschlafene Zeit im Verhältnis zum Bedarf jener Nacht.
private struct SleepBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.nightCard)
                Capsule().fill(LinearGradient(colors: Ramp.sleep.colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vom Bedarf geschlafen")
        .accessibilityValue("\(Int((fraction * 100).rounded())) Prozent")
    }
}
