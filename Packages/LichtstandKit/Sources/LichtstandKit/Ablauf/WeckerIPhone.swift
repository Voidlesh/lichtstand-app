import Foundation

public enum AlarmPermission: Sendable { case unknown, allowed, denied }

/// Zugang zu den Weckern des Systems. Führt nur aus, entschieden wird in `PhoneWaker`.
@MainActor
public protocol AlarmService {
    var permission: AlarmPermission { get }
    func requestPermission() async throws -> AlarmPermission
    func existing() throws -> [UUID: PhoneAlarm.State]
    func schedule(_ alarm: PhoneAlarm) async throws
    func cancel(_ id: UUID) throws
    func stop(_ id: UUID) throws
}

/// Eigener Stand des Weckers neben den Sammlungen, weil iOS die App für die Uhr weckt, ohne dass die Oberfläche lädt.
public struct WakeRecord: Codable, Equatable, Sendable {
    public var alarm = WakeAlarm(), confirmed: AcceptedWake?, readiness: WatchReadiness?
    public init() {}
}

@MainActor
public protocol WakeStore {
    /// `nil`: noch nie gesichert. Wirft, wenn die Datei da, aber gerade nicht lesbar ist.
    func load() throws -> WakeRecord?
    func save(_ record: WakeRecord) throws
    func erase() throws
}

/// Der Wecker am iPhone. Er fällt nie still aus: Erst wird gestellt, dann abgesagt, und ein einzelner Termin fällt nur nach
/// „Ich bin wach“ in der Uhr-App weg. Aufträge laufen nacheinander.
@MainActor
public final class PhoneWaker {
    private enum Knowledge { case unknown, missing, known }
    private enum Failure: Error { case notTaken, notCancelled, erased }

    public private(set) var record = WakeRecord()
    public private(set) var status = WakeStatus.off
    /// `status` stammt aus einem Abgleich mit iOS, auch einem gescheiterten. Sonst fehlt er noch und folgt.
    public private(set) var isChecked = false
    /// Warum das letzte Stellen oder Ausschalten nicht ging.
    public private(set) var problem: String?
    /// Nach jeder Änderung von Stand oder Status.
    public var onChange: @MainActor () -> Void = {}
    public var onError: @MainActor (String) -> Void = { _ in }

    private let service: any AlarmService, store: any WakeStore
    private let clock: @MainActor () -> Date, calendar: @MainActor () -> Calendar, pause: @MainActor (Double) async -> Void
    /// Solange der Stand nicht gelesen oder neu gesetzt ist, wird nichts gestellt und nichts abgesagt.
    private var knowledge = Knowledge.unknown
    private var last: Task<Void, Never>?
    /// Zählt jedes Löschen aller Daten. Ein Auftrag von davor stellt und sichert danach nichts mehr.
    private var erasures = 0

    public init(service: any AlarmService, store: any WakeStore, clock: @escaping @MainActor () -> Date = { Date() },
                calendar: @escaping @MainActor () -> Calendar = { .current },
                pause: @escaping @MainActor (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
        self.service = service; self.store = store; self.clock = clock; self.calendar = calendar; self.pause = pause
        load()
        evaluate()
    }

    // MARK: Aufträge

    /// Beim Start: nimmt den neueren der beiden Stände und gibt ihn zurück. `nil`: Die Sammlung war nicht lesbar.
    /// Ohne `async`, damit der Start der App nie auf iOS wartet. Danach gehört ein `refresh` dazu.
    public func follow(_ own: WakeAlarm?) -> WakeAlarm? {
        load()
        defer { evaluate() }
        // Beide Stände unlesbar: nichts anfassen, was vielleicht noch gestellt ist.
        guard knowledge == .known || own != nil else { return nil }
        let newer = own.map { knowledge == .known ? WakeAlarm.newer(record.alarm, $0) : $0 } ?? record.alarm
        // Eine gesperrte Datei nicht mit einem leeren Stand überschreiben.
        guard knowledge != .unknown || !newer.isUntouched else { return own }
        if newer != record.alarm { record.alarm = newer; record.confirmed = nil }
        knowledge = .known
        save()
        return record.alarm
    }

    /// Stellt den Wecker oder schaltet ihn aus. `false`: `problem` sagt, was jetzt gilt.
    public func set(_ alarm: WakeAlarm) async -> Bool {
        problem = nil
        let before = erasures
        // Außerhalb der Warteschlange: Der Dialog darf eine Bestätigung der Uhr nicht aufhalten.
        if alarm.isOn, await !askPermission() {
            problem = "Der Wecker ist nicht gestellt. Lichtstand braucht deine Erlaubnis."
            evaluate(isChecked: true)
            return false
        }
        return await queued { [self] in
            guard before == erasures else { return false }
            load()
            let old = record
            var new = old; new.alarm = alarm; new.confirmed = nil
            var reason = alarm.isOn ? "iOS hat den Wecker nicht angenommen." : "iOS hat den Wecker nicht ausgeschaltet."
            @MainActor func check() throws {
                guard alarm.isOn, alarm.next(after: clock(), calendar: calendar()) == nil else { return }
                reason = "Die Weckzeit ist inzwischen vorbei."
                throw Failure.notTaken
            }
            do {
                // Der Dialog oder das Stellen kann über die Weckzeit hinaus dauern.
                try check()
                do { try await reconcile(new, includingBusy: !alarm.isOn) }
                // Ohne Erlaubnis klingelt nichts. Kommt sie zurück, räumt der nächste Abgleich auf.
                catch where !alarm.isOn && service.permission == .denied {}
                guard before == erasures else { throw Failure.erased }
                try check()
                // Kam währenddessen eine Meldung der Uhr, gilt sie weiter.
                new.readiness = record.readiness
                do { try store.save(new) } catch { reason = "Der Wecker ließ sich nicht sichern."; throw error }
            } catch {
                // Inzwischen ist alles gelöscht, das Aufräumen steht schon an.
                guard before == erasures else { return false }
                onError("Nicht gestellt: \(error.localizedDescription)")
                // Holt fehlende alte Wecker zurück und nimmt danach die neuen wieder weg. Ohne bekannten alten Stand bleibt alles, wie es ist.
                var isRestored = false
                if knowledge != .unknown { isRestored = (try? await reconcile(old, includingBusy: false)) != nil }
                status = currentStatus(); isChecked = true
                problem = reason + " " + consequence(isRestored: isRestored)
                onChange()
                return false
            }
            record = new; knowledge = .known
            evaluate(isChecked: true)
            return true
        }
    }

    /// Was nach einem gescheiterten Auftrag wirklich gilt.
    /// Der Satz bleibt stehen, bis man ihn schließt, deshalb mit Wochentag.
    private func consequence(isRestored: Bool) -> String {
        let now = clock(), calendar = calendar()
        func time(_ next: Date) -> String { WakeText.lasting(next, now: now, calendar: calendar) }
        switch status {
        case .armed(let next), .confirmed(_, let next?): return "Dein bisheriger Wecker gilt weiter, als Nächstes \(time(next))."
        case .confirmed: return "Dein bisheriger Wecker gilt weiter."
        case .denied, .notArmed: return "Auch dein bisheriger Wecker\(record.alarm.next(after: now, calendar: calendar).map { " für " + time($0) } ?? "") ist nicht sicher gestellt."
        case .off: return isRestored ? "Es ist kein Wecker gestellt." : "Verlass dich nicht auf ihn. Einzelne Tage können trotzdem klingeln."
        }
    }

    /// Abgleich ohne Änderung. Antwortet iOS nicht, gilt nach `patience` Sekunden, was bis dahin feststeht: Ein Ausfall wird nie verschluckt.
    public func refresh() async {
        let watchdog = Task { @MainActor in
            await pause(Self.patience)
            if !Task.isCancelled, knowledge == .known { evaluate(isChecked: true) }
        }
        await queued { [self] in
            load()
            await reconcileQuietly()
        }
        watchdog.cancel()
    }
    static let patience = 10.0

    /// Wie `refresh`, fragt aber vorher nach der Erlaubnis, falls iOS das noch nie getan hat.
    public func retry() async {
        guard await askPermission() else { evaluate(isChecked: true); return }
        await refresh()
    }

    /// „Ich bin wach“ von der Uhr.
    public func confirm(_ c: WakeConfirmation) async -> WakeReply {
        await queued { [self] in
            load()
            guard knowledge == .known else { return WakeReply(isOff: false) }
            let isOff: Bool
            switch WakeRules.verdict(c, alarm: record.alarm, now: clock(), calendar: calendar()) {
            case .ignore: isOff = false; await reconcileQuietly()
            case .cancelNext(let occurrence): isOff = await cancelNext(occurrence)
            case .stopRinging(let occurrence): isOff = await stopRinging(occurrence)
            }
            evaluate(isChecked: true)
            let next: Date? = switch status { case .armed(let next): next; case .confirmed(_, let next): next; default: nil }
            return WakeReply(isOff: isOff, next: next)
        }
    }

    /// Die Uhr ist bereit oder nicht. Jede Meldung ist auch eine Gelegenheit, den Ersatzwecker zurückzutauschen.
    public func report(_ readiness: WatchReadiness) async {
        load()
        record.readiness = readiness
        if knowledge == .known { save() }
        evaluate()
        await refresh()
    }

    /// Beim Löschen aller Daten: vergisst den Wecker, erledigt `others` und sagt zuletzt alles ab, auch was gerade klingelt.
    /// Ohne `async`, damit das Löschen nie auf iOS wartet. Der leere Stand bleibt gesichert, bis iOS keinen Wecker mehr führt:
    /// Antwortet iOS erst später oder nach einem Neustart, räumt damit jeder Abgleich auf.
    @discardableResult
    public func eraseAll(after others: @MainActor () -> Void = {}) -> Task<Void, Never> {
        erasures += 1
        record = WakeRecord(); problem = nil; knowledge = .known
        save()
        evaluate(isChecked: true)
        others()
        cancelEverything()
        return Task { @MainActor in
            // Hinter einem Auftrag, der noch läuft: Was er zuletzt gestellt hat, fällt hier weg.
            await queued { [self] in
                cancelEverything()
                if (try? service.existing().isEmpty) == true { try? store.erase(); record = WakeRecord(); knowledge = .missing }
                evaluate(isChecked: true)
            }
        }
    }
    private func cancelEverything() {
        for id in ((try? service.existing()) ?? [:]).keys { try? service.stop(id); try? service.cancel(id) }
    }

    // MARK: Abgleich

    /// Hängt Arbeit hinten an, damit nie zwei Abgleiche gleichzeitig laufen.
    private func queued<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async -> Value {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    private func askPermission() async -> Bool {
        switch service.permission {
        case .allowed: true
        case .denied: false
        case .unknown: (try? await service.requestPermission()) == .allowed
        }
    }

    private func wanted(_ target: WakeRecord, _ existing: [UUID: PhoneAlarm.State], at date: Date? = nil) -> [PhoneAlarm] {
        PhoneAlarm.wanted(target.alarm, confirmed: target.confirmed, now: date ?? clock(), existing: existing, calendar: calendar())
    }

    /// Bringt das System auf den gewünschten Stand: erst alles Fehlende stellen und nachsehen, dann Überzähliges absagen.
    private func reconcile(_ target: WakeRecord, includingBusy: Bool) async throws {
        let started = erasures
        let before = try service.existing()
        let changes = PhoneAlarm.changes(wanted: wanted(target, before), existing: before, includingBusy: includingBusy)
        guard !changes.add.isEmpty || !changes.remove.isEmpty else { return }
        for alarm in changes.add {
            try await service.schedule(alarm)
            guard started == erasures else { throw Failure.erased }
        }
        let taken = try service.existing()
        guard changes.add.allSatisfy({ taken[$0.id] != nil }) else { throw Failure.notTaken }

        for id in changes.remove {
            if let state = taken[id], state != .scheduled {
                // Fing er erst während des Stellens an zu klingeln, bleibt er.
                guard includingBusy else { continue }
                try? service.stop(id)
            }
            try? service.cancel(id)
        }
        // Ob das Absagen geklappt hat, sagt nur das System: Ein inzwischen abgelaufener Wecker wirft auch einen Fehler.
        let after = try service.existing()
        guard changes.remove.allSatisfy({ after[$0] == nil || (!includingBusy && after[$0] != .scheduled) }) else { throw Failure.notCancelled }
    }

    private func reconcileQuietly() async {
        // Ohne Erlaubnis kann nichts gestellt werden, Überzähliges bleibt dann lieber stehen.
        if knowledge == .known, service.permission == .allowed || !record.alarm.isOn {
            do { try await reconcile(record, includingBusy: false) } catch { onError("Abgleich unvollständig: \(error.localizedDescription)") }
        }
        evaluate(isChecked: knowledge == .known)
    }

    private func cancelNext(_ occurrence: Date) async -> Bool {
        let old = record, before = erasures
        // Eine zweite Meldung zum selben Termin lässt den Ersatzwecker, wie er ist.
        if let done = record.confirmed, abs(done.occurrence.timeIntervalSince(occurrence)) <= 60 {} else {
            record.confirmed = AcceptedWake(occurrence: occurrence, accepted: clock())
        }
        // Ungesichert käme der Termin beim nächsten Start zurück, dann darf die Uhr nicht „aus“ sagen.
        guard save() else { record = old; return false }
        do { try await reconcile(record, includingBusy: false) } catch { onError("Termin nicht abgesagt: \(error.localizedDescription)") }
        guard before == erasures else { return false }

        if let existing = try? service.existing() {
            let ringers = PhoneAlarm.ringers(record.alarm, at: occurrence, calendar: calendar())
            if ringers.allSatisfy({ existing[$0.id] == nil }), wanted(record, existing).allSatisfy({ existing[$0.id] != nil }) { return true }
        }
        // Nicht sicher aus: Bestätigung zurücknehmen und alles wieder stellen.
        record.confirmed = nil
        save()
        do { try await reconcile(record, includingBusy: false) } catch { onError("Wecker nicht vollständig: \(error.localizedDescription)") }
        return clock() >= occurrence ? await stopRinging(occurrence) : false
    }

    /// Stoppt nur, was gerade klingelt. Wer am iPhone schlummert, will noch einmal geweckt werden.
    private func stopRinging(_ occurrence: Date) async -> Bool {
        // Genau zum Termin kann das Klingeln erst einen Moment später beginnen.
        while true {
            guard let existing = try? service.existing(), !existing.values.contains(.snoozing) else { return false }
            let ringing = existing.filter { $0.value == .ringing }.map(\.key)
            if !ringing.isEmpty {
                for id in ringing { try? service.stop(id) }
                return ((try? service.existing())?.values.allSatisfy { $0 == .scheduled }) ?? false
            }
            guard clock().timeIntervalSince(occurrence) < 5 else {
                // Ein einmaliger Wecker, der immer noch wartet, könnte verspätet klingeln.
                let single = PhoneAlarm.ringers(record.alarm, at: occurrence, calendar: calendar()).filter { if case .weekly = $0.rule { false } else { true } }
                return single.allSatisfy { existing[$0.id] == nil }
            }
            await pause(1.5)
        }
    }

    // MARK: Stand

    /// Prüft den Status neu, auch ohne Abgleich.
    public func evaluate() { evaluate(isChecked: false) }
    private func evaluate(isChecked: Bool) {
        status = currentStatus(); self.isChecked = isChecked
        onChange()
    }

    /// „Gestellt“ steht nur da, wenn iOS jeden gewünschten Wecker führt.
    private func currentStatus() -> WakeStatus {
        let now = clock(), calendar = calendar(), alarm = record.alarm
        let done = record.confirmed.flatMap { $0.occurrence > now && alarm.day(ringingAt: $0.occurrence, calendar: calendar) != nil ? $0.occurrence : nil }
        let next = alarm.next(after: done ?? now, calendar: calendar)
        guard alarm.isOn, next != nil || done != nil else { return .off }
        guard service.permission != .denied else { return .denied }
        guard service.permission == .allowed, let existing = try? service.existing(), holds(existing, next: next) else { return .notArmed }
        if let done { return .confirmed(done, next: next) }
        return next.map { .armed(next: $0) } ?? .off
    }

    private func holds(_ existing: [UUID: PhoneAlarm.State], next: Date?) -> Bool {
        if wanted(record, existing).allSatisfy({ existing[$0.id] != nil }) { return true }
        // Der bestätigte Termin ist vorbei, sein Ersatz noch nicht zurückgetauscht. Der nächste Termin muss mit seinem eigenen Wecker dastehen.
        guard let done = record.confirmed?.occurrence, done <= clock(), let next,
              let usual = PhoneAlarm.ringers(record.alarm, at: next, calendar: calendar()).first, existing[usual.id] != nil else { return false }
        return wanted(record, existing, at: done - 1).allSatisfy { existing[$0.id] != nil }
    }

    /// Liest den Stand, bis es einmal geklappt hat. Vor dem ersten Entsperren nach einem Neustart ist die Datei gesperrt.
    private func load() {
        guard knowledge == .unknown else { return }
        do {
            if let saved = try store.load() { record = saved; knowledge = .known } else { knowledge = .missing }
        } catch { onError("Stand unlesbar: \(error.localizedDescription)") }
    }

    @discardableResult
    private func save() -> Bool {
        do { try store.save(record); return true } catch { onError("Stand nicht gesichert: \(error.localizedDescription)"); return false }
    }
}
