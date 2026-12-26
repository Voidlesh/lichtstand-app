import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

/// Grund der Widgets: Graphit, oben ein Schein in der Farbe des Werts, feine Kante.
struct WidgetNight: View {
    let color: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.card, Theme.page], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [color.opacity(0.2), .clear], startPoint: .topLeading, endPoint: .center)
            ContainerRelativeShape().strokeBorder(Theme.line, lineWidth: 1)
        }
    }
}

/// Nachthimmel hinter dem Schlaf-Widget.
struct WidgetHimmel: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.nightTop, Theme.nightPage], startPoint: .top, endPoint: .bottom)
            StarField(count: 26)
            ContainerRelativeShape().strokeBorder(Theme.nightLine, lineWidth: 1)
        }
    }
}

struct WertEntry: TimelineEntry {
    let stand: StandEntry, metric: Metric
    var date: Date { stand.date }
}

/// Uhrzeit des Stands, „Beispiel“ im Demo-Modus oder der nächste Schritt, wenn für heute noch nichts da ist.
/// Mit `lead` steht die Angabe kurz dahinter: „Ziel 45 bis 65 · 12:19“.
private struct StandLine: View {
    let entry: StandEntry
    var lead: String?
    var body: some View { Text(text).font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7) }
    private var text: String {
        guard let today = entry.today else { return "App öffnen" }
        let time = Format.time(today.updated)
        if let lead { return "\(lead) · \(today.isDemo ? "Beispiel" : time)" }
        return today.isDemo ? "Beispiel" : "Stand \(time)"
    }
}

/// Zeichen und Name oben im Widget.
private struct WidgetTitle: View {
    let title: String, symbol: String, color: Color
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(color).widgetAccentable().accessibilityHidden(true)
            Text.ganz(title).foregroundStyle(Theme.text)
        }.font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
    }
}

struct TagesstandView: View {
    let entry: WertEntry
    @Environment(\.widgetFamily) private var family

    var body: some View { if family == .systemMedium { DreiWerteView(stand: entry.stand) } else { EinWertView(entry: entry) } }
}

/// Klein: Name, großer Ring, Ziel oder Stand.
struct EinWertView: View {
    let entry: WertEntry
    @Environment(\.widgetRenderingMode) private var mode
    private var today: Snapshot? { entry.stand.today }

    var body: some View {
        VStack(spacing: 6) {
            WidgetTitle(title: entry.metric.name, symbol: entry.metric.symbol, color: entry.metric.color).frame(maxWidth: .infinity, alignment: .leading)
            gauge.frame(maxWidth: .infinity, maxHeight: .infinity)
            StandLine(entry: entry.stand, lead: entry.metric.note(today))
        }
    }

    /// Stress hat wie in der App die Skala aus Strichen. Einfarbig wäre deren Scheibe eine volle Fläche, dort bleibt der Ring.
    @ViewBuilder private var gauge: some View {
        if entry.metric == .stress, mode == .fullColor {
            TickGauge(value: today?.stress, word: today?.stress.map(stressWord) ?? "Kein Wert").accessibilityLabel(Metric.stress.label(today))
        } else {
            MetricRing(metric: entry.metric, snapshot: today, size: 26, showsUnit: true)
        }
    }

    private func stressWord(_ value: Double) -> String { value < StressReport.mediumStart ? "Niedrig" : value < StressReport.highStart ? "Mittel" : "Hoch" }
}

/// Klein: Datum und die drei Ringe im Quadrat.
struct TagesringeView: View {
    let entry: StandEntry
    private static let german = Locale(identifier: "de_DE")

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                date.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ring(.load)
            }
            HStack(spacing: 10) { ring(.recovery); ring(.sleep) }
        }
    }

    private var date: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text.ganz(entry.date.formatted(Date.FormatStyle(locale: Self.german).weekday(.wide))).font(.caption2.weight(.medium)).foregroundStyle(Theme.textSoft)
            Text.ganz(entry.date.formatted(Date.FormatStyle(locale: Self.german).day())).font(.figure(24)).foregroundStyle(Theme.text)
            Text.ganz(entry.today.map { $0.isDemo ? "Beispiel" : entry.date.formatted(Date.FormatStyle(locale: Self.german).month(.wide)) } ?? "App öffnen")
                .font(.caption2.weight(.medium)).foregroundStyle(Theme.textSoft)
        }.lineLimit(1).minimumScaleFactor(0.6).accessibilityElement(children: .combine)
    }

    private func ring(_ metric: Metric) -> some View {
        MetricRing(metric: metric, snapshot: entry.today, size: 18, showsSymbol: true, marksDemo: false).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Mittel: die drei Ringe mit Namen, darüber der Stand.
struct DreiWerteView: View {
    let stand: StandEntry
    @Environment(\.widgetRenderingMode) private var mode
    private let three: [Metric] = [.load, .recovery, .sleep]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                companion.frame(width: 18, height: 18)
                Text("Heute").font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: Theme.Space.s)
                StandLine(entry: stand)
            }
            HStack(spacing: Theme.Space.l) {
                ForEach(three, id: \.self) { metric in
                    VStack(spacing: 4) {
                        MetricRing(metric: metric, snapshot: stand.today, size: 24, showsUnit: true).frame(maxHeight: .infinity)
                        Text(metric.name).font(.caption.weight(.medium)).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7).accessibilityHidden(true)
                    }.frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Einfarbig würde die Kugel zur vollen Scheibe.
    @ViewBuilder private var companion: some View {
        if mode == .fullColor { LightOrb() } else { Image(systemName: "circle.bottomhalf.filled").resizable().scaledToFit().widgetAccentable().accessibilityHidden(true) }
    }
}

struct EnergieView: View {
    let entry: StandEntry
    private var samples: [Sample] { entry.today?.energyCurve ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                WidgetTitle(title: Metric.energy.name, symbol: Metric.energy.symbol, color: Theme.energy)
                Spacer()
                StandLine(entry: entry)
            }
            HStack(alignment: .bottom, spacing: Theme.Space.l) {
                VStack(alignment: .leading, spacing: -2) {
                    Text.ganz(Metric.energy.text(entry.today)).font(.figure(42)).foregroundStyle(Theme.text)
                    Text("von 100").font(.caption2).foregroundStyle(Theme.textSoft)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Metric.energy.label(entry.today)).accessibilityValue(Metric.energy.spoken(entry.today))
                curve.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            WidgetTicks(fraction: (entry.today?.energy ?? 0) / 100)
        }
    }

    @ViewBuilder private var curve: some View {
        if samples.count > 1, let first = samples.first, let last = samples.last {
            VStack(spacing: 1) {
                StillCurve(name: Metric.energy.name, samples: samples, color: Theme.energy)
                HStack { Text.ganz(Format.time(first.date)); Spacer(); Text.ganz(Format.time(last.date)) }
                    .font(.caption2.monospacedDigit()).foregroundStyle(Theme.textFaint).lineLimit(1).accessibilityHidden(true)
            }
        } else {
            Text.ganz(entry.today == nil ? "Für heute gibt es noch keinen Stand." : "Die Kurve entsteht im Lauf des Tages.")
                .font(.footnote).foregroundStyle(Theme.textSoft).lineLimit(3).minimumScaleFactor(0.8)
        }
    }
}

struct NachtView: View {
    let entry: StandEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetTitle(title: "Heute Nacht", symbol: "moon.fill", color: Theme.sleep)
            Spacer(minLength: 0)
            if let bedtime = entry.bedtime {
                Text(entry.snapshot?.isDemo == true ? "Beispiel: ins Bett um" : "Ins Bett um").font(.caption).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                Text(Format.time(bedtime)).font(.figure(40)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                if let need = entry.snapshot?.tonightNeedMinutes {
                    Text("Bedarf \(Format.duration(need))").font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                Text("–").font(.figure(40)).foregroundStyle(Theme.text).accessibilityLabel("keine Empfehlung")
                Text.ganz("Der Plan entsteht aus deiner letzten Nacht.").font(.caption2).foregroundStyle(Theme.textSoft)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WasserView: View {
    let entry: StandEntry
    private var today: Snapshot? { entry.today }
    private var fraction: Double { today.map { $0.waterMl / max($0.waterGoalMl, 1) } ?? 0 }

    var body: some View {
        VStack(spacing: 6) {
            WidgetTitle(title: "Wasser", symbol: "drop.fill", color: Theme.water).frame(maxWidth: .infinity, alignment: .leading)
            ring.frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(footer).font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(today?.isDemo == true ? "Wasser (Beispiel)" : "Wasser")
        .accessibilityValue(today.map { "\(liters($0.waterMl)) von \(liters($0.waterGoalMl)) Litern" } ?? "keine Daten")
    }

    private var ring: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height)
            ZStack {
                WidgetRing(fraction: fraction, ramp: .water, lineWidth: width * 0.11)
                VStack(spacing: -1) {
                    Text.ganz(today.map { liters($0.waterMl) } ?? "–").font(.figure(width * 0.27)).foregroundStyle(Theme.text)
                    Text("Liter").font(.system(size: width * 0.12, weight: .medium)).foregroundStyle(Theme.textSoft)
                }.lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, width * 0.15)
            }
            .frame(width: width, height: width).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.aspectRatio(1, contentMode: .fit)
    }

    private var footer: String {
        guard let today else { return "App öffnen" }
        let goal = "von \(liters(today.waterGoalMl)) l"
        return "\(goal) · \(today.isDemo ? "Beispiel" : Format.percent(fraction))"
    }

    private func liters(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(1...2)).locale(Locale(identifier: "de_DE"))) }
}

struct SperrbildschirmView: View {
    let entry: WertEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline: Label("\(entry.metric.title(entry.stand.today)) \(entry.metric.inline(entry.stand.today))", systemImage: entry.metric.symbol).lineLimit(1)
            .accessibilityLabel("\(entry.metric.label(entry.stand.today)), \(entry.metric.spoken(entry.stand.today))")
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
            MetricRing(metric: entry.metric, snapshot: entry.stand.today, size: 20, showsSymbol: true).padding(4)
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
                        MetricRing(metric: metric, snapshot: stand.today, size: 18)
                        Text(metric.name).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity)
                }
            }
            DemoLine(snapshot: stand.today)
        }
    }
}
