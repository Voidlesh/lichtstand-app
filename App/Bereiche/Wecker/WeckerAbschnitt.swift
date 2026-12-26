import LichtstandKit
import LichtstandUI
import SwiftUI

/// Der Wecker auf der Schlafseite, führt zur eigenen Seite.
struct WeckerAbschnitt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lage = model.wecker
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Wecker")
            NavigationLink { WeckerView() } label: { TimelineView(.everyMinute) { time in card(lage, time.date) } }.buttonStyle(.card)
        }
    }

    private func card(_ lage: WeckerLage, _ date: Date) -> some View {
        let display = lage.display, now = lage.now(date), line = display.sleep(now: now)
        let isSafe = display.rings(now: now) != nil || display.alarm.isUntouched
        return HStack(spacing: Theme.Space.m) {
            IconRing("alarm.fill", color: line.tone == .warn ? Theme.attention : Theme.sleep, fraction: display.isOn ? 1 : 0).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(display.sleepTitle(now: now)).scaledFigure(23).foregroundStyle(isSafe ? Theme.text : Theme.textFaint)
                WeckerText(line.text).font(.subheadline).foregroundStyle(line.tone.color)
                if line.tone != .warn, let note = display.expiryNote(now: now) { WeckerText(note).font(.footnote).foregroundStyle(Theme.attention) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ArrowBox()
        }
        .glassCard().accessibilityElement(children: .combine)
    }
}
