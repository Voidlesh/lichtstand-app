import LichtstandKit
import LichtstandUI
import SwiftUI

/// Liegt über allem, auch über einem Training: erst das Wecken, danach die Rückmeldung vom iPhone.
struct WeckerKlingelt: View {
    @Environment(WeckerUhr.self) private var wake

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.s) {
                if let outcome = wake.outcome { after(outcome) } else if case .ringing(let ticket) = wake.phase { ringing(ticket) }
            }
            .frame(maxWidth: .infinity).padding(.horizontal, Theme.Space.s)
        }
        .background { NightGlow(color: Theme.sleep) }
    }

    @ViewBuilder private func ringing(_ ticket: WakeTicket) -> some View {
        TimelineView(.everyMinute) { time in
            let now = wake.frozen ?? time.date
            VStack(spacing: Theme.Space.s) {
                VStack(spacing: -2) {
                    Text("Guten Morgen").font(.headline).foregroundStyle(Theme.text)
                    Text(Format.time(now)).font(.figure(46)).foregroundStyle(Theme.sleep).lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
                Button { wake.confirm() } label: { Text("Ich bin wach").frame(maxWidth: .infinity) }
                    .mainButton().accessibilityHint("Schaltet auch den Wecker am iPhone aus.")
                Button { wake.sleepOn() } label: {
                    Text(ticket.occurrence.timeIntervalSince(now) >= 120 ? "Bis \(Format.time(ticket.occurrence)) weiterschlafen" : "Stopp")
                        .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                .softButton()
            }
        }
    }

    @ViewBuilder private func after(_ outcome: WeckerUhr.Outcome) -> some View {
        switch outcome {
        case .sending:
            ProgressView().tint(Theme.accent).frame(height: 40)
            Text("iPhone wird benachrichtigt").font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
        case .off: WatchNote(symbol: "checkmark.circle.fill", title: "Guten Morgen", text: "Der iPhone-Wecker ist aus.", color: Theme.good)
        case .stays(let time, let reached):
            WatchNote(symbol: "iphone.radiowaves.left.and.right", title: reached ? "Das iPhone klingelt noch" : "iPhone nicht erreicht",
                      text: "Es klingelt um \(Format.time(time)) trotzdem.", color: Theme.load)
        case .morning: WatchNote(symbol: "sun.max.fill", title: "Guten Morgen", text: "Klingelt das iPhone noch, stoppe es dort.", color: Theme.good)
        }
        Button { wake.closeOutcome() } label: { Text("Fertig").frame(maxWidth: .infinity) }.softButton()
    }
}
