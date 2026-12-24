import ActivityKit
import AlarmKit
import Foundation
import LichtstandKit
import LichtstandUI

/// Stellt Wecker über AlarmKit. Sie klingeln auch bei Stummschaltung und Fokus und ohne laufende App.
@MainActor
struct AlarmKitDienst: AlarmService {
    private static let snoozeSeconds = 9 * 60.0
    private static let weekdays: [Locale.Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    private var manager: AlarmManager { .shared }

    var permission: AlarmPermission { Self.permission(manager.authorizationState) }

    private static func permission(_ state: AlarmManager.AuthorizationState) -> AlarmPermission {
        switch state {
        case .authorized: .allowed
        case .denied: .denied
        case .notDetermined: .unknown
        @unknown default: .unknown
        }
    }

    func requestPermission() async throws -> AlarmPermission { Self.permission(try await manager.requestAuthorization()) }

    func existing() throws -> [UUID: PhoneAlarm.State] {
        try Dictionary(manager.alarms.map { ($0.id, Self.state($0.state)) }, uniquingKeysWith: { a, _ in a })
    }

    private static func state(_ state: Alarm.State) -> PhoneAlarm.State {
        switch state {
        case .scheduled: .scheduled
        case .alerting: .ringing
        case .countdown, .paused: .snoozing
        // Unbekanntes wird nie gestoppt.
        @unknown default: .snoozing
        }
    }

    func cancel(_ id: UUID) throws { try manager.cancel(id: id) }
    func stop(_ id: UUID) throws { try manager.stop(id: id) }

    func schedule(_ alarm: PhoneAlarm) async throws {
        let countdown = alarm.snoozes ? Alarm.CountdownDuration(preAlert: nil, postAlert: Self.snoozeSeconds) : nil
        let configuration = AlarmManager.AlarmConfiguration(countdownDuration: countdown, schedule: Self.schedule(alarm), attributes: Self.attributes(alarm),
                                                            stopIntent: nil, secondaryIntent: nil, sound: .default)
        _ = try await manager.schedule(id: alarm.id, configuration: configuration)
    }

    /// Meldet sich, sobald sich Wecker oder Erlaubnis außerhalb der App geändert haben.
    func observe(_ onChange: @escaping @MainActor () async -> Void) {
        Task { for await _ in manager.alarmUpdates { await onChange() } }
        Task { for await _ in manager.authorizationUpdates { await onChange() } }
    }

    private static func schedule(_ alarm: PhoneAlarm) -> Alarm.Schedule {
        let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
        switch alarm.rule {
        case .weekly(let day): return .relative(.init(time: time, repeats: .weekly([weekdays[min(max(day, 1), 7) - 1]])))
        case .once: return .relative(.init(time: time, repeats: .never))
        case .fixed(let date): return .fixed(date)
        }
    }

    private static func attributes(_ alarm: PhoneAlarm) -> AlarmAttributes<WakeMetadata> {
        let snooze = AlarmButton(text: "Schlummern", textColor: Theme.text, systemImageName: "zzz")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: "Guten Morgen", secondaryButton: alarm.snoozes ? snooze : nil, secondaryButtonBehavior: alarm.snoozes ? .countdown : nil)
        } else {
            alert = .init(title: "Guten Morgen", stopButton: AlarmButton(text: "Stopp", textColor: Theme.text, systemImageName: "stop.fill"),
                          secondaryButton: alarm.snoozes ? snooze : nil, secondaryButtonBehavior: alarm.snoozes ? .countdown : nil)
        }
        let countdown = alarm.snoozes ? AlarmPresentation.Countdown(title: "Schlummern", pauseButton: nil) : nil
        return AlarmAttributes(presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: nil), metadata: WakeMetadata(), tintColor: Theme.sleep)
    }
}
