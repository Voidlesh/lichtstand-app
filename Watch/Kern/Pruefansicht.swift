#if DEBUG
import Foundation
import LichtstandKit

/// Nur im Debug-Build: öffnet eine Seite mit Beispieldaten, damit die CI sie fotografieren kann. Start: `-pruefansicht nacht`
enum Pruefansicht {
    static let page: WatchModel.Page? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-pruefansicht"), args.indices.contains(i + 1) else { return nil }
        return WatchModel.Page(rawValue: args[i + 1])
    }()

    static func sampleState() -> PhoneState {
        let demo = DemoData.make(days: 60), now = Date(), profile = demo.input.profile
        let snapshot = Snapshot(output: Engine.run(demo.input), day: .today, record: demo.input.records[.today], profile: profile, now: now)
        return PhoneState(snapshot: snapshot, routines: demo.routines, exercises: ExerciseLibrary.all, maxHeartRate: 190)
    }
}
#endif
