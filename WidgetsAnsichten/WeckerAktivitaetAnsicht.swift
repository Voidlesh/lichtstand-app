import LichtstandKit
import LichtstandUI
import SwiftUI

// Ansichten der Live-Aktivität des Weckers. Sie kennen AlarmKit nicht und lassen sich deshalb auch in Tests zeichnen.

/// Restzeit bis zum nächsten Klingeln, vom System weitergezählt.
struct WeckerRestzeit: View {
    let fires: Date
    /// Beginn der Zählung. Liegt er nach dem Ende, steht die Uhr auf null.
    var now = Date()
    var body: some View {
        Text(timerInterval: min(now, fires)...fires, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1)
    }
}

/// Sperrbildschirm und Banner. `fires` ist nur beim Schlummern gesetzt.
struct WeckerAktivitaetAnsicht: View {
    let fires: Date?
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            IconRing("alarm.fill", color: Theme.sleep).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(fires == nil ? "Guten Morgen" : "Schlummern").font(.headline).foregroundStyle(Theme.text)
                if let fires { Text(WakeText.snooze(until: fires)).font(.subheadline).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: Theme.Space.s)
            if let fires { WeckerRestzeit(fires: fires).font(.figure(34)).foregroundStyle(Theme.sleep).minimumScaleFactor(0.6).frame(width: 100, alignment: .trailing) }
        }
        .padding(Theme.Space.l).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
    }
}
