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

private extension Metric {
    /// Seite der Uhr, die sich beim Antippen öffnet.
    var page: String { switch self { case .energy: "energie"; case .stress: "stress"; case .recovery, .load, .sleep: "stand" } }
}

@MainActor private func komplikation(_ metric: Metric, _ text: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: "lichtstand.uhr.\(metric.rawValue)", provider: StandProvider()) { entry in
        KomplikationView(metric: metric, entry: entry)
            .containerBackground(Theme.page, for: .widget)
            .widgetURL(URL(string: "lichtstand://\(metric.page)"))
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
        case .accessoryInline: Label(inlineText, systemImage: metric.symbol).lineLimit(1).accessibilityLabel("\(metric.label(snapshot)), \(metric.spoken(snapshot))\(targetText.map { ", \($0)" } ?? "")")
        case .accessoryRectangular: KomplikationRechteck(metric: metric, snapshot: snapshot)
        default: KomplikationRund(metric: metric, snapshot: snapshot)
        }
    }

    private var corner: some View {
        Text.ganz(metric.text(snapshot))
            .font(.figure(24)).foregroundStyle(Theme.text)
            .widgetCurvesContent()
            .widgetLabel {
                Gauge(value: min(max(metric.value(snapshot) ?? 0, 0), 100), in: 0...100) { Text.ganz(metric.title(snapshot)) }
                    .gaugeStyle(.accessoryLinearCapacity).tint(metric.color)
            }
            .accessibilityLabel(metric.label(snapshot))
            .accessibilityValue(metric.spoken(snapshot))
    }

    private var inlineText: String {
        let base = "\(metric.title(snapshot)) \(metric.inline(snapshot))"
        return targetText.map { "\(base) · \($0)" } ?? base
    }
    private var targetText: String? {
        metric.target(snapshot).map { $0.text }
    }
}
