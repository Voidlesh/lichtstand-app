import AppIntents
import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

@main
struct LichtstandWidgets: WidgetBundle {
    var body: some Widget {
        TagesstandWidget()
        TagesringeWidget()
        EnergieWidget()
        NachtWidget()
        WasserWidget()
        SperrbildschirmWidget()
        KraftAktivitaetWidget()
        WeckerAktivitaetWidget()
    }
}

// MARK: Wählbarer Wert

enum MetricChoice: String, AppEnum {
    case recovery, load, sleep, energy, stress

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wert"
    static let caseDisplayRepresentations: [MetricChoice: DisplayRepresentation] = [
        .recovery: "Erholung", .load: "Belastung", .sleep: "Schlaf", .energy: "Energie", .stress: "Stress",
    ]
    var metric: Metric {
        switch self { case .recovery: .recovery; case .load: .load; case .sleep: .sleep; case .energy: .energy; case .stress: .stress }
    }
}

struct WertIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Wert wählen"
    static let description = IntentDescription("Legt fest, welchen Wert das Widget zeigt.")

    @Parameter(title: "Wert", default: .recovery) var choice: MetricChoice
    init() {}
}

struct WertProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WertEntry { WertEntry(stand: .sample(Date()), metric: .recovery) }
    func snapshot(for configuration: WertIntent, in context: Context) async -> WertEntry {
        WertEntry(stand: StandTimeline.current(isPreview: context.isPreview), metric: configuration.choice.metric)
    }
    func timeline(for configuration: WertIntent, in context: Context) async -> Timeline<WertEntry> {
        let base = StandTimeline.make()
        return Timeline(entries: base.entries.map { WertEntry(stand: $0, metric: configuration.choice.metric) }, policy: base.policy)
    }
}

// MARK: Widgets

struct TagesstandWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lichtstand.tagesstand", intent: WertIntent.self, provider: WertProvider()) { entry in
            TagesstandView(entry: entry).containerBackground(for: .widget) { WidgetNight(color: entry.metric.color) }
        }
        .configurationDisplayName("Tagesstand")
        .description("Klein: ein Wert deiner Wahl. Mittel: Belastung, Erholung und Schlaf.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TagesringeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lichtstand.tagesringe", provider: StandProvider()) { entry in
            TagesringeView(entry: entry).containerBackground(for: .widget) { WidgetNight(color: Theme.sleep) }
        }
        .configurationDisplayName("Drei Ringe")
        .description("Datum, Belastung, Erholung und Schlaf auf einen Blick.")
        .supportedFamilies([.systemSmall])
    }
}

struct EnergieWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lichtstand.energie", provider: StandProvider()) { entry in
            EnergieView(entry: entry).containerBackground(for: .widget) { WidgetNight(color: Metric.energy.color) }
        }
        .configurationDisplayName("Energie")
        .description("Deine Energie im Tagesverlauf.")
        .supportedFamilies([.systemMedium])
    }
}

struct NachtWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lichtstand.nacht", provider: StandProvider()) { entry in
            NachtView(entry: entry).containerBackground(for: .widget) { WidgetHimmel() }
        }
        .configurationDisplayName("Heute Nacht")
        .description("Wann du für genug Schlaf ins Bett solltest.")
        .supportedFamilies([.systemSmall])
    }
}

struct WasserWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lichtstand.wasser", provider: StandProvider()) { entry in
            WasserView(entry: entry).containerBackground(for: .widget) { WidgetNight(color: Theme.water) }
        }
        .configurationDisplayName("Wasser")
        .description("Wie viel du heute getrunken hast.")
        .supportedFamilies([.systemSmall])
    }
}

struct SperrbildschirmWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lichtstand.sperrbildschirm", intent: WertIntent.self, provider: WertProvider()) { entry in
            SperrbildschirmView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Lichtstand")
        .description("Rund und Zeile: ein Wert deiner Wahl. Rechteck: Belastung, Erholung und Schlaf.")
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}
