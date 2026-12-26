import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Der ganze Weg einer Aktion: aufrufen, zustimmen, zurücknehmen, abbrechen.
@MainActor @Suite struct AblaufTests {
    private let today: JSONValue = .string(lastDay.description)
    private let block: JSONValue = ["exercise_id": "plank", "sets": 2, "seconds": 30, "rest_seconds": 30]
    private var meal: JSONValue {
        ["items": [["name": "Brei", "grams": 250, "kcal": 120, "protein": 5, "carbs": 18, "fat": 3], ["name": "Mus", "grams": 90, "kcal": 60, "protein": 0, "carbs": 14, "fat": 0]], "slot": "snack"]
    }
    private var newPlan: JSONValue {
        ["name": "Neu", "start": .string(lastDay.monday.description), "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]]
    }

    /// Führt aus und stimmt zu, falls es wartet.
    private func finished(_ id: String, _ arguments: JSONValue, _ app: FakeApp) async throws -> ChangeRecord {
        var answer = await app.actions.run(id, arguments, from: .assistant)
        if case .waiting(let record) = answer { answer = await app.actions.accept(record.id) }
        guard case .done(let record) = answer else { Issue.record("\(id): \(answer)"); throw ActionFailure.unknown }
        return record
    }
    private func text(_ answer: ActionRunner.Answer) -> String? { if case .failed(let text, _) = answer { text } else { nil } }

    /// Der Tag steht beim Vorschlagen fest: Wer erst zwei Tage später zustimmt, trägt die Mahlzeit trotzdem für damals ein.
    @Test func mahlzeitBleibtAmTagDesVorschlags() async throws {
        let app = FakeApp()
        guard case .waiting(let record) = await app.actions.run("log_meal", meal, from: .assistant) else { Issue.record("wartet nicht"); return }
        #expect(record.arguments?["date"] == today && record.arguments?["time"] == "19:00")
        app.world.now += 2 * 86_400
        #expect(try app.actions.preview(record).get().edits.allSatisfy { if case .meal(nil, let meal?) = $0 { DayKey(meal.date, calendar: berlin) == lastDay } else { false } })
        guard case .done = await app.actions.accept(record.id) else { Issue.record("Zustimmen scheitert"); return }
        #expect(app.editable.meals.count == 2 && app.editable.meals.allSatisfy { DayKey($0.date, calendar: berlin) == lastDay })
    }

    /// Jede Zeile einer Planänderung sagt vorher → nachher.
    @Test func planzeilenZeigenVorherUndNachher() async throws {
        let world = planWorld(), app = FakeApp(world), plan = world.own.plans[0], week = try #require(plan.weekIndex(for: lastDay)) + 1
        let unit = try #require(plan.weeks[week].first), id: JSONValue = .string(unit.id.uuidString), revision: JSONValue = .string(unit.revision(week: week + 1)), number: JSONValue = .number(Double(week + 1))
        let to = unit.weekday == 7 ? 6 : 7
        let edits: JSONValue = [
            ["type": "move", "unit_id": id, "revision": revision, "week": number, "weekday": .number(Double(to))],
            ["type": "update", "unit_id": id, "revision": revision, "minutes": 95, "kind": "yoga"], ["type": "rename", "name": "Anders"],
            ["type": "update", "unit_id": id, "revision": "000000", "minutes": 30],
        ]
        guard case .waiting(let record) = await app.actions.run("change_plan", ["plan_id": .string(plan.id.uuidString), "edits": .array(Array((edits.items ?? []).prefix(3)))], from: .assistant) else { Issue.record("wartet nicht"); return }
        let rows = try #require(app.actions.review(record)).changes
        #expect(rows[0].text == "\(unit.title), Woche \(week + 1): \(Format.weekday(unit.weekday)) → \(Format.weekday(to))")
        #expect(rows[1].text.contains("\(unit.targetMinutes) → 95 Min.") && rows[1].text.contains(" → Yoga"), "\(rows[1].text)")
        // Auf der Karte steht das Datum dabei, in der Antwort an das Modell nicht.
        let monday = plan.start.adding(week * 7), dated = "Woche \(week + 1) (ab \(monday.day).\(monday.month).)"
        #expect(rows[0].shown == "\(unit.title), \(dated): \(Format.weekday(unit.weekday)) → \(Format.weekday(to))" && rows[1].shown.contains(dated) && rows[2].text == "Name: „Anders“" && rows[2].shown == "Name: „\(plan.name)“ → „Anders“")
        #expect(record.reply?.string.contains("(ab ") == false)
        #expect(rows.map(\.isUnit) == [true, true, false])
        let stale = PlanEditor.review(edits.items ?? [], of: plan, in: world.edit())
        #expect(stale.changes[3].text == "\(unit.title): 30 Min." && stale.changes[3].issue?.isConflict == true)
        // Eine gesperrte Zeile sagt, welche Einheit gemeint ist und was gilt. Gleiche Namen stehen in mehreren Wochen.
        let locked = PlanEditor.review(Array((edits.items ?? []).suffix(1)), of: plan, in: world.edit())
        #expect(locked.changes[0].shown == "\(unit.title), \(dated), \(Format.weekday(unit.weekday)): jetzt \(unit.targetMinutes) Min., Vorschlag 30 Min.", "\(locked.changes[0].shown)")
        #expect(!locked.changes[0].text.contains("jetzt") && rows.counted == "3 Änderungen" && Array(rows.prefix(2)).counted == "2 Einheiten" && Array(rows.prefix(1)).counted == "1 Einheit")
    }

    /// Nach dem Übernehmen steht im Verlauf, was sich geändert hat, ohne Abgewähltes. Hinaus geht davon nichts, und ältere Einträge ohne diese Zeilen bleiben lesbar.
    @Test func verlaufNenntJedeAenderung() async throws {
        let world = planWorld(), app = FakeApp(world), plan = world.own.plans[0], week = try #require(plan.weekIndex(for: lastDay)) + 1
        let unit = try #require(plan.weeks[week].first), number: JSONValue = .number(Double(week + 1))
        let edits: JSONValue = [["type": "update", "unit_id": .string(unit.id.uuidString), "revision": .string(unit.revision(week: week + 1)), "minutes": 95],
                                ["type": "add", "week": number, "weekday": 3, "title": "Weg damit", "kind": "walking", "minutes": 20]]
        guard case .waiting(let asked) = await app.actions.run("change_plan", ["plan_id": .string(plan.id.uuidString), "edits": edits], from: .assistant) else { Issue.record("wartet nicht"); return }
        let rows = try #require(app.actions.review(asked)).changes
        #expect(asked.shownLines == nil)
        guard case .done(let done) = await app.actions.accept(asked.id, skipping: [1]) else { Issue.record("Zustimmen scheitert"); return }
        #expect(done.shownLines == [rows[0].shown] && rows[0].shown.contains("\(unit.targetMinutes) → 95 Min.") && done.summary.contains("1 Einheit"), "\(done.shownLines ?? [])")
        #expect(done.reply?.string.contains("(ab ") == false)
        let saved = try JSONEncoder().encode(done)
        #expect(try JSONDecoder().decode(ChangeRecord.self, from: saved).shownLines == done.shownLines)
        var fields = try #require(try JSONDecoder().decode(JSONValue.self, from: saved).fields)
        fields["shownLines"] = nil
        #expect(try JSONDecoder().decode(ChangeRecord.self, from: JSONEncoder().encode(JSONValue.object(fields))).shownLines == nil)
        guard case .done(let drink) = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: .assistant) else { Issue.record("Getränk fehlt"); return }
        #expect(drink.shownLines == nil)
    }

    /// Ein neuer Name allein heißt „umbenannt“, und keine Zeile sagt dasselbe zweimal.
    @Test func planzeileSagtNichtsDoppelt() throws {
        let world = planWorld(), id = JSONValue.string(world.own.plans[0].id.uuidString), old = world.own.plans[0].name
        func plan(_ edits: [JSONValue]) throws -> ActionOutcome { try ActionEngine.plan("change_plan", ["plan_id": id, "edits": .array(edits)], channel: .assistant, in: world.edit()).get() }
        let rename: JSONValue = ["type": "rename", "name": "Anders"], goal: JSONValue = ["type": "rename", "goal": "Beweglicher werden"], both: JSONValue = ["type": "rename", "name": "Anders", "goal": "Beweglicher werden"]
        #expect(try plan([rename]).summary == "Plan in „Anders“ umbenannt" && plan([rename]).proposal == "Plan in „Anders“ umbenennen")
        #expect(try plan([goal]).summary == "Plan „\(old)“ geändert" && plan([both]).summary == "Plan „Anders“ geändert" && plan([goal]).proposal == "Plan „\(old)“ ändern")
        #expect(try plan([rename, ["type": "add_week"]]).summary == "Plan „Anders“ an 2 Stellen geändert")
    }

    // MARK: Rückgängig

    /// Wer zurücknimmt, steht dabei: der Nutzer am Knopf, sonst die KI, die darum bat. Auch wenn er deren Bitte nur zustimmt.
    @Test func ruecknahmeNenntDenUrheber() async throws {
        let own = ChangeRecord.Source.connection(id: UUID(), name: "Meine KI")
        for (source, name) in [(ChangeRecord.Source.assistant, "Assistent"), (.rules, "Assistent"), (own, "Meine KI")] {
            for isByUser in [true, false] {
                let app = FakeApp()
                app.rights = { _ in ConnectionRights(areas: Set(ShareArea.changeable)) }
                guard case .done(let entry) = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: source) else { Issue.record("\(name) trägt nichts ein"); continue }
                #expect(entry.authorName == name && entry.isByUser == nil)
                let answer = isByUser ? await app.actions.undo(entry.id) : await app.actions.run("undo_change", ["change_id": .string(entry.id.uuidString)], from: source)
                guard case .done(let undo) = answer else { Issue.record("\(name): \(answer)"); continue }
                #expect(undo.authorName == (isByUser ? "Von dir" : name) && undo.source == source && undo.summary == "Zurückgenommen: 300 ml Wasser")
                #expect(try JSONDecoder().decode(ChangeRecord.self, from: JSONEncoder().encode(undo)).authorName == undo.authorName)
            }
        }
        let app = FakeApp(), dinner = try await finished("log_meal", meal, app)
        guard case .waiting(let asked) = await app.actions.run("undo_change", ["change_id": .string(dinner.id.uuidString)], from: .assistant),
              case .done(let undo) = await app.actions.accept(asked.id) else { Issue.record("Die Rücknahme wartet nicht"); return }
        #expect(undo.authorName == "Assistent")
    }

    /// Der Nutzer hat das Objekt schon selbst entfernt: Nach seiner Bestätigung ist die Zeile abgeschlossen.
    @Test func zuruecknehmenNachEigenemLoeschen() async throws {
        let calls: [(String, JSONValue)] = [
            ("set_journal_entry", ["tag_id": "sauna", "date": today, "value": 1]), ("log_workout", ["kind": "yoga", "date": today, "time": "08:00", "minutes": 30]),
            ("save_routine", ["name": "Neu", "blocks": [block]]), ("create_plan", newPlan), ("log_meal", meal),
        ]
        for (id, arguments) in calls {
            let app = FakeApp(), before = app.editable, record = try await finished(id, arguments, app)
            app.world.own.editable = before
            #expect(await app.actions.undo(record.id) == .changedSince, "\(id)")
            guard case .done = await app.actions.undo(record.id, force: true) else { Issue.record("\(id) lässt sich nicht abschließen"); continue }
            #expect(app.state(record.id) == .undone && app.editable == before && app.changes.allSatisfy { !$0.isOpen }, "\(id)")
        }
    }

    /// Der Eintrag ist nicht mehr freigegeben oder heißt anders. Der Knopf des Nutzers geht trotzdem, ohne falsche Rückfrage.
    @Test func zuruecknehmenOhneFreigabe() async throws {
        for change in [{ (tag: inout JournalTag) in tag.isShared = false }, { $0.name = "Etwas anderes"; $0.isShared = false }, { $0.name = "Periode" }] {
            var world = planWorld()
            let id = "custom-" + UUID().uuidString
            world.own.tags.append(JournalTag(id: id, name: "Lesen", symbol: "book", isCustom: true, isShared: true))
            let app = FakeApp(world), record = try await finished("set_journal_entry", ["tag_id": .string(id), "date": today, "value": 1], app)
            #expect(app.editable.journal.count == 1)
            change(&app.world.own.tags[app.world.own.tags.count - 1])
            guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig fragt oder scheitert"); continue }
            #expect(app.editable.journal.isEmpty && app.state(record.id) == .undone)
        }
    }

    /// Apple Health hat die Mahlzeit nie angenommen: Dort muss auch nichts weg.
    @Test func mahlzeitOhneSchreibrecht() async throws {
        let app = FakeApp()
        app.mayWrite = false
        let record = try await finished("log_meal", meal, app)
        #expect(app.editable.meals.count == 2 && record.mealsInHealth == [])
        guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig scheitert an Apple Health"); return }
        #expect(app.editable.meals.isEmpty && app.deletions.isEmpty)
    }

    /// Liegt dort etwas und das Recht fehlt inzwischen, bleibt alles stehen, mit Meldung. Mit Recht geht es danach.
    @Test func mahlzeitMitEntzogenemSchreibrecht() async throws {
        let app = FakeApp(), record = try await finished("log_meal", meal, app)
        #expect(app.meals.count == 2 && record.mealsInHealth?.count == 2)
        app.mayWrite = false
        let answer1 = await app.actions.undo(record.id)
        #expect(text(answer1)?.contains("Apple Health") == true)
        #expect(app.editable.meals.count == 2 && app.state(record.id) == .applied && app.changes.count == 1 && app.changes[0].note != nil)
        app.mayWrite = true
        guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig scheitert"); return }
        #expect(app.meals.isEmpty && app.editable.meals.isEmpty && app.deletions.map(\.count) == [2], "Beide Teile verschwinden mit einem Aufruf")
    }

    @Test func getraenkHinUndZurueck() async throws {
        let app = FakeApp(), record = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        #expect(app.drinks[record.id]?.amount == 300 && record.reply?["change_id"] != nil)
        guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig scheitert"); return }
        #expect(app.drinks.isEmpty && app.state(record.id) == .undone)
        let answer2 = await app.actions.undo(record.id)
        #expect(text(answer2)?.contains("schon zurückgenommen") == true)
    }

    // MARK: Neu rechnen

    /// Die Berichte werden nie fertig: Eintragen, Zurücknehmen und eine zweite Änderung schließen trotzdem ab, und alles ist gesichert.
    @Test func bestaetigungWartetNichtAufDasRechnen() async throws {
        let app = FakeApp(isSlow: true)
        func enter(_ amount: Int) async -> ChangeRecord? {
            let answer = await inTime { await app.actions.run("log_drink", ["kind": "water", "amount": .number(Double(amount))], from: .rules) }
            if case .done(let record)? = answer { return record } else { return nil }
        }
        let first = try #require(await enter(300), "Das Eintragen wartet auf die Berichte")
        #expect(app.drinks[first.id]?.amount == 300 && app.disk?.changes.first { $0.id == first.id }?.state == .applied)
        guard case .done? = await inTime({ await app.actions.undo(first.id) }) else { Issue.record("Das Zurücknehmen wartet auf die Berichte"); return }
        #expect(app.drinks.isEmpty && app.disk?.changes.first { $0.id == first.id }?.state == .undone)
        let second = try #require(await enter(200), "Die zweite Änderung kommt nicht durch")
        #expect(app.drinks[second.id]?.amount == 200)
        #expect(app.calculations == 0 && app.recalculation.settledNow == nil, "Es wurde doch gerechnet, der Test beweist nichts")
        await app.gate.open()
    }

    /// Eintragen und sofort fragen: Die Antwort wartet und nennt den neuen Wert.
    @Test func frageGleichNachDemEintrag() async throws {
        let app = FakeApp()
        app.recalculate()
        #expect(app.water(try await app.recalculation.settled()) == 0)
        for (amount, total) in [(300.0, 300.0), (250, 550)] {
            _ = try await finished("log_drink", ["kind": "water", "amount": .number(amount)], app)
            #expect(app.recalculation.settledNow == nil, "Vor dem Rechnen gibt es keinen Beleg")
            #expect(app.water(try await app.recalculation.settled()) == total)
        }
        let journal = app.calculations
        _ = try await app.recalculation.settled()
        #expect(app.calculations == journal && app.recalculation.settledNow != nil, "Ohne Änderung wird nicht gerechnet")
        // Auch eine Eingabe, die nach kurzer Pause gesammelt gerechnet wird, ist danach drin.
        app.world.records[lastDay, default: DayRecord(day: lastDay)].steps = 4321
        app.recalculation.request(after: .seconds(3600))
        #expect(app.recalculation.settledNow == nil)
        _ = try await app.recalculation.settled()
        #expect(app.shown[lastDay]?.steps == 4321)
    }

    /// Das Gespräch mit dem Modell auf dem iPhone läuft schon, dann trägt jemand etwas ein: Die nächste Frage bekommt den neuen Stand.
    @Test func modellAufDemIPhoneBekommtNeueWerte() async throws {
        let app = FakeApp()
        for (amount, total) in [(300.0, 300.0), (250, 550)] {
            _ = try await finished("log_drink", ["kind": "water", "amount": .number(amount)], app)
            #expect(app.coachValues(try await app.recalculation.settled()).days[lastDay]?.nutrition?.waterMl == total)
        }
    }

    /// Zwei Änderungen schnell nacheinander: Der Endstand stimmt, und die ältere Rechnung überschreibt die neuere nicht.
    @Test func aeltereRechnungUeberschreibtNichts() async throws {
        let app = FakeApp(isSlow: true)
        _ = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        while await app.gate.count == 0 { await Task.yield() }      // rechnet schon, kennt nur 300 ml
        _ = try await finished("log_drink", ["kind": "water", "amount": 200], app)
        #expect(await app.gate.count == 1, "Es läuft immer nur eine Rechnung")
        await app.gate.letOne()
        while app.calculations == 0 { await Task.yield() }
        #expect(app.shown[lastDay]?.waterMl == 300 && app.recalculation.settledNow == nil)
        await app.gate.open()
        #expect(app.water(try await app.recalculation.settled()) == 500 && app.calculations == 2)
    }

    /// Andere Herkunft der Daten: Was davor noch rechnete, kommt nicht mehr an und hält auch niemanden auf.
    @Test func verworfeneRechnungKommtNichtAn() async throws {
        let app = FakeApp(isSlow: true)
        _ = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        while await app.gate.count == 0 { await Task.yield() }
        app.recalculation.discard()
        #expect(app.recalculation.settledNow == nil, "Nach dem Wechsel wird erst neu geladen")
        app.recalculation.finishLoading()
        #expect(app.recalculation.settledNow != nil)
        app.drinks = [:]; app.world.records[lastDay, default: DayRecord(day: lastDay)].steps = 1
        app.recalculate()
        while await app.gate.count < 2 { await Task.yield() }
        await app.gate.open()
        _ = try await app.recalculation.settled()
        for _ in 0..<50 { await Task.yield() }
        #expect(app.calculations == 1 && app.shown[lastDay]?.steps == 1 && (app.shown[lastDay]?.waterMl ?? 0) == 0)
    }

    /// Vor dem Ende des ersten Ladens gibt es keinen Beleg, auch wenn schon gerechnet ist. Danach ist auch da, was währenddessen dazukam.
    @Test func belegErstNachDemLaden() async throws {
        let app = FakeApp(isLoading: true)
        await app.gate.open()
        var water: Double?
        let question = Task { water = app.water(try await app.recalculation.settled()) }
        _ = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        for _ in 0..<50 { await Task.yield() }
        #expect(app.calculations == 0 && app.recalculation.settledNow == nil && water == nil, "Vor dem Laden wird nur vorgemerkt")
        await app.recalculation.calculateNow()
        #expect(app.calculations == 1 && app.recalculation.isUpToDate && app.recalculation.settledNow == nil)
        _ = try await finished("log_drink", ["kind": "water", "amount": 200], app)      // während der ersten Rechnung
        for _ in 0..<50 { await Task.yield() }
        #expect(water == nil && !app.recalculation.isUpToDate, "Die Frage wartet auf das Ende des Ladens")
        app.recalculation.finishLoading()
        #expect(app.recalculation.settledNow == nil)
        #expect(app.water(try await app.recalculation.settled()) == 500)
        try await question.value
        #expect((water ?? 0) >= 300)
    }

    /// Scheitert das erste Laden, endet das Warten trotzdem, mit den eigenen Einträgen.
    @Test func ladefehlerBeendetDasWarten() async throws {
        let app = FakeApp(isLoading: true)
        await app.gate.open()
        _ = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        let question = Task { app.water(try await app.recalculation.settled()) }
        await Task.yield()
        app.recalculation.finishLoading()
        #expect(await inTime { try? await question.value } == .some(300))
    }

    /// Wer abbricht, wartet nicht weiter, weder auf das Laden noch auf eine Rechnung, die nie fertig wird.
    @Test func wartenLaesstSichAbbrechen() async throws {
        for isLoading in [true, false] {
            let app = FakeApp(isSlow: true, isLoading: isLoading)
            app.recalculate()
            let question = Task { try await app.recalculation.settled() }
            for _ in 0..<20 { await Task.yield() }
            question.cancel()
            let result = try #require(await inTime { await question.result }, "Das Warten geht weiter")
            #expect(throws: CancellationError.self) { try result.get() }
            await app.gate.open()
        }
    }

    /// Apple Health löscht das Getränk nicht: Dann steht auch nirgends „Zurückgenommen“, und es wird nicht neu gerechnet.
    @Test func getraenkLaesstSichNichtLoeschen() async throws {
        let app = FakeApp()
        let record = try await finished("log_drink", ["kind": "water", "amount": 300], app)
        _ = try await app.recalculation.settled()
        app.failsToRemove = true
        let answer = await app.actions.undo(record.id)
        #expect(text(answer)?.contains("Apple Health") == true)
        #expect(app.state(record.id) == .applied && app.changes.count == 1 && app.changes[0].note != nil && app.drinks.count == 1)
        #expect(app.calculations == 1 && app.recalculation.settledNow != nil)
        app.failsToRemove = false
        guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig scheitert"); return }
        #expect(app.state(record.id) == .undone && app.drinks.isEmpty)
    }

    /// Mit der Rücknahme verschwänden auch Haken, die der Nutzer gesetzt hat: vorher fragen.
    @Test func verloreneHakenFragenNach() async throws {
        let app = FakeApp(), record = try await finished("create_plan", newPlan, app)
        app.world.own.plans[0].markDone(Set(app.world.own.plans[0].trainingUnits.map(\.id)))
        #expect(await app.actions.undo(record.id) == .changedSince)
        #expect(app.editable.plans.count == 3)
    }

    /// Ein anderer Plan hält dadurch an: Was ein Training belegt hat, wird fest abgehakt, sonst wäre es danach wieder offen.
    @Test func angehaltenerPlanBehaeltErkannteEinheiten() async throws {
        let app = FakeApp(), old = app.world.own.plans[0].id
        let record = try await finished("set_plan_status", ["plan_id": .string(old.uuidString), "status": "paused"], app)
        app.world.own.plans[1].status = .active
        let matched = app.world.own.plans[1].weeks[0][0].id
        app.allCompletedUnits = [matched]
        #expect(await app.actions.undo(record.id) == .changedSince)
        guard case .done = await app.actions.undo(record.id, force: true) else { Issue.record("Rückgängig scheitert"); return }
        #expect(app.editable.plans.map(\.status) == [.active, .paused] && app.editable.plans[1].doneUnits == [matched])
    }

    /// Der Start eines Plans wird zurückgenommen: Er hält dadurch an, für seine erkannten Einheiten gilt dasselbe.
    @Test func zurueckgenommenerStartBehaeltErkannteEinheiten() async throws {
        let app = FakeApp()
        app.world.own.plans[0].status = .paused
        let id = app.world.own.plans[0].id, matched = app.world.own.plans[0].weeks[1][0].id, done = app.world.own.plans[0].doneUnits
        let record = try await finished("set_plan_status", ["plan_id": .string(id.uuidString), "status": "active"], app)
        app.allCompletedUnits = done.union([matched])
        guard case .done = await app.actions.undo(record.id) else { Issue.record("Rückgängig scheitert"); return }
        #expect(app.editable.plans[0].status == .paused && app.editable.plans[0].doneUnits == done.union([matched]))
    }

    // MARK: Zustimmung

    /// Eine KI nimmt Mahlzeiten, Pläne und vorhandene Routinen nie ohne Zustimmung zurück. Der Knopf des Nutzers wirkt sofort.
    @Test func ruecknahmeDurchEineKI() async throws {
        let world = planWorld(), planID: JSONValue = .string(world.own.plans[0].id.uuidString)
        let calls: [(id: String, arguments: JSONValue, waits: Bool)] = [
            ("log_meal", meal, true), ("create_plan", newPlan, true), ("set_plan_status", ["plan_id": planID, "status": "paused"], true),
            ("change_plan", ["plan_id": planID, "edits": [["type": "rename", "name": "Anders"]]], true),
            ("save_routine", ["id": .string(StarterRoutines.fullBodyA.uuidString), "name": "Anders", "blocks": [block]], true),
            ("save_routine", ["name": "Neu", "blocks": [block]], false), ("log_drink", ["kind": "water", "amount": 300], false),
            ("set_journal_entry", ["tag_id": "sauna", "date": today, "value": 1], false), ("log_workout", ["kind": "yoga", "date": today, "time": "08:00", "minutes": 30], false),
        ]
        for call in calls {
            let app = FakeApp(world), before = app.editable, record = try await finished(call.id, call.arguments, app), after = app.editable
            let answer = await app.actions.run("undo_change", ["change_id": .string(record.id.uuidString)], from: .assistant)
            switch answer {
            case .waiting(let undo):
                #expect(call.waits && app.editable == after && app.state(record.id) == .applied && undo.reply == ["state": "shown_to_user"] && undo.summary.hasPrefix("Zurücknehmen"), "\(call.id)")
                guard case .done = await app.actions.accept(undo.id) else { Issue.record("\(call.id): Zustimmen scheitert"); continue }
            case .done(let undo): #expect(!call.waits && undo.reply?["change_id"] != nil, "\(call.id)")
            default: Issue.record("\(call.id): \(answer)")
            }
            #expect(app.editable == before && app.drinks.isEmpty && app.meals.isEmpty && app.state(record.id) == .undone, "\(call.id)")

            let own = FakeApp(world), mine = try await finished(call.id, call.arguments, own)
            guard case .done = await own.actions.undo(mine.id) else { Issue.record("\(call.id): Der Knopf wirkt nicht sofort"); continue }
            #expect(own.editable == before, "\(call.id)")
        }
    }

    /// Freigabe entzogen: Eine KI nimmt ihren Eintrag nur noch mit Zustimmung zurück, und die Antwort verrät nicht, was seitdem geschah.
    @Test func ruecknahmeOhneFreigabeWartet() async throws {
        var replies: [JSONValue?] = []
        for (value, isAnswered) in [(1.0, false), (1.0, true), (0.0, false)] {
            var world = planWorld()
            let id = "custom-" + UUID().uuidString
            world.own.tags.append(JournalTag(id: id, name: "Lesen", symbol: "book", isCustom: true, isShared: true))
            world.own.journal = [JournalEntry(day: lastDay, tagID: id, value: 1)]
            let app = FakeApp(world)
            // Beim dritten Mal hat die KI den Eintrag geleert.
            let arguments: JSONValue = value == 0 ? ["tag_id": .string(id), "date": today, "value": .null] : ["tag_id": .string(id), "date": today, "value": 0]
            let record = try await finished("set_journal_entry", arguments, app)
            app.world.own.tags[app.world.own.tags.count - 1].isShared = false
            if isAnswered { app.world.own.journal[0].value = 1 }
            let before = app.editable
            guard case .waiting(let undo) = await app.actions.run("undo_change", ["change_id": .string(record.id.uuidString)], from: .assistant) else { Issue.record("wirkt sofort"); continue }
            #expect(app.editable == before && app.state(record.id) == .applied)
            replies.append(undo.reply)
        }
        #expect(replies.count == 3 && Set(replies.map { $0?.string }).count == 1)
    }

    /// Die Karte einer wartenden Rücknahme weiß, ob eigene Änderungen verloren gehen.
    @Test func karteWarntVorVerlust() async throws {
        let app = FakeApp(), record = try await finished("log_meal", meal, app)
        guard case .waiting(let undo) = await app.actions.run("undo_change", ["change_id": .string(record.id.uuidString)], from: .assistant) else { Issue.record("wartet nicht"); return }
        #expect(try app.actions.preview(undo).get().needsConfirmation == false)
        app.world.own.meals[0].grams = 10
        #expect(try app.actions.preview(undo).get().needsConfirmation)
    }

    /// Ändert der Nutzer genau während des Sicherns etwas, überschreibt eine Rücknahme das nicht ungefragt.
    @Test func eigeneAenderungWaehrendDesSicherns() async throws {
        for isAI in [true, false] {
            let app = FakeApp(), record = try await finished("set_journal_entry", ["tag_id": "sauna", "date": today, "value": 1], app)
            app.duringSave = { $0.world.own.journal[0].value = 0 }
            let answer = isAI ? await app.actions.run("undo_change", ["change_id": .string(record.id.uuidString)], from: .assistant) : await app.actions.undo(record.id)
            if isAI { guard case .waiting = answer else { Issue.record("\(answer)"); continue } } else { #expect(answer == .changedSince) }
            #expect(app.editable.journal.map(\.value) == [0] && app.state(record.id) == .applied && !app.changes.contains { $0.state == .running })
        }
    }

    @Test func ablehnenUndGescheitertesSichern() async throws {
        let app = FakeApp(), before = app.editable
        guard case .waiting(let record) = await app.actions.run("log_meal", meal, from: .assistant) else { Issue.record("wartet nicht"); return }
        app.failsToSave = true
        let answer3 = await app.actions.accept(record.id)
        #expect(text(answer3) != nil && app.state(record.id) == .waiting && app.editable == before)
        let answer4 = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: .assistant)
        #expect(text(answer4) != nil && app.changes.count == 1 && app.drinks.isEmpty)
        app.failsToSave = false
        await app.actions.decline(record.id)
        let answer5 = await app.actions.accept(record.id)
        #expect(app.state(record.id) == .declined && text(answer5) != nil && app.editable == before)
    }

    // MARK: Wiederholen und Neustart

    /// Derselbe Aufruf kommt nach einem Abbruch noch einmal an: Es bleibt bei einer Änderung und derselben Antwort.
    @Test func derselbeAufrufLaeuftNurEinmal() async throws {
        let app = FakeApp(), water: JSONValue = ["kind": "water", "amount": 300], id = UUID(), proposal = UUID()
        async let first = app.actions.run("log_drink", water, from: .assistant, callID: id)
        async let second = app.actions.run("log_drink", water, from: .assistant, callID: id)
        let (one, two) = await (first, second)
        #expect(one == two && app.drinks.count == 1 && app.changes.count == 1 && app.drinks[id] != nil)
        // Eine andere Quelle oder Aktion mit derselben Kennung ist ein Fehler, keine Wiederholung.
        let answer6 = await app.actions.run("log_drink", water, from: .rules, callID: id)
        #expect(text(answer6) != nil)
        let answer7 = await app.actions.run("log_meal", meal, from: .assistant, callID: id)
        #expect(text(answer7) != nil)
        let waiting = await app.actions.run("log_meal", meal, from: .assistant, callID: proposal)
        #expect(await app.actions.run("log_meal", meal, from: .assistant, callID: proposal) == waiting && app.changes.count == 2)
        await app.actions.decline(proposal)
        let answer8 = await app.actions.run("log_meal", meal, from: .assistant, callID: proposal)
        #expect(text(answer8)?.contains("abgelehnt") == true && app.editable.meals.isEmpty)
    }

    @Test func neustartBringtZuEnde() async throws {
        let source = FakeApp()
        var record = try await finished("log_meal", meal, source)
        record.state = .running; record.mealsInHealth = nil
        let app = FakeApp()
        app.world.own.changes = [record]; app.isFullyLoaded = false
        await app.actions.recover()
        #expect(app.state(record.id) == .running && app.editable.meals.isEmpty, "Mit einer gesperrten Datei wartet alles bis zum nächsten Laden")
        // Das Recht fehlt inzwischen. Der erste Versuch kann aber schon geschrieben haben.
        app.isFullyLoaded = true; app.mayWrite = false
        await app.actions.recover()
        #expect(app.state(record.id) == .applied && app.editable.meals.count == 2 && app.changes[0].mealsInHealth?.count == 2)
    }

    /// Nach dem Abbruch hat der Nutzer etwas geändert: Die Zeile wartet, und eine Wiederholung liest nicht „ausgeführt“.
    @Test func wartendeZeileSagtNieAusgefuehrt() async throws {
        let app = FakeApp()
        var record = try await finished("set_journal_entry", ["tag_id": "sauna", "date": today, "value": 1], app)
        #expect(record.reply?["change_id"] != nil)
        record.state = .running; record.arguments = ["tag_id": "sauna", "date": today, "value": 1]
        app.world.own.changes = [record]; app.world.own.journal[0].value = 0
        await app.actions.recover()
        #expect(app.state(record.id) == .waiting && app.changes[0].reply == ["state": "shown_to_user"])
        #expect(await app.actions.run("set_journal_entry", ["tag_id": "sauna", "date": today, "value": 1], from: .assistant, callID: record.id) == .waiting(app.changes[0]))
    }

    @Test func trainingZurSelbenZeitGibtEinenHinweis() async throws {
        var world = planWorld()
        world.own.manualWorkouts = [Workout(kind: .running, start: at(lastDay, 8), end: at(lastDay, 9), isManual: true)]
        for (time, isDouble) in [("08:30", true), ("07:30", false), ("09:00", false)] {
            let record = try await finished("log_workout", ["kind": "yoga", "date": today, "time": .string(time), "minutes": 30], FakeApp(world))
            let reply = try #require(record.reply)
            #expect((reply["hint"] != nil) == isDouble, "\(time)")
            expect(reply, fits: "log_workout", time)
        }
    }
}
