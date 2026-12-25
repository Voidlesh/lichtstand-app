import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Ändern, zurücknehmen und Abbruch mitten im Sichern.
@Suite struct AenderungenTests {
    private func outcome(_ id: String, _ arguments: JSONValue, _ world: World, change: UUID = UUID(), completed: Set<UUID> = []) throws -> ActionOutcome {
        try ActionEngine.plan(id, arguments, channel: .assistant, in: world.edit(change, completed: completed)).get()
    }
    private func record(_ outcome: ActionOutcome, _ id: UUID, _ world: World) -> ChangeRecord {
        ChangeRecord(id: id, date: world.now, source: .assistant, actionID: "test", summary: outcome.summary, edits: outcome.edits, state: .applied)
    }

    /// Ausgangsstand mit einem Journal-Eintrag und je ein Aufruf für jede Art von Änderung.
    private func cases() -> (World, [(String, JSONValue)]) {
        var world = planWorld()
        world.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: 2, updated: at(lastDay, 8.123))]
        let day: JSONValue = .string(lastDay.description), plan: JSONValue = .string(world.own.plans[0].id.uuidString)
        let unit = world.own.plans[0].weeks[2][0], routine: JSONValue = .string(StarterRoutines.fullBodyA.uuidString)
        return (world, [
            ("log_drink", ["kind": "caffeine", "amount": 80]),
            ("log_meal", ["items": [["name": "Brei", "grams": 250, "kcal": 120, "protein": 5, "carbs": 18, "fat": 3], ["name": "Mus", "grams": 90, "kcal": 60, "protein": 0, "carbs": 14, "fat": 0]], "slot": "snack"]),
            ("set_journal_entry", ["tag_id": "mood", "date": day, "value": 5]),
            ("set_journal_entry", ["tag_id": "mood", "date": day, "value": .null]),
            ("set_journal_entry", ["tag_id": "sauna", "date": day, "value": 1]),
            ("log_workout", ["kind": "yoga", "date": day, "time": "08:00", "minutes": 30]),
            ("save_routine", ["name": "Neu", "blocks": [["exercise_id": "plank", "sets": 2, "seconds": 30, "rest_seconds": 30]]]),
            ("save_routine", ["id": routine, "name": "Anders", "blocks": [["exercise_id": "plank", "sets": 2, "seconds": 30, "rest_seconds": 30]]]),
            ("create_plan", ["name": "Plan", "start": .string(lastDay.monday.description), "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]]),
            ("change_plan", ["plan_id": plan, "edits": [["type": "move", "unit_id": .string(unit.id.uuidString), "revision": .string(unit.revision(week: 3)), "week": 4, "weekday": 2]]]),
            ("set_plan_status", ["plan_id": plan, "status": "paused"]),
            ("set_plan_status", ["plan_id": .string(world.own.plans[1].id.uuidString), "status": "active"]),
        ])
    }

    @Test func jedeAenderungHinUndZurueckIstExakt() throws {
        let (world, all) = cases()
        for (action, arguments) in all {
            let id = UUID(), outcome = try outcome(action, arguments, world, change: id)
            expect(outcome.reply, fits: action, action)
            #expect((outcome.reply["state"] == "shown_to_user") == outcome.needsConfirmation && (outcome.reply["change_id"] == nil) == outcome.needsConfirmation, "\(action)")
            // Was noch wartet, klingt nie wie schon geschehen.
            if outcome.needsConfirmation { for word in ["gestartet", "pausiert", "geändert", "beendet", "Zurückgenommen"] { #expect(!outcome.proposal.contains(word), "\(outcome.proposal)") } }
            var data = world.own.editable
            for edit in outcome.edits { data.apply(edit) }
            #expect(data != world.own.editable, "\(action) ändert nichts")
            let once = data
            for edit in outcome.edits { data.apply(edit) }
            #expect(data == once, "\(action) zweimal ist nicht wie einmal")
            // Verlauf und Daten überstehen das Speichern unverändert.
            let saved = try JSONDecoder().decode(ChangeRecord.self, from: JSONEncoder().encode(record(outcome, id, world)))
            #expect(saved == record(outcome, id, world) && !data.isChanged(since: saved), "\(action) fragt ohne Grund")
            for edit in data.undoing(saved) { data.apply(edit) }
            #expect(data == world.own.editable, "\(action) stellt nicht den alten Stand her")
        }
    }

    @Test func nachEigenerAenderungKommtDieRueckfrage() throws {
        let (world, all) = cases()
        for (action, arguments) in all where action != "log_drink" {
            let id = UUID(), outcome = try outcome(action, arguments, world, change: id)
            var changed = world
            for edit in outcome.edits { changed.own.editable.apply(edit) }
            changed.own.changes = [record(outcome, id, world)]
            for i in changed.own.journal.indices { changed.own.journal[i].value = 3 }
            if changed.own.journal.isEmpty { changed.own.journal = [JournalEntry(day: lastDay, tagID: "mood", value: 1)] }
            for i in changed.own.meals.indices { changed.own.meals[i].grams += 10 }
            for i in changed.own.manualWorkouts.indices { changed.own.manualWorkouts[i].effort = 9 }
            for i in changed.own.routines.indices { changed.own.routines[i].name += "!" }
            for i in changed.own.plans.indices { changed.own.plans[i].goal = "Mein Ziel" }
            let undo = try ActionEngine.plan("undo_change", ["change_id": .string(id.uuidString)], channel: .assistant, in: changed.edit()).get()
            expect(undo.reply, fits: "undo_change", action)
            #expect(undo.proposal.hasPrefix("Zurücknehmen: "))
            #expect(undo.needsConfirmation, "\(action) überschreibt Eigenes ohne Frage")
            // Mit Zustimmung kommt genau der alte Stand der betroffenen Objekte zurück.
            for edit in undo.edits { changed.own.editable.apply(edit) }
            #expect(changed.own.editable.edits(since: world.own.editable).allSatisfy { edit in !outcome.edits.contains { $0.isSameObject(as: edit) } }, "\(action)")
        }
    }

    @Test func aktivierenUndZuruecknehmenStelltAllesHer() throws {
        var world = planWorld()
        world.own.routines.removeAll { $0.id == StarterRoutines.fullBodyA }
        let before = world.own.editable, id = UUID(), matched = world.own.plans[0].weeks[1][0].id
        let outcome = try outcome("set_plan_status", ["plan_id": .string(world.own.plans[1].id.uuidString), "status": "active"], world, change: id, completed: [matched])
        for edit in outcome.edits { world.own.editable.apply(edit) }
        #expect(outcome.edits.count == 3 && world.own.plans.map(\.status) == [.paused, .active] && world.own.routines.contains { $0.id == StarterRoutines.fullBodyA })
        #expect(world.own.plans[0].weeks[1][0].isDone, "Die erkannte Einheit wird beim Pausieren abgehakt")
        let row = record(outcome, id, world)
        // Danach erledigt: keine Rückfrage, und die Einheit bleibt erledigt.
        var used = world.own.editable
        let done = used.plans[1].weeks[0][0].id
        used.plans[1].markDone([done])
        #expect(!used.isChanged(since: row))
        for edit in used.undoing(row) { used.apply(edit) }
        #expect(used.plans[1].weeks[0][0].isDone && used.plans[1].status == .draft && used.plans[0] == before.plans[0])
        // Ohne weiteres Training: exakt wie vorher.
        var plain = world.own.editable
        for edit in plain.undoing(row) { plain.apply(edit) }
        #expect(plain == before)
    }

    /// Läuft inzwischen ein dritter Plan, gäbe es nach der Rücknahme zwei aktive.
    @Test func ruecknahmeErgibtNieZweiAktivePlaene() throws {
        var world = planWorld()
        let id = UUID(), outcome = try outcome("set_plan_status", ["plan_id": .string(world.own.plans[0].id.uuidString), "status": "paused"], world, change: id)
        for edit in outcome.edits { world.own.editable.apply(edit) }
        world.own.plans[1].status = .active
        let row = record(outcome, id, world)
        #expect(world.own.editable.isChanged(since: row))
        for edit in world.own.editable.undoing(row) { world.own.editable.apply(edit) }
        #expect(world.own.plans.map(\.status) == [.active, .paused])
    }

    @Test func nurEigeneUndNeueAenderungenLassenSichZuruecknehmen() throws {
        var world = planWorld()
        let drink = Edit.drink(LocalValue(kind: .water, amount: 200, date: world.now), isAdded: true)
        func row(_ source: ChangeRecord.Source, days: Double = 0, state: ChangeRecord.State = .applied) -> ChangeRecord {
            ChangeRecord(id: UUID(), date: world.now.addingTimeInterval(-days * 86_400), source: source, actionID: "log_drink", summary: "x", edits: [drink], state: state)
        }
        let link = UUID()
        let rows = [row(.assistant), row(.connection(id: link, name: "Alt")), row(.rules), row(.assistant, days: 30), row(.assistant, days: 31), row(.assistant, state: .waiting)]
        world.own.changes = rows
        func undo(_ index: Int, as source: ChangeRecord.Source) -> ActionFailure? {
            ActionEngine.plan("undo_change", ["change_id": .string(rows[index].id.uuidString)], channel: .mcp, in: world.edit(source: source)).failure
        }
        #expect(undo(0, as: .assistant) == nil && undo(3, as: .assistant) == nil && undo(4, as: .assistant) == .tooOld && undo(1, as: .connection(id: link, name: "Neu")) == nil)
        for failure in [undo(1, as: .assistant), undo(0, as: .connection(id: link, name: "Alt")), undo(2, as: .assistant), undo(1, as: .connection(id: UUID(), name: "Alt"))] {
            guard case .notFound = failure else { Issue.record("fremde Änderung: \(String(describing: failure))"); continue }
        }
        #expect(undo(5, as: .assistant) != nil)
    }

    // MARK: Abbruch

    /// Eine Festplatte, die nach `limit` Dateien stehen bleibt. Schreibt in der Reihenfolge von `LocalStore`.
    private struct Disk {
        var files: [String: Data] = [:], limit = Int.max
        mutating func save(_ own: UserCollections) throws {
            for slot in UserCollections.files {
                let data = try slot.encode(own)
                guard files[slot.file] != data else { continue }
                guard limit > 0 else { return }
                limit -= 1; files[slot.file] = data
            }
        }
        func load() throws -> UserCollections {
            var own = UserCollections()
            for slot in UserCollections.files { if let data = files[slot.file] { _ = try slot.decode(data, &own) } }
            return own
        }
    }

    @Test func abbruchNachJedemSchrittErgibtGenauEineAenderung() throws {
        var (world, all) = cases()
        world.own.routines.removeAll { $0.id == StarterRoutines.fullBodyA }
        all.removeAll { $0.1["id"] != nil }
        for (action, arguments) in all {
            let id = UUID(), outcome = try outcome(action, arguments, world, change: id)
            var row = record(outcome, id, world)
            row.state = .running
            var end = world.own.editable
            for edit in outcome.edits { end.apply(edit) }
            for limit in 0...6 {
                var disk = Disk()
                try disk.save(world.own)
                disk.limit = limit
                var own = world.own
                own.changes.put(row); try disk.save(own)
                for edit in row.edits { own.editable.apply(edit) }
                own.changes.finish(row); try disk.save(own)
                disk.limit = .max

                // Neustart: Eine Zeile „läuft“ wird zu Ende gebracht, ohne Zeile war noch nichts geschehen.
                own = try disk.load()
                for open in own.changes where open.state == .running {
                    let recovery = own.editable.recovery(of: open)
                    #expect(recovery != .ask, "\(action) nach \(limit) Dateien")
                    if recovery == .execute { for edit in open.edits { own.editable.apply(edit) } }
                    own.changes.finish(open)
                }
                let isDone = own.changes.first?.state == .applied
                #expect(own.changes.count == (limit == 0 ? 0 : 1) && isDone == (limit > 0), "\(action) nach \(limit) Dateien")
                #expect(own.editable == (isDone ? end : world.own.editable), "\(action) nach \(limit) Dateien")
            }
        }
    }

    @Test func neustartFragtBeiFremdemStand() throws {
        var world = planWorld()
        let id = UUID(), outcome = try outcome("set_plan_status", ["plan_id": .string(world.own.plans[0].id.uuidString), "status": "paused"], world, change: id)
        world.own.plans[0].goal = "Selbst geändert"
        #expect(world.own.editable.recovery(of: record(outcome, id, world)) == .ask)
    }

    @Test func wartendesWirdNieVonSelbstAusgefuehrt() throws {
        let world = planWorld()
        let outcome = try outcome("set_plan_status", ["plan_id": .string(world.own.plans[0].id.uuidString), "status": "paused"], world)
        var rows = [record(outcome, UUID(), world)]
        rows[0].state = .waiting; rows[0].arguments = ["status": "paused"]
        var own = world.own, disk = Disk()
        own.changes = rows; try disk.save(own)
        var again = try disk.load()
        again.changes.tidy(now: world.now.addingTimeInterval(6.9 * 86_400))
        #expect(again.changes == rows && again.editable == world.own.editable)
        again.changes.tidy(now: world.now.addingTimeInterval(7.1 * 86_400))
        #expect(again.changes.first?.state == .expired)
    }

    @Test func verlaufBleibtBegrenzt() {
        let now = at(lastDay, 12)
        func row(_ days: Double, _ state: ChangeRecord.State = .applied) -> ChangeRecord {
            ChangeRecord(id: UUID(), date: now.addingTimeInterval(-days * 86_400), source: .rules, actionID: "log_drink", summary: "x", state: state)
        }
        var rows = (0..<600).map { row(Double($0) / 10) } + [row(200, .running), row(181)]
        rows.tidy(now: now)
        #expect(rows.count == 501 && rows.contains { $0.state == .running } && !rows.contains { $0.state == .applied && $0.isOlder(than: 180, at: now) })
    }

    /// Demo: Änderungen und Verlauf treffen nur das Beispiel.
    @Test func demoAendertNurDasBeispiel() throws {
        let world = planWorld()
        var data = UserData(own: world.own)
        data.change(\.settings) { $0.demoMode = true }
        data.show(sample: UserCollections(demo: DemoData.make(days: 5, now: world.now, calendar: berlin)), for: lastDay)
        let outcome = try outcome("log_drink", ["kind": "water", "amount": 300], world)
        data.change(\.editable) { for edit in outcome.edits { $0.apply(edit) } }
        data.change(\.changes) { $0.put(self.record(outcome, UUID(), world)) }
        #expect(data.shown.changes.count == 1 && data.shown.localValues.count == 1 && data.own.changes.isEmpty && data.own.editable == world.own.editable)
    }

    @Test func alteJournalEintraegeSindNichtFreigegeben() throws {
        let old = #"{"id":"custom-1","name":"Lesen","symbol":"book","input":{"yesNo":{}},"daypart":"day","isPinned":false,"isActive":true,"isCustom":true}"#
        #expect(try !JSONDecoder().decode(JournalTag.self, from: Data(old.utf8)).isShared)
        let shared = JournalTag(id: "custom-2", name: "Lesen", symbol: "book", isCustom: true, isShared: true)
        #expect(try JSONDecoder().decode(JournalTag.self, from: JSONEncoder().encode(shared)) == shared)
    }
}

private extension Edit {
    func isSameObject(as other: Edit) -> Bool {
        switch (self, other) {
        case (.plan(let a, let b), .plan(let c, let d)): (a ?? b)?.id == (c ?? d)?.id
        case (.routine(let a, let b), .routine(let c, let d)): (a ?? b)?.id == (c ?? d)?.id
        default: false
        }
    }
}
