import Foundation
import LichtstandKit
import Observation
import UserNotifications

/// Laufende Satzpause. Gespeichert wird das Ende, damit sie Hintergrund und Neustart übersteht.
struct KraftPause: Codable, Equatable {
    var end: Date, total: TimeInterval
    func remaining(at date: Date = Date()) -> TimeInterval { max(0, end.timeIntervalSince(date)) }
}

/// Zusatzangaben zur laufenden Einheit, die nicht in `StrengthSession` stehen.
struct KraftMerker: Codable {
    var sessionID: UUID
    var planID: UUID?, unitID: UUID?
    var rest: KraftPause?
    var lastSetAt: Date?, lastSetID: UUID?

    private static let key = "training.laufendeEinheit"
    static func load(for id: UUID) -> KraftMerker {
        let stored = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(KraftMerker.self, from: $0) }
        return stored?.sessionID == id ? stored ?? KraftMerker(sessionID: id) : KraftMerker(sessionID: id)
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) } }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// Lokale Mitteilung am Ende der Pause. Ist das Training sichtbar, übernimmt das haptische Signal.
enum KraftMitteilung {
    static let identifier = "training.pause"
    @MainActor static var isTrainingVisible = false

    /// `false`, wenn der Nutzer Mitteilungen abgelehnt hat.
    static func schedule(at end: Date, text: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let seconds = end.timeIntervalSinceNow
        guard seconds > 1, !Task.isCancelled else { return true }
        let content = UNMutableNotificationContent()
        content.title = "Pause vorbei"
        content.body = text
        content.sound = .default
        content.interruptionLevel = .active
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return true
    }
    static func cancel() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier]) }
}

/// Zustand eines laufenden Krafttrainings: Sätze, Pause, Sicherung.
@MainActor @Observable
final class KraftSteuerung {
    private(set) var session: StrengthSession
    private(set) var rest: KraftPause?
    private(set) var restEndedCount = 0
    private(set) var checkedCount = 0
    private(set) var notificationsDenied = false
    /// Kurzer Hinweis unter den Übungen, z. B. zum Supersatz.
    private(set) var hint: String?
    private(set) var lastSets: [String: [StrengthSet]] = [:]

    @ObservationIgnored private var model: AppModel?
    @ObservationIgnored private var memo: KraftMerker
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var displayTask: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false

    init(session: StrengthSession) { self.session = session; memo = KraftMerker(sessionID: session.id) }

    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        memo = KraftMerker.load(for: session.id)
        // Der gesicherte Stand ist neuer als eine übergebene Kopie.
        if let stored = model.data.sessions.first(where: { $0.id == session.id && $0.end == nil }) { session = stored }
        for block in session.blocks { loadLast(block.exerciseID) }
        if let stored = memo.rest, stored.remaining() > 0 { rest = stored; waitForRest(stored) } else { memo.rest = nil }
        saveNow()
        KraftAnzeige.start(session, stand: stand)
    }

    // MARK: Lesen

    var doneSets: Int { session.blocks.flatMap(\.sets).filter(\.done).count }
    var openSets: Int { session.blocks.flatMap(\.sets).filter { !$0.done }.count }
    func block(_ id: UUID) -> ExerciseBlock? { session.blocks.first { $0.id == id } }

    /// Vorschlag für das Ende: jetzt, oder der letzte Satz, wenn der lange her ist.
    var suggestedEnd: Date {
        guard let last = memo.lastSetAt, last > session.start, Date().timeIntervalSince(last) > 45 * 60 else { return Date() }
        return last
    }

    // MARK: Ändern

    func edit(_ change: (inout StrengthSession) -> Void) {
        change(&session)
        scheduleSave()
        refreshDisplay()
    }
    func replace(_ block: ExerciseBlock) {
        edit { if let i = $0.blocks.firstIndex(where: { $0.id == block.id }) { $0.blocks[i] = block } }
    }

    func add(_ exercises: [Exercise]) {
        guard let model else { return }
        let blocks = exercises.map { model.newBlock(for: $0) }
        for exercise in exercises { loadLast(exercise.id) }
        edit { $0.blocks.append(contentsOf: blocks) }
    }

    /// Erledigte Sätze bleiben bei der alten Übung; die neue übernimmt nur, was noch offen war.
    func replaceExercise(in id: UUID, with exercise: Exercise) {
        guard let model, let i = session.blocks.firstIndex(where: { $0.id == id }), session.blocks[i].exerciseID != exercise.id else { return }
        loadLast(exercise.id)
        var fresh = model.newBlock(for: exercise)
        fresh.supersetGroup = session.blocks[i].supersetGroup
        let done = session.blocks[i].sets.filter(\.done)
        edit { session in
            if done.isEmpty { session.blocks[i] = fresh } else {
                session.blocks[i].sets = done
                session.blocks[i].supersetGroup = nil
                session.blocks.insert(fresh, at: i + 1)
            }
            session.blocks.normalizeSupersets()
        }
    }

    enum CheckResult { case done, reopened, needsAmount(SatzFeld) }

    /// Satz abhaken oder wieder öffnen. Ohne Wiederholungen oder Sekunden wird nicht abgehakt.
    func toggle(_ setID: UUID, in blockID: UUID) -> CheckResult {
        guard let b = session.blocks.firstIndex(where: { $0.id == blockID }), let s = session.blocks[b].sets.firstIndex(where: { $0.id == setID }) else { return .reopened }
        let set = session.blocks[b].sets[s]
        if set.done {
            edit { $0.blocks[b].sets[s].done = false }
            return .reopened
        }
        let timed = TrainingSets.isTimed(session.blocks[b], model?.exercise(session.blocks[b].exerciseID))
        guard (timed ? set.seconds ?? 0 : set.reps) > 0 else {
            hint = timed ? "Trag zuerst die Sekunden ein." : "Trag zuerst die Wiederholungen ein."
            return .needsAmount(SatzFeld(setID: setID, part: .amount))
        }
        edit { $0.blocks[b].sets[s].done = true }
        checkedCount += 1
        memo.lastSetAt = Date(); memo.lastSetID = setID; memo.save()
        continueAfter(block: b, set: s)
        return .done
    }

    /// Entscheidet, was nach einem Satz kommt: nächste Supersatz-Übung, Reduktionssatz ohne Pause oder Pause.
    private func continueAfter(block b: Int, set s: Int) {
        hint = nil
        let blocks = session.blocks, block = blocks[b]
        guard openSets > 0 else { stopRest(); hint = "Alle Sätze sind erledigt."; return }
        if let group = block.supersetGroup {
            let members = blocks.indices.filter { blocks[$0].supersetGroup == group && $0 != b }
            let ordered = members.filter { $0 > b } + members.filter { $0 < b }
            if let next = ordered.first(where: { blocks[$0].sets.indices.contains(s) && !blocks[$0].sets[s].done }) {
                stopRest()
                hint = "Ohne Pause weiter: \(model?.exerciseName(blocks[next].exerciseID) ?? "nächste Übung")"
                return
            }
        }
        if block.sets.indices.contains(s + 1), block.sets[s + 1].kind == .drop, !block.sets[s + 1].done {
            stopRest(); hint = "Reduktionssatz: Gewicht runter, ohne Pause weiter."; return
        }
        startRest(block.restSeconds)
    }

    // MARK: Pause

    private var nextText: String {
        guard let next = session.nextSet(after: memo.lastSetID) else { return "Weiter geht's." }
        return "Weiter mit \(model?.exerciseName(session.blocks[next.block].exerciseID) ?? "der nächsten Übung"), Satz \(next.set + 1)."
    }

    func startRest(_ seconds: Int) {
        guard seconds > 0 else { stopRest(); return }
        setRest(KraftPause(end: Date().addingTimeInterval(TimeInterval(seconds)), total: TimeInterval(seconds)))
    }
    func extendRest(by seconds: TimeInterval) {
        guard let rest else { return }
        let end = rest.end.addingTimeInterval(seconds)
        guard end > Date() else { stopRest(); return }
        setRest(KraftPause(end: end, total: max(rest.total + seconds, end.timeIntervalSinceNow)))
    }
    func stopRest() {
        restTask?.cancel(); noticeTask?.cancel()
        KraftMitteilung.cancel()
        rest = nil; memo.rest = nil
        if !isClosed { memo.save(); refreshDisplay() }
    }

    private func setRest(_ pause: KraftPause) {
        KraftMitteilung.cancel()
        rest = pause; memo.rest = pause; memo.save()
        refreshDisplay()
        waitForRest(pause)
        let text = nextText, previous = noticeTask
        previous?.cancel()
        noticeTask = Task { [weak self] in
            // Reihenfolge wahren, damit eine alte Mitteilung keine neuere überschreibt.
            await previous?.value
            guard !Task.isCancelled else { return }
            let allowed = await KraftMitteilung.schedule(at: pause.end, text: text)
            if Task.isCancelled { if self?.rest == nil { KraftMitteilung.cancel() } } else { self?.notificationsDenied = !allowed }
        }
    }

    private func waitForRest(_ pause: KraftPause) {
        restTask?.cancel()
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause.remaining()))
            guard !Task.isCancelled, let self, self.rest == pause else { return }
            self.rest = nil; self.memo.rest = nil; self.memo.save()
            self.restEndedCount += 1
            self.refreshDisplay()
        }
    }

    // MARK: Live-Aktivität

    private var stand: KraftStand {
        var stand = KraftStand(doneSets: doneSets, totalSets: doneSets + openSets)
        if let next = session.nextSet(after: memo.lastSetID) {
            let block = session.blocks[next.block]
            stand.exercise = model?.exerciseName(block.exerciseID)
            stand.set = next.set + 1; stand.sets = block.sets.count
        }
        if let rest { stand.restStart = rest.end.addingTimeInterval(-rest.total); stand.restEnd = rest.end }
        return stand
    }

    /// Fasst zusammen, was in einem Zug passiert: Abhaken und Pausenbeginn ergeben eine Aktualisierung.
    private func refreshDisplay() {
        displayTask?.cancel()
        displayTask = Task { [weak self] in
            guard !Task.isCancelled, let self, !self.isClosed, self.model != nil else { return }
            KraftAnzeige.update(self.session.id, stand: self.stand)
        }
    }

    // MARK: Sichern und beenden

    private func loadLast(_ exerciseID: String) {
        guard lastSets[exerciseID] == nil, let model else { return }
        lastSets[exerciseID] = model.progress(exerciseID).lastSets
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Sichert die offene Einheit sofort, z. B. beim Wechsel in den Hintergrund.
    func saveNow() {
        saveTask?.cancel()
        guard !isClosed, let model else { return }
        let current = session
        model.update(\.sessions, recompute: false) { list in
            if let i = list.firstIndex(where: { $0.id == current.id }) { list[i] = current } else { list.append(current) }
        }
        memo.save()
    }

    /// Die Einheit, wie sie gespeichert würde: nur erledigte Sätze.
    func result(end: Date, effort: Double?, note: String) -> StrengthSession {
        var done = session
        for i in done.blocks.indices { done.blocks[i].sets.removeAll { !$0.done } }
        done.blocks.removeAll { $0.sets.isEmpty }
        done.blocks.normalizeSupersets()
        done.end = max(end, done.start.addingTimeInterval(60)); done.effort = effort; done.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return done
    }

    func finish(_ done: StrengthSession) {
        guard let model, !isClosed else { return }
        close()
        if let plan = memo.planID, let unit = memo.unitID { model.setUnit(unit, in: plan, done: true) }
        Task { await model.finishSession(done) }
    }

    func discard() {
        guard let model, !isClosed else { return }
        close()
        let id = session.id
        model.update(\.sessions, recompute: false) { $0.removeAll { $0.id == id } }
    }

    private func close() {
        isClosed = true
        saveTask?.cancel(); displayTask?.cancel()
        stopRest()
        KraftMerker.clear()
        KraftAnzeige.end(except: nil)
    }
}
