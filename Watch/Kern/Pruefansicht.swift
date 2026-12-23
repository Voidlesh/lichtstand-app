#if DEBUG
import Foundation
import LichtstandKit

/// Nur im Debug-Build: öffnet eine Seite mit Beispieldaten, damit die CI sie fotografieren kann. Start: `-pruefansicht nacht`
enum Pruefansicht {
    /// Zustände rund ums Training, die sonst eine echte Messung brauchen.
    enum Training: String { case auswahl, lauf, steuerung, satz, pause, uebungen, fertig, anstrengung }

    private static let name: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-pruefansicht"), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }()
    static let page = name.flatMap(WatchModel.Page.init)
    static let training = name.flatMap(Training.init)

    static func sampleState() -> PhoneState {
        let demo = DemoData.make(days: 60), now = DemoData.clock(), profile = demo.input.profile
        let snapshot = Snapshot(output: Engine.run(demo.input, now: now), day: .today, record: demo.input.records[.today], profile: profile, now: now)
        return PhoneState(snapshot: snapshot, routines: demo.routines, exercises: ExerciseLibrary.all, maxHeartRate: 190)
    }
}
#endif
