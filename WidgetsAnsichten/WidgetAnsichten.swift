import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

struct WidgetNight: View {
    let color: Color
    var body: some View {
        ZStack {
            Theme.page
            RadialGradient(colors: [color.opacity(0.26), .clear], center: .init(x: 0.5, y: -0.1), startRadius: 0, endRadius: 240)
        }
    }
}

struct WertEntry: TimelineEntry {
    let stand: StandEntry, metric: Metric
    var date: Date { stand.date }
}

/// Uhrzeit des Stands, „Beispiel“ im Demo-Modus oder der nächste Schritt, wenn für heute noch nichts da ist.
private struct StandLine: View {
    let entry: StandEntry
    var body: some View {
        Text(entry.today.map { $0.isDemo ? "Beispiel" : "Stand \(Format.time($0.updated))" } ?? "App öffnen")
            .font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.8)
    }
}

struct TagesstandView: View {
    let entry: WertEntry
    @Environment(\.widgetFamily) private var family

    var body: some View { if family == .systemMedium { DreiWerteView(stand: entry.stand) } else { EinWertView(entry: entry) } }
}

struct EinWertView: View {
    let entry: WertEntry

    var body: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            MetricRing(metric: entry.metric, snapshot: entry.stand.today, size: 32).frame(width: 66)
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: entry.metric.symbol).foregroundStyle(entry.metric.color).widgetAccentable().accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(entry.metric.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                if let target = entry.metric.target(entry.stand.today) {
                    Text(target.text).font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                }
                StandLine(entry: entry.stand)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DreiWerteView: View {
    let stand: StandEntry
    private let three: [Metric] = [.load, .recovery, .sleep]

    var body: some View {
        HStack(spacing: Theme.Space.l) {
            ForEach(three, id: \.self) { metric in
                VStack(spacing: 6) {
                    MetricRing(metric: metric, snapshot: stand.today, size: 32).frame(maxWidth: 74)
                    Text(metric.name).font(.caption).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                LightOrb().frame(width: 26, height: 26).widgetAccentable()
                Spacer(minLength: 0)
                StandLine(entry: stand)
            }.frame(width: 62, alignment: .leading)
        }
    }
}

struct EnergieView: View {
    let entry: StandEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label(Metric.energy.name, systemImage: Metric.energy.symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.recovery).widgetAccentable()
                Spacer()
                StandLine(entry: entry)
            }
            HStack(alignment: .bottom, spacing: Theme.Space.l) {
                Text(Metric.energy.text(entry.today)).font(.figure(46)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(Metric.energy.label(entry.today)).accessibilityValue(Metric.energy.spoken(entry.today))
                curve.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private var curve: some View {
        let samples = entry.today?.energyCurve ?? []
        if samples.count > 1, let first = samples.first, let last = samples.last {
            VStack(spacing: 2) {
                StillCurve(name: Metric.energy.name, samples: samples, color: Theme.recovery)
                HStack { Text(Format.time(first.date)); Spacer(); Text(Format.time(last.date)) }
                    .font(.caption2.monospacedDigit()).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
            }
        } else {
            Text(entry.today == nil ? "Für heute gibt es noch keinen Stand." : "Die Kurve entsteht im Lauf des Tages.")
                .font(.footnote).foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}

struct NachtView: View {
    let entry: StandEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Heute Nacht", systemImage: "moon.zzz.fill").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sleep).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
            Spacer(minLength: 0)
            if let bedtime = entry.bedtime {
                Text(entry.snapshot?.isDemo == true ? "Beispiel: ins Bett um" : "Ins Bett um").font(.caption).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                Text(Format.time(bedtime)).font(.figure(40)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                if let need = entry.snapshot?.tonightNeedMinutes {
                    Text("Bedarf \(Format.duration(need))").font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                Text("–").font(.figure(40)).foregroundStyle(Theme.text).accessibilityLabel("keine Empfehlung")
                Text("Der Plan entsteht aus deiner letzten Nacht.").font(.caption2).foregroundStyle(Theme.textSoft)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WasserView: View {
    let entry: StandEntry
    private var fraction: Double? { entry.today.map { $0.waterMl / max($0.waterGoalMl, 1) } }

    var body: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            ZStack {
                RingArc(fraction ?? 0, ramp: .water, lineWidth: 7, track: Theme.cardStrong).widgetAccentable()
                Text(fraction.map { Format.percent($0) } ?? "–").font(.figure(16)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 10)
            }.frame(width: 66, height: 66)
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: "drop.fill").foregroundStyle(Theme.sleep).widgetAccentable()
                Spacer(minLength: 0)
                if entry.today?.isDemo == true { Text("Beispiel").font(.caption2).foregroundStyle(Theme.textSoft) }
                Text(entry.today.map { liters($0.waterMl) } ?? "–").font(.figure(24)).foregroundStyle(Theme.text)
                Text(entry.today.map { "von \(liters($0.waterGoalMl)) l" } ?? "App öffnen").font(.caption2).foregroundStyle(Theme.textSoft)
            }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.today?.isDemo == true ? "Wasser (Beispiel)" : "Wasser")
        .accessibilityValue(entry.today.map { "\(liters($0.waterMl)) von \(liters($0.waterGoalMl)) Litern" } ?? "keine Daten")
    }

    private func liters(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE"))) }
}

struct SperrbildschirmView: View {
    let entry: WertEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline: Label("\(entry.metric.label(entry.stand.today)) \(entry.metric.text(entry.stand.today))", systemImage: entry.metric.symbol)
        case .accessoryRectangular: SperrRechteckView(stand: entry.stand)
        default: SperrRundView(entry: entry)
        }
    }
}

struct SperrRundView: View {
    let entry: WertEntry
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            MetricRing(metric: entry.metric, snapshot: entry.stand.today, size: 19, showsSymbol: true).frame(width: 36, height: 46)
        }
    }
}

struct SperrRechteckView: View {
    let stand: StandEntry
    private let three: [Metric] = [.load, .recovery, .sleep]

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 6) {
                ForEach(three, id: \.self) { metric in
                    VStack(spacing: 1) {
                        MetricRing(metric: metric, snapshot: stand.today, size: 19)
                        Text(metric.name).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity)
                }
            }
            DemoLine(snapshot: stand.today)
        }
    }
}
