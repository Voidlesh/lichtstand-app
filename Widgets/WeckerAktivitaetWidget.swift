import ActivityKit
import AlarmKit
import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

/// Schlummernder Wecker auf Sperrbildschirm und Dynamic Island. Ohne diese Ansicht darf iOS Wecker mit Schlummern verwerfen.
struct WeckerAktivitaetWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WakeMetadata>.self) { context in
            WeckerAktivitaetAnsicht(fires: context.state.fires)
                .activityBackgroundTint(Theme.page)
                .activitySystemActionForegroundColor(Theme.text)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { WeckerAktivitaetAnsicht(fires: context.state.fires) }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(Theme.sleep).accessibilityLabel("Wecker")
            } compactTrailing: {
                if let fires = context.state.fires { WeckerRestzeit(fires: fires).foregroundStyle(Theme.sleep).frame(width: 44) }
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(Theme.sleep).accessibilityLabel("Wecker")
            }
            .keylineTint(Theme.sleep)
        }
    }
}

private extension AlarmPresentationState {
    /// Nächstes Klingeln, solange er schlummert.
    var fires: Date? { if case .countdown(let countdown) = mode { countdown.fireDate } else { nil } }
}
