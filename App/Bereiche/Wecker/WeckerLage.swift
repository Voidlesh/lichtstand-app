import Foundation
import LichtstandKit
import LichtstandUI

/// Was die Oberfläche über den Wecker zeigt: der eigene, im Demo-Modus der Beispielwecker.
struct WeckerLage {
    var alarm: WakeAlarm, status: WakeStatus, watch: WatchStatus
    /// Nur im Demo-Modus: was mit dem echten Wecker ist.
    var demoText: String?

    var isOn: Bool { status != .off }
    /// Nächster Termin, der wirklich klingeln soll.
    var next: Date? {
        switch status {
        case .armed(let next): next
        case .confirmed(_, let next): next
        case .off, .denied, .notArmed: alarm.next(after: Date())
        }
    }
    /// Ab wann die Uhr wecken darf.
    var opens: String { Self.opens(alarm) }
    static func opens(_ alarm: WakeAlarm) -> String {
        let minutes = (alarm.hour * 60 + alarm.minute - alarm.windowMinutes + 1440) % 1440
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// Zeile in den Einstellungen.
    var settingsText: String {
        switch status {
        case .off: "Aus"
        case .denied: "Braucht deine Erlaubnis"
        case .notArmed: "Nicht gestellt"
        case .armed, .confirmed: "\(WakeText.time(alarm)), \(WakeText.days(alarm.weekdays))"
        }
    }
}

extension AppModel {
    /// In diesem App-Start schon gesagt, dass die Erlaubnis fehlt.
    private static var toldAboutAlarm = false

    var wecker: WeckerLage {
        guard userData.isDemo else { return WeckerLage(alarm: Wecker.shared.alarm, status: Wecker.shared.status, watch: Wecker.shared.watch) }
        let own = Wecker.shared.alarm, now = Date()
        let text = own.next(after: now) == nil ? "Beispielwecker. Er klingelt nicht." : "Beispielwecker. Dein eigener Wecker um \(WakeText.time(own)) bleibt gestellt."
        #if DEBUG
        if let probe = WeckerProbe.current {
            let shown = probe.show(data.wakeAlarm, now: now)
            return WeckerLage(alarm: shown.alarm, status: shown.status, watch: probe.watch, demoText: text)
        }
        #endif
        return WeckerLage(alarm: data.wakeAlarm, status: data.wakeAlarm.next(after: now).map { .armed(next: $0) } ?? .off, watch: .ready, demoText: text)
    }

    /// Stellt den Wecker oder schaltet ihn aus. Im Demo-Modus ändert sich nur das Beispiel. `false`: nichts geändert.
    func setWakeAlarm(_ alarm: WakeAlarm) async -> Bool {
        if userData.isDemo { update(\.wakeAlarm) { $0 = alarm }; return true }
        guard await Wecker.shared.set(alarm) else { return false }
        // Wurde inzwischen der Demo-Modus eingeschaltet, holt der nächste Start den neueren Stand nach.
        if !userData.isDemo { update(\.wakeAlarm) { $0 = alarm } }
        return true
    }

    /// Gleicht mit iOS ab und sagt einmal je App-Start Bescheid, wenn die Erlaubnis fehlt.
    func checkWecker() async {
        await Wecker.shared.refresh()
        guard Wecker.shared.status == .denied, !Self.toldAboutAlarm else { return }
        Self.toldAboutAlarm = true
        notice = "Dein Wecker kann nicht klingeln. Lichtstand hat keine Erlaubnis dafür. Öffne Einstellungen › Wecker."
    }
}
