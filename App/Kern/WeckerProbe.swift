#if DEBUG
import Foundation
import LichtstandKit

/// Nur im Debug-Build und nur im Simulator: ersetzt AlarmKit, das dort nicht zuverlässig ist. Start: `-weckerprobe bereit`
/// Zusammen mit `-pruefansicht` zeigt sie den Zustand wie bei einem echten Wecker, ohne sie steht dort der Demo-Modus.
@MainActor
final class WeckerProbe: AlarmService {
    enum Zustand: String {
        case bereit, uhroffen, uhrfehlt, uhrapp, uhrproblem, uhrerlaubnis, uhrhaengt, uhrfehler
        case abgelehnt, unbekannt, fehler, haengt, bestaetigt, einmalig, wochenende, ablauf, aus, leer
    }

    static let current: WeckerProbe? = {
        if let state = Pruefansicht.alarmProbe.flatMap(Zustand.init) { return WeckerProbe(state) }
        return Pruefansicht.current == nil ? nil : WeckerProbe(.bereit)
    }()

    private struct Refused: LocalizedError { var errorDescription: String? { "Probe lehnt ab" } }
    let state: Zustand
    private var alarms: [UUID: PhoneAlarm.State] = [:]
    private(set) var permission: AlarmPermission
    private init(_ state: Zustand) {
        self.state = state
        permission = state == .abgelehnt ? .denied : state == .unbekannt ? .unknown : .allowed
    }

    func requestPermission() async throws -> AlarmPermission {
        if permission == .unknown { permission = .allowed }
        return permission
    }
    func existing() throws -> [UUID: PhoneAlarm.State] { alarms }
    /// `fehler`: nimmt nur 07:00 an, damit ein bestehender Wecker sich nicht mehr ändern lässt. `haengt`: antwortet nie.
    func schedule(_ alarm: PhoneAlarm) async throws {
        if state == .fehler, alarm.hour != 7 { throw Refused() }
        if state == .haengt { try await Task.sleep(for: .seconds(3600)) }
        alarms[alarm.id] = .scheduled
    }
    func cancel(_ id: UUID) throws { alarms[id] = nil }
    func stop(_ id: UUID) throws {}

    var watch: WatchStatus {
        switch state {
        case .uhroffen: .notOpened
        case .uhrfehlt: .noWatch
        case .uhrapp: .appMissing
        case .uhrproblem: .problem(.backgroundOff)
        case .uhrerlaubnis: .problem(.notApproved)
        case .uhrhaengt: .problem(.stuck)
        case .uhrfehler: .problem(.other)
        case .wochenende: .problem(.tooFar)
        default: .ready
        }
    }

    /// Zustand für ein Bild, dazu die Uhrzeit, zu der er im Betrieb vorkommt.
    func show(_ sample: WakeAlarm) -> (display: WakeDisplay, clock: Date?) {
        let now = Date()
        var alarm = sample, clock: Date?, status = WakeStatus.off, expiry: Date?
        switch state {
        case .leer: alarm = WakeAlarm()
        case .aus: alarm = alarm.turnedOff(at: now)
        case .einmalig: alarm.weekdays = []; alarm = alarm.armed(at: now)
        case .wochenende:
            alarm.weekdays = Array(1...5)
            let friday = (0...6).map { DayKey(now).adding($0) }.first { $0.weekday == 5 } ?? DayKey(now)
            clock = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: friday.start())
        case .bestaetigt: clock = alarm.next(after: now)?.addingTimeInterval(-12 * 60)
        default: break
        }
        if let next = alarm.next(after: clock ?? now) {
            switch state {
            case .abgelehnt: status = .denied
            case .fehler, .unbekannt, .haengt: status = .notArmed
            case .bestaetigt: status = .confirmed(next, next: alarm.next(after: next))
            default: status = .armed(next: next)
            }
            if state == .ablauf { expiry = next.addingTimeInterval(-3600) }
        }
        return (WakeDisplay(alarm: alarm, status: status, watch: watch, expiry: expiry), clock)
    }
}
#endif
