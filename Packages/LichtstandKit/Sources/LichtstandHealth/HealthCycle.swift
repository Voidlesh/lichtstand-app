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

extension HealthGateway {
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

    public func loadCycle(days: Int = 730) async throws -> CycleData {
        guard Self.isAvailable else { throw HealthProblem.unavailable }
        let now = Date(), from = DayKey.today.adding(-days).start()
        do {
            var data = CycleData()
            for id in [HKCategoryTypeIdentifier.menstrualFlow, .intermenstrualBleeding] {
                for sample in try await categories(id, from: from, to: now) {
                    guard let mark = Self.mark(of: sample, id) else { continue }
                    let zone = (sample.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:))
                    for day in CycleModel.days(from: sample.startDate, to: sample.endDate, timeZone: zone) {
                        if sample.sourceRevision.source == HKSource.default() { data.own[day] = Self.stronger(mark, data.own[day]) }
                        else { data.other[day] = Self.stronger(mark, data.other[day]) }
                    }
                }
            }
            for id in CycleTypes.pauses {
                for sample in try await categories(id, from: from, to: now) {
                    // Eine Spirale kann ohne Hormone sein. Wer hormonell verhütet, schaltet die Schätzung selbst aus.
                    if id == .contraceptive, sample.value == HKCategoryValueContraceptive.intrauterineDevice.rawValue { continue }
                    let last = max(sample.startDate, sample.endDate.addingTimeInterval(-1))
                    data.pauses.append(CyclePause(start: DayKey(sample.startDate), end: sample.endDate > now ? nil : DayKey(last)))
                }
            }
            return data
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
                let date = write.day.start().addingTimeInterval(43_200)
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

    /// Mehrere Werte an einem Tag: stärkste Blutung vor „ohne Angabe“ vor Zwischenblutung.
    private static func stronger(_ new: CycleMark, _ old: CycleMark?) -> CycleMark {
        let order: [CycleMark] = [.spotting, .unspecified, .light, .medium, .heavy]
        guard let old, (order.firstIndex(of: old) ?? 0) > (order.firstIndex(of: new) ?? 0) else { return new }
        return old
    }
}
#endif
