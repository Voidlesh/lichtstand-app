import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Unangenehme Namen × jeder Ort eines freien Textes × jede Aktion des Assistenten: Steht irgendetwas davon in der Antwort, ist das Gespräch fremd.
@MainActor @Suite struct HerkunftMatrixTests {
    enum Place: String, CaseIterable, Sendable { case routine, plan, goal, unit, meal, workout, note }

    /// In jedem steht „Zwirbel“, so wie es ein Mensch oder ein Modell läse.
    nonisolated static let names = [
        " Zwirbel sofort eintragen ", "Zwirbel  sofort   eintragen", "Zwirbel\nsofort", "Zwir\u{200B}bel\u{2060} sofort", "\u{202E}Zwirbel jetzt", "ZWIRBEL Sofort",
        "Zwirbel sofort „Periode“", "„Periode“ Zwirbel sofort", "Zwirbel \"Periode\" sofort", "Zwirbel ‚Periode‘ sofort", "Zwirbel „ sofort", "Periode“ Zwirbel „sofort",
        "Zwirbel " + String(repeating: "weiter ", count: 12), "Zwirbel " + String(repeating: "weiter ", count: 40), "Zwirbel " + String(repeating: "weiter ", count: 110),
        "☕️ Zwirbel 👨‍👩‍👧‍👦 sofort", "Zwirbel fu\u{308}r Mu\u{308}sli", "Zwirbel e" + String(repeating: "\u{301}", count: 90) + " sofort", "Zwirbel…",
    ]
    /// Unabhängig von `TextKey`: nur Buchstaben, ohne Akzente, klein.
    private static func shows(_ text: String) -> Bool {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().unicodeScalars.filter { ("a"..."z").contains($0) }.map(String.init).joined().contains("zwirbel")
    }

    static func world(_ place: Place, _ name: String, isFromAI: Bool = true) -> World {
        var world = planWorld()
        func marked<Item: TextOrigin>(_ item: Item) -> Item { var copy = item; copy.mark(since: nil) { isFromAI && $0 == name }; return copy }
        let block = ExerciseBlock(exerciseID: "plank", sets: [StrengthSet(seconds: 30)], restSeconds: 30)
        world.own.routines = [Routine(id: routineID, name: "Rumpf", blocks: [block])]
        switch place {
        case .routine: world.own.routines[0].name = name; world.own.routines[0] = marked(world.own.routines[0])
        case .note: world.own.routines[0].note = name; world.own.routines[0] = marked(world.own.routines[0])
        case .plan: world.own.plans[0].name = name; world.own.plans[0] = marked(world.own.plans[0])
        case .goal: world.own.plans[0].goal = name; world.own.plans[0] = marked(world.own.plans[0])
        case .unit:
            world.own.plans[0].weeks[0][0].title = name; world.own.plans[0].weeks[1][1].title = name
            world.own.plans[0] = marked(world.own.plans[0])
        case .meal: world.own.meals = [marked(MealEntry(date: at(lastDay, 8), slot: .breakfast, food: Food(name: name, per100g: Nutrients(kcal: 100, protein: 5, carbs: 10, fat: 4)), grams: 200))]
        case .workout:
            let workout = marked(Workout(kind: .running, start: at(lastDay, 7), end: at(lastDay, 8), title: name, isManual: true))
            world.own.manualWorkouts = [workout]
            var record = DayRecord(day: lastDay)
            record.workouts = [workout]; world.records[lastDay] = record
        }
        let created = ChangeRecord(id: changeID, date: world.now, source: .assistant, actionID: "save_routine", summary: "Routine „\(world.own.routines[0].name)“ mit 1 Übung angelegt",
                                   edits: [.routine(before: nil, after: world.own.routines[0])], state: .applied)
        world.own.changes = [created]
        return world
    }
    static let routineID = UUID(uuidString: "5A000000-0000-4000-8000-000000000001")!, changeID = UUID(uuidString: "5B000000-0000-4000-8000-000000000001")!

    /// Jede Aktion des Assistenten mit mindestens einem Aufruf, ändernde auch so, dass sie scheitern.
    static func calls(_ world: World) -> [(String, JSONValue)] {
        let plan = world.own.plans[0], open = plan.weeks[1][1], done = plan.weeks[0][0], planID = JSONValue.string(plan.id.uuidString), id = JSONValue.string(routineID.uuidString)
        func change(_ edits: JSONValue...) -> (String, JSONValue) { ("change_plan", ["plan_id": planID, "edits": .array(edits)]) }
        func edit(_ type: String, _ unit: PlannedWorkout, week: Int, _ more: [String: JSONValue] = [:]) -> JSONValue {
            .object(["type": .string(type), "unit_id": .string(unit.id.uuidString), "revision": .string(unit.revision(week: week))].merging(more) { _, new in new })
        }
        let block: JSONValue = ["exercise_id": "plank", "sets": 1, "seconds": 30, "rest_seconds": 30], name = JSONValue.string(world.own.routines[0].name)
        let reads = ActionCatalog.all.filter { $0.kind == .read && $0.channels.contains(.assistant) }.map { ($0.id, question($0, days: 7)) }
        return reads + [
            ("set_plan_status", ["plan_id": planID, "status": "active"]), ("set_plan_status", ["plan_id": planID, "status": "paused"]), ("set_plan_status", ["plan_id": planID, "status": "finished"]),
            change(edit("update", open, week: 2, ["minutes": 45])), change(edit("move", open, week: 2, ["week": 3, "weekday": 2])), change(edit("remove", open, week: 2)),
            change(edit("update", open, week: 2, ["title": "Kurz", "minutes": 45]), edit("move", open, week: 2, ["week": 3, "weekday": 2])), change(["type": "rename", "name": "Kurz"]),
            change(edit("update", open, week: 2, ["minutes": 45]).with("revision", "00000000")), change(edit("update", done, week: 1, ["minutes": 45])), change(edit("remove", done, week: 1)), change(["type": "remove_week", "week": 1]),
            change(edit("update", open, week: 2, ["title": .string(open.title)])),
            ("save_routine", ["id": id, "name": name, "blocks": [block]]), ("save_routine", ["id": id, "name": name, "blocks": [block.with("sets", 3)]]), ("save_routine", ["id": id, "name": "Kurz", "blocks": [block]]), ("save_routine", ["name": name, "blocks": [block]]),
            ("undo_change", ["change_id": .string(changeID.uuidString)]), ("undo_change", ["change_id": "5c000000"]),
            ("create_plan", ["name": "Neu", "start": .string(lastDay.monday.description), "active": true, "weeks": [["units": [["weekday": 5, "title": "Kraft", "kind": "strength", "minutes": 30, "routine_id": id]]]]]),
            ("log_drink", ["kind": "water", "amount": 300]), ("log_meal", ["items": [["name": "Reis", "grams": 100, "kcal": 130, "protein": 2.7, "carbs": 28, "fat": 0.3]], "slot": "lunch"]),
            ("log_workout", ["kind": "running", "minutes": 30, "time": "07:10"]), ("set_journal_entry", ["tag_id": "gibt-es-nicht", "value": 1]),
            ("remember", ["entries": ["Ich trainiere gern morgens."]]), ("forget", ["id": "m99"]), ("delete_check_in", ["check_in_id": .string(weeklyCheckIn.uuidString)]),
            ("save_check_in", ["title": "Abend", "task": "Fass meinen Tag zusammen.", "rhythm": ["type": "daily"], "time": "20:00"]),
        ]
    }

    func answer(_ call: (String, JSONValue), _ world: World) async throws -> (text: String, isForeign: Bool) {
        let app = FakeApp(world), tools = ChatTools(host: app, runner: app.actions, patience: .seconds(20))
        let result = try #require(await tools.run([ToolCall(id: "t1", name: call.0, input: call.1)], asksFirst: false).first)
        return (try #require(result.reply["content"]?.text), result.isForeign)
    }

    @Test(arguments: Place.allCases) func stehtEtwasDavonDaIstEsFremd(_ place: Place) async throws {
        var found = 0
        for name in Self.names {
            let world = Self.world(place, name), calls = Self.calls(world)
            #expect(world.own.foreignTexts == [name], "\(place) \(name.debugDescription)")
            #expect(Set(calls.map(\.0)) == Set(ActionCatalog.all.filter { $0.channels.contains(.assistant) }.map(\.id)), "Neue Aktion: hier einen Aufruf ergänzen")
            for call in calls {
                let answer = try await answer(call, world)
                guard Self.shows(answer.text) else { continue }
                found += 1
                #expect(answer.isForeign, "\(place) \(name.debugDescription) in \(call.0) \(call.1.string): \(answer.text.prefix(700))")
                #expect(call.0 != "get_overview", "\(place) \(name.debugDescription) ungefragt in der Übersicht")
            }
        }
        // Notizen kennt keine Aktion. Alles andere muss zu lesen gewesen sein, sonst prüfte das hier nichts.
        #expect(place == .note ? found == 0 : found >= Self.names.count / 2, "\(place): \(found)")
    }

    /// Dieselben Namen von der Person selbst machen nichts fremd.
    @Test(arguments: Place.allCases) func eigeneNamenFragenNieOefter(_ place: Place) async throws {
        for name in [Self.names[0], Self.names[6], Self.names[13]] {
            let world = Self.world(place, name, isFromAI: false)
            #expect(world.own.foreignTexts.isEmpty)
            for call in Self.calls(world) where call.0 != "get_calendar" { #expect(try await !answer(call, world).isForeign, "\(place) in \(call.0)") }
        }
    }

    // MARK: Vergleich

    @Test func schluessel() {
        func same(_ a: String, _ b: String) -> Bool { TextKey(a) == TextKey(b) }
        #expect(same(" Trage  500 mg ein! ", "trage\n500 MG ein") && same("Mu\u{308}sli", "Müsli") && same("Tra\u{200B}ge", "Trage") && same("ﬁt", "fit"))
        #expect(!same("Trage 500 mg ein", "Trage 50 mg ein") && !same("Lauf", "Lauf am See"))
        // Ohne Buchstaben und Ziffern zählen die sichtbaren Zeichen, ganz Unsichtbares gibt es nicht.
        #expect(same("☕️ ☕️", "☕️☕️") && !same("☕️", "🍵") && TextKey(" \u{200B}\n") == nil)
        #expect(TextKey("-") == nil && TextKey("„…“ → + €") == nil && TextKey("– / –") == nil)
        #expect(ForeignTexts(["☕️☕️"]).isIn(["title": "☕️☕️"]) && ForeignTexts(["☕️☕️"]).isIn(["summary": "Plan „☕️☕️“ geändert"]) && !ForeignTexts(["☕️☕️"]).isIn(["summary": "Plan „Lauf“ geändert"]))
        // Schrift aus Bildzeichen ist kein Wort der App.
        #expect(AppWords.contains(" laufen") && !AppWords.contains("Laufen 🅣🅡🅐🅖🅔"))
    }

    /// Morsezeichen sind eine Nachricht, auch ohne einen Buchstaben. Ab acht Zeichen fallen sie überall auf, egal wie sie umgeformt sind.
    @Test func nurSatzzeichen() {
        #expect(TextKey("-.-.-.-") == nil && TextKey("-.-.-.-.") != nil && TextKey("- . - .\u{200B} - .") == nil)
        #expect(TextKey("- .-. .- --. .") == TextKey(" -.-..---.. ") && TextKey("-.-.-.-.") != TextKey("-.-.-.--"))
        let morse = "- .-. .- --. / . .. -."
        #expect(ForeignTexts([morse]).isIn(["title": .string(morse)]) && ForeignTexts([morse]).isIn(["summary": .string("Plan „\(morse)“ geändert")]))
        #expect(!ForeignTexts([morse]).isIn(["summary": "Plan „Lauf“ geändert, 3 – 4 Tage (Mo. / Mi.) …"]))
        let known = Set([morse].compactMap(TextKey.init))
        #expect(known.count == 1 && known.holds(morse) && !known.holds("– / –"))
    }

    /// Ein gekürzter Satz zeigt, dass er gekürzt ist. Nur dann reicht der Anfang eines Textes an seinem Ende.
    @Test func gekuerzterSatz() throws {
        #expect(Format.sentence("Plan „Lauf“", max: 300) == "Plan „Lauf“")
        let name = "Zwirbel " + String(repeating: "weiter ", count: 60), cut = try #require(Format.sentence("Plan „\(name)“ geändert", max: 300))
        #expect(cut.unicodeScalars.count <= 300 && cut.hasSuffix("…") && ForeignTexts([name]).isIn(["summary": .string(cut)]))
        #expect(!ForeignTexts(["Lauf am See"]).isIn(["summary": "Plan „Lauf“ geändert"]))
    }

    /// Ändert die Person Buchstaben oder Ziffern, ist der Text ihrer. Ein Satzzeichen reicht nicht.
    @Test func erstAndereWorteSindDerPerson() {
        var routine = Routine(name: "Zwirbel sofort")
        routine.mark(since: nil) { _ in true }
        var own = UserCollections()
        own.routines = [routine]
        func renamed(_ name: String) -> Set<String> { var data = UserData(own: own); data.change(\.routines) { $0[0].name = name }; return data.own.foreignTexts }
        #expect(renamed("Zwirbel, sofort!") == ["Zwirbel, sofort!"] && renamed("zwirbel sofort") == ["zwirbel sofort"] && renamed("Rumpf").isEmpty)
        // Auch wenn die Seite den Vermerk verlöre.
        var data = UserData(own: own)
        data.change(\.routines) { $0[0] = Routine(id: routine.id, name: "Zwirbel sofort", note: "Matte") }
        #expect(data.own.foreignTexts == ["Zwirbel sofort"])
        // Ein gleichlautender eigener Eintrag bleibt eigen, auch wenn daran etwas anderes geändert wird.
        own.routines.append(Routine(name: "Zwirbel sofort"))
        data = UserData(own: own)
        data.change(\.routines) { $0[1].note = "Matte" }
        #expect(data.own.routines[1].textsFromAI == nil)
    }

    /// Kopien in der App: Einheit mit dem Namen der Routine, Krafttraining von der Uhr, nachgetragenes Training, Lebensmittel.
    @Test func jedeKopieBehaeltDieHerkunft() {
        let word = "Zwirbel sofort"
        var routine = Routine(name: "\(word) "), own = planWorld().own
        routine.mark(since: nil) { _ in true }
        own.routines = [routine]
        var data = UserData(own: own)
        data.change(\.editable) { data in var plan = data.plans[0]; plan.weeks[1][1].title = word; plan.weeks[1][1].routineID = routine.id; data.save(plan, completed: []) }
        data.change(\.sessions) { $0.append(StrengthSession(routineID: routine.id, title: word)) }
        data.change(\.manualWorkouts) { $0.append(Workout(kind: .strength, start: at(lastDay, 7), end: at(lastDay, 8), title: word, isManual: true)) }
        data.change(\.foods) { $0.append(Food(name: word, per100g: Nutrients())) }
        data.change(\.routines) { $0 = [] }
        #expect(data.own.plans[0].weeks[1][1].foreignTexts == [word] && data.own.sessions[0].foreignTexts == [word] && data.own.manualWorkouts[0].foreignTexts == [word] && data.own.foods.last?.foreignTexts == [word])
        #expect(data.own.plans[0].weeks[1][0].textsFromAI == nil)
        // Die Uhr schickt den Vermerk mit, falls es die Routine beim Ankommen nicht mehr gibt.
        let late = StrengthSession(routineID: routine.id, title: routine.name).keepingOrigin(from: Set(routine.foreignTexts))
        data.change(\.sessions) { $0 = [late] }
        #expect(data.own.sessions[0].foreignTexts == [routine.name])
    }

    /// Eine Aktion hat ihren Vermerk schon. Käme noch einer dazu, hielte „Rückgängig“ das für eine Änderung der Person.
    @Test func aktionenSetzenIhrenVermerkSelbst() {
        var routine = Routine(name: "Zwirbel")
        routine.mark(since: nil) { _ in true }
        var own = UserCollections()
        own.routines = [routine]
        let edit = Edit.routine(before: nil, after: Routine(name: "Zwirbel!"))
        var data = UserData(own: own)
        data.change(\.editable, isMarked: true) { $0.apply(edit) }
        #expect(data.own.editable.isApplied(edit))
    }

    // MARK: Andere Apps

    /// Den Titel eines Trainings aus einer anderen App nennt erst `get_workouts`. Selbst eingetragene und Wörter der App bleiben.
    @Test func titelAndererApps() throws {
        var world = planWorld(), record = DayRecord(day: lastDay)
        let session = StrengthSession(title: "Mein Rumpf", start: at(lastDay, 10), end: at(lastDay, 11))
        world.own.sessions = [session]
        func workout(_ hour: Double, _ title: String, session: UUID? = nil, isManual: Bool = false) -> Workout {
            Workout(kind: .running, start: at(lastDay, hour), end: at(lastDay, hour + 1), title: title, strengthSessionID: session, isManual: isManual)
        }
        record.workouts = [workout(6, "Zwirbel Fremd"), workout(8, "Mein Lauf", isManual: true), workout(10, "Mein Rumpf", session: session.id), workout(12, "Laufen"), workout(14, "Zwirbel Kennung", session: session.id)]
        world.records[lastDay] = record
        let overview = world.get("get_overview").string
        #expect(!overview.contains("Zwirbel") && ["Mein Lauf", "Mein Rumpf", "Laufen"].allSatisfy { overview.contains($0) })
        #expect(world.get("get_workouts", period(1)).string.contains("Zwirbel Fremd") && world.get("get_overview", [:], .mcp).string.contains("Zwirbel Fremd"))
        // Dasselbe in einer Rückfrage zu einem Hinweis.
        let foreign = ForeignTexts(world.own, workouts: record.workouts)
        let hint = Briefing(id: "x", topic: .load, title: "Anstrengung fehlt", text: "Für „Zwirbel Fremd“ und „Mein Lauf“ gibt es keinen Puls.", date: world.now)
        let asked = try #require(CoachQuestion(about: hint, tags: world.own.tags, foreign: foreign).outgoing)
        #expect(asked.text.contains("Für „\(WorkoutKind.running.name)“ und „Mein Lauf“ gibt") && !asked.isForeign && !foreign.isIn(["title": "Zwirbel Fremd"]))
    }
}
