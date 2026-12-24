#if canImport(HealthKit)
import Foundation
import HealthKit
import LichtstandKit

extension HealthGateway {
    /// Mit `id` ist zweimal schreiben harmlos: Apple Health behält je Kennung einen Eintrag, und `delete` findet genau diesen.
    public func save(_ drink: Drink, _ amount: Double, at date: Date, id: UUID? = nil) async throws {
        try await save(drink.type, amount, drink.unit, at: date, name: drink.title, id: id)
    }

    /// Löscht den Eintrag mit dieser Kennung. `nil`, wenn es ihn nicht (mehr) gibt.
    public func delete(_ drink: Drink, id: UUID) async throws -> Sample? {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let type = HKQuantityType(drink.type)
        guard wasAsked(type) else { return nil }
        guard mayWrite(type) else { throw HealthProblem.writeDenied(drink.title, isChange: true) }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [id.uuidString]), HKQuery.predicateForObjects(from: HKSource.default()),
        ])
        let found: HKQuantitySample? = try await orEmpty(nil) {
            try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)],
                                              sortDescriptors: [SortDescriptor(\.startDate)], limit: 1).result(for: self.store).first
        }
        guard let found else { return nil }
        try await finish { self.store.delete(found, withCompletion: $0) }
        return Sample(found.startDate, found.quantity.doubleValue(for: drink.unit))
    }

    private static func syncMetadata(_ id: String) -> [String: Any] { [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: 1] }

    /// Löscht den zeitlich letzten eigenen Eintrag im Zeitraum. Einträge anderer Apps darf iOS nicht löschen lassen, sie zählen hier nicht.
    public func deleteLast(_ drink: Drink, from: Date, to: Date) async throws -> Sample? {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let type = HKQuantityType(drink.type)
        guard wasAsked(type) else { return nil }        // Ohne Rechte hat diese App dort nie etwas eingetragen.
        guard mayWrite(type) else { throw HealthProblem.writeDenied(drink.title, isChange: true) }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate), HKQuery.predicateForObjects(from: HKSource.default()),
        ])
        let last: HKQuantitySample? = try await orEmpty(nil) {
            try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)],
                                              sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1).result(for: self.store).first
        }
        guard let last else { return nil }
        try await finish { self.store.delete(last, withCompletion: $0) }
        return Sample(last.startDate, last.quantity.doubleValue(for: drink.unit))
    }

    public func saveWeight(_ kg: Double, at date: Date, id: UUID? = nil) async throws {
        try await save(.bodyMass, kg, .gramUnit(with: .kilo), at: date, name: "dein Gewicht", id: id)
    }

    private func save(_ id: HKQuantityTypeIdentifier, _ value: Double, _ unit: HKUnit, at date: Date, name: String, id sync: UUID?) async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let type = HKQuantityType(id)
        guard wasAsked(type) else { throw HealthProblem.notAsked }
        guard mayWrite(type) else { throw HealthProblem.writeDenied(name) }
        var metadata: [String: Any] = [HKMetadataKeyWasUserEntered: true]
        if let sync { metadata.merge(Self.syncMetadata(sync.uuidString)) { $1 } }
        let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: date, end: date, metadata: metadata)
        try await finish { self.store.save(sample, withCompletion: $0) }
    }

    func mayWrite(_ type: HKObjectType) -> Bool { store.authorizationStatus(for: type) == .sharingAuthorized }
    func wasAsked(_ type: HKObjectType) -> Bool { store.authorizationStatus(for: type) != .notDetermined }

    // MARK: Mahlzeiten

    /// Mahlzeit als zusammengehörige Nährwerte. Die eigene ID steht in den Metadaten, damit Löschen auch in Apple Health wirkt.
    /// Wurde nie nach Rechten gefragt, bleibt die Mahlzeit ohne Fehler nur in der App.
    /// Liefert, ob dort etwas eingetragen wurde. `isRepeatable`: Ein zweiter Aufruf mit derselben Mahlzeit ändert nichts, für Aktionen nach einem Abbruch.
    @discardableResult
    public func saveMeal(_ meal: MealEntry, isRepeatable: Bool = false) async throws -> Bool {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let metadata: [String: Any] = [HKMetadataKeyExternalUUID: meal.id.uuidString, HKMetadataKeyFoodType: meal.food.name, HKMetadataKeyWasUserEntered: true]
        let nutrients = meal.nutrients
        var samples: Set<HKSample> = [], anyAllowed = false, anyAsked = false
        for (id, unit, value) in HealthTypes.meal {
            let type = HKQuantityType(id), amount = value(nutrients)
            anyAsked = anyAsked || wasAsked(type)
            guard mayWrite(type) else { continue }
            anyAllowed = true
            guard amount > 0 else { continue }
            var own = metadata
            if isRepeatable { own.merge(Self.syncMetadata("\(meal.id.uuidString)-\(id.rawValue)")) { $1 } }
            samples.insert(HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: amount), start: meal.date, end: meal.date, metadata: own))
        }
        guard anyAsked else { return false }
        guard anyAllowed else { throw HealthProblem.writeDenied("Mahlzeiten") }
        guard !samples.isEmpty else { return false }      // z. B. Wasser: nichts, was Health als Nährwert kennt
        var own = metadata
        if isRepeatable { own.merge(Self.syncMetadata(meal.id.uuidString)) { $1 } }
        let correlation = HKCorrelation(type: HKCorrelationType(.food), start: meal.date, end: meal.date, objects: samples, metadata: own)
        try await finish { self.store.save(correlation, withCompletion: $0) }
        return true
    }

    /// Mehrere auf einmal: Sonst bliebe nach einem Fehler von einer Mahlzeit aus mehreren Lebensmitteln nur ein Teil stehen.
    public func deleteMeals(_ ids: [UUID]) async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: ids.map(\.uuidString))
        // Beim Löschen der Klammer bleiben die Einzelwerte sonst liegen.
        let asked: [HKObjectType] = HealthTypes.meal.map { HKQuantityType($0.0) }.filter(wasAsked), allowed = asked.filter(mayWrite)
        guard !asked.isEmpty else { return }        // Ohne Rechte hat diese App dort nie etwas eingetragen.
        guard !allowed.isEmpty else { throw HealthProblem.writeDenied("Mahlzeiten", isChange: true) }
        let types: [HKObjectType] = [HKCorrelationType(.food)] + allowed
        for type in types {
            try await finish { done in self.store.deleteObjects(of: type, predicate: predicate) { success, _, error in done(success, error) } }
        }
    }

    // MARK: Krafttraining

    /// Sichert ein am iPhone geführtes Krafttraining. Hat die Uhr dieselbe Zeit schon als Krafttraining erfasst, bleibt es bei deren Eintrag.
    /// Wurde nie nach Rechten gefragt, bleibt es ohne Fehler nur in der App.
    public func saveStrengthSession(_ session: StrengthSession, bodyWeightKg: Double?) async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        guard let end = session.end, end > session.start else { return }
        guard wasAsked(HKObjectType.workoutType()) else { return }
        guard mayWrite(HKObjectType.workoutType()) else { throw HealthProblem.writeDenied("Trainings") }
        guard try await !alreadyRecorded(session, end: end) else { return }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await finish { builder.beginCollection(withStart: session.start, completion: $0) }
            let energy = HKQuantityType(.activeEnergyBurned)
            if let kcal = Self.estimatedKcal(session, end: end, bodyWeightKg: bodyWeightKg), mayWrite(energy) {
                let sample = HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: session.start, end: end)
                try await finish { builder.add([sample], completion: $0) }
            }
            var metadata: [String: Any] = [Self.strengthSessionKey: session.id.uuidString, HKMetadataKeyIndoorWorkout: true]
            if !session.title.isEmpty { metadata[HKMetadataKeyWorkoutBrandName] = session.title }
            if let effort = session.effort { metadata[Self.effortKey] = effort }
            try await finish { builder.addMetadata(metadata, completion: $0) }
            try await finish { builder.endCollection(withEnd: end, completion: $0) }
            try await finish { done in builder.finishWorkout { workout, error in done(workout != nil, error) } }
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    private func alreadyRecorded(_ session: StrengthSession, end: Date) async throws -> Bool {
        let found: [HKWorkout] = try await orEmpty([]) {
            let predicate = HKQuery.predicateForSamples(withStart: session.start, end: end, options: [])
            return try await HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)], limit: nil).result(for: self.store)
        }
        let strength: Set<HKWorkoutActivityType> = [.traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining]
        return found.contains { workout in
            if Self.sessionID(of: workout) == session.id { return true }
            return strength.contains(workout.workoutActivityType)
                && Self.overlapShare((workout.startDate, workout.endDate), (session.start, end)) > 0.5
        }
    }

    /// Aktive Energie nach MET-Werten für Krafttraining (3,5 leicht, 5 mittel, 6 hart) ohne den Ruheanteil von 1 MET.
    private static func estimatedKcal(_ session: StrengthSession, end: Date, bodyWeightKg: Double?) -> Double? {
        guard let weight = bodyWeightKg, weight > 0 else { return nil }
        let met: Double
        switch session.effort { case .some(let e) where e >= 8: met = 6; case .some(let e) where e <= 4: met = 3.5; default: met = 5 }
        let hours = min(end.timeIntervalSince(session.start) / 3600, 4)
        return (met - 1) * weight * hours
    }

    /// Macht aus den Rückruf-Methoden von HealthKit eine wartende Funktion mit deutscher Fehlermeldung.
    func finish(_ start: (@escaping @Sendable (Bool, (any Error)?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            start { success, error in
                // „Nichts da“ beim Löschen ist kein Fehler.
                if let error, (error as? HKError)?.code != .errorNoData { continuation.resume(throwing: HealthProblem.translate(error, while: .writing)) }
                else if success || error != nil { continuation.resume() }
                else { continuation.resume(throwing: HealthProblem.writeFailed("Es gab keinen Grund an.")) }
            }
        }
    }
}

private extension Drink {
    var type: HKQuantityTypeIdentifier { self == .water ? .dietaryWater : .dietaryCaffeine }
    var unit: HKUnit { self == .water ? .literUnit(with: .milli) : .gramUnit(with: .milli) }
}
#endif
