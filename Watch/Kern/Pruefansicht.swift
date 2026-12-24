#if DEBUG
import Foundation
import LichtstandKit

/// Nur im Debug-Build: öffnet eine Seite mit Beispieldaten, damit die CI sie fotografieren kann. Start: `-pruefansicht nacht`
/// Wirkt nur im Simulator, eine echte Uhr zeigt immer echte Daten.
enum Pruefansicht {
    /// Zustände rund ums Training, die sonst eine echte Messung brauchen.
    enum Training: String { case auswahl, lauf, steuerung, beenden, satz, pause, uebungen, fertig, anstrengung }

    /// Zustände des Weckers, die sonst eine Nacht brauchen.
    enum Wecker: String {
        case wecker, weckerleer, weckerproblem, weckerstumm, weckerstellt, weckerweit, weckerakku, weckereinmal
        case weckerlauscht, weckerklingelt, weckerstopp, weckersendet, weckeraus, weckeroffline, weckernoch, weckerunklar, weckermorgen
    }

    private static let name: String? = {
        #if !targetEnvironment(simulator)
        return nil
        #else
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-pruefansicht"), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
        #endif
    }()
    /// `beispiel` zeigt die erste Seite so, wie sie im Demo-Modus aussieht.
    private static let isDemo = name == "beispiel"
    static let page = isDemo ? WatchModel.Page.stand : name.flatMap(WatchModel.Page.init)
    static let training = name.flatMap(Training.init)
    static let wecker = name.flatMap(Wecker.init)
    /// `-unten`: Die Wecker-Seite beginnt am Ende, für Bilder des unteren Teils.
    static let startsAtBottom = name != nil && ProcessInfo.processInfo.arguments.contains("-unten")
    static let isOpen = page != nil || training != nil || wecker != nil

    static func sampleState() -> PhoneState {
        let demo = DemoData.make(), now = DemoData.clock(), profile = demo.input.profile
        let snapshot = Snapshot(output: Engine.run(demo.input, now: now), day: .today, record: demo.input.records[.today], profile: profile, now: now, isDemo: isDemo)
        let routines = demo.routines.map { StrengthMath.filled($0, from: demo.input.strength) }
        // Wie vom iPhone: nur die Übungen, die in den Routinen vorkommen.
        let used = Set(routines.flatMap(\.blocks).map(\.exerciseID))
        return PhoneState(snapshot: snapshot, routines: routines, exercises: ExerciseLibrary.all.filter { used.contains($0.id) }, maxHeartRate: 190)
    }
}
#endif
