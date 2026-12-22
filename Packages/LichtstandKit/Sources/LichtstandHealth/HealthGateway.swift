#if canImport(HealthKit)
import Foundation
import HealthKit
import LichtstandKit

/// Einziger Zugang zu Apple Health. Lesen: `HealthRead`, Schreiben: `HealthWrite`, Beobachten: `HealthChanges`.
public final class HealthGateway: @unchecked Sendable {
    let store = HKHealthStore()
    public init() {}

    public static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Metadaten-Schlüssel, der ein HealthKit-Training mit einer `StrengthSession` verbindet (`uuidString`). iPhone und Uhr benutzen denselben.
    public static let strengthSessionKey = "LichtstandStrengthSession"
    /// Gefühlte Anstrengung 1–10 an selbst gesicherten Trainings.
    public static let effortKey = "LichtstandEffort"

    public func requestAuthorization() async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        do { try await store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read) } catch { throw HealthProblem.translate(error) }
    }

    /// Ob Apple Health noch nie (oder für neue Datenarten noch nicht) gefragt hat. Eine Ablehnung beim Lesen verrät iOS nicht.
    public func needsAuthorization() async -> Bool {
        guard Self.isAvailable else { return false }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: HealthTypes.share, read: HealthTypes.read) { status, _ in
                continuation.resume(returning: status == .shouldRequest)
            }
        }
    }
}

public enum HealthProblem: LocalizedError, Sendable {
    case unavailable, locked, denied(String), failed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Auf diesem Gerät gibt es kein Apple Health."
        case .locked: "Apple Health ist gesperrt. Entsperre dein Gerät und versuche es noch einmal."
        case .denied(let what): "Lichtstand darf \(what) nicht sichern. Du kannst das in der Health-App unter Teilen › Apps › Lichtstand erlauben."
        case .failed(let text): "Apple Health meldet einen Fehler: \(text)"
        }
    }

    static func translate(_ error: Error) -> Error {
        if error is HealthProblem || error is CancellationError { return error }
        guard let health = error as? HKError else { return HealthProblem.failed(error.localizedDescription) }
        switch health.code {
        case .errorDatabaseInaccessible: return HealthProblem.locked
        case .errorHealthDataUnavailable, .errorHealthDataRestricted: return HealthProblem.unavailable
        case .errorAuthorizationDenied, .errorAuthorizationNotDetermined: return HealthProblem.denied("diese Daten")
        default: return HealthProblem.failed(health.localizedDescription)
        }
    }
}

enum HealthTypes {
    static let meal: [(HKQuantityTypeIdentifier, HKUnit, @Sendable (Nutrients) -> Double)] = [
        (.dietaryEnergyConsumed, .kilocalorie(), { $0.kcal }),
        (.dietaryProtein, .gram(), { $0.protein }),
        (.dietaryCarbohydrates, .gram(), { $0.carbs }),
        (.dietaryFatTotal, .gram(), { $0.fat }),
        (.dietaryFiber, .gram(), { $0.fiber }),
        (.dietarySugar, .gram(), { $0.sugar }),
        (.dietaryFatSaturated, .gram(), { $0.saturatedFat }),
        (.dietarySodium, .gram(), { $0.salt / 2.5 }),     // Health kennt nur Natrium
    ]

    static var share: Set<HKSampleType> {
        var types: Set<HKSampleType> = [HKQuantityType(.dietaryWater), HKQuantityType(.dietaryCaffeine), HKQuantityType(.bodyMass),
                                        HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()]
        for entry in meal { types.insert(HKQuantityType(entry.0)) }
        return types
    }

    static var read: Set<HKObjectType> {
        let quantities: [HKQuantityTypeIdentifier] = [
            .heartRate, .restingHeartRate, .walkingHeartRateAverage, .heartRateVariabilitySDNN, .heartRateRecoveryOneMinute, .vo2Max,
            .respiratoryRate, .oxygenSaturation, .appleSleepingWristTemperature,
            .stepCount, .distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceRowing, .walkingSpeed,
            .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime, .timeInDaylight,
            .bodyMass, .bodyFatPercentage, .leanBodyMass, .bloodPressureSystolic, .bloodPressureDiastolic,
            .dietaryWater, .dietaryCaffeine, .workoutEffortScore, .estimatedWorkoutEffortScore,
        ]
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKCategoryType(.appleStandHour), HKObjectType.workoutType()]
        for id in quantities { types.insert(HKQuantityType(id)) }
        return types
    }
}
#endif
