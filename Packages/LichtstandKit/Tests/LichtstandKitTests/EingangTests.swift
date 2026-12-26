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

    /// Übertragungen, die eine KI gelesen haben kann, je mit dem Zeitpunkt ihrer eigenen Daten.
    private func seen(_ area: ShareArea, _ copies: [(Date, [UUID: String])]) -> SentCopies {
        copies.reduce(into: SentCopies()) { seen, copy in _ = seen.add(area, values: stamp(copy.0).text ?? "", taken: copy.0, marks: copy.1) }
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
        #expect(decide(incoming("log_meal", dish), all) == .ask(nil))
        #expect(decide(incoming("change_plan", planChange(world)), all, world) == .ask(nil))
        #expect(decide(incoming("change_plan", planChange(world, revision: "00000000")), all, world) == .ask(.changed))
        #expect(decide(incoming("change_plan", planChange(world, revision: "00000000")), silent, world) == .ask(.changed), "Auch ohne Nachfrage fragt ein Konflikt")
        #expect(decide(incoming("change_plan", planChange(world)), silent, world) == .execute)
        #expect(decide(incoming("log_drink", water), all) == .execute)
    }

    /// Rechte, Gedächtnis, Lesen und alles, was nur der Assistent kennt, gibt es für eine fremde KI nicht.
    @Test func nurWasDerKanalKennt() {
        var world = planWorld()
        _ = try? world.own.memories.add("Ich trainiere gern morgens.", at: world.now, isOwn: false)
        let writes: [String: JSONValue] = ["remember": ["entries": ["Ich laufe gern."]], "forget": ["id": "m1"], "delete_check_in": ["check_in_id": "3c4d5e6f"],
                                           "save_check_in": ["title": "Abend", "task": "Wie war mein Tag?", "rhythm": ["type": "daily"], "time": "21:00"]], everywhere = ConnectionRights(areas: Set(ShareArea.allCases), skipsAsking: true)
        for spec in ActionCatalog.all where spec.kind != .write || !spec.channels.contains(.mcp) {
            // Gültige Angaben: Abgelehnt wird die Aktion selbst, nicht ein falsches Feld.
            let arguments = writes[spec.id] ?? question(spec, days: 7)
            if spec.kind == .write { #expect(ActionEngine.plan(spec.id, arguments, channel: .assistant, in: world.edit()).failure == nil, "\(spec.id) ist als Probe ungültig") }
            #expect(decide(incoming(spec.id, arguments), everywhere, world) == .reject(.unknown), "\(spec.id)")
        }
    }

    /// Der Satz unter „Darf ändern“ sagt genau, was `decide` tut, für jede Auswahl und mit und ohne Nachfrage.
    @Test(arguments: [[], [.training], [.nutrition], [.journal], [.training, .nutrition], [.training, .journal], [.nutrition, .journal], [.training, .nutrition, .journal]] as [[ShareArea]], [false, true])
    func satzUnterDarfAendern(_ areas: [ShareArea], _ skips: Bool) throws {
        let world = planWorld(), rights = ConnectionRights(areas: Set(areas), skipsAsking: skips)
        let text = ChangeRights.note(areas, skipsAsking: skips), sentences = text.components(separatedBy: ". ")
        let direct = sentences.first { $0.hasSuffix("trägt sie direkt ein") } ?? "", asked = sentences.first { $0.hasPrefix("Bei ") } ?? "", silent = sentences.first { $0.hasSuffix("ohne Nachfrage") } ?? ""
        let new: JSONValue = ["name": "Neu", "blocks": [["exercise_id": "plank", "sets": 2, "seconds": 30, "rest_seconds": 30]]]
        let run: JSONValue = ["kind": "running", "date": .string(lastDay.description), "time": "07:30", "minutes": 30]
        let cases: [(word: String, area: ShareArea, change: IncomingChange)] = [
            ("Getränke", .nutrition, incoming("log_drink", water)), ("Mahlzeiten", .nutrition, incoming("log_meal", dish)),
            ("Journal", .journal, incoming("set_journal_entry", ["tag_id": "mood", "date": .string(lastDay.description), "value": 4])),
            ("Trainings", .training, incoming("log_workout", run)), ("neue Routinen", .training, incoming("save_routine", new)), ("Pläne", .training, incoming("change_plan", planChange(world))),
        ]
        for item in cases {
            let decision = decide(item.change, rights, world)
            if !areas.contains(item.area) { #expect(decision == .reject(.notAllowed) && !text.contains(item.word), "\(item.word): \(text)") }
            // Neue Routinen legt sie in beiden Fällen selbst an, ohne Nachfrage fasst der Satz sie mit den geänderten zusammen.
            else if decision == .execute { #expect(!asked.contains(item.word) && (direct.contains(item.word) || (skips && item.area == .training && silent == "Pläne und Routinen ändert sie ohne Nachfrage")), "\(item.word): \(text)") }
            else { #expect(decision == .ask(nil) && asked.contains(item.word) && !direct.contains(item.word) && silent.isEmpty == (!skips || !areas.contains(.training)), "\(item.word): \(text)") }
        }
        #expect(text.contains("Alles steht unter „Änderungen“") && !text.contains("  ") && text.hasSuffix("."))
    }

    /// Beim Verschwinden einer Karte steht da, warum, soweit die App es weiß.
    @Test func warumEinVorschlagNichtMehrGilt() {
        func text(_ reason: String?, _ name: String = "Claude") -> String {
            var record = ChangeRecord(id: UUID(), date: at(lastDay, 12), source: .connection(id: claude, name: name), actionID: "log_meal", summary: "x", state: .withdrawn)
            record.outside = .init(reason: reason)
            return record.withdrawnText
        }
        #expect(text("withdrawn") == "Gilt nicht mehr. Claude hat den Vorschlag zurückgezogen. An deinen Daten wurde nichts geändert.")
        #expect(text("withdrawn", "Programm auf einem Computer").contains(" Die KI hat den Vorschlag"))
        #expect(text("replaced") == "Gilt nicht mehr. Ein neuerer Vorschlag ersetzt ihn. An deinen Daten wurde nichts geändert.")
        #expect(text(nil) == "Gilt nicht mehr. An deinen Daten wurde nichts geändert." && text("etwas") == text(nil))
    }

    @Test func ohneNachfrageGiltNurFuerPlaene() {
        #expect(Inbox.silent == ["create_plan", "change_plan", "save_routine", "set_plan_status"])
        #expect(decide(incoming("log_meal", dish), silent) == .ask(nil))
        let new: JSONValue = ["name": "Neu", "start": .string(lastDay.monday.description), "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]]
        #expect(decide(incoming("create_plan", new), silent) == .execute && decide(incoming("create_plan", new), all) == .ask(nil))
    }

    /// Hat der Nutzer denselben Eintrag nach dem Lesen selbst gesetzt, fragt es.
    @Test func journalFragtNachEigenerEingabe() {
        let entry: JSONValue = ["tag_id": "mood", "date": .string(lastDay.description), "value": 4]
        func decision(updated: Date, base: Date?, value: Double = 2) -> Inbox.Decision {
            var world = planWorld()
            world.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: value, updated: updated)]
            return decide(incoming("set_journal_entry", entry, base: base), ConnectionRights(areas: [.journal], seen: seen(.journal, [(at(lastDay, 14), [:])])), world)
        }
        #expect(decide(incoming("set_journal_entry", entry), all) == .execute, "Leer überschreibt nichts")
        #expect(decision(updated: at(lastDay, 12), base: at(lastDay, 14)) == .execute)
        #expect(decision(updated: at(lastDay, 16), base: at(lastDay, 14)) == .ask(.changed))
        #expect(decision(updated: at(lastDay, 16), base: at(lastDay, 13)) == .ask(.unknown), "Diesen Stand hat es hier nie gegeben")
        #expect(decision(updated: at(lastDay, 12), base: nil) == .ask(.unknown), "Ohne Lesen weiß niemand, ob die KI den Eintrag kannte")
        #expect(decision(updated: at(lastDay, 16), base: at(lastDay, 14), value: 4) == .execute, "Derselbe Wert ist kein Konflikt")
    }

    /// Pläne anhalten und Routinen ersetzen tragen keine `revision`. Es zählt, welche Fassung die KI gelesen haben kann.
    @Test func ganzePlaeneUndRoutinenNachGelesenemStand() {
        let world = planWorld(), read = at(lastDay, 14)
        func decision(_ seen: SentCopies, base: Date?, _ now: World) -> Inbox.Decision {
            decide(incoming("set_plan_status", pausing(now), base: base), ConnectionRights(areas: [.training], skipsAsking: true, seen: seen), now)
        }
        func marks(_ world: World) -> [UUID: String] { SentCopies.marks(plans: world.own.plans, routines: []) }
        #expect(decision(SentCopies(), base: read, world) == .ask(.unknown), "Nie übertragen")
        let first = seen(.training, [(read, marks(world))])
        #expect(decision(first, base: read, world) == .execute && decision(first, base: nil, world) == .ask(.unknown))
        var changed = world
        changed.own.plans[0].goal = "Mein Ziel"
        #expect(decision(first, base: read, changed) == .ask(.changed))
        let both = seen(.training, [(read, marks(world)), (read.addingTimeInterval(600), marks(changed))])
        #expect(decision(both, base: read, changed) == .ask(.changed), "Die KI hat noch die alte Fassung gelesen")
        #expect(decision(both, base: read.addingTimeInterval(900), changed) == .ask(.unknown), "Unbekannter Stand")
        #expect(decision(both, base: read.addingTimeInterval(600), changed) == .execute)
        // Abhaken ist keine Änderung am Plan.
        changed.own.plans[0].markDone([changed.own.plans[0].weeks[1][0].id])
        #expect(decision(both, base: read.addingTimeInterval(600), changed) == .execute)
    }

    /// Nach vielen Übertragungen ist der gelesene Stand hier vergessen. Ist sein Zeitpunkt jünger, hat die KI trotzdem alles davor gelesen.
    @Test func vergessenerStandZaehltNachSeinemZeitpunkt() {
        var world = planWorld()
        let id = UUID()
        let entry = JournalEntry(day: lastDay, tagID: "mood", value: 3, updated: at(lastDay, 10))
        // Die ursprüngliche Zeile fehlt schon, und sie kam vom Assistenten.
        let undo = ChangeRecord(id: id, date: at(lastDay, 12), source: .assistant, actionID: "undo_change", summary: "x", edits: [.journal(day: lastDay, tagID: "mood", before: entry, after: nil)], state: .applied)
        world.own.changes = [undo]
        world.own.changes[0].isByUser = true
        func answer(_ base: Date?, _ seen: SentCopies = SentCopies()) -> Inbox.Decision {
            decide(incoming("set_journal_entry", ["tag_id": "sauna", "date": .string(lastDay.description), "value": 1], base: base), ConnectionRights(areas: [.journal], seen: seen), world)
        }
        #expect(answer(at(lastDay, 13)) == .execute && answer(at(lastDay, 11)) == .ask(.unknown) && answer(nil) == .ask(.undone))
        // Die Uhr ging beim Übertragen vor: Es zählt, was darin steckte, nicht die Uhrzeit.
        var ahead = SentCopies(), after = SentCopies()
        _ = ahead.add(.journal, values: stamp(at(lastDay, 15)).text ?? "", taken: at(lastDay, 15))
        _ = after.add(.journal, values: stamp(at(lastDay, 11)).text ?? "", taken: at(lastDay, 11), undone: [id])
        #expect(answer(at(lastDay, 15), ahead) == .ask(.undone) && answer(at(lastDay, 11), after) == .execute)
        world.own.changes = []
        world.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: 2, updated: at(lastDay, 12))]
        func mood(_ base: Date) -> Inbox.Decision { decide(incoming("set_journal_entry", ["tag_id": "mood", "date": .string(lastDay.description), "value": 4], base: base), all, world) }
        #expect(mood(at(lastDay, 13)) == .execute && mood(at(lastDay, 11)) == .ask(.unknown))
    }

    /// Eigene Einträge ändern den Zeitpunkt der Messwerte nicht. Trotzdem ist jede Übertragung zu erkennen, und die auf dem Server geht nie verloren.
    @Test func jedeUebertragungIstZuErkennen() {
        var seen = SentCopies()
        let values = "2026-06-17T16:00:00+02:00", first = seen.add(.journal, values: values, taken: at(lastDay, 16)), second = seen.add(.journal, values: values, taken: at(lastDay, 17))
        #expect(first == values && second == "2026-06-17T16:00:00.000001+02:00" && Date(serverText: second) != nil)
        #expect(seen.copy(.journal, asOf: first)?.taken == at(lastDay, 16) && seen.copy(.journal, asOf: second)?.taken == at(lastDay, 17) && seen.copy(.training, asOf: first) == nil)
        seen.confirm(.journal, asOf: second)
        for _ in 0..<50 { _ = seen.add(.journal, values: values, taken: at(lastDay, 18)) }
        #expect(seen.current(.journal)?.asOf == second && seen.copy(.journal, asOf: first) == nil && seen.copies["journal"]?.count == SentCopies.limit)
        #expect(Set(seen.copies["journal"]?.map(\.asOf) ?? []).count == SentCopies.limit)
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
@MainActor private func deleteAccount(_ phone: Phone) async { phone.server.before = [:]; try? await phone.engine.stopEverything(deletesAccount: true) }
@MainActor private func close(_ phone: Phone, _ id: String, isGone: Bool) {
    phone.server.before = [:]
    if isGone { phone.server.changes = [] } else { phone.server.states[id] = "expired" }
}
/// Der Nutzer tippt, während etwas unterwegs ist.
@MainActor private final class Decision {
    var task: Task<Void, Never>?
    /// Der Assistent trägt etwas ein und hängt an Apple Health, bis `gate` offen ist.
    func write(_ phone: Phone, _ gate: Gate) {
        phone.server.before = [:]
        phone.app.duringEnter = { await gate.pass() }
        task = Task { _ = await phone.app.actions.run("log_drink", water, from: .assistant) }
    }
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
        #expect(phone.app.drinks.isEmpty && state(phone, drink) == "discarded" && state(phone, meal) == "rejected")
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

    /// Was ohne Nachfrage lief, hat niemand übernommen. Das steht nur im Verlauf: Die KI und der Server erfahren es nicht, und Einträge ohne das Merkmal bleiben lesbar.
    @Test func ohneNachfrageStehtImVerlauf() async throws {
        for isSilent in [true, false] {
            let phone = try await phone(silent: isSilent), change = give(phone, raw("change_plan", planChange(phone.app.world))), drink = give(phone, raw("log_drink", water))
            await phone.inbox.run()
            if !isSilent { _ = await phone.app.actions.accept(change); await phone.inbox.run() }
            let done = try #require(phone.app.changes.first { $0.id == change }), entry = try #require(phone.app.changes.first { $0.id == drink })
            #expect(done.state == .applied && done.ranUnasked == (isSilent ? true : nil) && state(phone, change) == "applied", "\(isSilent)")
            #expect(entry.state == .applied && entry.ranUnasked == nil, "Ein Getränk fragt nie")
            #expect(done.reply == nil, "Was eine verbundene KI ändert, bekommt keine gespeicherte Antwort")
            let saved = try JSONEncoder().encode(done)
            #expect(String(decoding: saved, as: UTF8.self).contains("ranUnasked") == isSilent, "Sonst sucht die Probe darunter das falsche Wort")
            // Was wirklich hinausging: die Meldungen und die Kopie danach. Ohne `lastRefresh` wären es feste Testdaten statt der geänderten.
            phone.lastRefresh = phone.clock.now
            await phone.share(ShareArea.changeable)
            let changed = try #require(phone.app.world.own.plans.flatMap(\.trainingUnits).first { $0.targetMinutes == 45 })
            #expect(phone.server.count(.reportChange) >= 2 && Set(phone.server.areas.keys) == ["training", "nutrition", "journal"])
            #expect(phone.server.areas["training"]?.string.contains(changed.revision(week: 3)) == true, "Die Kopie enthält die Änderung nicht")
            #expect(!phone.server.calls.contains { $0.path.contains("nasked") || $0.content?.string.contains("nasked") == true }, "Der Server erfährt es")
            #expect(try JSONDecoder().decode(ChangeRecord.self, from: saved) == done)
            var fields = try #require(try JSONDecoder().decode(JSONValue.self, from: saved).fields)
            fields["ranUnasked"] = nil
            #expect(try JSONDecoder().decode(ChangeRecord.self, from: JSONEncoder().encode(JSONValue.object(fields))).ranUnasked == nil)
        }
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

    /// Der Nutzer erledigt genau die Einheit, die die KI ändern möchte. „Übernehmen“ lässt sie, wie sie ist.
    @Test func erledigteEinheitBleibt() async throws {
        let phone = try await phone(), id = give(phone, raw("change_plan", planChange(phone.app.world)))
        await phone.inbox.run()
        phone.app.world.own.plans[0].markDone([phone.app.world.own.plans[0].weeks[2][0].id])
        let before = phone.app.world.own.plans
        guard case .failed = await phone.app.actions.accept(id) else { Issue.record("Erledigtes geändert"); return }
        await phone.inbox.run()
        #expect(phone.app.world.own.plans == before && before[0].weeks[2][0].targetMinutes == 30 && phone.app.state(id) == .waiting && state(phone, id) == "needs_confirmation")
        await phone.app.actions.decline(id); await phone.inbox.run()
        #expect(state(phone, id) == "rejected")
    }

    /// Eine andere erledigte Einheit hindert nicht und bleibt erledigt.
    @Test func andereErledigteEinheitBleibt() async throws {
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
        #expect(gone.contains("gilt nicht mehr") && phone.app.state(id) == .withdrawn && phone.app.editable.meals.isEmpty && state(phone, undo) == "applied")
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
        #expect(answers == ["rejected not_found"])
    }

    // MARK: Wer zuletzt entschieden hat

    /// Beide KIs haben alles gelesen, was sie ändern dürfen. Apple Health wurde seit 16 Uhr nicht neu geladen, eigene Einträge gehen trotzdem hinaus.
    private func reading() async throws -> Phone {
        let phone = try await phone(silent: true)
        phone.engine.setSkipsAsking(try #require(phone.engine.connection(other)), true)
        phone.lastRefresh = at(lastDay, 16)
        phone.app.world.own.routines = [World.shared.own.routines[0]]
        await phone.share(ShareArea.changeable)
        #expect(phone.server.areas.count == 3 && phone.engine.connection(claude)?.skipsAsking == true)
        return phone
    }
    /// Zeitpunkt, den die KI beim Lesen bekommt und den der Server bei ihrer nächsten Änderung nennt.
    private func read(_ phone: Phone, _ area: ShareArea) throws -> String { try #require(phone.server.areas[area.rawValue]?["as_of"]?.text) }
    private func give(_ phone: Phone, _ action: String, _ arguments: JSONValue, read base: String?, from connection: UUID = claude) -> UUID {
        phone.app.world.now += 60
        var change = raw(action, arguments, from: connection)
        change["base"] = base.map { .string($0) } ?? .null
        return give(phone, change)
    }
    private func mood(_ value: Double?) -> JSONValue { ["tag_id": "mood", "date": .string(lastDay.description), "value": value.map { .number($0) } ?? .null] }
    private func setMood(_ phone: Phone, _ value: Double) {
        phone.app.world.now += 60
        phone.app.world.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: value, updated: phone.app.world.now)]
    }

    private func newPlan(_ name: String) -> JSONValue { ["name": .string(name), "start": .string(lastDay.monday.description), "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]] }
    private func newRoutine(_ name: String) -> JSONValue { ["name": .string(name), "blocks": [["exercise_id": "barbell-back-squat", "sets": 3, "reps": 5, "weight_kg": 60, "rest_seconds": 120]]] }
    private func run(_ minutes: Double) -> JSONValue { ["kind": "running", "date": .string(lastDay.adding(-1, calendar: berlin).description), "time": "06:00", "minutes": .number(minutes)] }

    /// Eine Änderung, die die KI macht, und eine andere von derselben Art.
    private struct Attempt { let name: String, area: ShareArea, action: String, same: JSONValue, different: JSONValue, prepares: @MainActor (Phone) -> Void }
    private func attempts() -> [Attempt] {
        let world = planWorld(), plan = world.own.plans[0].id.uuidString, routine = World.shared.own.routines[0].id.uuidString
        func save(_ name: String) -> JSONValue { ["id": .string(routine), "name": .string(name), "blocks": [["exercise_id": "barbell-back-squat", "sets": 3, "reps": 5, "weight_kg": 60, "rest_seconds": 120]]] }
        // Kennungen des Plans vergibt `planWorld` jedes Mal neu, deshalb bekommt jedes iPhone genau diese Welt.
        let own: @MainActor (Phone) -> Void = { $0.app.world.own.plans = world.own.plans }
        return [
            Attempt(name: "Status", area: .training, action: "set_plan_status", same: ["plan_id": .string(plan), "status": "paused"], different: ["plan_id": .string(plan), "status": "finished"], prepares: own),
            Attempt(name: "Einheit", area: .training, action: "change_plan", same: planChange(world), different: planChange(world, minutes: 60), prepares: own),
            Attempt(name: "Routine", area: .training, action: "save_routine", same: save("Beine neu"), different: save("Beine anders"), prepares: { _ in }),
            Attempt(name: "Neuer Plan", area: .training, action: "create_plan", same: newPlan("Neu"), different: newPlan("Ganz anders"), prepares: { _ in }),
            Attempt(name: "Neue Routine", area: .training, action: "save_routine", same: newRoutine("Rücken"), different: newRoutine("Schultern"), prepares: { _ in }),
            Attempt(name: "Training", area: .training, action: "log_workout", same: run(30), different: run(40), prepares: { _ in }),
            Attempt(name: "Getränk", area: .nutrition, action: "log_drink", same: ["kind": "water", "amount": 300, "time": "12:00"], different: ["kind": "water", "amount": 200, "time": "12:00"], prepares: { _ in }),
            Attempt(name: "Journal leer", area: .journal, action: "set_journal_entry", same: mood(4), different: mood(5), prepares: { _ in }),
            Attempt(name: "Journal", area: .journal, action: "set_journal_entry", same: mood(4), different: mood(5), prepares: { self.setMood($0, 2) }),
        ]
    }

    /// Der Nutzer nimmt eine Änderung der KI zurück. Mit ihrem alten Lesestand setzt sie sich nicht ohne Frage wieder durch, nach neuem Lesen schon.
    @Test func rueckgaengigDesNutzersGewinnt() async throws {
        for attempt in attempts() {
            let phone = try await reading()
            attempt.prepares(phone); await phone.engine.run()
            let old = try read(phone, attempt.area), first = give(phone, attempt.action, attempt.same, read: old)
            await phone.inbox.run()
            #expect(phone.app.state(first) == .applied, "\(attempt.name)")
            phone.app.world.now += 60
            guard case .done = await phone.app.actions.undo(first) else { Issue.record("\(attempt.name): Rückgängig scheitert"); continue }
            let mine = phone.app.editable, drinks = phone.app.drinks.count
            let again = give(phone, attempt.action, attempt.same, read: old), another = give(phone, attempt.action, attempt.different, read: old), blind = give(phone, attempt.action, attempt.same, read: nil)
            await phone.inbox.run()
            #expect(phone.app.editable == mine && phone.app.drinks.count == drinks, "\(attempt.name): überschrieben")
            #expect(phone.app.changes.filter { $0.state == .waiting }.allSatisfy { $0.note?.hasPrefix("Du hast hier etwas zurückgenommen.") == true }, "\(attempt.name)")
            #expect(phone.app.state(another) == .waiting && phone.app.state(blind) == .waiting && phone.app.state(again) == .withdrawn, "\(attempt.name)")
            #expect(phone.server.reports.filter { $0.state == "needs_confirmation" }.map(\.reason) == ["conflict", "conflict", "conflict"] && state(phone, first) == "undone", "\(attempt.name)")
            // Die KI liest neu. Der Inhalt ist derselbe wie beim ersten Mal, der Zeitpunkt nicht.
            await phone.engine.run()
            let new = try read(phone, attempt.area)
            let later = give(phone, attempt.action, attempt.same, read: new)
            await phone.inbox.run()
            #expect(new != old && phone.app.state(later) == .applied, "\(attempt.name): fragt trotz neuem Lesen")
        }
    }

    /// Was die KI nach dem „Rückgängig“ sonst noch ändert, macht ihren alten Lesestand nicht neuer.
    @Test func spaetereAenderungHebtRueckgaengigNichtAuf() async throws {
        let phone = try await reading(), old = try read(phone, .training), plan = phone.app.world.own.plans[0], unit = plan.weeks[3][0], one = planChange(phone.app.world)
        let first = give(phone, "change_plan", one, read: old)
        await phone.inbox.run()
        phone.app.world.now += 60
        guard case .done = await phone.app.actions.undo(first) else { Issue.record("Rückgängig scheitert"); return }
        let two = give(phone, "change_plan", ["plan_id": .string(plan.id.uuidString), "edits": [["type": "update", "unit_id": .string(unit.id.uuidString), "revision": .string(unit.revision(week: 4)), "minutes": 50]]], read: old)
        await phone.inbox.run()
        guard case .done = await phone.app.actions.accept(two) else { Issue.record("Übernehmen scheitert"); return }
        let again = give(phone, "change_plan", one, read: old)
        await phone.inbox.run()
        #expect(phone.app.state(again) == .waiting && phone.app.editable.plans[0].weeks[2][0].revision(week: 3) == plan.weeks[2][0].revision(week: 3))

        let other = try await reading(), base = try read(other, .journal), three = give(other, "set_journal_entry", mood(3), read: base)
        await other.inbox.run()
        let four = give(other, "set_journal_entry", mood(4), read: base)
        await other.inbox.run()
        other.app.world.now += 60
        guard case .done = await other.app.actions.undo(four) else { Issue.record("Rückgängig scheitert"); return }
        let undo = give(other, "undo_change", ["change_id": .string(three.uuidString.lowercased())], read: base)
        await other.inbox.run()
        #expect(state(other, undo) == "applied" && other.app.editable.journal.isEmpty, "Was die KI selbst zurücknimmt, fragt nicht")
        let back = give(other, "set_journal_entry", mood(4), read: base)
        await other.inbox.run()
        #expect(other.app.state(back) == .waiting && other.app.editable.journal.isEmpty)
    }

    /// Es gilt für jede verbundene KI, aber nur in dem Bereich, um den es ging.
    @Test func rueckgaengigGiltFuerJedeKIImBereich() async throws {
        for attempt in attempts() where ["Neuer Plan", "Training", "Getränk"].contains(attempt.name) {
            let phone = try await reading(), old = try read(phone, attempt.area), journal = try read(phone, .journal), first = give(phone, attempt.action, attempt.same, read: old)
            await phone.inbox.run()
            phone.app.world.now += 60
            guard case .done = await phone.app.actions.undo(first) else { Issue.record("\(attempt.name): Rückgängig scheitert"); continue }
            let entry = give(phone, "set_journal_entry", mood(4), read: journal), theirs = give(phone, attempt.action, attempt.same, read: old, from: other)
            await phone.inbox.run()
            #expect(phone.app.state(entry) == .applied && phone.app.state(theirs) == .waiting, "\(attempt.name)")
            await phone.engine.run()
            let again = give(phone, attempt.action, attempt.same, read: try read(phone, attempt.area), from: other)
            await phone.inbox.run()
            #expect(phone.app.state(again) == .applied, "\(attempt.name) nach neuem Lesen")
        }
    }

    /// Der Nutzer nimmt etwas vom Assistenten oder von einer anderen KI zurück. Der alte Eintrag trägt wieder sein altes Datum, daran ist es nicht zu sehen.
    @Test func rueckgaengigSchuetztVorJederKI() async throws {
        for isAssistant in [true, false] {
            for earlier in [2.0, nil] {
                let phone = try await reading(), name = "\(isAssistant ? "Assistent" : "andere KI"), vorher \(earlier.map { "\($0)" } ?? "leer")"
                if let earlier { setMood(phone, earlier); await phone.engine.run() }
                var set = UUID()
                if isAssistant { _ = await phone.app.actions.run("set_journal_entry", mood(4), from: .assistant, callID: set) } else {
                    set = give(phone, "set_journal_entry", mood(4), read: try read(phone, .journal), from: other); await phone.inbox.run()
                }
                #expect(phone.app.state(set) == .applied, "\(name)")
                phone.app.world.now += 60
                await phone.engine.run()
                let old = try read(phone, .journal)
                phone.app.world.now += 60
                guard case .done = await phone.app.actions.undo(set) else { Issue.record("\(name): Rückgängig scheitert"); continue }
                let change = give(phone, "set_journal_entry", mood(5), read: old)
                await phone.inbox.run()
                #expect(phone.app.state(change) == .waiting && phone.app.editable.journal.first?.value == earlier, "\(name)")
            }
        }
    }

    /// Neu eingerichtet, und die Liste der Verbindungen fehlt noch, oder sie lässt sich nach einem Neustart nicht mehr lesen: Der Abgleich lädt sie
    /// selbst nach. Sonst holte die App keinen Vorschlag ab, bis jemand die Seite öffnet.
    @Test func fehlendeListeWirdNachgeladen() async throws {
        let phone = Phone(SyncState(signIn: "konto"))
        phone.server.connections = [CopyServer.writer()]
        phone.offline(.connections, 20)
        let first = give(phone, raw("log_drink", water))
        await phone.share(ShareArea.changeable)
        #expect(phone.server.areas.count == 3 && phone.engine.state.connections == nil && phone.app.changes.isEmpty)
        phone.server.refusals = [:]
        await phone.engine.run()
        #expect(phone.app.state(first) == .applied && state(phone, first) == "applied")

        let file = try #require(phone.saved)
        var saved = try #require(JSONValue(data: file).fields)
        saved["connections"] = "unlesbar"
        phone.saved = JSONValue.object(saved).encoded()
        try phone.restart()
        #expect(phone.engine.state.hasConsent && phone.engine.state.connections == nil)
        let second = give(phone, raw("log_drink", water))
        await phone.engine.run()
        #expect(phone.app.state(second) == .applied)
        // Ist sie da, lädt sie nicht jeder Durchgang neu.
        let before = phone.server.count(.connections)
        await phone.engine.run()
        #expect(phone.server.count(.connections) == before)
    }

    /// Nimmt der Nutzer etwas an einem Journal-Eintrag zurück, den keine KI sieht, verrät ihr das auch kein Konflikt. Gibt er ihn wieder frei, zählt es.
    @Test func ruecknahmeAnVerborgenemVerraetNichts() async throws {
        let phone = try await reading(), tag = "custom-" + UUID().uuidString, id = UUID()
        func share(_ isOn: Bool) { phone.app.world.own.tags.removeAll { $0.id == tag }; phone.app.world.own.tags.append(JournalTag(id: tag, name: "Lesen", symbol: "book", isCustom: true, isShared: isOn)) }
        share(true)
        _ = await phone.app.actions.run("set_journal_entry", ["tag_id": .string(tag), "date": .string(lastDay.description), "value": 1], from: .assistant, callID: id)
        #expect(phone.app.state(id) == .applied)
        share(false)
        await phone.engine.run()
        let old = try read(phone, .journal), uploads = phone.server.count(.putArea)
        phone.app.world.now += 60
        guard case .done = await phone.app.actions.undo(id) else { Issue.record("Rückgängig scheitert"); return }
        let hidden = give(phone, "set_journal_entry", mood(4), read: old)
        await phone.inbox.run()
        #expect(phone.app.state(hidden) == .applied && phone.server.reports.last?.reason == nil)
        _ = await phone.app.actions.undo(hidden); phone.app.world.own.changes.removeAll { $0.target == hidden || $0.id == hidden }
        await phone.engine.run()
        #expect(phone.server.count(.putArea) == uploads, "Auch eine neue Übertragung verriete es")

        share(true)
        let shown = give(phone, "set_journal_entry", mood(5), read: old)
        await phone.inbox.run()
        #expect(phone.app.state(shown) == .waiting && phone.server.reports.last?.reason == "conflict")
    }

    /// Was der Assistent in einem vertraulichen Gespräch vorschlägt, einträgt und der Nutzer zurücknimmt, steht in keiner Meldung, keiner Übertragung,
    /// keinem gemerkten Lesestand und auf keiner Karte der eigenen KI. Umgekehrt ändert der Eingang nichts am Gespräch.
    @Test func vertraulichesBleibtAusDemEingang() async throws {
        let word = "Zwirbelkur", phone = try await reading(), training = try read(phone, .training), nutrition = try read(phone, .nutrition)
        phone.app.isConfidential = true
        guard case .waiting(let plan) = await phone.app.actions.run("create_plan", newPlan(word), from: .assistant),
              case .done(let routine) = await phone.app.actions.run("save_routine", newRoutine(word), from: .assistant) else { Issue.record("Der Assistent kam nicht durch"); return }
        var talk = Conversation(at: phone.app.world.now, lifetime: .day, usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "a")
        talk.items = [Conversation.Item(isQuestion: true, text: word), Conversation.Item(isQuestion: false, text: plan.summary)]
        talk.chat = ChatRecord(wire: [["role": "user", "content": [["type": "text", "text": .string(word)]]]], hints: [word], asked: 1)
        phone.app.world.own.talks.put(talk)
        let talks = phone.app.world.own.talks
        phone.app.world.now += 60
        guard case .done = await phone.app.actions.undo(routine.id) else { Issue.record("Rückgängig scheitert"); return }

        let asked = give(phone, "save_routine", newRoutine("Rücken"), read: training), entered = give(phone, "log_drink", water, read: nutrition)
        // Nach dem Vorschlag des Assistenten zu fragen, verrät nicht einmal, dass es ihn gibt.
        let probes = [plan.id, routine.id, UUID()].map { give(phone, "undo_change", ["change_id": .string($0.uuidString.lowercased())], read: training) }
        await phone.inbox.run(); await phone.engine.run()
        #expect(phone.app.state(asked) == .waiting && phone.app.state(entered) == .applied && phone.app.state(plan.id) == .waiting && phone.app.state(routine.id) == .undone)
        #expect(phone.app.changes.first { $0.id == asked }?.note?.hasPrefix("Du hast hier etwas zurückgenommen.") == true)
        let answers = probes.map { id in phone.server.reports.filter { $0.id == id.uuidString.lowercased() }.map { "\($0.state) \($0.reason ?? "")" } }
        #expect(answers[0].count == 1 && Set(answers).count == 1, "\(answers)")

        #expect(phone.app.world.own.talks == talks)
        #expect(!phone.server.calls.contains { $0.path.contains(word) || $0.content?.string.contains(word) == true })
        #expect(!String(decoding: phone.saved ?? Data(), as: UTF8.self).contains(word) && phone.saved != nil)
        let cards = try phone.app.changes.filter { $0.outside != nil }.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        #expect(cards.count == 2 && !cards.contains { $0.contains(word) })
        let named = Set(phone.server.calls.filter { $0.kind == .reportChange }.flatMap { $0.content?.fields?.keys.map { $0 } ?? [] })
        #expect(named.contains("state") && named.isSubset(of: ["state", "reason"]))
    }

    /// Die Karte sagt nur, was sicher ist. Zeigt eine Zeile den Konflikt schon selbst, steht es dort.
    @Test func karteSagtNurSicheres() async throws {
        func note(_ phone: Phone, _ id: UUID) -> String? { phone.app.changes.first { $0.id == id && $0.state == .waiting }.map { $0.note ?? "" } }
        // Umbenennen und Streichen tragen keine Fassung, dort zeigt keine Zeile etwas.
        for edit in [["type": "rename", "name": "Anders"], ["type": "remove_week", "week": 4]] as [JSONValue] {
            let phone = try await reading(), old = try read(phone, .training), id = phone.app.world.own.plans[0].id.uuidString
            phone.app.world.own.plans[0].goal = "Mein Ziel"
            let change = give(phone, "change_plan", ["plan_id": .string(id), "edits": [edit]], read: old)
            await phone.inbox.run()
            #expect(note(phone, change) == "Seit Claude deine Werte gelesen hat, hat sich hier etwas geändert. Prüfe, ob der Vorschlag noch passt.", "\(edit)")
        }
        // Die KI hat ihre eigene Änderung gelesen, danach nimmt der Nutzer sie zurück: Die Einheit selbst zeigt es.
        let phone = try await reading(), first = give(phone, "change_plan", planChange(phone.app.world), read: try read(phone, .training))
        await phone.inbox.run(); await phone.engine.run()
        let more = planChange(phone.app.world, minutes: 60), old = try read(phone, .training)
        phone.app.world.now += 60
        guard case .done = await phone.app.actions.undo(first) else { Issue.record("Rückgängig scheitert"); return }
        let change = give(phone, "change_plan", more, read: old)
        await phone.inbox.run()
        #expect(note(phone, change) == "" && phone.app.changes.first { $0.id == change }?.outside?.reason == "conflict")
        // Ein Stand, den es hier nie gab.
        let journal = try await reading()
        setMood(journal, 2)
        let unknown = give(journal, "set_journal_entry", mood(5), read: "2026-06-17T09:00:00+02:00")
        await journal.inbox.run()
        #expect(note(journal, unknown) == "Claude kennt vielleicht nicht deinen neuesten Stand. Prüfe, ob der Vorschlag noch passt.")
    }

    /// Auch „Trotzdem zurücksetzen“ ist eine Entscheidung des Nutzers. Nimmt die KI selbst zurück, bleibt es ihr eigener Stand.
    @Test func werZuruecknimmtEntscheidet() async throws {
        let phone = try await reading(), old = try read(phone, .journal), first = give(phone, "set_journal_entry", mood(4), read: old)
        await phone.inbox.run()
        setMood(phone, 3)
        #expect(await phone.app.actions.undo(first) == .changedSince)
        guard case .done = await phone.app.actions.undo(first, force: true) else { Issue.record("Zurücksetzen scheitert"); return }
        let again = give(phone, "set_journal_entry", mood(4), read: old)
        await phone.inbox.run()
        #expect(phone.app.state(again) == .waiting && phone.app.editable.journal.isEmpty)

        let other = try await reading(), read = try read(other, .journal), entry = give(other, "set_journal_entry", mood(4), read: read)
        await other.inbox.run()
        let undo = give(other, "undo_change", ["change_id": .string(entry.uuidString.lowercased())], read: nil)
        await other.inbox.run()
        #expect(other.app.editable.journal.isEmpty && state(other, undo) == "applied" && state(other, entry) == "undone")
        let next = give(other, "set_journal_entry", mood(5), read: read)
        await other.inbox.run()
        #expect(other.app.state(next) == .applied && other.app.editable.journal.first?.value == 5)
    }

    /// Eigene Einträge gehen ohne neues Laden aus Apple Health hinaus. Liest die KI genau sie, hat sich danach nichts geändert.
    @Test func eigeneAenderungGelesenIstKeinKonflikt() async throws {
        let phone = try await reading(), before = (journal: try read(phone, .journal), training: try read(phone, .training))
        setMood(phone, 2); phone.app.world.own.plans[0].goal = "Mein Ziel"
        await phone.engine.run()
        let after = (journal: try read(phone, .journal), training: try read(phone, .training))
        // Die Werte sehen dadurch nicht frischer aus.
        for text in [after.journal, after.training] { #expect(abs(try #require(Date(serverText: text)).timeIntervalSince(at(lastDay, 16))) < 1, "\(text)") }
        let late = give(phone, "set_journal_entry", mood(5), read: before.journal), stop = give(phone, "set_plan_status", pausing(phone.app.world), read: before.training)
        await phone.inbox.run()
        #expect(phone.app.state(late) == .waiting && phone.app.state(stop) == .waiting && phone.server.reports.map(\.reason) == ["conflict", "conflict"], "Den Stand davor kennt sie nicht")
        let entry = give(phone, "set_journal_entry", mood(4), read: after.journal), pause = give(phone, "set_plan_status", ["plan_id": .string(phone.app.world.own.plans[0].id.uuidString), "status": "finished"], read: after.training)
        await phone.inbox.run()
        #expect(phone.app.state(entry) == .applied && phone.app.state(pause) == .applied)
        // Ein Zeitpunkt, den dieses iPhone nie genannt hat: Es fragt, behauptet aber nichts.
        setMood(phone, 1)
        let unknown = give(phone, "set_journal_entry", mood(3), read: "2026-06-17T09:00:00+02:00")
        await phone.inbox.run()
        #expect(phone.app.state(unknown) == .waiting && phone.app.changes.first { $0.id == unknown }?.outside?.reason == nil)
    }

    // MARK: Demo-Modus mitten im Durchgang

    /// Schaltet der Nutzer um, während ein Durchgang läuft, landet nichts in den Beispieldaten, und der Server erfährt nichts Falsches.
    @Test func demoMittenImDurchgang() async throws {
        for isSaving in [false, true] {
            let phone = try await phone(), gate = Gate(isOpen: false), id = give(phone, raw("log_drink", water))
            var mine: UserCollections?
            func toDemo() { mine = phone.app.world.own; phone.isDemo = true; phone.app.world.own = planWorld().own }
            if isSaving { phone.app.duringSave = { _ in toDemo() }; await phone.inbox.run() } else {
                // `receive` wartet, weil der Assistent gerade nach Apple Health schreibt.
                let writing = Decision()
                phone.server.before[.connections] = { await writing.write(phone, gate) }
                let round = Task { await phone.inbox.run() }
                while await gate.count == 0 { try await Task.sleep(for: .milliseconds(2)) }
                try await Task.sleep(for: .milliseconds(100))
                toDemo(); await gate.open()
                await writing.task?.value; await round.value
            }
            #expect(phone.app.drinks[id] == nil && !phone.app.changes.contains { $0.id == id } && phone.server.reports.isEmpty, "\(isSaving)")
            // Zurück bei den eigenen Daten geschieht es, genau einmal.
            phone.app.world.own = try #require(mine); phone.isDemo = false
            await phone.app.actions.recover(); await phone.inbox.run(); await phone.inbox.run()
            #expect(phone.app.state(id) == .applied && phone.app.drinks[id]?.amount == 300 && state(phone, id) == "applied" && phone.server.reports.count == 1, "\(isSaving)")
        }
    }

    // MARK: Rechte ohne klare Antwort

    /// Der Server hat das Recht vielleicht schon eingetragen. Die App sagt nie „Nicht geändert“, bevor sie es weiß.
    @Test func verloreneAntwortBeimEinschalten() async throws {
        func reader() async throws -> (Phone, AIConnection) {
            let phone = Phone()
            var link = CopyServer.writer(); link["write_areas"] = []
            phone.server.connections = [link]; await phone.engine.loadConnections()
            return (phone, try #require(phone.engine.connection(claude)))
        }
        var (phone, link) = try await reader()
        phone.server.lostReplies[.changeConnection] = 1
        // Die neue Liste ist die klare Antwort: Es ist an.
        #expect(await phone.engine.set(link, to: link.areas, writing: [.training]) == nil)
        #expect(phone.engine.connection(claude)?.mayChange == [.training])
        // Auch danach kein Netz.
        (phone, link) = try await reader()
        phone.server.lostReplies[.changeConnection] = 1; phone.offline(.connections)
        var text = await phone.engine.set(link, to: link.areas, writing: [.training])
        #expect(text?.hasPrefix("Noch nicht bestätigt.") == true && phone.engine.connection(claude)?.mayChange == [] && !phone.engine.hasWriters)
        // Dasselbe beim Leserecht.
        text = await phone.engine.set(link, to: [.training], writing: [])
        #expect(text == nil && phone.engine.connection(claude)?.areas == [.training])
        phone.offline(.changeConnection, 1); phone.offline(.connections, 1)
        text = await phone.engine.set(link, to: [.training, .journal], writing: [])
        #expect(text?.hasPrefix("Noch nicht bestätigt.") == true)
        // Eine klare Ablehnung ist eine.
        phone.server.refusals = [.changeConnection: [(400, "invalid_request")]]
        text = await phone.engine.set(link, to: link.areas, writing: [.training])
        #expect(text?.hasPrefix("Nicht geändert.") == true)
    }

    /// Mit dem Recht für Training endet „ohne Nachfrage“, egal wer es entzieht. Neu erlaubt fragt die App wieder.
    @Test func ohneNachfrageEndetMitDemRecht() async throws {
        for way in ["hier", "ohne Netz", "Bereich beendet", "auf dem Server"] {
            let phone = try await phone(silent: true), link = try #require(phone.engine.connection(claude))
            switch way {
            case "hier": try await phone.engine.change(link, to: ShareArea.changeable, writing: [.nutrition])
            case "ohne Netz": phone.offline(.changeConnection, 1); try? await phone.engine.change(link, to: ShareArea.changeable, writing: [.nutrition])
            case "Bereich beendet":
                await phone.share([.training, .journal]); phone.engine.stopSharing(.training); await phone.engine.run()
                await phone.share([.training, .journal])
            default: phone.server.connections[0]["write_areas"] = ["nutrition"]; await phone.engine.loadConnections()
            }
            #expect(phone.engine.connection(claude)?.skipsAsking == false, "\(way)")
            try await phone.engine.change(try #require(phone.engine.connection(claude)), to: ShareArea.changeable, writing: ShareArea.changeable)
            #expect(phone.engine.connection(claude)?.mayChange.contains(.training) == true && phone.engine.connection(claude)?.skipsAsking == false, "\(way)")
        }
    }

    // MARK: Störungen

    /// Der Server stört beim Holen oder beim Melden. Nichts geschieht doppelt, und beim nächsten Mal geht es weiter.
    @Test func stoerungBeimHolenUndMelden() async throws {
        let refusals = [(401, "unauthorized"), (429, "busy"), (500, "internal"), (503, "mcp_off"), (503, "sync_off"), (0, "")]
        for kind in [ServerCall.Kind.changes, .reportChange] {
            for refusal in refusals {
                let phone = try await phone(), id = give(phone, raw("log_drink", water)), name = "\(kind) \(refusal)"
                phone.server.refusals[kind] = [refusal, refusal, refusal]
                await phone.inbox.run()
                #expect(phone.inbox.problem != nil && state(phone, id) == nil && phone.app.drinks.count == (kind == .changes ? 0 : 1), "\(name)")
                phone.server.refusals = [:]
                await phone.inbox.run(); await phone.inbox.run()
                #expect(phone.app.drinks.count == 1 && state(phone, id) == "applied" && phone.app.changes.count == 1 && phone.server.reports.count == 1 && phone.inbox.problem == nil, "\(name)")
            }
        }
        // Eine Antwort, die keine Liste enthält, ist keine leere Liste.
        let phone = try await phone(), id = give(phone, raw("log_drink", water))
        phone.server.refusals[.changes] = [(200, "kaputt")]
        await phone.inbox.run()
        #expect(phone.inbox.problem?.code == .unavailable && phone.app.drinks.isEmpty)
        await phone.inbox.run()
        #expect(state(phone, id) == "applied")
    }

    /// Während geholt wird, löscht der Nutzer sein Konto.
    @Test func kontoGeloeschtBeimHolen() async throws {
        let phone = try await phone()
        _ = give(phone, raw("log_drink", water))
        phone.server.before[.changes] = { await deleteAccount(phone) }
        await phone.inbox.run(); await phone.engine.run(); await phone.inbox.run()
        #expect(phone.app.drinks.isEmpty && phone.app.changes.isEmpty && phone.server.reports.isEmpty)
    }

    /// Der Server führt den Vorschlag nicht mehr als offen, wenn die Meldung „wartet“ ankommt.
    @Test func wartendesGiltAufDemServerNichtMehr() async throws {
        for isGone in [false, true] {
            let phone = try await phone(), id = give(phone, raw("log_meal", dish)), key = id.uuidString.lowercased()
            phone.server.before[.reportChange] = { await close(phone, key, isGone: isGone) }
            await phone.inbox.run()
            #expect(phone.app.state(id) == .withdrawn && phone.app.editable.meals.isEmpty)
            guard case .failed(let text, _) = await phone.app.actions.accept(id) else { Issue.record("trotzdem übernommen"); return }
            #expect(!text.contains("KI"), "Wer es beendet hat, weiß die App nicht: \(text)")
        }
    }

    /// Dort abgelaufen, hier noch offen: Der Nutzer darf es übernehmen, und die KI erfährt es.
    @Test func dortAbgelaufenHierUebernommen() async throws {
        let phone = try await phone(), id = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        phone.server.states[id.uuidString.lowercased()] = "expired"
        guard case .done = await phone.app.actions.accept(id) else { Issue.record("Übernehmen scheitert"); return }
        await phone.inbox.run()
        #expect(phone.app.editable.meals.count == 1 && state(phone, id) == "applied")
    }

    /// Ist nur der Speicher voll, ist eine Rücknahme nicht endgültig gescheitert. Lässt Apple Health nicht löschen, schon.
    @Test func ruecknahmeOhneSpeicherplatz() async throws {
        let phone = try await phone(), drink = give(phone, raw("log_drink", water))
        await phone.inbox.run()
        let undo = give(phone, raw("undo_change", ["change_id": .string(drink.uuidString.lowercased())]))
        phone.app.failsToSave = true
        await phone.inbox.run()
        #expect(phone.app.drinks.count == 1 && state(phone, undo) == nil)
        phone.app.failsToSave = false; phone.app.failsToRemove = true
        await phone.inbox.run()
        #expect(phone.app.drinks.count == 1 && state(phone, undo) == "rejected" && phone.server.reports.last?.reason == "internal")
    }

    /// Ist die Anmeldung weg, verspricht keine Karte mehr etwas.
    @Test func kartenOhneAnmeldungVerschwinden() async throws {
        let phone = try await phone(), id = give(phone, raw("log_meal", dish))
        await phone.inbox.run()
        #expect(phone.app.state(id) == .waiting)
        phone.server.isRefreshRefused = true; phone.server.refusals[.connections] = [(401, "unauthorized")]
        await phone.engine.loadConnections(); await phone.inbox.sweep()
        #expect(phone.app.state(id) == .declined && !phone.engine.hasWriters && phone.engine.state.connections?.count == 2)
    }
}
