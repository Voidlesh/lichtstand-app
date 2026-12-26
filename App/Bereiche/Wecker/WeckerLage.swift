import Foundation
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Was die Oberfläche über den Wecker zeigt: der eigene, im Demo-Modus der Beispielwecker. Alle Sätze stehen in `WakeDisplay`.
@MainActor
struct WeckerLage {
    let display: WakeDisplay
    /// Feste Uhrzeit für Bilder.
    var clock: Date?
    var alarm: WakeAlarm { display.alarm }
    func now(_ date: Date) -> Date { clock ?? date }
}

extension AppModel {
    /// Titel des Ausfalls, der in diesem App-Start schon gemeldet wurde.
    private static var toldAboutAlarm: String?

    var wecker: WeckerLage {
        #if DEBUG
        if Pruefansicht.current != nil, Pruefansicht.alarmProbe != nil, let probe = WeckerProbe.current {
            let shown = probe.show(data.wakeAlarm)
            return WeckerLage(display: shown.display, clock: shown.clock)
        }
        #endif
        let real = Wecker.shared.display
        guard data.settings.demoMode else { return WeckerLage(display: real) }
        let sample = data.wakeAlarm, status = sample.next(after: Date()).map { WakeStatus.armed(next: $0) } ?? .off
        return WeckerLage(display: WakeDisplay(alarm: sample, status: status, watch: real.watch, expiry: real.expiry, own: .init(alarm: real.alarm, status: real.status)))
    }

    /// Stellt den Wecker oder schaltet ihn aus. Im Demo-Modus ändert sich nur das Beispiel. `false`: `Wecker.problem` sagt, was gilt.
    func setWakeAlarm(_ alarm: WakeAlarm) async -> Bool {
        if data.settings.demoMode { update(\.wakeAlarm) { $0 = alarm }; return true }
        guard await Wecker.shared.set(alarm) else { return false }
        // Wurde inzwischen der Demo-Modus eingeschaltet, holt der nächste Start den neueren Stand nach.
        if !data.settings.demoMode { update(\.wakeAlarm) { $0 = alarm } }
        // Läuft die App bald ab, kann nur eine Mitteilung rechtzeitig daran erinnern.
        if alarm.isOn, Wecker.expiry != nil { Task { if await Reminders.requestPermission() { await Wecker.shared.refresh() } } }
        return true
    }

    /// Gleicht mit iOS ab und sagt einmal je App-Start Bescheid, wenn der echte Wecker nicht sicher klingelt.
    func checkWecker() async {
        await Wecker.shared.refresh()
        #if DEBUG
        if Pruefansicht.current != nil { return }      // sonst verdeckt der Wecker eines früheren Tests das Bild
        #endif
        guard let alert = Wecker.shared.display.alert(now: Date()), Self.toldAboutAlarm != alert.title else { return }
        Self.toldAboutAlarm = alert.title
        notice = "\(alert.title). \(alert.text)"
    }
}

/// Knopf, der einen Ausfall behebt.
struct WeckerLoesung: View {
    let fix: WakeFix
    @Environment(\.openURL) private var openURL
    @State private var isBusy = false

    var body: some View {
        Button(action: act) { if isBusy { ProgressView().tint(Theme.onAccent) } else { Text.ganz(fix == .settings ? "Einstellungen öffnen" : "Noch einmal stellen") } }
            .buttonStyle(.main).disabled(isBusy)
    }

    private func act() {
        guard fix == .retry else {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            return
        }
        isBusy = true
        Task { await Wecker.shared.retry(); isBusy = false }
    }
}

/// Ganz oben auf der Übersicht, solange der Wecker an, aber nicht sicher gestellt ist.
struct WeckerWarnung: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lage = model.wecker
        // Ohne Ausfall gar keine Ansicht, sonst bliebe oben eine Lücke.
        if lage.display.alert(now: lage.now(Date())) != nil {
            TimelineView(.everyMinute) { time in
                if let alert = lage.display.alert(now: lage.now(time.date)) { card(alert) }
            }
        }
    }

    private func card(_ alert: WakeAlert) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconRing("alarm.fill", color: Theme.attention).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    WeckerText(alert.title).font(.headline).foregroundStyle(Theme.attention)
                    WeckerText(alert.text).font(.subheadline).foregroundStyle(Theme.textSoft)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if let fix = alert.fix { WeckerLoesung(fix: fix) }
        }
        .glassCard()
    }
}
