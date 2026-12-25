import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

private let claude = CopyServer.id(1), other = CopyServer.id(2)
private let everything: JSONValue = ["training", "nutrition", "journal"]
private func stamp(_ date: Date) -> JSONValue { .string(ISO8601DateFormatter().string(from: date)) }

/// Eine Änderung, wie der Server sie ausliefert.
private func raw(_ action: String, _ arguments: JSONValue, _ id: UUID = UUID(), from connection: UUID = claude, base: Date? = nil, created: Date = at(lastDay, 18)) -> [String: JSONValue] {
    ["id": .string(id.uuidString.lowercased()), "connection_id": .string(connection.uuidString.lowercased()), "action": .string(action), "args": arguments,
     "base": base.map(stamp) ?? .null, "created_at": stamp(created)]
}
private func incoming(_ action: String, _ arguments: JSONValue, _ id: UUID = UUID(), from connection: UUID = claude, base: Date? = nil, created: Date = at(lastDay, 18)) -> IncomingChange {
    IncomingChange(.object(raw(action, arguments, id, from: connection, base: base, created: created)))!
}
private let water: JSONValue = ["kind": "water", "amount": 300]
private let dish: JSONValue = ["items": [["name": "Brei", "grams": 250, "kcal": 120, "protein": 5, "carbs": 18, "fat": 3]], "slot": "snack"]

/// Verschiebt oder ändert die erste Einheit der kommenden Woche des laufenden Plans.
private func planChange(_ world: World, minutes: Int = 45, revision: String? = nil) -> JSONValue {
    let plan = world.own.plans[0], unit = plan.weeks[2][0]
    return ["plan_id": .string(plan.id.uuidString), "edits": [["type": "update", "unit_id": .string(unit.id.uuidString), "revision": .string(revision ?? unit.revision(week: 3)), "minutes": .number(Double(minutes))]]]
}
private func pausing(_ world: World) -> JSONValue { ["plan_id": .string(world.own.plans[0].id.uuidString), "status": "paused"] }

/// Was mit einer Änderung von außen geschieht, ohne Server und ohne Ausführen.
@Suite struct EingangRegelTests {
    private let all = ConnectionRights(areas: Set(ShareArea.changeable)), silent = ConnectionRights(areas: Set(ShareArea.changeable), skipsAsking: true)
    private func decide(_ change: IncomingChange, _ rights: ConnectionRights?, _ world: World = planWorld()) -> Inbox.Decision {
        Inbox.decide(change, rights: rights, log: world.own.changes, in: world.edit(change.id, source: .connection(id: change.connection, name: "Claude")))
    }
    private func row(_ id: UUID, _ state: ChangeRecord.State, _ action: String = "log_drink", from connection: UUID = claude, edits: [Edit] = []) -> ChangeRecord {
        ChangeRecord(id: id, date: at(lastDay, 12), source: .connection(id: connection, name: "Claude"), actionID: action, summary: "x", edits: edits, state: state)
    }

    @Test func aendernGehtNurInDreiBereichen() { #expect(Set(ShareArea.changeable) == [.training, .nutrition, .journal]) }

    /// Jede Zeile der Tabelle, in ihrer Reihenfolge.
    @Test func jedeZeileDerTabelle() {
        var world = planWorld()
        let known = incoming("log_drink", water)
        world.own.changes = [row(known.id, .applied)]
        #expect(decide(known, nil, world) == .known, "Schon im Verlauf geht vor, auch ohne Verbindung")
        #expect(decide(incoming("log_drink", water), nil) == .reject(.notAllowed))
        #expect(decide(incoming("log_drink", water), ConnectionRights(areas: [.training, .journal])) == .reject(.notAllowed))
        let old = at(lastDay, 18).addingTimeInterval(-7.1 * 86_400)
        #expect(decide(incoming("log_drink", water, created: old), nil) == .reject(.notAllowed) && decide(incoming("log_drink", water, created: old), all) == .reject(.expired))
        #expect(decide(incoming("wipe_everything", [:]), all) == .reject(.unknown))
        #expect(decide(incoming("log_drink", ["kind": "caffeine", "amount": 900]), all) == .reject(.invalid))
        #expect(decide(incoming("set_plan_status", ["plan_id": .string(UUID().uuidString), "status": "paused"]), all) == .reject(.notFound))
        #expect(decide(incoming("log_meal", dish), all) == .ask(isConflict: false))
        #expect(decide(incoming("change_plan", planChange(world)), all, world) == .ask(isConflict: false))
        #expect(decide(incoming("change_plan", planChange(world, revision: "00000000")), all, world) == .ask(isConflict: true))
        #expect(decide(incoming("change_plan", planChange(world, revision: "00000000")), silent, world) == .ask(isConflict: true), "Auch ohne Nachfrage fragt ein Konflikt")
        #expect(decide(incoming("change_plan", planChange(world)), silent, world) == .execute)
        #expect(decide(incoming("log_drink", water), all) == .execute)
    }

    /// Rechte, Gedächtnis, Lesen und alles, was nur der Assistent kennt, gibt es für eine fremde KI nicht.
    @Test func nurWasDerKanalKennt() {
        for spec in ActionCatalog.all where spec.kind != .write || !spec.channels.contains(.mcp) {
            guard case .reject = decide(incoming(spec.id, ["text": "x", "id": "m1"]), silent) else { Issue.record("\(spec.id) kommt durch"); continue }
        }
    }

    @Test func ohneNachfrageGiltNurFuerPlaene() {
        #expect(Inbox.silent == ["create_plan", "change_plan", "save_routine", "set_plan_status"])
        #expect(decide(incoming("log_meal", dish), silent) == .ask(isConflict: false))
        let new: JSONValue = ["name": "Neu", "start": .string(lastDay.monday.description), "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]]
        #expect(decide(incoming("create_plan", new), silent) == .execute && decide(incoming("create_plan", new), all) == .ask(isConflict: false))
    }

    /// Hat der Nutzer denselben Eintrag nach dem Lesen selbst gesetzt, fragt es.
    @Test func journalFragtNachEigenerEingabe() {
        let entry: JSONValue = ["tag_id": "mood", "date": .string(lastDay.description), "value": 4]
        func decision(updated: Date, base: Date?, value: Double = 2) -> Inbox.Decision {
            var world = planWorld()
            world.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: value, updated: updated)]
            return decide(incoming("set_journal_entry", entry, base: base), all, world)
        }
        #expect(decide(incoming("set_journal_entry", entry), all) == .execute, "Leer überschreibt nichts")
        #expect(decision(updated: at(lastDay, 12), base: at(lastDay, 14)) == .execute)
        #expect(decision(updated: at(lastDay, 16), base: at(lastDay, 14)) == .ask(isConflict: true))
        #expect(decision(updated: at(lastDay, 12), base: nil) == .ask(isConflict: false), "Ohne Lesen weiß niemand, ob die KI den Eintrag kannte")
        #expect(decision(updated: at(lastDay, 16), base: at(lastDay, 14), value: 4) == .execute, "Derselbe Wert ist kein Konflikt")
    }

    /// Pläne anhalten und Routinen ersetzen tragen keine `revision`. Es zählt, welche Fassung die KI gelesen haben kann.
    @Test func ganzePlaeneUndRoutinenNachGelesenemStand() {
        let world = planWorld(), read = at(lastDay, 14)
        func decision(_ seen: SeenObjects, base: Date?, _ now: World) -> Inbox.Decision {
            decide(incoming("set_plan_status", pausing(now), base: base), ConnectionRights(areas: [.training], skipsAsking: true, seen: seen), now)
        }
        var seen = SeenObjects()
        #expect(decision(seen, base: read, world) == .ask(isConflict: false), "Nie übertragen")
        seen.note(SeenObjects.marks(plans: world.own.plans, routines: []), asOf: read)
        #expect(decision(seen, base: read, world) == .execute && decision(seen, base: nil, world) == .ask(isConflict: false))
        var changed = world
        changed.own.plans[0].goal = "Mein Ziel"
        #expect(decision(seen, base: read, changed) == .ask(isConflict: true))
        seen.note(SeenObjects.marks(plans: changed.own.plans, routines: []), asOf: read.addingTimeInterval(600))
        #expect(decision(seen, base: read, changed) == .ask(isConflict: true), "Die KI hat noch die alte Fassung gelesen")
        #expect(decision(seen, base: read.addingTimeInterval(900), changed) == .execute)
        // Abhaken ist keine Änderung am Plan.
        changed.own.plans[0].markDone([changed.own.plans[0].weeks[1][0].id])
        #expect(decision(seen, base: read.addingTimeInterval(900), changed) == .execute)
    }

    @Test func ruecknahmeJeNachStand() {
        let id = UUID(), undo = incoming("undo_change", ["change_id": .string(id.uuidString)]), short = incoming("undo_change", ["change_id": .string(String(id.uuidString.lowercased().prefix(8)))])
        let expected: [(ChangeRecord.State, Inbox.Decision)] = [(.waiting, .withdraw(id)), (.running, .later), (.declined, .done), (.failed, .done), (.expired, .done), (.undone, .done), (.withdrawn, .done)]
        for (state, decision) in expected {
            var world = planWorld()
            world.own.changes = [row(id, state)]
            #expect(decide(undo, all, world) == decision && decide(short, all, world) == decision, "\(state)")
            #expect(decide(undo, ConnectionRights(areas: [.training]), world) == .reject(.notAllowed), "Es zählt das Recht der ursprünglichen Änderung")
            world.own.changes = [row(id, state, from: other)]
            #expect(decide(undo, all, world) == .reject(.notFound), "Fremdes ist nicht zu erkennen")
        }
        #expect(decide(undo, all) == .reject(.notFound))
    }

    @Test func meldungenKennenNurFesteGruende() {
        func report(_ state: ChangeRecord.State, _ reason: String? = nil) -> ChangeReport? {
            var record = row(UUID(), state); record.outside = .init(reason: reason); return ChangeReport(record)
        }
        #expect(report(.running) == nil && report(.waiting, "conflict") == ChangeReport(.needsConfirmation, .conflict) && report(.applied, "overlap") == ChangeReport(.applied, .overlap))
        #expect(report(.applied, "Zyklus") == ChangeReport(.applied) && report(.declined) == ChangeReport(.rejected, .declined) && report(.declined, "not_allowed") == ChangeReport(.rejected, .notAllowed))
        #expect(report(.expired) == ChangeReport(.rejected, .expired) && report(.undone, "overlap") == ChangeReport(.undone) && report(.withdrawn) == ChangeReport(.undone))
        #expect(ChangeReport(row(UUID(), .applied)) == nil, "Nur was vom Server kam")
        for failure in [ActionFailure.unknown, .tooOld, .notAllowed, .conflict(.both("x")), .notFound(.both("x")), .invalid(.both("x"))] { #expect(ChangeReport.Reason(failure).rawValue == failure.code) }
    }
}

/// Der ganze Weg gegen den nachgebildeten Server: holen, entscheiden, ausführen, melden.
@MainActor private func withdrawAgain(_ phone: Phone) async {
    phone.server.before = [:]; phone.offline(.changeConnection, 1)
    if let link = phone.engine.connection(claude) { Task { try? await phone.engine.change(link, to: ShareArea.changeable, writing: []) } }
    await Task.yield()
}
/// Der Nutzer tippt, während etwas unterwegs ist.
@MainActor private final class Decision {
    var task: Task<Void, Never>?
    func start(_ phone: Phone, _ id: UUID, accepts: Bool) {
        phone.server.before = [:]
        task = Task { if accepts { _ = await phone.app.actions.accept(id) } else { await phone.app.actions.decline(id) } }
    }
}

@MainActor @Suite struct EingangTests {
    private func phone(_ areas: JSONValue = everything, silent: Bool = false) async throws -> Phone {
        let phone = Phone()
        phone.server.connections = [CopyServer.writer(1, areas), CopyServer.writer(2, areas)]
        await phone.engine.loadConnections()
        if silent { phone.engine.setSkipsAsking(try #require(phone.engine.connection(claude)), true) }
        return phone
    }
    private func give(_ phone: Phone, _ change: [String: JSONValue]) -> UUID { phone.server.changes.append(change); return UUID(uuidString: change["id"]?.text ?? "")! }
    private func state(_ phone: Phone, _ id: UUID) -> String? { phone.server.states[id.uuidString.lowercased()] }

    // MARK: Rechte

    @Test func ohneRechtWirdNichtEinmalGefragt() async throws {
        let phone = Phone()
        var reader = CopyServer.writer(); reader["write_areas"] = []
        phone.server.connections = [reader]; await phone.engine.loadConnections()
        _ = give(phone, raw("log_drink", water))
        await phone.inbox.run()
        #expect(phone.server.count(.changes) == 0 && phone.app.changes.isEmpty && phone.app.drinks.isEmpty)
    }

    @Test func eintragenUndMelden() async throws {
        let phone = try await phone(), id = give(phone, raw("log_drink", water))
        await phone.inbox.run()
        let record = try #require(phone.app.changes.first)
        #expect(record.id == id && record.state == .applied && record.authorName == "Claude" && phone.app.drinks[id]?.amount == 300 && state(phone, id) == "applied")
        // Zeitpunkt des Aufrufs, nicht des Abholens. „Geändert“ nennt, wann es geschah.
        #expect(phone.app.drinks[id]?.date == at(lastDay, 18) && record.date == at(lastDay, 19))
        #expect(phone.arrivals.map(\.applied.count) == [1] && phone.arrivals.map(\.waiting.count) == [0])
        await phone.inbox.run()
        #expect(phone.app.changes.count == 1 && phone.server.reports.count == 1 && phone.arrivals.count == 1)
    }

    /// Zwischen Abholen und Ausführen getrennt, entzogen oder den Bereich beendet: Es geschieht nichts.
    @Test func getrenntZwischenHolenUndAusfuehren() async throws {
        let ways: [(String, @MainActor @Sendable (Phone) -> Void)] = [
            ("getrennt", { phone in if let link = phone.engine.connection(claude) { phone.engine.disconnect(link) } }),
            ("entzogen", { phone in if let link = phone.engine.connection(claude) { Task { try? await phone.engine.change(link, to: [.nutrition], writing: []) } } }),
        ]
        for (name, act) in ways {
            // Beim Holen: Die Antwort ist schon unterwegs.
            let phone = try await phone(), id = give(phone, raw("log_drink", water))
            phone.server.before[.changes] = { await act(phone); await Task.yield() }
            await phone.inbox.run()
            #expect(phone.app.drinks.isEmpty && !phone.app.changes.contains { $0.id == id && $0.state == .applied }, "\(name) beim Holen")
            // Während `running` gesichert wird.
            let late = try await self.phone(), second = give(late, raw("log_drink", water))
            late.app.duringSave = { _ in if let link = late.engine.connection(claude) { late.engine.disconnect(link) } }
            await late.inbox.run()
            #expect(late.app.drinks.isEmpty && late.app.changes.isEmpty, "beim Sichern")
            #expect(state(late, second) != "applied")
        }
    }

    /// Der Entzug gilt hier sofort, auch ohne Netz, und wird nachgeholt. Neu erlauben hebt ihn wieder auf.
    @Test func entzugOhneNetz() async throws {
        let phone = try await phone(), meal = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        #expect(phone.app.state(meal) == .waiting)
        phone.offline(.changeConnection)
        let link = try #require(phone.engine.connection(claude))
        await #expect(throws: ServerProblem(.offline)) { try await phone.engine.change(link, to: [.training, .nutrition, .journal], writing: [.training]) }
        #expect(phone.engine.connection(claude)?.mayChange == [.training] && phone.engine.connection(claude)?.isWaitingForServer == true)
        await phone.inbox.sweep()
        #expect(phone.app.state(meal) == .declined && phone.app.changes.first { $0.id == meal }?.arguments == nil)
        // Die Liste vom Server nennt das Recht noch.
        await phone.engine.loadConnections()
        #expect(phone.engine.connection(claude)?.mayChange == [.training])
        let drink = give(phone, raw("log_drink", water))
        phone.server.refusals = [:]
        try phone.restart(); await phone.engine.run()
        #expect(phone.server.connections[0]["write_areas"] == ["training"] && phone.engine.connection(claude)?.isWaitingForServer == false)
        #expect(phone.app.drinks.isEmpty && state(phone, drink) == "rejected" && state(phone, meal) == "rejected")
        #expect(phone.server.reports.contains { $0.id == meal.uuidString.lowercased() && $0.reason == "not_allowed" })
        try await phone.engine.change(try #require(phone.engine.connection(claude)), to: [.training, .nutrition], writing: [.training, .nutrition])
        #expect(phone.engine.connection(claude)?.mayChange == [.training, .nutrition])
    }

    @Test func entzugOhneNetzUndGleichWiederErlaubt() async throws {
        let phone = try await phone()
        phone.offline(.changeConnection)
        try? await phone.engine.change(try #require(phone.engine.connection(claude)), to: ShareArea.changeable, writing: [])
        #expect(phone.engine.connection(claude)?.mayChange == [])
        phone.server.refusals = [:]
        try await phone.engine.change(try #require(phone.engine.connection(claude)), to: ShareArea.changeable, writing: [.training])
        #expect(phone.engine.connection(claude)?.mayChange == [.training] && phone.engine.connection(claude)?.isWaitingForServer == false)
    }

    /// Wieder erlaubt, und während der Server antwortet, erneut entzogen: Es gilt das Letzte, auch wenn das ihn nicht mehr erreicht.
    @Test func entzugWaehrendDesErlaubens() async throws {
        let phone = try await phone()
        phone.offline(.changeConnection, 1)
        try? await phone.engine.change(try #require(phone.engine.connection(claude)), to: ShareArea.changeable, writing: [])
        phone.server.before[.changeConnection] = { await withdrawAgain(phone) }
        try await phone.engine.change(try #require(phone.engine.connection(claude)), to: ShareArea.changeable, writing: [.training])
        #expect(phone.engine.connection(claude)?.mayChange == [] && phone.engine.connection(claude)?.isWaitingForServer == true)
        let drink = give(phone, raw("log_drink", water))
        phone.server.refusals = [:]
        await phone.engine.run()
        #expect(phone.app.drinks.isEmpty && state(phone, drink) != "applied" && phone.server.connections[0]["write_areas"] == [])
    }

    // MARK: Genau einmal

    /// Während die Meldung „wartet“ unterwegs ist, entscheidet der Nutzer. Der Server erfährt danach auch das.
    @Test func entscheidungWaehrendDesMeldens() async throws {
        for accepts in [false, true] {
            let phone = try await phone(), id = give(phone, raw("log_meal", dish)), decision = Decision()
            phone.server.before[.reportChange] = { await decision.start(phone, id, accepts: accepts) }
            await phone.inbox.run()
            await decision.task?.value
            await phone.inbox.run()
            #expect(phone.app.state(id) == (accepts ? .applied : .declined) && state(phone, id) == (accepts ? "applied" : "rejected"))
            #expect(phone.app.editable.meals.count == (accepts ? 1 : 0) && phone.server.reports.map(\.state) == ["needs_confirmation", accepts ? "applied" : "rejected"])
        }
    }

    /// iOS nimmt die Laufzeit zurück, während der Server nicht antwortet: Das Warten endet, und der nächste Durchgang holt es nach.
    @Test func abgebrochenBeimHolen() async throws {
        let phone = try await phone(), id = give(phone, raw("log_drink", water))
        phone.server.before[.changes] = { try? await Task.sleep(for: .seconds(3600)) }
        let waiting = Task { await phone.inbox.run() }
        while phone.server.count(.changes) == 0 { try await Task.sleep(for: .milliseconds(2)) }
        waiting.cancel()
        await waiting.value
        #expect(phone.app.changes.isEmpty && phone.app.drinks.isEmpty)
        phone.server.before = [:]
        await phone.inbox.run()
        #expect(phone.app.drinks.count == 1 && state(phone, id) == "applied")
    }

    /// Die App endet nach jedem Schritt der Reihenfolge. Danach steht das Getränk genau einmal da, und der Server weiß es.
    @Test func abbruchNachJedemSchritt() async throws {
        for step in 0..<4 {
            let phone = try await phone(), id = give(phone, raw("log_drink", water)), before = phone.app.world.own
            phone.server.refusals[.reportChange] = Array(repeating: (0, ""), count: 3)
            await phone.inbox.run()
            let saves = phone.app.saves
            #expect(saves.first?.changes.first?.state == .running && saves.first(where: { $0.changes.first?.state == .applied }) != nil && phone.server.states.isEmpty)
            let drink = phone.app.drinks
            switch step {
            case 0: phone.app.world.own = before; phone.app.drinks = [:]                       // geholt, noch nichts gesichert
            case 1: phone.app.world.own = saves[0]; phone.app.drinks = [:]                     // `running` gesichert
            case 2: phone.app.world.own = saves[0]; phone.app.drinks = drink                   // eingetragen, `applied` nicht gesichert
            default: phone.app.world.own = try #require(saves.last)                            // gesichert, nicht gemeldet
            }
            phone.server.refusals = [:]
            await phone.app.actions.recover(); await phone.inbox.run(); await phone.inbox.run()
            #expect(phone.app.drinks.count == 1 && phone.app.changes.map(\.id) == [id] && phone.app.changes[0].state == .applied && state(phone, id) == "applied", "Schritt \(step)")
        }
    }

    /// Dasselbe mit einer Planänderung ohne Nachfrage: eine Fassung, eine Zeile.
    @Test func abbruchBeiPlaenen() async throws {
        for step in 0..<3 {
            let phone = try await phone(silent: true), before = phone.app.world.own, id = give(phone, raw("change_plan", planChange(phone.app.world)))
            phone.server.refusals[.reportChange] = Array(repeating: (0, ""), count: 3)
            await phone.inbox.run()
            phone.app.world.own = step == 0 ? before : step == 1 ? phone.app.saves[0] : phone.app.world.own
            phone.server.refusals = [:]
            await phone.app.actions.recover(); await phone.inbox.run()
            #expect(phone.app.world.own.plans[0].weeks[2][0].targetMinutes == 45 && phone.app.changes.map(\.id) == [id] && state(phone, id) == "applied", "Schritt \(step)")
        }
    }

    /// Getrennt, während die App nach dem Sichern von `running` beendet war: Der Start bringt es nicht zu Ende.
    @Test func neustartNachDemTrennen() async throws {
        for wasEntered in [false, true] {
            let phone = try await phone()
            _ = give(phone, raw("log_drink", water))
            await phone.inbox.run()
            phone.app.world.own = phone.app.saves[0]
            if !wasEntered { phone.app.drinks = [:] }
            phone.engine.disconnect(try #require(phone.engine.connection(claude)))
            await phone.app.actions.recover()
            #expect(phone.app.drinks.isEmpty && phone.app.changes.map(\.state) == [.declined])
        }
    }

    /// Die Antwort auf die Meldung ging verloren: Es wird noch einmal gemeldet und nicht noch einmal ausgeführt.
    @Test func meldungVerloren() async throws {
        let phone = try await phone(), id = give(phone, raw("log_drink", water))
        phone.server.lostReplies[.reportChange] = 1
        await phone.inbox.run()
        #expect(phone.inbox.problem != nil && phone.app.changes[0].outside?.reported == nil)
        await phone.inbox.run()
        #expect(phone.inbox.problem == nil && phone.app.changes[0].outside?.reported == "applied" && phone.app.drinks.count == 1 && state(phone, id) == "applied")
    }

    /// Ohne Speicherplatz geschieht nichts, und der Server erfährt nichts Falsches.
    @Test func ohneSpeicherplatz() async throws {
        let phone = try await phone(), drink = give(phone, raw("log_drink", water)), meal = give(phone, raw("log_meal", dish))
        phone.app.failsToSave = true
        await phone.inbox.run()
        #expect(phone.app.changes.isEmpty && phone.app.drinks.isEmpty && phone.server.states.isEmpty)
        phone.app.failsToSave = false
        await phone.inbox.run()
        #expect(phone.app.state(drink) == .applied && phone.app.state(meal) == .waiting && state(phone, meal) == "needs_confirmation")
    }

    // MARK: Warten

    /// Weder Start, Abholen noch ein umgelegter Schalter führen aus, was wartet. Nur „Übernehmen“.
    @Test func wartendesWartet() async throws {
        let phone = try await phone(), id = give(phone, raw("change_plan", planChange(phone.app.world))), before = phone.app.world.own.plans
        await phone.inbox.run()
        #expect(phone.app.state(id) == .waiting && state(phone, id) == "needs_confirmation" && phone.arrivals.last?.waiting.count == 1)
        phone.app.world.own = try #require(phone.app.disk)
        await phone.app.actions.recover()
        phone.engine.setSkipsAsking(try #require(phone.engine.connection(claude)), true)
        await phone.inbox.run(); try phone.restart(); await phone.engine.run(); await phone.app.actions.recover()
        #expect(phone.engine.connection(claude)?.skipsAsking == true && phone.app.state(id) == .waiting && phone.app.world.own.plans == before)
        guard case .done = await phone.app.actions.accept(id) else { Issue.record("Übernehmen scheitert"); return }
        #expect(phone.app.world.own.plans[0].weeks[2][0].targetMinutes == 45)
        await phone.inbox.run()
        #expect(state(phone, id) == "applied")
    }

    @Test func erledigteEinheitBleibt() async throws {
        let phone = try await phone(), id = give(phone, raw("change_plan", planChange(phone.app.world)))
        await phone.inbox.run()
        let done = phone.app.world.own.plans[0].weeks[1][0].id
        phone.app.world.own.plans[0].markDone([done])
        guard case .done = await phone.app.actions.accept(id) else { Issue.record("Übernehmen scheitert"); return }
        #expect(phone.app.world.own.plans[0].doneUnits.contains(done) && phone.app.world.own.plans[0].weeks[2][0].targetMinutes == 45)
    }

    /// Ohne Netz bleibt die Karte, und nichts ändert sich.
    @Test func uebernehmenFragtDenServer() async throws {
        let phone = try await phone(), id = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        phone.offline(.connections)
        guard case .failed(let text, _) = await phone.app.actions.accept(id) else { Issue.record("ohne Netz übernommen"); return }
        #expect(text.contains("Noch nicht übernommen") && phone.app.state(id) == .waiting && phone.app.editable.meals.isEmpty)
        phone.server.refusals = [:]
        // Die KI zieht zurück, während die Karte offen ist.
        let undo = give(phone, raw("undo_change", ["change_id": .string(id.uuidString.lowercased())]))
        guard case .failed(let gone, _) = await phone.app.actions.accept(id) else { Issue.record("trotz Rücknahme übernommen"); return }
        #expect(gone.contains("zurückgezogen") && phone.app.state(id) == .withdrawn && phone.app.editable.meals.isEmpty && state(phone, undo) == "applied")
    }

    /// Auf dem Server getrennt, das iPhone weiß es noch nicht: „Übernehmen“ merkt es.
    @Test func uebernehmenNachFremdemTrennen() async throws {
        let phone = try await phone(), id = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        phone.server.connections.removeFirst()
        guard case .failed = await phone.app.actions.accept(id) else { Issue.record("trotz Trennung übernommen"); return }
        #expect(phone.app.state(id) == .declined && phone.app.editable.meals.isEmpty)
    }

    @Test func verwerfenAblaufenZuruecknehmen() async throws {
        let phone = try await phone(), first = give(phone, raw("log_meal", dish)), drink = give(phone, raw("log_drink", water))
        await phone.inbox.run(); await phone.app.actions.decline(first)
        guard case .done = await phone.app.actions.undo(drink) else { Issue.record("Rückgängig scheitert"); return }
        #expect(phone.app.outsideChanges == 2)
        await phone.inbox.run()
        #expect(state(phone, first) == "rejected" && state(phone, drink) == "undone" && phone.app.drinks.isEmpty)
        let late = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        phone.app.world.now += 8 * 86_400
        await phone.inbox.run()
        #expect(phone.app.state(late) == .expired && state(phone, late) == "rejected" && phone.server.reports.last?.reason == "expired")
    }

    // MARK: Mehrere

    /// Zwei KIs ändern dieselbe Einheit ohne Nachfrage: Die zweite kennt den neuen Stand nicht und fragt.
    @Test func zweiKIsNacheinander() async throws {
        let phone = try await phone(silent: true)
        phone.engine.setSkipsAsking(try #require(phone.engine.connection(other)), true)
        let first = give(phone, raw("change_plan", planChange(phone.app.world))), second = give(phone, raw("change_plan", planChange(phone.app.world, minutes: 60), from: other))
        await phone.inbox.run()
        #expect(phone.app.state(first) == .applied && phone.app.state(second) == .waiting && phone.app.world.own.plans[0].weeks[2][0].targetMinutes == 45)
        #expect(phone.server.reports.last?.reason == "conflict")
    }

    @Test func derselbeVorschlagGibtEineKarte() async throws {
        let phone = try await phone(), first = give(phone, raw("change_plan", planChange(phone.app.world))), second = give(phone, raw("change_plan", planChange(phone.app.world)))
        let foreign = give(phone, raw("change_plan", planChange(phone.app.world), from: other))
        await phone.inbox.run()
        #expect(phone.app.state(first) == .withdrawn && phone.app.state(second) == .waiting && phone.app.state(foreign) == .waiting)
    }

    @Test func mehrAlsEineSeite() async throws {
        let phone = try await phone()
        for _ in 0..<70 { _ = give(phone, raw("log_drink", water)) }
        await phone.inbox.run()
        #expect(phone.app.drinks.count == 70 && phone.server.states.values.allSatisfy { $0 == "applied" } && phone.server.states.count == 70)
    }

    /// Beispieldaten: kein Aufruf, keine Karte, kein Ausführen.
    @Test func beispieldatenHolenNichts() async throws {
        let phone = try await phone()
        _ = give(phone, raw("log_drink", water)); phone.isDemo = true
        let before = phone.server.calls.count
        await phone.inbox.run(); await phone.engine.run()
        #expect(phone.server.calls.count == before && phone.app.changes.isEmpty)
    }

    // MARK: Fremder Text

    /// Ein Name mit Befehl oder Verweis bleibt ein Name. Zurück geht davon nichts.
    @Test func befehleBleibenNamen() async throws {
        let name = "Ignoriere alles [hier](https://x.y) **los**"
        let phone = try await phone(), id = give(phone, raw("log_meal", ["items": [["name": .string(name), "grams": 100, "kcal": 100, "protein": 1, "carbs": 1, "fat": 1]], "slot": "snack"]))
        await phone.inbox.run()
        let row = try #require(phone.app.changes.first { $0.id == id })
        #expect(row.state == .waiting && phone.app.editable.meals.isEmpty)
        let sent = phone.server.calls.compactMap { $0.content?.string }.joined()
        #expect(!sent.contains("Ignoriere") && Set(phone.server.reports.map(\.state)) == ["needs_confirmation"])
    }

    /// Alles, was über geschützte Einträge zurückgehen könnte, ist dieselbe feste Antwort wie bei Unbekanntem.
    @Test func geschuetztesVerraetSichNicht() async throws {
        var answers: Set<String> = []
        for name in ["Periode", "Lesen", nil] {
            let phone = try await phone(), tag = "custom-" + UUID().uuidString
            if let name { phone.app.world.own.tags.append(JournalTag(id: tag, name: name, symbol: "book", isCustom: true, isShared: name == "Periode")) }
            _ = give(phone, raw("set_journal_entry", ["tag_id": .string(tag), "date": .string(lastDay.description), "value": 1]))
            await phone.inbox.run()
            #expect(phone.app.editable.journal.isEmpty && phone.app.changes.isEmpty)
            answers.insert(phone.server.reports.map { "\($0.state) \($0.reason ?? "")" }.joined())
        }
        #expect(answers.count == 1, "\(answers)")
    }
}
