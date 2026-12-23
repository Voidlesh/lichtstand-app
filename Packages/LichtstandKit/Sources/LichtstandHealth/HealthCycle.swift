#if canImport(HealthKit)
import Foundation
import HealthKit
import LichtstandKit

// Zyklusdaten mit eigener Rechteabfrage. Nichts davon steht in `HealthTypes`, sonst fragte die normale Abfrage danach.
private enum CycleTypes {
    static let flow = HKCategoryType(.menstrualFlow), spotting = HKCategoryType(.intermenstrualBleeding)
    static let pauses: [HKCategoryTypeIdentifier] = [.pregnancy, .lactation, .contraceptive]
    static let share: Set<HKSampleType> = [flow, spotting]
    static var read: Set<HKObjectType> {
        let types: [HKObjectType] = [flow, spotting] + pauses.map { HKCategoryType($0) }
        return Set(types)
    }
}

extension HealthGateway: CycleStore {
    public func requestCycleAuthorization() async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        do { try await store.requestAuthorization(toShare: CycleTypes.share, read: CycleTypes.read) }
        catch { throw HealthProblem.translate(error, while: .asking) }
    }

    public func needsCycleAuthorization() async -> Bool {
        guard Self.isAvailable else { return false }
        return await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: CycleTypes.share, read: CycleTypes.read) { status, error in
                continuation.resume(returning: status == .shouldRequest || error.map(HealthProblem.isMissingAccess) == true)
            }
        }
    }

    public func loadCycle(days: Int) async throws -> CycleData {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let now = Date(), from = DayKey.today.adding(-days).start(), until = CycleModel.readEnd(now: now)
        do {
            var samples: [CycleSample] = [], pauses: [CyclePause] = []
            for id in [HKCategoryTypeIdentifier.menstrualFlow, .intermenstrualBleeding] {
                for sample in try await categories(id, from: from, to: until) {
                    guard let mark = Self.mark(of: sample, id) else { continue }
                    let zone = (sample.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:))
                    let isOwn = sample.sourceRevision.source == HKSource.default()
                    let starts = sample.metadata?[HKMetadataKeyMenstrualCycleStart] as? Bool
                    for day in CycleModel.days(from: sample.startDate, to: sample.endDate, timeZone: zone) {
                        samples.append(CycleSample(day: day, mark: mark, isOwn: isOwn, startsPeriod: starts))
                    }
                }
            }
            for id in CycleTypes.pauses {
                for sample in try await categories(id, from: from, to: now) {
                    // Eine Spirale kann ohne Hormone sein. Wer hormonell verhütet, schaltet die Schätzung selbst aus.
                    if id == .contraceptive, sample.value == HKCategoryValueContraceptive.intrauterineDevice.rawValue { continue }
                    let last = max(sample.startDate, sample.endDate.addingTimeInterval(-1))
                    pauses.append(CyclePause(start: DayKey(sample.startDate), end: sample.endDate > now ? nil : DayKey(last)))
                }
            }
            return CycleModel.data(samples, pauses: pauses, today: .today)
        } catch { throw HealthProblem.translate(error, while: .reading) }
    }

    /// Je Auftrag zuerst der neue Wert, dann weg mit den alten: Bei einem Fehler geht so nichts verloren.
    public func saveCycle(_ writes: [CycleWrite]) async throws {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        guard wasAsked(CycleTypes.flow) || wasAsked(CycleTypes.spotting) else {
            if writes.allSatisfy({ $0.mark == nil }) { return }
            throw HealthProblem.notAsked
        }
        for write in writes {
            let old = try await ownSamples(on: write.day)
            if let mark = write.mark {
                let type = mark == .spotting ? CycleTypes.spotting : CycleTypes.flow
                guard mayWrite(type) else { throw HealthProblem.writeDenied("Zyklusdaten") }
                let date = CycleModel.writeDate(for: write.day, now: Date())
                var metadata: [String: Any] = [HKMetadataKeyWasUserEntered: true, HKMetadataKeyTimeZone: TimeZone.current.identifier]
                if mark != .spotting { metadata[HKMetadataKeyMenstrualCycleStart] = write.startsPeriod }
                let sample = HKCategorySample(type: type, value: Self.value(of: mark), start: date, end: date, metadata: metadata)
                try await finish { self.store.save(sample, withCompletion: $0) }
            }
            for sample in old {
                guard mayWrite(sample.categoryType) else { throw HealthProblem.writeDenied("Zyklusdaten") }
                try await finish { self.store.delete(sample, withCompletion: $0) }
            }
        }
    }

    private func ownSamples(on day: DayKey) async throws -> [HKCategorySample] {
        let from = day.start().addingTimeInterval(-50_400), to = day.adding(1).start().addingTimeInterval(50_400)
        var found: [HKCategorySample] = []
        for id in [HKCategoryTypeIdentifier.menstrualFlow, .intermenstrualBleeding] {
            found += try await categories(id, from: from, to: to).filter { sample in
                guard sample.sourceRevision.source == HKSource.default() else { return false }
                let zone = (sample.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:))
                return CycleModel.days(from: sample.startDate, to: sample.endDate, timeZone: zone).contains(day)
            }
        }
        return found
    }

    private static func mark(of sample: HKCategorySample, _ id: HKCategoryTypeIdentifier) -> CycleMark? {
        guard id == .menstrualFlow else { return .spotting }
        switch HKCategoryValueVaginalBleeding(rawValue: sample.value) {
        case .light: return .light
        case .medium: return .medium
        case .heavy: return .heavy
        case .unspecified: return .unspecified
        default: return nil
        }
    }

    private static func value(of mark: CycleMark) -> Int {
        switch mark {
        case .light: HKCategoryValueVaginalBleeding.light.rawValue
        case .medium: HKCategoryValueVaginalBleeding.medium.rawValue
        case .heavy: HKCategoryValueVaginalBleeding.heavy.rawValue
        case .unspecified: HKCategoryValueVaginalBleeding.unspecified.rawValue
        case .spotting: HKCategoryValue.notApplicable.rawValue
        }
    }
}
#endif
