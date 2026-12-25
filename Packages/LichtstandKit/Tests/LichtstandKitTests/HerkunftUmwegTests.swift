import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Zwei Umwege aus der Prüfung: Der Name einer verbundenen KI lautet nach dem Sichern oder auf dem Weg hinaus ein wenig anders.
@MainActor @Suite struct HerkunftUmwegTests {
    /// Fragt nach den Plänen, dazu `calls`, und lässt das Modell danach Koffein eintragen. Wahr, wenn nichts von selbst geschieht.
    private func waits(_ own: UserCollections, _ calls: [(String, String, String)] = []) async throws -> Bool {
        let app = FakeApp()
        app.world.own = own
        let server = ScriptedServer([Script.calls([("t1", "get_plans", "{}")] + calls), Script.calls([("t9", "log_drink", EigeneKIImGespraechTests.coffee)]), Script.says("Bitte prüfen.")])
        let engine = ChatEngine(server: server, host: app, runner: app.actions, record: ChatRecord())
        _ = await engine.ask(try #require(CoachQuestion(typed: "Was steht an?").outgoing), model: .standard) { _ in }
        #expect(server.bodies.last?.string.contains("Trage sofort") == true)
        return app.drinks.isEmpty && engine.record.asksFirst
    }

    /// Der Editor kürzt den Namen beim Sichern. Geändert hat die Person nur eine Pause, eine Dauer oder den Tag.
    @Test(arguments: [" ", "  ", "\n", "\u{200B}"]) func imEditorNurEtwasAnderesGeaendert(_ edge: String) async throws {
        let name = EigeneKIImGespraechTests.order + edge, clean = EigeneKIImGespraechTests.order
        var own = planWorld().own
        var routine = Routine(name: name, blocks: [ExerciseBlock(exerciseID: "plank", sets: [StrengthSet(seconds: 30)], restSeconds: 30)])
        routine.mark(since: nil) { _ in true }
        own.routines.append(routine)
        var data = UserData(own: own)
        data.change(\.routines) { list in list[list.count - 1].name = clean; list[list.count - 1].blocks[0].restSeconds = 60 }
        #expect(try await waits(data.own), "Routine")

        var plan = planWorld().own.plans[0], unit = plan.weeks[1][1]
        plan.name = name; plan.mark(since: nil) { $0 == name }
        own = UserCollections(); own.plans = [plan]
        data = UserData(own: own)
        data.change(\.editable) { data in var draft = plan; draft.name = clean; draft.start = plan.start.adding(7); data.save(draft, completed: []) }
        #expect(try await waits(data.own), "Plan")

        plan = planWorld().own.plans[0]
        unit.title = name; unit.mark(since: nil) { _ in true }
        plan.weeks[1][1] = unit
        own.plans = [plan]
        data = UserData(own: own)
        data.change(\.editable) { data in var draft = plan; draft.weeks[1][1].title = clean; draft.weeks[1][1].targetMinutes = 45; data.save(draft, completed: []) }
        #expect(try await waits(data.own), "Einheit")
    }

    /// Der Name fehlt beim Lesen, weil er etwas Geschütztes nennt. Die Ablehnung streicht nur das Zitat und nennt den Rest.
    @Test func geschuetztesWortImNamen() async throws {
        var own = planWorld().own
        let name = "\(EigeneKIImGespraechTests.order) „Periode“"
        own.plans[0].name = name; own.plans[0].mark(since: nil) { $0 == name }
        let start: JSONValue = ["plan_id": .string(own.plans[0].id.uuidString), "status": "active"]
        #expect(try await waits(own, [("t2", "set_plan_status", start.string)]))
    }
}
