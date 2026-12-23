import LichtstandKit
import LichtstandUI
import SwiftUI

/// Der Wecker auf der Schlafseite, führt zur eigenen Seite.
struct WeckerAbschnitt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lage = model.wecker, line = line(lage)
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Wecker")
            NavigationLink { WeckerView() } label: {
                HStack(spacing: Theme.Space.m) {
                    IconRing("alarm.fill", color: Theme.sleep, fraction: lage.isOn ? 1 : 0).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lage.alarm.isUntouched ? "Wecker stellen" : WakeText.time(lage.alarm)).scaledFigure(23).foregroundStyle(lage.isOn || lage.alarm.isUntouched ? Theme.text : Theme.textFaint)
                        Text(line.text).font(.subheadline).foregroundStyle(line.color)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    ArrowBox()
                }
                .glassCard().accessibilityElement(children: .combine)
            }
            .buttonStyle(.card)
        }
    }

    /// Das Wichtigste zuerst: Problem am iPhone, dann die Uhr.
    private func line(_ lage: WeckerLage) -> (text: String, color: Color) {
        switch lage.status {
        case .off: return (lage.alarm.isUntouched ? "Kein Wecker gestellt" : "Aus", Theme.textSoft)
        case .denied: return ("iPhone darf nicht klingeln", Theme.attention)
        case .notArmed: return ("Am iPhone nicht gestellt", Theme.attention)
        case .confirmed: return ("Für heute aus", Theme.good)
        case .armed: break
        }
        switch lage.watch {
        case .ready: return ("Uhr bereit", Theme.good)
        case .notOpened: return ("Öffne Lichtstand auf der Uhr", Theme.load)
        case .problem(.tooFar): return ("Uhr am Abend davor öffnen", Theme.textSoft)
        case .problem: return ("Uhr nicht bereit", Theme.attention)
        case .noWatch, .appMissing: return ("Nur iPhone", Theme.textSoft)
        }
    }
}
