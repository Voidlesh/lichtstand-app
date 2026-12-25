import Foundation
import LichtstandKit
import Observation

/// Womit eine Krafteinheit beginnt.
struct TrainingStart {
    var title: String, routineID: UUID?
    var planID: UUID?, unitID: UUID?
    init(title: String, routineID: UUID? = nil, planID: UUID? = nil, unitID: UUID? = nil) {
        self.title = title; self.routineID = routineID; self.planID = planID; self.unitID = unitID
    }
}

/// Vorbelegung für das Eintragen von Hand.
struct TrainingEintragVorgabe: Identifiable {
    let id = UUID()
    var kind: WorkoutKind?, day: DayKey = .today, minutes: Int?, title = ""
    var planID: UUID?, unitID: UUID?
}

/// Steuert, was über der Trainingsseite liegt: laufende Einheit und Eintragen.
@MainActor @Observable
final class TrainingAblauf {
    var running: StrengthSession?
    var entry: TrainingEintragVorgabe?
    /// Neuer Start, während noch eine Einheit offen ist.
    var conflict: TrainingStart?

    func start(_ start: TrainingStart, model: AppModel) {
        if model.openSession != nil { conflict = start } else { begin(start, model: model) }
    }

    func resume(_ model: AppModel) {
        conflict = nil
        running = model.openSession
    }

    /// Verwirft eine offene Einheit und beginnt neu.
    func begin(_ start: TrainingStart, model: AppModel) {
        conflict = nil
        KraftMitteilung.cancel()
        let blocks = model.data.routines.first { $0.id == start.routineID }?.blocks.map { model.prefilled($0) } ?? []
        let session = StrengthSession(routineID: start.routineID, title: start.title, blocks: blocks).keepingOrigin(from: model.data.foreignTexts)
        KraftMerker(sessionID: session.id, planID: start.planID, unitID: start.unitID).save()
        model.update(\.sessions, recompute: false) { list in list.removeAll { $0.end == nil }; list.append(session) }
        running = session
    }

    /// Planeinheit beginnen: Kraft läuft live, alles andere wird eingetragen.
    func start(_ unit: PlannedWorkout, plan: TrainingPlan, day: DayKey, model: AppModel) {
        if unit.kind.isStrength {
            start(TrainingStart(title: unit.title, routineID: unit.routineID, planID: plan.id, unitID: unit.id), model: model)
        } else {
            entry = TrainingEintragVorgabe(kind: unit.kind, day: min(day, .today), minutes: unit.targetMinutes, title: unit.title, planID: plan.id, unitID: unit.id)
        }
    }
}
