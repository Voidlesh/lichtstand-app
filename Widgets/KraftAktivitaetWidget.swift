import ActivityKit
import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

/// Laufendes Krafttraining auf Sperrbildschirm und Dynamic Island. Tippen öffnet die App.
struct KraftAktivitaetWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KraftAktivitaetAttribute.self) { context in
            KraftAktivitaetAnsicht(title: context.attributes.title, start: context.attributes.start, stand: context.state, isOver: context.isStale)
                .activityBackgroundTint(Theme.night)
                .activitySystemActionForegroundColor(Theme.text)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.title, systemImage: "dumbbell.fill")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.load).lineLimit(1).minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    KraftDauer(start: context.attributes.start).font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: Theme.Space.s) {
                        KraftAktuell(stand: context.state, isOver: context.isStale)
                        KraftBalken(stand: context.state, isOver: context.isStale)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Theme.load).accessibilityLabel("Krafttraining")
            } compactTrailing: {
                KraftKurz(stand: context.state, isOver: context.isStale)
            } minimal: {
                KraftKurz(stand: context.state, isOver: context.isStale).font(.caption2)
            }
            .keylineTint(Theme.load)
        }
    }
}
