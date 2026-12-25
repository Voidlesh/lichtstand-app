#if DEBUG
import Foundation
import LichtstandKit

/// Probe für `Kanarienprobe`: die Weckzeit, auch auf dem Umweg über die empfohlene Schlafenszeit.
/// Beide Male ist ein Wecker gestellt, nur zu verschiedenen Zeiten. Der Text darf sich dadurch nicht ändern.
extension Kanarienprobe {
    static let weckzeit = Kanarienprobe(
        clear: { set(6, 50, in: $0) },
        fill: { model in
            // Der Plan muss dem Wecker wirklich folgen, sonst wäre die Probe wertlos.
            guard model.today?.sleep?.tonight.followsAlarm == true else { return false }
            set(6, 7, in: model)
            return model.data.wakeAlarm.minute == 7
        },
        arrived: { model in
            guard let plan = model.today?.sleep?.tonight else { return false }
            return plan.followsAlarm && Calendar.current.component(.minute, from: plan.wakeTime) == 7
        },
        words: ["Wecker"])

    @MainActor private static func set(_ hour: Int, _ minute: Int, in model: AppModel) {
        model.update(\.wakeAlarm, recompute: false) { alarm in
            alarm.hour = hour; alarm.minute = minute; alarm.weekdays = Array(1...7)
            alarm = alarm.armed(at: .now)
        }
    }
}
#endif
