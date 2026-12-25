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
        do { try await store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read) } catch { throw HealthProblem.translate(error, while: .asking) }
    }

    /// Ob Apple Health noch nie (oder für neue Datenarten noch nicht) gefragt hat. Eine Ablehnung beim Lesen verrät iOS nicht.
    /// Gibt iOS keine Auskunft, weil jeder Zugriff fehlt, zählt das ebenso als „noch nicht erlaubt“.
    public func needsAuthorization() async -> Bool {
        guard Self.isAvailable else { return false }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: HealthTypes.share, read: HealthTypes.read) { status, error in
                continuation.resume(returning: status == .shouldRequest || error.map(HealthProblem.isMissingAccess) == true)
            }
        }
    }
}

public enum HealthProblem: LocalizedError, Sendable {
    case unavailable, locked
    /// Der Nutzer wurde noch nie gefragt.
    case notAsked
    /// Der App fehlt die HealthKit-Berechtigung, z. B. nach einer Installation ohne passende Signatur.
    case noEntitlement
    /// `isChange`: Ein vorhandener Eintrag sollte weg, nicht ein neuer hinein.
    case writeDenied(String, isChange: Bool = false)
    case readFailed(String), writeFailed(String), failed(String)

    /// Wobei ein Fehler auftrat, damit die Meldung dazu passt.
    enum Activity { case asking, reading, writing }

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Auf diesem Gerät gibt es kein Apple Health."
        case .locked: "Apple Health ist gesperrt. Entsperre dein Gerät und versuche es noch einmal."
        case .notAsked: "Lichtstand ist noch nicht mit Apple Health verbunden. Erlaube zuerst den Zugriff."
        case .noEntitlement: "Diese Installation von Lichtstand darf Apple Health nicht benutzen. Installiere die App neu und mit der Berechtigung für HealthKit."
        case .writeDenied(let what, let isChange): "Lichtstand darf \(what) \(isChange ? "in Apple Health nicht ändern" : "nicht in Apple Health sichern"). Du kannst das in der Health-App erlauben: Profilbild antippen, dann „Apps“ und „Lichtstand“."
        case .readFailed(let text): "Deine Werte ließen sich nicht aus Apple Health lesen: \(text)"
        case .writeFailed(let text): "Apple Health hat den Eintrag nicht angenommen: \(text)"
        case .failed(let text): "Apple Health meldet einen Fehler: \(text)"
        }
    }

    /// Nie gefragt oder Zugriff ganz gesperrt. Beim Lesen heißt das „keine Werte“, eine einzelne Ablehnung verschweigt iOS.
    static func isMissingAccess(_ error: Error) -> Bool {
        guard let code = (error as? HKError)?.code else { return false }
        return code == .errorAuthorizationNotDetermined || code == .errorAuthorizationDenied
    }

    static func translate(_ error: Error, while activity: Activity) -> Error {
        if error is HealthProblem || error is CancellationError { return error }
        guard let health = error as? HKError else { return general(error.localizedDescription, activity) }
        switch health.code {
        case .errorDatabaseInaccessible: return HealthProblem.locked
        case .errorHealthDataUnavailable, .errorHealthDataRestricted: return HealthProblem.unavailable
        case .errorAuthorizationNotDetermined: return HealthProblem.notAsked
        case .errorAuthorizationDenied: return activity == .writing ? HealthProblem.writeDenied("diesen Eintrag") : HealthProblem.noEntitlement
        default: return general(health.localizedDescription, activity)
        }
    }

    private static func general(_ text: String, _ activity: Activity) -> HealthProblem {
        switch activity {
        case .asking: return .failed(text)
        case .reading: return .readFailed(text)
        case .writing: return .writeFailed(text)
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
            .bodyMass, .bodyFatPercentage, .leanBodyMass, .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
            .dietaryWater, .dietaryCaffeine, .workoutEffortScore, .estimatedWorkoutEffortScore,
        ]
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKCategoryType(.appleStandHour), HKObjectType.workoutType()]
        for id in quantities { types.insert(HKQuantityType(id)) }
        return types
    }
}
#endif
