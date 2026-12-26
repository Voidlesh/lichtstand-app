import Foundation
import LichtstandKit

/// Was der Ablauf von der App braucht: eigene Daten, Sichern und Apple Health. Die Tests setzen hier eine Nachbildung ein.
@MainActor
public protocol ActionHost: AnyObject {
    var clock: Date { get }
    /// `false`, solange beim Start nicht alle Dateien lesbar waren.
    var isFullyLoaded: Bool { get }
    /// Beispieldaten, oder die eigenen sind noch nicht da. Dann wird nichts ausgeführt, was vom Server kommt.
    var isServerBlocked: Bool { get }
    var changes: [ChangeRecord] { get }
    /// Der ungefilterte Stand. Er dient nur zum Ausführen und für den Knopf des Nutzers, nie für eine Antwort nach außen.
    var editable: EditableData { get }
    /// Erledigte Einheiten aller Pläne, auch die nur durch ein Training belegten.
    var allCompletedUnits: Set<UUID> { get }
    func editContext(for changeID: UUID, from source: ChangeRecord.Source) -> EditContext

    func updateChanges(_ change: (inout [ChangeRecord]) -> Void)
    /// Ändert die Daten in der App. Getränke sind nie dabei, die gehen über `enter` und `remove`.
    func apply(_ edits: [Edit])
    /// Kehrt erst zurück, wenn alles auf der Platte steht.
    func saveNow() async throws
    func report(_ problem: String)

    /// Kehrt zurück, sobald das Getränk in Apple Health steht oder auf der Platte liegt, ohne neu zu rechnen.
    func enter(_ drink: LocalValue) async
    /// Ebenso nach dem Löschen. Ist das Getränk schon weg, passiert nichts.
    func remove(_ drink: LocalValue) async throws
    /// Meldet, dass neu zu rechnen ist. Absichtlich ohne `async`: Eine Bestätigung wartet nie auf die Berichte.
    func recalculate()
    /// Schreibt nach Apple Health, beliebig oft mit demselben Ergebnis. `false`: Dort liegt danach sicher nichts von diesem Aufruf.
    func writeMealToHealth(_ meal: MealEntry) async -> Bool
    /// Alle auf einmal, damit von einer Mahlzeit nicht nur ein Teil verschwindet.
    func deleteMealsFromHealth(_ ids: [UUID]) async throws

    // Änderungen einer verbundenen KI.
    /// Was sie in diesem Moment ändern darf. `nil`: getrennt oder nicht bekannt, dann geschieht nichts.
    func rights(of connection: UUID) -> ConnectionRights?
    /// Vor dem Übernehmen: fragt den Server, ob Verbindung und Vorschlag noch bestehen. Ein Text heißt: Es wird nichts ausgeführt.
    func clearance(for record: ChangeRecord) async -> String?
    /// Eine Änderung vom Server hat einen neuen Zustand, den er noch erfahren muss.
    func outsideChanged()
}

/// Führt Aktionen aus: `running` sichern, ausführen, `applied` sichern. Bricht die App dazwischen ab, bringt `recover` es beim
/// nächsten Start zu Ende. Mahlzeiten und Änderungen an Plänen warten immer auf den Nutzer.
@MainActor
public final class ActionRunner {
    public enum Answer: Equatable, Sendable {
        /// Die Antwort an die KI steht in `reply`.
        case done(ChangeRecord), waiting(ChangeRecord)
        /// Der Text ist ein Satz für Menschen. An eine KI geht nur `ActionFailure.reply`, der eigene Text kann von anderem handeln.
        case failed(String, ActionFailure)
        /// Rückgängig: Der Nutzer hat danach selbst etwas geändert, erst fragen.
        case changedSince
    }

    private unowned let host: any ActionHost
    /// Aktionen laufen nacheinander, sonst rechnete eine mit einem Stand, den die andere gerade ändert.
    private var last: Task<Void, Never>?
    private var lastBasket: Basket?

    public init(host: any ActionHost) { self.host = host }

    // MARK: Aufrufen

    /// `callID`: Kennung des Aufrufs. Kommt derselbe Aufruf noch einmal, läuft er nicht erneut, sondern liefert den Stand von damals.
    /// `asksFirst`: Auch was sonst gleich geschieht, wartet auf den Nutzer. `place`: Das Gespräch, in dessen Korb eine Mahlzeit kommt.
    public func run(_ id: String, _ arguments: JSONValue, from source: ChangeRecord.Source, callID: UUID = UUID(), asksFirst: Bool = false, in place: ChatPlace? = nil) async -> Answer {
        await inOrder { [self] in
            if let earlier = change(callID) { return repeated(earlier, id, source) }
            var record = ChangeRecord(id: callID, date: host.clock, source: source, actionID: id, summary: "", state: .running, arguments: arguments)
            let channel: ActionSpec.Channel = if case .connection = source { .mcp } else { .assistant }
            var context = host.editContext(for: callID, from: source)
            context.asksFirst = asksFirst
            switch ActionEngine.plan(id, arguments, channel: channel, in: context) {
            case .failure(let failure): return .failed(failure.userText, failure)
            case .success(let outcome):
                record.target = outcome.target; record.reply = outcome.reply
                if !outcome.needsConfirmation {
                    let answer = await execute(record, isConfirmed: false)
                    guard answer == .changedSince else { return answer }
                }
                record.arguments = ActionEngine.dated(arguments, outcome, in: context)
                record.state = .waiting; record.summary = outcome.proposal; record.reply = ActionEngine.waiting(outcome.reply)
                var replaced: [ChangeRecord] = []
                if id == "log_meal", let place {
                    record.chat = place.id; record.isConfidential = place.isConfidential ? true : nil
                    replaced = baskets(in: place.id)
                    let new = BasketMeal(outcome.edits, context.calendar)
                    let others = replaced.map { (id: $0.id, meal: (try? plan($0).get()).flatMap { BasketMeal($0.edits, context.calendar) }) }
                    if let failure = place.conflict(new, with: others) { return .failed(failure.userText, failure) }
                    let now = record
                    host.updateChanges { list in
                        for (old, other) in zip(replaced, others) { list.put(old.replaced(bySameMeal: other.meal == new)) }
                        list.put(now)
                    }
                } else { put(record) }
                do { try await host.saveNow() } catch {
                    discard(record.id, restoring: nil)
                    for old in replaced { put(old) }
                    return .failed(Self.unsaved(error), .notSaved)
                }
                return .waiting(record)
            }
        }
    }

    private func repeated(_ earlier: ChangeRecord, _ id: String, _ source: ChangeRecord.Source) -> Answer {
        func failed(_ text: String) -> Answer { .failed(text, .conflict(.both(text))) }
        guard earlier.actionID == id, earlier.source.isSame(as: source) else { return failed("Diese Kennung gehört schon zu einer anderen Änderung.") }
        switch earlier.state {
        case .applied, .undone: return .done(earlier)
        case .waiting: return .waiting(earlier)
        case .running, .declined, .failed, .expired, .withdrawn: return failed("„\(earlier.summary)“ \(earlier.state.explanation).")
        }
    }

    /// Der Nutzer stimmt zu. `skipping`: abgewählte Zeilen einer Planänderung. `asDraft`: einen neuen Plan nur sichern, nicht starten.
    /// `meals`: die Lebensmittel, wie der Nutzer sie auf der Prüfseite berichtigt hat. Gerechnet wird mit dem Stand von jetzt.
    public func accept(_ id: UUID, skipping: Set<Int> = [], asDraft: Bool = false, meals: [MealEntry]? = nil) async -> Answer {
        let isOutside = change(id)?.outside != nil
        if let asked = change(id), isOutside, asked.state == .waiting, let refusal = await host.clearance(for: asked) { return .failed(refusal, .notSaved) }
        defer { if isOutside { host.outsideChanged() } }
        return await inOrder { [self] in
            guard var record = change(id), record.state == .waiting else {
                let text = change(id)?.state == .withdrawn ? "Der Vorschlag gilt nicht mehr. Es ist nichts geändert." : change(id)?.outside?.reason == ChangeReport.Reason.notAllowed.rawValue ? ActionFailure.notAllowed.userText : "Diese Änderung wartet nicht mehr."
                return .failed(text, .notFound(.both(text)))
            }
            if asDraft, record.actionID == "create_plan", var fields = record.arguments?.fields { fields["active"] = false; record.arguments = .object(fields) }
            if let meals, meals.isEmpty || record.actionID != "log_meal" { return .failed("Ohne Lebensmittel gibt es nichts einzutragen.", .invalid(.both("Ohne Lebensmittel gibt es nichts einzutragen."))) }
            return await execute(record, skipping: skipping, meals: meals, isConfirmed: true)
        }
    }

    public func decline(_ id: UUID) async {
        await inOrder { [self] in
            guard var record = change(id), record.state == .waiting else { return }
            record.state = .declined; record.arguments = nil; record.edits = []; record.shownLines = nil; record.note = nil; record.outside?.reason = nil
            put(record)
            if record.outside != nil { host.outsideChanged() }
        }
    }

    /// Der Knopf des Nutzers, wirkt sofort. `force`: auch zurücksetzen, was danach geändert wurde.
    public func undo(_ id: UUID, force: Bool = false) async -> Answer {
        await inOrder { [self] in
            guard let target = change(id) else { return .failed("Diese Änderung gibt es nicht mehr.", .notFound(.both("Diese Änderung gibt es nicht mehr."))) }
            var record = ChangeRecord(id: UUID(), date: host.clock, source: target.source, actionID: "undo_change", summary: "", state: .running,
                                      arguments: ["change_id": .string(id.uuidString)], target: id)
            record.isByUser = true
            defer { if target.outside != nil { host.outsideChanged() } }
            return await execute(record, isConfirmed: force)
        }
    }

    /// Vor dem ersten Laden: bringt zu Ende, was beim letzten Mal unterbrochen wurde, und räumt den Verlauf auf.
    /// Fehlt noch eine gesperrte Datei, wartet es bis zum nächsten Laden, sonst stünde „ausgeführt“ ohne den Eintrag da.
    public func recover() async {
        await inOrder { [self] in
            guard host.isFullyLoaded, !host.changes.isEmpty else { return }
            let now = host.clock      // vorher lesen: `updateChanges` hält die Daten der App fest
            host.updateChanges { $0.tidy(now: now) }
            for record in host.changes where record.state == .running {
                if !isPermitted(record), await callOff(record) { continue }
                guard host.editable.recovery(of: record) != .ask else {
                    var waiting = record
                    waiting.state = .waiting; waiting.note = "Lichtstand wurde beim Ausführen beendet, und danach hat sich etwas geändert."
                    // Dort steht noch die Antwort „ausgeführt“.
                    waiting.reply = ActionEngine.waiting(record.reply ?? .null)
                    if case .success(let outcome) = plan(record) { waiting.summary = outcome.proposal }
                    put(waiting)
                    continue
                }
                _ = await carryOut(record, restoring: nil, isRepeated: true)
            }
        }
    }

    /// Eine unterbrochene Änderung, deren Verbindung inzwischen getrennt ist. `false`: Ein Teil ist schon geschehen, dann wird sie fertig.
    private func callOff(_ record: ChangeRecord) async -> Bool {
        for edit in record.edits {
            switch edit {
            // Liegt es schon in Apple Health, muss es dort wieder weg. Sonst stünde es da, ohne dass der Verlauf es kennt.
            case .drink(let value, isAdded: true): do { try await host.remove(value) } catch { return false }
            case .drink, .meal: return false
            default: if !host.editable.isApplied(edit.reversed) { return false }
            }
        }
        var closed = record
        closed.state = .declined; closed.arguments = nil; closed.edits = []; closed.shownLines = nil; closed.outside?.reason = ChangeReport.Reason.notAllowed.rawValue
        put(closed)
        return true
    }

    // MARK: Von außen

    /// Was aus einer Änderung vom Server wurde. `closed`: Es gibt keine Zeile dazu, nur diese Meldung. `later`: Es ließ sich gerade nicht sichern.
    enum Received: Equatable, Sendable { case logged(ChangeRecord), closed(ChangeReport), later }

    /// Entscheidet und führt aus, beides mit dem Stand und den Rechten von jetzt. `name`: der Dienst, nie ein Name, den sich die KI selbst gab.
    func receive(_ incoming: IncomingChange, name: String) async -> Received {
        await inOrder { [self] in
            // Erst hier, denn davor kann es auf eine andere Aktion gewartet haben. Mit Beispieldaten bliebe die Änderung sonst dort hängen.
            guard host.isFullyLoaded, !host.isServerBlocked else { return .later }
            let source = ChangeRecord.Source.connection(id: incoming.connection, name: name), target = Inbox.target(of: incoming, in: host.changes)
            var decision = decide(incoming, source)
            if decision == .execute {
                var record = ChangeRecord(id: incoming.id, date: host.clock, source: source, actionID: incoming.actionID, summary: "", state: .running,
                                          arguments: Inbox.arguments(of: incoming, host.editContext(for: incoming.id, from: source)), target: target?.id)
                record.outside = .init()
                let answer = await execute(record, isConfirmed: false, mayRun: { self.decide(incoming, source, isRunning: true) == .execute })
                guard !host.isServerBlocked else { return .later }
                switch answer {
                case .done(let done): return .logged(done)
                case .failed(_, .notSaved): return .later
                // Lässt Apple Health nicht löschen, ändert sich das nicht von selbst.
                case .failed(_, .notDeleted): return .closed(ChangeReport(.rejected, .internal))
                case .failed(_, .notAllowed): return .closed(ChangeReport(.rejected, .notAllowed))
                case .failed, .waiting, .changedSince:
                    decision = decide(incoming, source)
                    // Es ändert sich gerade zu viel. Dann soll der Nutzer entscheiden.
                    if decision == .execute { decision = .ask(.unknown) }
                }
            }
            switch decision {
            case .known:
                host.updateChanges { list in if let i = list.firstIndex(where: { $0.id == incoming.id }) { list[i].outside?.reported = nil } }
                return change(incoming.id).map(Received.logged) ?? .later
            case .later, .execute: return .later
            case .reject(let reason): return .closed(ChangeReport(.rejected, reason))
            case .done: return .closed(ChangeReport(.applied))
            case .withdraw(let id):
                close(id, as: .withdrawn, reason: ChangeRecord.Withdrawal.withdrawn.rawValue)
                do { try await host.saveNow() } catch { return .later }
                return .closed(ChangeReport(.applied))
            case .ask(let doubt): return await park(incoming, source, target, doubt)
            }
        }
    }

    /// `isRunning`: Beim Ausführen steht die Zeile schon im Verlauf, sie zählt dann nicht als „schon da“.
    private func decide(_ incoming: IncomingChange, _ source: ChangeRecord.Source, isRunning: Bool = false) -> Inbox.Decision {
        Inbox.decide(incoming, rights: host.rights(of: incoming.connection), log: isRunning ? host.changes.filter { $0.id != incoming.id } : host.changes, in: host.editContext(for: incoming.id, from: source))
    }

    /// Legt eine Änderung von außen als Karte ab. Ausführen kann sie danach nur noch `accept`.
    private func park(_ incoming: IncomingChange, _ source: ChangeRecord.Source, _ target: ChangeRecord?, _ doubt: Inbox.Doubt?) async -> Received {
        let context = host.editContext(for: incoming.id, from: source)
        var record = ChangeRecord(id: incoming.id, date: min(incoming.created, host.clock), source: source, actionID: incoming.actionID, summary: "", state: .waiting,
                                  arguments: Inbox.arguments(of: incoming, context), target: target?.id)
        record.outside = .init(reason: doubt?.isConflict == true ? ChangeReport.Reason.conflict.rawValue : nil)
        record.summary = proposal(for: record)
        // Zeigt eine Zeile der Planänderung den Konflikt schon selbst, reicht das.
        if review(record)?.changes.contains(where: { $0.issue?.isConflict == true }) != true { record.note = doubt?.text(record.source.shortName) }
        // Fragt dieselbe KI dasselbe noch einmal, gibt es trotzdem nur eine Karte.
        for old in host.changes where old.state == .waiting && old.outside != nil && old.source.isSame(as: source) && old.actionID == record.actionID && old.arguments == record.arguments {
            close(old.id, as: .withdrawn, reason: ChangeRecord.Withdrawal.replaced.rawValue)
        }
        put(record)
        do { try await host.saveNow() } catch { discard(record.id, restoring: nil); return .later }
        guard change(record.id) != nil else { return .later }
        return .logged(record)
    }

    private func proposal(for record: ChangeRecord) -> String {
        let conflicts = Set((review(record)?.changes ?? []).filter { $0.issue?.isConflict == true }.map(\.id))
        if case .success(let outcome) = plan(record, skipping: conflicts) { return outcome.proposal }
        if let name = review(record)?.before.name { return "Plan „\(name)“ ändern" }
        return ActionCatalog.find(record.actionID)?.title ?? "Änderung"
    }

    /// `reason`: aus `ChangeReport.Reason` oder `ChangeRecord.Withdrawal`. `nil`: Der Server führt die Änderung nicht mehr, warum, sagt er nicht.
    private func close(_ id: UUID, as state: ChangeRecord.State, reason: String?) {
        guard var record = change(id), record.state == .waiting else { return }
        record.state = state; record.arguments = nil; record.edits = []; record.shownLines = nil; record.note = nil; record.outside?.reason = reason
        put(record)
    }

    /// Nach dem Trennen und nach jedem entzogenen Recht: Karten, die niemand mehr übernehmen darf, verschwinden. Abgelaufene auch.
    func closeForbidden() async {
        await inOrder { [self] in
            guard host.isFullyLoaded, host.changes.contains(where: { $0.outside != nil && $0.state == .waiting }) else { return }
            let now = host.clock
            // Nur schreiben, wenn sich etwas ändert: Jedes Schreiben löst den nächsten Abgleich aus.
            if host.changes.contains(where: { $0.state == .waiting && $0.isOlder(than: ChangeRecord.waitingDays, at: now) }) { host.updateChanges { $0.tidy(now: now) } }
            for record in host.changes where record.state == .waiting && record.outside != nil && !isPermitted(record) { close(record.id, as: .declined, reason: ChangeReport.Reason.notAllowed.rawValue) }
        }
    }

    /// `isGone`: Der Server führt die Änderung nicht mehr als offen. Eine wartende Karte dazu ist dann hinfällig.
    func noteReported(_ report: ChangeReport, for id: UUID, isGone: Bool) async {
        await inOrder { [self] in
            host.updateChanges { list in if let i = list.firstIndex(where: { $0.id == id }) { list[i].outside?.reported = report.state.rawValue } }
            if isGone, report.state == .needsConfirmation { close(id, as: .withdrawn, reason: nil) }
        }
    }

    /// Änderungen vom Server gelten nur mit dem Recht von jetzt. Was der Nutzer selbst zurücknimmt, braucht keins.
    private func isPermitted(_ record: ChangeRecord) -> Bool {
        guard record.isByUser != true, case .connection(let id, _) = record.source else { return true }
        guard let rights = host.rights(of: id), let area = Inbox.area(of: record.actionID, target: record.target.flatMap(change)) else { return false }
        return rights.areas.contains(area)
    }

    // MARK: Vorschau

    /// Was eine wartende Änderung jetzt täte.
    public func preview(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> { plan(record, skipping: skipping) }

    /// Die Zeilen einer wartenden Planänderung, `nil` bei anderen Aktionen.
    public func review(_ record: ChangeRecord, skipping: Set<Int> = []) -> PlanReview? {
        guard record.actionID == "change_plan", let arguments = record.arguments else { return nil }
        return try? ActionEngine.review(arguments, skipping: skipping, in: host.editContext(for: record.id, from: record.source)).get()
    }

    /// Die Zeilen eines wartenden Vorschlags fürs Gedächtnis, `nil` bei anderen Aktionen.
    public func memoryReview(_ record: ChangeRecord, skipping: Set<Int> = []) -> MemoryReview? {
        guard record.actionID == "remember", let arguments = record.arguments else { return nil }
        return MemoryReview(arguments, skipping: skipping, in: host.editContext(for: record.id, from: record.source))
    }

    /// Eine Rücknahme rechnet hier mit dem ganzen Stand: Ihr Ziel steht fest, und eine KI bekommt davon nichts zu sehen.
    private func plan(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> {
        if let target = record.target {
            guard let original = change(target) else { return .failure(.notFound(.both("Diese Änderung gibt es nicht mehr."))) }
            return ActionEngine.undoing(original, in: UndoContext(data: host.editable, completed: host.allCompletedUnits, now: host.clock))
        }
        let channel: ActionSpec.Channel = if case .connection = record.source { .mcp } else { .assistant }
        return ActionEngine.plan(record.actionID, record.arguments ?? [:], channel: channel, skipping: skipping, in: host.editContext(for: record.id, from: record.source))
    }

    // MARK: Korb

    private func baskets(in chat: UUID) -> [ChangeRecord] { host.changes.filter { $0.chat == chat && $0.state == .waiting } }

    /// Was in einem Gespräch darauf wartet, geprüft und eingetragen zu werden.
    public func basket(in chat: UUID) -> Basket? {
        guard let record = baskets(in: chat).first else { return nil }
        // Das Gespräch fragt bei jedem Zeichnen. Solange dieselbe Mahlzeit wartet, ist auch der Korb derselbe.
        if let known = lastBasket, known.record == record { return known }
        let basket = Basket(record, (try? plan(record).get())?.edits ?? [])
        lastBasket = basket
        return basket
    }

    /// Wie es um eine Mahlzeit steht, deren Prüfseite offen ist. Claude kann den Korb inzwischen ersetzt haben, oder das vertrauliche Gespräch ist abgelaufen.
    public func standing(of record: ChangeRecord, slot: MealSlot, date: Date) -> BasketStanding {
        guard let now = change(record.id) else { return record.chat == nil ? .decided : .gone }
        if now.state == .waiting { return .waiting(now) }
        guard now.isReplaced, let chat = record.chat, let new = basket(in: chat) else { return .decided }
        return new.slot == slot && new.day() == DayKey(date) ? .waiting(new.record) : .gone
    }

    // MARK: Ausführen

    /// `changedSince`: Es bräuchte eine Zustimmung, und es gibt keine. Dann ist nichts geschehen.
    /// `mayRun`: Darf es trotz `needsConfirmation` ohne Rückfrage laufen? Wird mit jedem neuen Stand neu gefragt.
    private func execute(_ asked: ChangeRecord, skipping: Set<Int> = [], meals: [MealEntry]? = nil, isConfirmed: Bool, mayRun: (@MainActor () -> Bool)? = nil) async -> Answer {
        var record = asked
        let earlier = change(asked.id)
        // Während des Sicherns kann der Nutzer weiter ändern. Dann gilt der neue Stand, also noch einmal rechnen.
        for _ in 0..<3 {
            let planned = meals.map { .success(ActionEngine.corrected($0, of: asked.arguments, in: host.editContext(for: record.id, from: record.source))) } ?? plan(record, skipping: skipping)
            switch planned {
            case .failure(let failure): discard(record.id, restoring: earlier); return .failed(failure.userText, failure)
            case .success(let outcome):
                guard isConfirmed || (mayRun?() ?? !outcome.needsConfirmation) else { discard(record.id, restoring: earlier); return .changedSince }
                // Vor dem Ändern: Danach hätte jede Einheit schon ihren neuen Stand.
                let lines = review(record, skipping: skipping)?.changes.filter { !skipping.contains($0.id) }.map(\.shown)
                record.summary = outcome.summary; record.edits = outcome.edits; record.shownLines = lines
                record.ranUnasked = outcome.needsConfirmation && !isConfirmed ? true : nil
                record.outside?.reason = outcome.reply["hint"] == nil ? nil : ChangeReport.Reason.overlap.rawValue
            }
            record.state = .running; record.note = nil
            put(record)
            do { try await host.saveNow() } catch { discard(record.id, restoring: earlier); return .failed(Self.unsaved(error), .notSaved) }
            guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
            guard mayRun == nil || !host.isServerBlocked else { discard(record.id, restoring: earlier); return .failed(Self.replaced, .notSaved) }
            // Direkt davor, denn während des Sicherns kann der Nutzer die Verbindung getrennt haben.
            guard isPermitted(record) else { discard(record.id, restoring: earlier); return .failed(ActionFailure.notAllowed.userText, .notAllowed) }
            // Auch `applied`: Hat der Nutzer das Objekt schon selbst entfernt, bleibt nur, den Verlauf abzuschließen.
            if host.editable.recovery(of: record) != .ask { return await carryOut(record, restoring: earlier, isRepeated: false) }
        }
        discard(record.id, restoring: earlier)
        let text = "Gerade ändert sich zu viel gleichzeitig. Versuch es noch einmal."
        return .failed(text, .conflict(.both(text)))
    }

    /// Ab hier darf jeder Schritt ein zweites Mal laufen.
    private func carryOut(_ asked: ChangeRecord, restoring earlier: ChangeRecord?, isRepeated: Bool) async -> Answer {
        var record = asked
        // Zuerst das, was scheitern kann: Bleibt der Eintrag in Apple Health, bleibt auch hier alles, wie es war.
        do { try await removeFromHealth(record) } catch {
            let text = "Das ließ sich in Apple Health nicht löschen. \(error.localizedDescription)"
            discard(record.id, restoring: earlier)
            host.updateChanges { list in if let i = list.firstIndex(where: { $0.id == record.target }) { list[i].note = text } }
            return .failed(text, .notDeleted)
        }
        guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
        let local = record.edits.filter { if case .drink = $0 { false } else { true } }
        if !local.isEmpty { host.apply(local) }
        for edit in record.edits {
            switch edit {
            case .drink(let value, isAdded: true): await host.enter(value)
            case .meal(_, let meal?):
                // Nach einem Abbruch kann der erste Versuch schon geschrieben haben, auch wenn es jetzt nicht mehr geht.
                if await host.writeMealToHealth(meal) || isRepeated { record.mealsInHealth = (record.mealsInHealth ?? []) + [meal.id] }
                else { record.mealsInHealth = record.mealsInHealth ?? [] }
            default: break
            }
        }
        guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
        let now = host.clock
        // „Geändert von …“ nennt, wann es geschah. Gefragt hat die KI vielleicht Tage vorher. Bei „Rückgängig“ zeigt der Zeitpunkt, welche Übertragung es schon enthält.
        if record.outside != nil || record.isByUser == true { record.date = now }
        // Die Daten sind geändert, und auf der Platte steht, was zu tun war. Ab hier stimmt die Bestätigung, auch nach einem Abbruch.
        // Im selben Schritt gemeldet: Wer sie sieht und gleich fragt, bekommt den neuen Stand.
        host.updateChanges { list in list.finish(record); list.tidy(now: now) }
        host.recalculate()
        // Scheitert das, steht auf der Platte noch `running`, und der nächste Start wiederholt den Schritt.
        do { try await host.saveNow() } catch { host.report(Self.unsaved(error)) }
        return change(record.id).map(Answer.done) ?? .failed(Self.replaced, .notSaved)
    }

    private func removeFromHealth(_ record: ChangeRecord) async throws {
        let written = record.target.flatMap(change)?.mealsInHealth
        // Was Apple Health nie angenommen hat, muss dort auch nicht weg. Sonst scheiterte es ohne Schreibrecht für immer.
        let meals = record.edits.compactMap { edit -> UUID? in if case .meal(let before?, nil) = edit { before.id } else { nil } }.filter { written?.contains($0) ?? true }
        if !meals.isEmpty { try await host.deleteMealsFromHealth(meals) }
        for edit in record.edits { if case .drink(let value, isAdded: false) = edit { try await host.remove(value) } }
    }

    // MARK: Hilfen

    private static let replaced = "Inzwischen zeigt Lichtstand andere Daten."
    private static func unsaved(_ error: Error) -> String { "Sichern fehlgeschlagen: \(error.localizedDescription)" }

    /// `nil` auch dann, wenn inzwischen der Demo-Modus wechselte oder alles gelöscht wurde.
    private func change(_ id: UUID) -> ChangeRecord? { host.changes.first { $0.id == id } }
    private func put(_ record: ChangeRecord) { host.updateChanges { $0.put(record) } }
    private func discard(_ id: UUID, restoring old: ChangeRecord?) {
        host.updateChanges { list in if let old { list.put(old) } else { list.removeAll { $0.id == id } } }
    }

    private func inOrder<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async -> Value {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return await task.value
    }
}
