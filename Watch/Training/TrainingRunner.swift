import Foundation
import HealthKit
import LichtstandHealth
import LichtstandKit
import Observation
import WatchKit

/// Laufendes Training auf der Uhr: Sitzung, Messwerte, Krafttraining, Abschluss.
@MainActor @Observable
final class TrainingRunner {
    enum Phase: Equatable { case idle, starting, active, saving, unsaved(String), summary(Summary) }

    struct Reading: Equatable, Sendable { var heartRate: Double?, average: Double?, highest: Double?, kcal: Double?, meters: Double? }

    struct Summary: Equatable {
        var kind: WorkoutKind, title: String, seconds: Double, reading: Reading
        /// `nil`, wenn Apple Health das Training erst nach dem Entsperren der Uhr ablegt.
        var workoutID: UUID?
        var strength: StrengthSession?
        var measuresDistance: Bool
        var canRate: Bool { workoutID != nil || strength != nil }
    }

    /// Sicherung für den Fall, dass die App während des Trainings beendet wird.
    private struct Draft: Codable { var kind: WorkoutKind, title: String, updated: Date, flow: StrengthFlow? }

    private(set) var phase: Phase = .idle
    private(set) var isPaused = false
    private(set) var kind: WorkoutKind = .other
    private var isIndoor = false
    private(set) var title = ""
    private(set) var started: Date?
    private(set) var reading = Reading()
    private(set) var flow: StrengthFlow?
    private(set) var rest: ClosedRange<Date>?
    var notice: String?

    @ObservationIgnored var onEvent: @MainActor (WatchEvent) -> Void = { _ in }
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let health = HealthGateway()
    @ObservationIgnored private let bridge = SessionBridge()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var collectionEnded = false
    @ObservationIgnored private var isFinalizing = false
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var unsentStrength: StrengthSession?
    @ObservationIgnored private let draftFile = LocalFile<Draft>(name: "watch-training.json")
    @ObservationIgnored private let unsentFile = LocalFile<StrengthSession>(name: "watch-kraft-fertig.json")

    init() { bridge.runner = self }

    /// Trainingszeit ohne Pausen.
    func elapsed(at date: Date) -> TimeInterval {
        #if DEBUG
        if builder == nil, let started { return max(0, date.timeIntervalSince(started)) }
        #endif
        return builder?.elapsedTime(at: date) ?? 0
    }

    /// Ein gekoppeltes Ergometer liefert die Strecke auch drinnen.
    var measuresDistance: Bool {
        if kind.measuresDistance(isIndoor: isIndoor) { return true }
        return kind.measuresDistance(isIndoor: false) && (reading.meters ?? 0) > 0
    }

    // MARK: Start

    func start(_ choice: TrainingChoice) async {
        guard phase == .idle else { return }
        phase = .starting
        do {
            try await health.requestAuthorization()
            guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { throw HealthProblem.writeDenied("Trainings") }
            let configuration = choice.configuration
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            attach(session)
            let now = Date()
            kind = choice.kind; title = choice.title; started = now; reading = Reading(); isPaused = false
            flow = choice.routine.map { StrengthFlow(routine: $0, start: now) }
            session.startActivity(with: now)
            try await builder?.beginCollection(at: now)
            if let id = flow?.session.id { try await builder?.addMetadata([HealthGateway.strengthSessionKey: id.uuidString]) }
            saveDraft()
            phase = .active
            play(.start)
        } catch {
            discardSession()
            notice = "Das Training konnte nicht starten: \(error.localizedDescription)"
            play(.failure)
        }
    }

    private func attach(_ session: HKWorkoutSession) {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        session.delegate = bridge; builder.delegate = bridge
        self.session = session; self.builder = builder
        isIndoor = session.workoutConfiguration.locationType == .indoor
        endDate = nil; collectionEnded = false; isFinalizing = false
    }

    // MARK: Wiederaufnahme

    /// Nimmt nach einem Neustart ein laufendes Training wieder auf und schickt Liegengebliebenes ab.
    func restore() async {
        guard phase == .idle, !isRestoring else { return }
        isRestoring = true; defer { isRestoring = false }
        if unsentStrength == nil { unsentStrength = unsentFile.load(); releaseStrength(effort: nil) }
        let draft = draftFile.load()
        if draft != nil { phase = .starting }
        let recovered: HKWorkoutSession? = try? await store.recoverActiveWorkoutSession()
        // Ohne Entwurf blieb die App bedienbar; ein inzwischen neu gestartetes Training geht vor.
        guard phase == (draft == nil ? .idle : .starting) else { return }
        guard let recovered else {
            phase = .idle
            if let draft { keepLog(of: draft) }
            return
        }
        attach(recovered)
        kind = draft?.kind ?? WorkoutKind(healthType: recovered.workoutConfiguration.activityType)
        title = draft?.title ?? "Training"
        flow = draft?.flow
        started = recovered.startDate
        isPaused = recovered.state == .paused
        if let builder { reading = SessionBridge.reading(from: builder) }
        phase = .active
        if recovered.state == .stopped || recovered.state == .ended { await finalize(at: recovered.endDate ?? Date()) }
    }

    /// Die Sitzung ist verloren, das Satzprotokoll bleibt erhalten.
    private func keepLog(of draft: Draft) {
        if var flow = draft.flow, flow.doneCount > 0 {
            flow.close(at: draft.updated)
            onEvent(.finishedStrength(flow.session))
            notice = "Dein letztes Krafttraining wurde unterbrochen. Die erledigten Sätze sind gesichert."
        }
        clearDraft()
    }

    // MARK: Steuern

    func togglePause() {
        if isPaused { session?.resume() } else { session?.pause() }
    }

    func finish() {
        guard phase == .active, let session else { return }
        phase = .saving
        cancelRest()
        let end = Date()
        endDate = end
        session.stopActivity(with: end)
        // Falls das System den Stopp nicht meldet, wird trotzdem gesichert.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.session === session else { return }
            await self.finalize(at: end)
        }
    }

    func retrySaving() async {
        guard case .unsaved = phase else { return }
        phase = .saving
        await finalize(at: endDate ?? Date())
    }

    func discard() {
        discardSession()
        clearDraft()
        play(.stop)
    }

    private func discardSession() {
        cancelRest()
        let (oldSession, oldBuilder) = (session, builder)
        session = nil; builder = nil; flow = nil; started = nil; isPaused = false
        phase = .idle
        oldSession?.end()
        oldBuilder?.discardWorkout()
    }

    private func finalize(at date: Date) async {
        guard phase == .active || phase == .saving, !isFinalizing, let session, let builder else { return }
        isFinalizing = true; defer { isFinalizing = false }
        phase = .saving
        cancelRest()
        let end = endDate ?? date
        endDate = end
        do {
            if !collectionEnded { try await builder.endCollection(at: end); collectionEnded = true }
            let workout = try await builder.finishWorkout()
            let seconds = workout?.duration ?? builder.elapsedTime(at: end)
            reading = SessionBridge.reading(from: builder)
            complete(workoutID: workout?.uuid, seconds: seconds, end: end)
            session.end()
        } catch {
            phase = .unsaved(error.localizedDescription)
            play(.failure)
        }
    }

    private func complete(workoutID: UUID?, seconds: Double, end: Date) {
        // Ohne erledigten Satz gibt es kein Protokoll, nur das Training selbst.
        if flow?.doneCount == 0 { flow = nil }
        if var done = flow {
            done.close(at: end)
            unsentStrength = done.session
            do { try unsentFile.save(done.session) } catch { releaseStrength(effort: nil) }
            flow = done
        }
        phase = .summary(Summary(kind: kind, title: title, seconds: seconds, reading: reading, workoutID: workoutID, strength: flow?.session, measuresDistance: measuresDistance))
        clearDraft()
        play(.success)
    }

    // MARK: Abschluss

    /// Schickt das fertige Krafttraining genau einmal ans iPhone.
    func releaseStrength(effort: Double?) {
        guard var done = unsentStrength else { return }
        done.effort = effort
        unsentStrength = nil
        onEvent(.finishedStrength(done))
        do { try unsentFile.save(nil) } catch { notice = "Eine Zwischendatei ließ sich nicht löschen: \(error.localizedDescription)" }
    }

    /// Schließt die Zusammenfassung, mit oder ohne Anstrengung. Ging die Krafteinheit schon vorher ohne Bewertung ab
    /// (Uhr weggelegt), folgt die Bewertung einzeln.
    func close(effort: Double?) {
        guard case .summary(let summary) = phase else { return }
        let wasReleased = unsentStrength == nil
        releaseStrength(effort: effort)
        if let effort {
            if wasReleased, let id = summary.strength?.id { onEvent(.strengthEffort(sessionID: id, value: effort)) }
            if let id = summary.workoutID { onEvent(.effort(workoutID: id, value: effort)) }
        }
        session = nil; builder = nil; flow = nil; started = nil; reading = Reading(); isPaused = false
        phase = .idle
        if effort != nil { play(.success) }
    }

    // MARK: Krafttraining

    func completeSet(weightKg: Double, reps: Int, seconds: Int?) {
        guard var next = flow else { return }
        let pause = next.complete(weightKg: weightKg, reps: reps, seconds: seconds)
        flow = next
        saveDraft()
        play(next.cursor == nil ? .success : .click)
        if let pause { startRest(until: Date().addingTimeInterval(Double(pause)), from: Date()) }
    }
    func select(block: Int) { cancelRest(); flow?.select(block: block); saveDraft() }
    func addSet(block: Int) { cancelRest(); flow?.addSet(block: block); saveDraft() }

    func extendRest(by seconds: Double) {
        guard let rest else { return }
        let end = rest.upperBound.addingTimeInterval(seconds)
        if end <= Date() { cancelRest() } else { startRest(until: end, from: min(rest.lowerBound, end)) }
    }
    func cancelRest() { restTask?.cancel(); restTask = nil; rest = nil }

    private func startRest(until end: Date, from start: Date) {
        restTask?.cancel()
        rest = start...end
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            self.rest = nil
            self.play(.notification)
        }
    }

    // MARK: Rückmeldungen der Sitzung

    fileprivate func changed(_ source: HKWorkoutSession, to state: HKWorkoutSessionState, at date: Date) {
        guard source === session else { return }
        switch state {
        case .running: isPaused = false
        case .paused: isPaused = true
        case .stopped, .ended: Task { await finalize(at: date) }
        default: break
        }
    }
    fileprivate func failed(_ source: HKWorkoutSession, message: String) {
        guard source === session, phase == .active else { return }
        notice = "Das Training wurde vom System beendet: \(message)"
        Task { await finalize(at: Date()) }
    }
    fileprivate func collected(_ source: HKLiveWorkoutBuilder, _ new: Reading) {
        guard source === builder, new != reading else { return }
        reading = new
    }

    // MARK: Helfer

    private func saveDraft() {
        do { try draftFile.save(Draft(kind: kind, title: title, updated: Date(), flow: flow)) }
        catch { notice = "Der Zwischenstand ließ sich nicht sichern: \(error.localizedDescription)" }
    }
    private func clearDraft() { try? draftFile.save(nil) }
    private func play(_ haptic: WKHapticType) { WKInterfaceDevice.current().play(haptic) }
}

#if DEBUG
extension TrainingRunner {
    /// Stellt einen Trainingszustand ohne Messung her, damit die CI ihn fotografieren kann.
    func preview(_ page: Pruefansicht.Training, routine: Routine?) {
        let now = Date(), isRun = [.lauf, .steuerung, .beenden].contains(page)
        kind = isRun ? .running : .strength; title = isRun ? "Laufen draußen" : routine?.name ?? "Kraft"
        started = now.addingTimeInterval(-1884)
        reading = Reading(heartRate: 148, average: 139, highest: 171, kcal: 312, meters: isRun ? 5230 : nil)
        flow = isRun ? nil : routine.map { StrengthFlow(routine: $0, start: now) }
        for _ in 0..<3 { if let set = flow?.currentSet { _ = flow?.complete(weightKg: set.weightKg, reps: set.reps, seconds: set.seconds) } }
        switch page {
        case .auswahl: started = nil; flow = nil
        case .pause: phase = .active; startRest(until: now.addingTimeInterval(105), from: now.addingTimeInterval(-75))
        case .fertig, .anstrengung: phase = .summary(Summary(kind: kind, title: title, seconds: 1884, reading: reading, workoutID: UUID(), strength: flow?.session, measuresDistance: measuresDistance))
        case .lauf, .steuerung, .beenden, .satz, .uebungen: phase = .active
        }
    }
}
#endif

/// Nimmt die HealthKit-Rückrufe auf ihrem eigenen Thread an und reicht sie an den Hauptthread weiter.
final class SessionBridge: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, @unchecked Sendable {
    weak var runner: TrainingRunner?

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        let target = runner
        Task { @MainActor in target?.changed(workoutSession, to: toState, at: date) }
    }
    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let target = runner, message = error.localizedDescription
        Task { @MainActor in target?.failed(workoutSession, message: message) }
    }
    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let target = runner, reading = Self.reading(from: workoutBuilder)
        Task { @MainActor in target?.collected(workoutBuilder, reading) }
    }
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    static func reading(from builder: HKLiveWorkoutBuilder) -> TrainingRunner.Reading {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let pulse = builder.statistics(for: HKQuantityType(.heartRate))
        let distances: [HKQuantityTypeIdentifier] = [.distanceWalkingRunning, .distanceCycling, .distanceRowing]
        let meters: [Double] = distances.compactMap { builder.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }
        return TrainingRunner.Reading(
            heartRate: pulse?.mostRecentQuantity()?.doubleValue(for: perMinute),
            average: pulse?.averageQuantity()?.doubleValue(for: perMinute),
            highest: pulse?.maximumQuantity()?.doubleValue(for: perMinute),
            kcal: builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
            meters: meters.max())
    }
}
