import Foundation

/// Entscheidet, was über den echten Wecker nach außen geht: die Mitteilung aus dem Hintergrund und der Stand für die Uhr.
/// Einen Ausfall sagt beides erst nach einem Abgleich mit iOS (`PhoneWaker.isChecked`). Vorher kann er sich noch von selbst erledigen.
public enum WakeReport {
    public enum Notice: Equatable, Sendable { case none, send(WakeAlert), withdraw }

    /// `told`: Titel des zuletzt gemeldeten Ausfalls, damit jeder nur einmal kommt.
    public static func notice(_ display: WakeDisplay, isChecked: Bool, isBackground: Bool, told: String?, now: Date, calendar: Calendar = .current) -> Notice {
        // Vor dem Ablauf der App warnt eine eigene, geplante Mitteilung.
        guard let alert = display.alert(now: now, isLasting: true, calendar: calendar), alert.fix != nil else { return told == nil ? .none : .withdraw }
        return isChecked && isBackground && told != alert.title ? .send(alert) : .none
    }

    /// `nil`: nichts schicken, die Uhr behält ihren letzten Stand.
    public static func watch(_ display: WakeDisplay, isChecked: Bool, now: Date, calendar: Calendar = .current) -> PhoneWake? {
        guard !display.alarm.isUntouched else { return nil }
        let isArmed: Bool
        switch display.state(now: now, calendar: calendar) {
        case .rings, .done: isArmed = true
        case .denied, .notArmed:
            guard isChecked else { return nil }
            isArmed = false
        case .off, .example, .expiring: isArmed = false
        }
        var skipped: Date?
        if case .confirmed(let date, _) = display.status { skipped = date }
        return PhoneWake(alarm: display.alarm, isArmed: isArmed, skipped: skipped, at: now)
    }
}
