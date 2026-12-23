import HealthKit
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Was auf der Uhr gestartet werden kann.
struct TrainingChoice: Identifiable, Hashable {
    var kind: WorkoutKind
    var title: String
    var symbol: String
    var location: HKWorkoutSessionLocationType = .unknown
    var routine: Routine?
    var id: String { "\(kind.rawValue)-\(location.rawValue)-\(routine?.id.uuidString ?? "")" }

    static let freeStrength = TrainingChoice(kind: .strength, title: "Ohne Routine", symbol: "figure.strengthtraining.traditional", location: .indoor)
    static let endurance: [TrainingChoice] = [
        .init(kind: .running, title: "Laufen draußen", symbol: "figure.run", location: .outdoor),
        .init(kind: .running, title: "Laufband", symbol: "figure.run", location: .indoor),
        .init(kind: .cycling, title: "Rad draußen", symbol: "figure.outdoor.cycle", location: .outdoor),
        .init(kind: .cycling, title: "Ergometer", symbol: "figure.indoor.cycle", location: .indoor),
        .init(kind: .walking, title: "Gehen", symbol: "figure.walk", location: .outdoor),
        .init(kind: .hiking, title: "Wandern", symbol: "figure.hiking", location: .outdoor),
        .init(kind: .rowing, title: "Rudergerät", symbol: "figure.rower", location: .indoor),
        .init(kind: .hiit, title: "Intervalle", symbol: "figure.highintensity.intervaltraining"),
    ]
    static let ball: [TrainingChoice] = [
        .init(kind: .football, title: "Fußball", symbol: "figure.soccer", location: .outdoor),
        .init(kind: .football, title: "Hallenfußball", symbol: "figure.soccer", location: .indoor),
        .init(kind: .handball, title: "Handball", symbol: "figure.handball", location: .indoor),
        .init(kind: .tennis, title: "Tennis", symbol: "figure.tennis"),
        .init(kind: .other, title: "Anderer Ballsport", symbol: "sportscourt.fill"),
    ]
    static let more: [TrainingChoice] = [
        .init(kind: .core, title: "Rumpf", symbol: "figure.core.training", location: .indoor),
        .init(kind: .yoga, title: "Yoga", symbol: "figure.yoga"),
        .init(kind: .mobility, title: "Beweglichkeit", symbol: "figure.flexibility"),
        .init(kind: .other, title: "Sonstiges", symbol: "figure.mixed.cardio"),
    ]
    static func strength(_ routine: Routine) -> TrainingChoice {
        .init(kind: .strength, title: routine.name, symbol: "figure.strengthtraining.traditional", location: .indoor, routine: routine)
    }

    var configuration: HKWorkoutConfiguration {
        let result = HKWorkoutConfiguration()
        result.activityType = kind.healthType
        result.locationType = location
        return result
    }
}

extension WorkoutKind {
    /// Kraft in Bernstein, jede andere Bewegung in Grün.
    var color: Color { isStrength ? Theme.strength : Theme.accent }
    var healthType: HKWorkoutActivityType {
        switch self {
        case .strength: .traditionalStrengthTraining
        case .running: .running
        case .cycling: .cycling
        case .walking: .walking
        case .hiking: .hiking
        case .swimming: .swimming
        case .rowing: .rowing
        case .hiit: .highIntensityIntervalTraining
        case .handball: .handball
        case .football: .soccer
        case .tennis: .tennis
        case .yoga: .yoga
        case .core: .coreTraining
        case .mobility: .flexibility
        case .other: .other
        }
    }
    init(healthType: HKWorkoutActivityType) { self = WorkoutKind.allCases.first { $0.healthType == healthType } ?? .other }
    /// Ob die Uhr eine Strecke messen kann: draußen überall dort, wo man vorankommt, drinnen nur beim Laufen und Gehen (Laufband).
    func measuresDistance(isIndoor: Bool) -> Bool {
        let onFoot: [WorkoutKind] = [.running, .walking, .hiking], outdoors: [WorkoutKind] = [.cycling, .rowing]
        return onFoot.contains(self) || (!isIndoor && outdoors.contains(self))
    }
}
