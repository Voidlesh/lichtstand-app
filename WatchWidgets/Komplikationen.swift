import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

@main
struct LichtstandKomplikationen: WidgetBundle {
    var body: some Widget {
        ErholungKomplikation()
        BelastungKomplikation()
        SchlafKomplikation()
        EnergieKomplikation()
        StressKomplikation()
    }
}

struct ErholungKomplikation: Widget {
    var body: some WidgetConfiguration { komplikation(.recovery, "Wie erholt du heute bist.") }
}
struct BelastungKomplikation: Widget {
    var body: some WidgetConfiguration { komplikation(.load, "Belastung heute mit Zielbereich.") }
}
struct SchlafKomplikation: Widget {
    var body: some WidgetConfiguration { komplikation(.sleep, "Dein Schlafwert der letzten Nacht.") }
}
struct EnergieKomplikation: Widget {
    var body: some WidgetConfiguration { komplikation(.energy, "Deine Energie, im Rechteck als Kurve.") }
}
struct StressKomplikation: Widget {
    var body: some WidgetConfiguration { komplikation(.stress, "Dein Stress, im Rechteck als Kurve.") }
}

@MainActor private func komplikation(_ metric: Metric, _ text: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: "lichtstand.uhr.\(metric.rawValue)", provider: StandProvider()) { entry in
        KomplikationView(metric: metric, entry: entry)
            .containerBackground(Theme.night, for: .widget)
            .widgetURL(URL(string: "lichtstand://\(metric == .energy || metric == .stress ? "energie" : "stand")"))
    }
    .configurationDisplayName(metric.name)
    .description(text)
    .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
}

struct KomplikationView: View {
    let metric: Metric, entry: StandEntry
    @Environment(\.widgetFamily) private var family
    private var snapshot: Snapshot? { entry.today }

    var body: some View {
        switch family {
        case .accessoryCorner: corner
        case .accessoryInline: Label(inlineText, systemImage: metric.symbol)
        case .accessoryRectangular: rectangular
        default: circular
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            MetricWindow(metric: metric, snapshot: snapshot, size: 17, showsSymbol: true)
                .frame(width: 32, height: 40)
        }
    }

    private var corner: some View {
        Text(metric.text(snapshot))
            .font(.figure(24)).foregroundStyle(Theme.text)
            .widgetCurvesContent()
            .widgetLabel {
                Gauge(value: min(max(metric.value(snapshot) ?? 0, 0), 100), in: 0...100) { Text(metric.name) }
                    .gaugeStyle(.accessoryLinearCapacity).tint(metric.color)
            }
            .accessibilityLabel(metric.name)
            .accessibilityValue(metric.spoken(snapshot))
    }

    private var inlineText: String {
        let base = "\(metric.name) \(metric.text(snapshot))"
        return targetText.map { "\(base) · \($0)" } ?? base
    }
    private var targetText: String? {
        metric.target(snapshot).map { "Ziel \(Int($0.lowerBound.rounded()))–\(Int($0.upperBound.rounded()))" }
    }

    @ViewBuilder private var rectangular: some View {
        switch metric {
        case .energy: curve(snapshot?.energyCurve ?? [])
        case .stress: curve(snapshot?.stressCurve ?? [])
        default: threeValues
        }
    }

    private func curve(_ samples: [Sample]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Label(metric.name, systemImage: metric.symbol).font(.caption2).foregroundStyle(metric.color).widgetAccentable()
                Spacer(minLength: 2)
                Text(metric.text(snapshot)).font(.figure(20)).foregroundStyle(Theme.text)
            }.lineLimit(1).minimumScaleFactor(0.7)
            if samples.count > 1 {
                StillCurve(name: metric.name, samples: samples, color: metric.color)
            } else {
                Text(snapshot == nil ? "Öffne Lichtstand am iPhone." : "Noch keine Kurve.").font(.caption2).foregroundStyle(Theme.textSoft)
                Spacer(minLength: 0)
            }
        }
    }

    /// Der gewählte Wert steht zuerst, daneben die beiden anderen.
    private var threeValues: some View {
        let base: [Metric] = [.load, .recovery, .sleep]
        let all: [Metric] = [metric] + base.filter { $0 != metric }
        return HStack(spacing: 6) {
            ForEach(all, id: \.self) { item in
                VStack(spacing: 1) {
                    MetricWindow(metric: item, snapshot: snapshot, size: 18)
                    Text(item.name).font(.system(size: 10)).foregroundStyle(item == metric ? Theme.text : Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth: .infinity)
            }
        }
    }
}
