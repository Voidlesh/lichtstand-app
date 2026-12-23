#if DEBUG
import Foundation
import LichtstandKit

/// Nur im Debug-Build und nur im Simulator: ersetzt AlarmKit, das dort nicht zuverlässig ist. Start: `-weckerprobe bereit`
@MainActor
final class WeckerProbe: WeckerDienst {
    enum Zustand: String { case bereit, uhrfehlt, uhrproblem, abgelehnt, fehler, bestaetigt, aus }

    static let current: WeckerProbe? = {
        if let state = Pruefansicht.alarmProbe.flatMap(Zustand.init) { return WeckerProbe(state) }
        return Pruefansicht.current == nil ? nil : WeckerProbe(.bereit)
    }()

    private struct Refused: LocalizedError { var errorDescription: String? { "Probe lehnt ab" } }
    let state: Zustand
    private var alarms: [UUID: PhoneAlarm.State] = [:]
    private init(_ state: Zustand) { self.state = state }

    var permission: WeckerErlaubnis { state == .abgelehnt ? .denied : .allowed }
    func requestPermission() async throws -> WeckerErlaubnis { permission }
    func existing() throws -> [UUID: PhoneAlarm.State] { alarms }
    /// `fehler`: nimmt nur 07:00 an, damit ein bestehender Wecker sich nicht mehr ändern lässt.
    func schedule(_ alarm: PhoneAlarm) async throws {
        if state == .fehler, alarm.hour != 7 { throw Refused() }
        alarms[alarm.id] = .scheduled
    }
    func cancel(_ id: UUID) throws { alarms[id] = nil }
    func stop(_ id: UUID) throws { if alarms[id] == .busy { alarms[id] = .scheduled } }
    func observe(_ onChange: @escaping @MainActor () async -> Void) {}

    var watch: WatchStatus {
        switch state { case .uhrfehlt: .noWatch; case .uhrproblem: .problem(.backgroundOff); default: .ready }
    }

    /// Was die Seite für den Beispielwecker zeigen soll.
    func show(_ alarm: WakeAlarm, now: Date) -> (alarm: WakeAlarm, status: WakeStatus) {
        if state == .aus { return (alarm.turnedOff(at: now), .off) }
        guard let next = alarm.next(after: now) else { return (alarm, .off) }
        switch state {
        case .abgelehnt: return (alarm, .denied)
        case .fehler: return (alarm, .notArmed)
        case .bestaetigt: return (alarm, .confirmed(next, next: alarm.next(after: next)))
        default: return (alarm, .armed(next: next))
        }
    }
}
#endif
