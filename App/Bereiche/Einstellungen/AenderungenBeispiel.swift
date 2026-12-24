#if DEBUG
import LichtstandAktionen
import LichtstandHealth
import LichtstandKit
import SwiftUI

/// Nur für Bilder und Tests: Seite „Änderungen“, gefüllt durch echte Aktionen auf den Beispieldaten.
struct AenderungenBeispiel: View {
    @Environment(AppModel.self) private var model
    @State private var isFilled = false

    var body: some View {
        AenderungenView().task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            await fill()
        }
    }

    private func fill() async {
        let ownAI = ChangeRecord.Source.connection(id: UUID(), name: "Claude"), today = DayKey.today, actions = model.actions, now = model.clock
        model.update(\.changes, recompute: false) { list in
            let old: [(Int, String, String, ChangeRecord.State)] = [
                (1, "set_plan_status", "Plan „Laufen im Sommer“ starten", .declined), (9, "log_meal", "Mittagessen: Linsensuppe, 430 kcal", .expired),
            ]
            for (days, id, summary, state) in old {
                list.put(ChangeRecord(id: UUID(), date: now.addingTimeInterval(Double(-days) * 86_400), source: ownAI, actionID: id, summary: summary, state: state))
            }
        }
        _ = await actions.run("log_drink", ["kind": "water", "amount": 300], from: .rules)
        _ = await actions.run("set_journal_entry", ["tag_id": "mood", "date": .string(today.description), "value": 4], from: .assistant)
        _ = await actions.run("log_workout", ["kind": "running", "date": .string(today.adding(-1).description), "time": "07:30", "minutes": 45, "effort": 6], from: ownAI)
        if case .done(let coffee) = await actions.run("log_drink", ["kind": "caffeine", "amount": 80], from: .assistant) { _ = await actions.undo(coffee.id) }
        let bowl: JSONValue = ["name": "Haferbrei mit Beeren", "grams": 320, "kcal": 110, "protein": 4.5, "carbs": 16, "fat": 2.8, "fiber": 2, "sugar": .null, "saturatedFat": .null, "salt": .null]
        _ = await actions.run("log_meal", ["items": [bowl], "slot": "breakfast"], from: ownAI)
        // Danach selbst geändert: „Rückgängig“ fragt dann nach.
        model.update(\.journal, recompute: false) { list in for i in list.indices where list[i].day == today && list[i].tagID == "mood" { list[i].value = 2 } }
        let sauce: JSONValue = ["name": "Apfelmus", "grams": 100, "kcal": 60, "protein": 0, "carbs": 14, "fat": 0]
        if case .waiting(let asked) = await actions.run("log_meal", ["items": [sauce], "slot": "snack"], from: .assistant), case .done = await actions.accept(asked.id) {
            await showFailure(asked.id)
        }
        if let arguments = planArguments() { _ = await actions.run("change_plan", arguments, from: .assistant) }
        // Danach selbst geändert: Eine Zeile der Vorschau ist dadurch strittig.
        if let plan = model.activePlan, let week = plan.weekIndex(for: today), let unit = plan.weeks[week + 1].last { change(unit.id, in: plan.id) }
    }

    /// So steht es da, wenn die Schreibrechte in Apple Health inzwischen fehlen. Im Demo-Modus kommt das nicht vor.
    private func showFailure(_ id: UUID) async {
        let text = "Das ließ sich in Apple Health nicht löschen. \(HealthProblem.writeDenied("Mahlzeiten", isChange: true).localizedDescription)"
        model.update(\.changes, recompute: false) { list in if let i = list.firstIndex(where: { $0.id == id }) { list[i].note = text } }
    }

    private func change(_ unitID: UUID, in planID: UUID) {
        model.update(\.plans, recompute: false) { plans in
            guard let p = plans.firstIndex(where: { $0.id == planID }) else { return }
            for w in plans[p].weeks.indices {
                for u in plans[p].weeks[w].indices where plans[p].weeks[w][u].id == unitID { plans[p].weeks[w][u].targetMinutes += 10 }
            }
        }
    }

    /// Erste Einheit der nächsten Woche verschieben, letzte kürzen, eine neue dazu.
    private func planArguments() -> JSONValue? {
        guard let plan = model.activePlan, let current = plan.weekIndex(for: .today), plan.weeks.indices.contains(current + 1),
              let first = plan.weeks[current + 1].first, let last = plan.weeks[current + 1].last, first.id != last.id else { return nil }
        let week = JSONValue.number(Double(current + 2))
        let move: JSONValue = ["type": "move", "unit_id": .string(first.id.uuidString), "revision": .string(first.revision(week: current + 2)), "week": week, "weekday": 7]
        let shorten: JSONValue = ["type": "update", "unit_id": .string(last.id.uuidString), "revision": .string(last.revision(week: current + 2)), "minutes": 30]
        let add: JSONValue = ["type": "add", "week": week, "weekday": 4, "title": "Lockerer Spaziergang", "kind": "walking", "minutes": 40]
        return ["plan_id": .string(plan.id.uuidString), "edits": [move, shorten, add]]
    }
}
#endif
