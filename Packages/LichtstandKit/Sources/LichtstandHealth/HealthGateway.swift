#if canImport(HealthKit)
import Foundation
import HealthKit
import LichtstandKit

/// Einziger Zugang zu Apple Health. Vertrag: Signaturen hier nicht ändern, nur füllen und in Dateien aufteilen.
public final class HealthGateway: @unchecked Sendable {
    let store = HKHealthStore()
    public init() {}

    public static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
}
#endif
