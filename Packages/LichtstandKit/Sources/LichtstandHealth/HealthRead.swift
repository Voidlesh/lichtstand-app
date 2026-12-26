#if canImport(HealthKit)
import Foundation
import HealthKit
import LichtstandKit

private extension HKUnit {
    static var perMinute: HKUnit { HKUnit.count().unitDivided(by: .minute()) }
    static var millisecond: HKUnit { .secondUnit(with: .milli) }
    static var milligramPerDeciliter: HKUnit { HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci)) }
}

/// Ein Messwert mit Zeitraum, z. B. die Handgelenktemperatur einer Nacht.
private struct Span: Sendable { var start: Date, end: Date, value: Double }

/// Mittelwerte in festen Schritten; `samples` tragen den Beginn des Schritts.
private struct Buckets: Sendable {
    var samples: [Sample] = [], step: TimeInterval = 300
    func mean(in session: SleepSession) -> Double? {
        let half = step / 2, gaps = session.gaps
        // Erste passende Stelle binär suchen: Bei einem Jahr mit 5-Minuten-Werten zählt das.
        var low = 0, high = samples.count
        while low < high { let mid = (low + high) / 2; if samples[mid].date.addingTimeInterval(half) < session.start { low = mid + 1 } else { high = mid } }
        var sum = 0.0, count = 0.0
        while low < samples.count, samples[low].date.addingTimeInterval(half) <= session.end {
            let middle = samples[low].date.addingTimeInterval(half)
            if !gaps.contains(where: { middle > $0.start && middle < $0.end }) { sum += samples[low].value; count += 1 }
            low += 1
        }
        return count > 0 ? sum / count : nil
    }
}

extension HealthGateway {
    /// Minutenpuls nur für die letzten Wochen: Ältere Tage brauchen ihn nicht mehr, und das Laden bleibt schnell.
    private static let minuteHeartRateDays = 70
    /// Pulsverlauf nur für neuere Trainings. Bei älteren reicht der Durchschnitt, den Apple Health mitliefert.
    private static let workoutHeartRateDays = 60

    /// Alle Messwerte der letzten `days` Tage. Tage ohne jede Messung fehlen im Ergebnis.
    public func loadRecords(days: Int, profile: UserProfile) async throws -> [DayKey: DayRecord] {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let now = Date(), today = DayKey(now)
        let first = today.adding(-(max(days, 1) - 1))
        let start = first.start(), nightStart = first.adding(-1).start()
        let recentStart = max(nightStart, today.adding(-Self.minuteHeartRateDays).start())

        async let daily = dailyValues(from: start, to: now)
        async let stand = standHours(from: start, to: now)
        async let sleep = sleepSessions(from: nightStart, to: now)
        async let recentHeart = buckets(.heartRate, unit: .perMinute, minutes: 5, from: recentStart, to: now)
        async let olderHeart = buckets(.heartRate, unit: .perMinute, minutes: 30, from: nightStart, to: recentStart)
        async let breathing = buckets(.respiratoryRate, unit: .perMinute, minutes: 30, from: nightStart, to: now)
        async let oxygen = buckets(.oxygenSaturation, unit: .percent(), minutes: 30, from: nightStart, to: now)
        async let variability = spans(.heartRateVariabilitySDNN, unit: .millisecond, from: nightStart, to: now)
        async let temperature = spans(.appleSleepingWristTemperature, unit: .degreeCelsius(), from: nightStart, to: now)
        async let stepQuarters = statistics(.stepCount, unit: .count(), option: .cumulativeSum, interval: DateComponents(minute: 15), anchor: recentStart, from: recentStart, to: now)
        async let caffeine = spans(.dietaryCaffeine, unit: .gramUnit(with: .milli), from: start, to: now)
        async let trainings = workouts(from: start, to: now, heartRateFrom: today.adding(-Self.workoutHeartRateDays).start())

        var records: [DayKey: DayRecord] = [:]
        func edit(_ day: DayKey, _ change: (inout DayRecord) -> Void) {
            guard day >= first, day <= today else { return }
            change(&records[day, default: DayRecord(day: day)])
        }

        for (index, values) in try await daily {
            let path = Self.dailySpecs[index].path
            for (day, value) in values { edit(day) { $0[keyPath: path] = value } }
        }
        for (day, hours) in try await stand { edit(day) { $0.standHours = hours } }

        let heart = try await recentHeart, heartBefore = try await olderHeart
        for sample in heart.samples { edit(DayKey(sample.date)) { $0.heartRate.append(sample) } }
        for sample in try await stepQuarters where sample.value > 0 { edit(DayKey(sample.date)) { $0.stepSamples = ($0.stepSamples ?? []) + [sample] } }
        for item in try await caffeine { edit(DayKey(item.start)) { $0.caffeineSamples = ($0.caffeineSamples ?? []) + [Sample(item.start, item.value)] } }
        let hrv = try await variability
        for item in hrv { edit(DayKey(item.start)) { $0.hrv.append(Sample(item.start, item.value)) } }
        for workout in try await trainings { edit(DayKey(workout.start)) { $0.workouts.append(workout) } }

        let breaths = try await breathing, saturation = try await oxygen, warmth = try await temperature
        for (day, night) in SleepMerge.byDay(try await sleep) {
            edit(day) { record in
                record.sleep = night.main
                record.naps = night.others
                guard let main = night.main else { return }
                let gaps = main.gaps
                let own = hrv.filter { item in
                    item.start >= main.start && item.start <= main.end && !gaps.contains { item.start > $0.start && item.start < $0.end }
                }
                record.overnightHRV = Self.median(own.map(\.value))
                record.overnightHeartRate = (main.start >= recentStart ? heart : heartBefore).mean(in: main)
                record.respiratoryRate = breaths.mean(in: main)
                record.oxygenSaturation = saturation.mean(in: main)
                record.wristTemperature = Self.bestOverlap(warmth, with: main)
            }
        }
        return records
    }

    // MARK: Tageswerte

    private struct DailySpec {
        var path: WritableKeyPath<DayRecord, Double?>, type: HKQuantityTypeIdentifier, unit: HKUnit, option: HKStatisticsOptions
    }

    private static let dailySpecs: [DailySpec] = [
        DailySpec(path: \.steps, type: .stepCount, unit: .count(), option: .cumulativeSum),
        DailySpec(path: \.distanceMeters, type: .distanceWalkingRunning, unit: .meter(), option: .cumulativeSum),
        DailySpec(path: \.activeKcal, type: .activeEnergyBurned, unit: .kilocalorie(), option: .cumulativeSum),
        DailySpec(path: \.basalKcal, type: .basalEnergyBurned, unit: .kilocalorie(), option: .cumulativeSum),
        DailySpec(path: \.exerciseMinutes, type: .appleExerciseTime, unit: .minute(), option: .cumulativeSum),
        DailySpec(path: \.daylightMinutes, type: .timeInDaylight, unit: .minute(), option: .cumulativeSum),
        DailySpec(path: \.waterMl, type: .dietaryWater, unit: .literUnit(with: .milli), option: .cumulativeSum),
        DailySpec(path: \.caffeineMg, type: .dietaryCaffeine, unit: .gramUnit(with: .milli), option: .cumulativeSum),
        DailySpec(path: \.restingHeartRate, type: .restingHeartRate, unit: .perMinute, option: .discreteAverage),
        DailySpec(path: \.walkingHeartRate, type: .walkingHeartRateAverage, unit: .perMinute, option: .discreteAverage),
        DailySpec(path: \.walkingSpeed, type: .walkingSpeed, unit: HKUnit.meter().unitDivided(by: .second()), option: .discreteAverage),
        DailySpec(path: \.vo2Max, type: .vo2Max, unit: HKUnit(from: "ml/kg*min"), option: .discreteAverage),
        DailySpec(path: \.systolic, type: .bloodPressureSystolic, unit: .millimeterOfMercury(), option: .discreteAverage),
        DailySpec(path: \.diastolic, type: .bloodPressureDiastolic, unit: .millimeterOfMercury(), option: .discreteAverage),
        DailySpec(path: \.bloodGlucose, type: .bloodGlucose, unit: .milligramPerDeciliter, option: .discreteAverage),
        // Körpermaße: der letzte Stand des Tages gilt, kein Mittel.
        DailySpec(path: \.weightKg, type: .bodyMass, unit: .gramUnit(with: .kilo), option: .mostRecent),
        DailySpec(path: \.bodyFat, type: .bodyFatPercentage, unit: .percent(), option: .mostRecent),
        DailySpec(path: \.leanMassKg, type: .leanBodyMass, unit: .gramUnit(with: .kilo), option: .mostRecent),
    ]

    private func dailyValues(from: Date, to: Date) async throws -> [Int: [DayKey: Double]] {
        try await withThrowingTaskGroup(of: (Int, [DayKey: Double]).self) { group in
            for index in Self.dailySpecs.indices {
                group.addTask {
                    let spec = Self.dailySpecs[index]
                    let values = try await self.statistics(spec.type, unit: spec.unit, option: spec.option, interval: DateComponents(day: 1),
                                                           anchor: Calendar.current.startOfDay(for: from), from: from, to: to)
                    return (index, Dictionary(values.map { (DayKey($0.date), $0.value) }, uniquingKeysWith: { _, last in last }))
                }
            }
            var result: [Int: [DayKey: Double]] = [:]
            for try await (index, values) in group { result[index] = values }
            return result
        }
    }

    private func buckets(_ id: HKQuantityTypeIdentifier, unit: HKUnit, minutes: Int, from: Date, to: Date) async throws -> Buckets {
        let step = TimeInterval(minutes * 60)
        guard to > from else { return Buckets(step: step) }
        let values = try await statistics(id, unit: unit, option: .discreteAverage, interval: DateComponents(minute: minutes), anchor: from, from: from, to: to)
        return Buckets(samples: values, step: step)
    }

    /// Statistik in festen Abständen. HealthKit rechnet dabei doppelte Quellen (iPhone und Uhr) selbst heraus.
    private func statistics(_ id: HKQuantityTypeIdentifier, unit: HKUnit, option: HKStatisticsOptions, interval: DateComponents,
                            anchor: Date, from: Date, to: Date) async throws -> [Sample] {
        try await orEmpty([]) {
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
                options: option, anchorDate: anchor, intervalComponents: interval)
            let collection = try await query.result(for: self.store)
            return collection.statistics().compactMap { (item: HKStatistics) -> Sample? in
                let quantity: HKQuantity?
                if option == .cumulativeSum { quantity = item.sumQuantity() }
                else if option == .mostRecent { quantity = item.mostRecentQuantity() }
                else { quantity = item.averageQuantity() }
                return quantity.map { Sample(item.startDate, $0.doubleValue(for: unit)) }
            }.sorted { $0.date < $1.date }
        }
    }

    private func spans(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> [Span] {
        try await orEmpty([]) {
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)], limit: nil)
            return try await query.result(for: self.store).map { Span(start: $0.startDate, end: $0.endDate, value: $0.quantity.doubleValue(for: unit)) }
        }
    }

    // MARK: Schlaf und Stehen

    func categories(_ id: HKCategoryTypeIdentifier, from: Date, to: Date) async throws -> [HKCategorySample] {
        try await orEmpty([]) {
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
            let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(id), predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)], limit: nil)
            return try await query.result(for: self.store)
        }
    }

    private func sleepSessions(from: Date, to: Date) async throws -> [SleepSession] {
        let raw = try await categories(.sleepAnalysis, from: from, to: to).compactMap { sample -> RawSleep? in
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
            let stage: SleepStage
            switch value {
            case .inBed: stage = .inBed
            case .awake: stage = .awake
            case .asleepCore: stage = .core
            case .asleepDeep: stage = .deep
            case .asleepREM: stage = .rem
            default: stage = .asleep
            }
            let revision = sample.sourceRevision, product = revision.productType ?? ""
            return RawSleep(start: sample.startDate, end: sample.endDate, stage: stage,
                            source: revision.source.bundleIdentifier + "|" + product, isWatch: product.hasPrefix("Watch"),
                            timeZoneID: sample.metadata?[HKMetadataKeyTimeZone] as? String)
        }
        return SleepMerge.sessions(from: raw)
    }

    private func standHours(from: Date, to: Date) async throws -> [DayKey: Double] {
        let stood = try await categories(.appleStandHour, from: from, to: to).filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }
        // Zwei Uhren können dieselbe Stunde melden.
        let hours = Set(stood.map { Int(($0.startDate.timeIntervalSince1970 / 3600).rounded(.down)) })
        return Dictionary(grouping: hours) { DayKey(Date(timeIntervalSince1970: Double($0) * 3600)) }.mapValues { Double($0.count) }
    }

    // MARK: Trainings

    private func workouts(from: Date, to: Date, heartRateFrom: Date) async throws -> [Workout] {
        let found: [HKWorkout] = try await orEmpty([]) {
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
            let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)], limit: nil)
            return try await query.result(for: self.store)
        }
        let kept = Self.withoutDuplicates(found)
        guard !kept.isEmpty else { return [] }

        async let effortValues = efforts()
        async let recoveryValues = spans(.heartRateRecoveryOneMinute, unit: .perMinute, from: from, to: to)
        let pulse = try await withThrowingTaskGroup(of: (UUID, [Sample]).self) { group in
            // Ohne Durchschnitt (manche importierten Trainings) wird der Verlauf auch weiter zurück gelesen.
            for workout in kept where workout.startDate >= heartRateFrom || Self.averageHeartRate(of: workout) == nil {
                let id = workout.uuid, start = workout.startDate, end = workout.endDate
                group.addTask {
                    (id, try await self.statistics(.heartRate, unit: .perMinute, option: .discreteAverage, interval: DateComponents(second: 15), anchor: start, from: start, to: end))
                }
            }
            var result: [UUID: [Sample]] = [:]
            for try await (id, samples) in group { result[id] = samples }
            return result
        }
        let effort = await effortValues, recoveries = try await recoveryValues

        return kept.map { workout in
            let (kind, name) = Self.kind(of: workout.workoutActivityType)
            let metadata = workout.metadata ?? [:]
            let drop = recoveries.filter { $0.start >= workout.startDate && $0.start <= workout.endDate.addingTimeInterval(600) }
                .min { abs($0.start.timeIntervalSince(workout.endDate)) < abs($1.start.timeIntervalSince(workout.endDate)) }
            return Workout(
                id: workout.uuid, kind: kind, start: workout.startDate, end: workout.endDate,
                title: metadata[HKMetadataKeyWorkoutBrandName] as? String ?? name?.rawValue,
                energyKcal: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                distanceMeters: Self.distance(of: workout), heartRate: pulse[workout.uuid] ?? [],
                effort: effort[workout.uuid] ?? metadata[Self.effortKey] as? Double, heartRateRecovery: drop?.value,
                strengthSessionID: Self.sessionID(of: workout), recordedAverageHeartRate: Self.averageHeartRate(of: workout))
        }
    }

    private static func averageHeartRate(of workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: .perMinute)
    }

    static func sessionID(of workout: HKWorkout) -> UUID? {
        (workout.metadata?[strengthSessionKey] as? String).flatMap(UUID.init(uuidString:))
    }

    /// Dasselbe Training aus zwei Quellen (Uhr und importierende App) darf nur einmal belasten.
    private static func withoutDuplicates(_ workouts: [HKWorkout]) -> [HKWorkout] {
        func rank(_ w: HKWorkout) -> Int {
            let watch = w.sourceRevision.productType?.hasPrefix("Watch") == true
            return (watch ? 2 : 0) + (sessionID(of: w) != nil ? 1 : 0)
        }
        var kept: [HKWorkout] = []
        for workout in workouts.sorted(by: { rank($0) > rank($1) }) {
            let source = workout.sourceRevision.source.bundleIdentifier
            let isCopy = kept.contains { other in
                other.sourceRevision.source.bundleIdentifier != source
                    && overlapShare((workout.startDate, workout.endDate), (other.startDate, other.endDate)) > 0.7
            }
            if !isCopy { kept.append(workout) }
        }
        return kept.sorted { $0.startDate < $1.startDate }
    }

    /// Anteil der Überlappung am kürzeren der beiden Zeiträume, 0…1.
    static func overlapShare(_ a: (Date, Date), _ b: (Date, Date)) -> Double {
        let shared = min(a.1, b.1).timeIntervalSince(max(a.0, b.0))
        let shorter = min(a.1.timeIntervalSince(a.0), b.1.timeIntervalSince(b.0))
        return shorter > 0 ? max(0, shared) / shorter : 0
    }

    private static func distance(of workout: HKWorkout) -> Double? {
        let types: [HKQuantityTypeIdentifier] = [.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceRowing]
        let values = types.compactMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }
        if let longest = values.max(), longest > 0 { return longest }
        // Importierte Trainings tragen die Strecke oft nur als Gesamtwert.
        guard let total = workout.totalDistance?.doubleValue(for: .meter()), total > 0 else { return nil }
        return total
    }

    /// Anstrengung aus der Fitness-App: selbst eingetragen vor geschätzt. Fehlt sie, ist das kein Fehler.
    private func efforts() async -> [UUID: Double] {
        await withCheckedContinuation { continuation in
            let once = Once()
            let query = HKWorkoutEffortRelationshipQuery(predicate: nil, anchor: nil, options: .default) { query, relations, _, _ in
                guard once.claim() else { return }
                self.store.stop(query)
                var result: [UUID: Double] = [:]
                for relation in relations ?? [] {
                    let samples = (relation.samples ?? []).compactMap { $0 as? HKQuantitySample }
                    let own = samples.last { $0.quantityType == HKQuantityType(.workoutEffortScore) }
                    let estimated = samples.last { $0.quantityType == HKQuantityType(.estimatedWorkoutEffortScore) }
                    if let value = (own ?? estimated)?.quantity.doubleValue(for: .appleEffortScore()), value > 0 { result[relation.workout.uuid] = value }
                }
                continuation.resume(returning: result)
            }
            store.execute(query)
        }
    }

    // MARK: Hilfen

    /// „Keine Daten“ und „kein Zugriff“ sind je Datenart leere Ergebnisse, alles andere ein verständlicher Fehler.
    func orEmpty<Value>(_ empty: Value, _ work: () async throws -> Value) async throws -> Value {
        do { return try await work() }
        catch let error as HKError where error.code == .errorNoData || HealthProblem.isMissingAccess(error) { return empty }
        catch { throw HealthProblem.translate(error, while: .reading) }
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    private static func bestOverlap(_ spans: [Span], with session: SleepSession) -> Double? {
        func shared(_ s: Span) -> TimeInterval { min(s.end, session.end).timeIntervalSince(max(s.start, session.start)) }
        return spans.filter { shared($0) > 0 }.max { shared($0) < shared($1) }?.value
    }

    /// Name nur dort, wo unsere Sportarten gröber sind als die von Apple Health. Er kommt aus `NamedSport`, damit ihn jede Stelle als Wort der App kennt.
    private static func kind(of type: HKWorkoutActivityType) -> (WorkoutKind, NamedSport?) {
        switch type {
        case .traditionalStrengthTraining, .functionalStrengthTraining: (.strength, nil)
        case .coreTraining: (.core, nil)
        case .running: (.running, nil)
        case .trackAndField: (.running, .athletics)
        case .cycling: (.cycling, nil)
        case .handCycling: (.cycling, .handbike)
        case .walking: (.walking, nil)
        case .hiking: (.hiking, nil)
        case .swimming: (.swimming, nil)
        case .waterFitness: (.swimming, .waterFitness)
        case .rowing: (.rowing, nil)
        case .paddleSports: (.rowing, .paddling)
        case .highIntensityIntervalTraining: (.hiit, nil)
        case .jumpRope: (.hiit, .jumpRope)
        case .crossTraining: (.hiit, .crossTraining)
        case .handball: (.handball, nil)
        case .soccer: (.football, nil)
        case .tennis: (.tennis, nil)
        case .badminton: (.tennis, .badminton)
        case .squash: (.tennis, .squash)
        case .tableTennis: (.tennis, .tableTennis)
        case .yoga: (.yoga, nil)
        case .pilates: (.yoga, .pilates)
        case .flexibility: (.mobility, nil)
        case .cooldown: (.mobility, .cooldown)
        case .mindAndBody: (.mobility, .mindAndBody)
        case .taiChi: (.mobility, .taiChi)
        case .elliptical: (.other, .elliptical)
        case .stairClimbing, .stairs, .stepTraining: (.other, .stairs)
        case .basketball: (.other, .basketball)
        case .volleyball: (.other, .volleyball)
        case .hockey: (.other, .hockey)
        case .americanFootball: (.other, .americanFootball)
        case .rugby: (.other, .rugby)
        case .climbing: (.other, .climbing)
        case .boxing: (.other, .boxing)
        case .kickboxing: (.other, .kickboxing)
        case .martialArts: (.other, .martialArts)
        case .wrestling: (.other, .wrestling)
        case .gymnastics: (.other, .gymnastics)
        case .cardioDance, .socialDance: (.other, .dancing)
        case .golf: (.other, .golf)
        case .downhillSkiing: (.other, .downhillSkiing)
        case .crossCountrySkiing: (.other, .crossCountrySkiing)
        case .snowboarding: (.other, .snowboarding)
        case .skatingSports: (.other, .skating)
        case .surfingSports: (.other, .surfing)
        case .equestrianSports: (.other, .riding)
        case .mixedCardio: (.other, .mixedCardio)
        default: (.other, nil)
        }
    }
}

/// Lässt genau einen Durchgang zu, falls HealthKit eine Antwort mehrfach liefert.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if used { return false }; used = true; return true }
}
#endif
