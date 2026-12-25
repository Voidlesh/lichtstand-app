import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Was ein Mensch bei einer Ablehnung liest: deutsch, ohne Feldnamen und Kennungen aus dem Katalog.
@Suite struct AblehnungTests {
    /// Alle Felder des Katalogs mit Pfad, auch in Listen und Varianten.
    private static let fields: [(path: String, schema: ActionSchema)] = ActionCatalog.all.flatMap { nested($0.schema, "") }
    private static func nested(_ schema: ActionSchema, _ path: String) -> [(path: String, schema: ActionSchema)] {
        func inside(_ fields: [ActionSchema.Field]) -> [(path: String, schema: ActionSchema)] {
            fields.flatMap { field in
                let path = path.isEmpty ? field.name : path + "." + field.name
                return [(path: path, schema: field.schema)] + nested(field.schema, path)
            }
        }
        switch schema {
        case .object(let fields): return inside(fields)
        case .list(let item, _, _): return nested(item, path + "[0]")
        case .nullable(let schema): return nested(schema, path)
        case .oneOf(_, let variants): return variants.flatMap { inside($0.fields) }
        default: return []
        }
    }
    /// Wörter, die nur eine KI kennen muss: Feldnamen, Aktionen, Auswahlwerte.
    private static let codes: Set<String> = {
        var words = Set(ActionCatalog.all.map(\.id)).union(["true", "false", "null", "Feld", "Felder", "Argumente"])
        for (path, schema) in fields {
            words.insert(String(path.split(separator: ".").last!))
            if case .choice(let values) = schema { words.formUnion(values) }
            if case .list(.oneOf(let key, let variants), _, _) = schema { words.insert(key); words.formUnion(variants.map(\.name)) }
        }
        return words
    }()

    private func check(_ text: String?, _ place: String) {
        guard let text else { Issue.record("\(place): keine Ablehnung"); return }
        let words = text.split { !$0.isLetter && !$0.isNumber && $0 != "_" }.map(String.init)
        #expect(Self.codes.isDisjoint(with: words) && !text.contains("_") && !text.contains("[") && !text.contains("JJJJ"), "\(place): \(text)")
        #expect(text.hasSuffix(".") && text.count > 10, "\(place): \(text)")
    }

    /// Werte, die das Feld ablehnen muss: falscher Typ und je Grenze einer darüber und darunter.
    private func wrong(_ schema: ActionSchema) -> [JSONValue] {
        let type: JSONValue = ["falsch": true]
        switch schema {
        case .text(let max): return [type, "", "a\nb"] + (max.map { [.string(String(repeating: "a", count: $0 + 1))] } ?? [])
        case .id, .choice, .date, .time: return [type, "falsch!"]
        case .boolean: return [type]
        case .number(let low, let high): return [type] + [low.map { $0 - 1 }, high.map { $0 + 1 }].compactMap { $0.map(JSONValue.number) }
        case .integer(let low, let high): return [type, 1.5] + [low.map { $0 - 1 }, high.map { $0 + 1 }].compactMap { $0.map { .number(Double($0)) } }
        case .list(let item, let low, let high):
            var values: [JSONValue] = [type]
            if low > 0 { values.append([]) }
            if let high { values.append(.array(Array(repeating: 1, count: high + 1))) }
            if case .oneOf = item { values.append([["type": "falsch"]]) }
            return values
        case .object: return ["falsch", ["falsch": 1]]
        case .nullable(let schema): return wrong(schema)
        case .oneOf: return ["falsch"]
        }
    }

    @Test func jedesFeldHatEinenDeutschenNamen() {
        let names = Set(Self.fields.map { String($0.path.split(separator: ".").last!) })
        #expect(names.subtracting(FieldName.names.keys).isEmpty && names.count > 40)
        #expect(FieldName.names.allSatisfy { $0.key != $0.value && !$0.value.isEmpty })
    }

    @Test func jedeGrenzeInAlltagssprache() {
        for (path, schema) in Self.fields {
            for value in wrong(schema) {
                var failure: ActionFailure?
                do { try schema.check(value, at: path) } catch { failure = error as? ActionFailure }
                check(failure?.userText, "\(path) = \(value.string.prefix(40))")
            }
        }
        for spec in ActionCatalog.all {
            for value in ["Text", ["fremd": 1]] as [JSONValue] {
                var failure: ActionFailure?
                do { try spec.schema.check(value) } catch { failure = error as? ActionFailure }
                check(failure?.userText, spec.id)
            }
        }
    }

    /// Wartet ein Vorschlag zu lange, ist der Plan oft schon weg oder sein Beginn vorbei. Dann steht da, was los ist und was hilft.
    @Test func liegengebliebenerVorschlag() {
        let world = planWorld(), nobody = JSONValue.string(UUID().uuidString), start = JSONValue.string(lastDay.monday.adding(-7).description)
        func text(_ id: String, _ arguments: JSONValue) -> String? { ActionEngine.plan(id, arguments, channel: .assistant, in: world.edit()).failure?.userText }
        #expect(text("set_plan_status", ["plan_id": nobody, "status": "paused"]) == "Diesen Plan gibt es nicht mehr.")
        #expect(text("undo_change", ["change_id": nobody]) == "Diese Änderung gibt es nicht mehr.")
        let late = text("create_plan", ["name": "Neu", "start": start, "weeks": [["units": [["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]]]]])
        #expect(late?.hasSuffix("Bitte lass dir einen neuen Vorschlag machen.") == true)
    }

    /// Ablehnungen, die erst beim Rechnen auffallen: Koffein, Tag, Uhrzeit, Journal, Essen, Training, Routine und Pläne.
    @Test func auchBeimRechnenInAlltagssprache() {
        let world = planWorld(), today = lastDay, running = world.own.plans[0], unit = running.weeks[2][0]
        let tomorrow = JSONValue.string(today.adding(1).description), old = JSONValue.string(today.adding(-31).description), now = JSONValue.string(today.description)
        let monday = JSONValue.string(today.monday.description), planID = JSONValue.string(running.id.uuidString), nobody = JSONValue.string(UUID().uuidString)
        let food: JSONValue = ["name": "Brei", "grams": 100, "kcal": 5, "protein": 5, "carbs": 5, "fat": 90]
        let lift: JSONValue = ["exercise_id": "barbell-back-squat", "sets": 3, "rest_seconds": 60]
        let session: JSONValue = ["weekday": 1, "title": "Lauf", "kind": "running", "minutes": 30]
        let known: JSONValue = ["type": "remove", "unit_id": .string(unit.id.uuidString), "revision": .string(unit.revision(week: 3))]
        let past = running.weeks[0][0]
        func edit(_ edits: JSONValue...) -> JSONValue { ["plan_id": planID, "edits": .array(edits)] }
        func create(_ start: JSONValue, _ weeks: JSONValue...) -> JSONValue { ["name": "Neu", "start": start, "weeks": .array(weeks)] }
        let calls: [(String, JSONValue)] = [
            ("log_drink", ["kind": "caffeine", "amount": 900]), ("log_drink", ["kind": "water", "amount": 200, "date": tomorrow]), ("log_drink", ["kind": "water", "amount": 200, "date": old]),
            ("log_drink", ["kind": "water", "amount": 200, "time": "23:59"]), ("log_meal", ["items": [food], "slot": "lunch"]),
            ("set_journal_entry", ["tag_id": "mood", "date": now, "value": 6]), ("set_journal_entry", ["tag_id": "sauna", "date": now, "value": 3]),
            ("set_journal_entry", ["tag_id": .string("custom-" + UUID().uuidString), "date": now, "value": 1]), ("set_journal_entry", ["tag_id": "sauna", "date": now, "value": .null]),
            ("log_workout", ["kind": "running", "date": now, "time": "18:59", "minutes": 60]),
            ("save_routine", ["name": "Beine", "blocks": [lift.with("exercise_id", "gibt-es-nicht").with("reps", 5)]]), ("save_routine", ["name": "Beine", "blocks": [lift.with("seconds", 30)]]),
            ("save_routine", ["name": "Beine", "blocks": [lift.with("exercise_id", "plank").with("reps", 5)]]), ("save_routine", ["id": nobody, "name": "Beine", "blocks": [lift.with("reps", 5)]]),
            ("create_plan", create(now, ["units": [session]])), ("create_plan", create(.string(today.monday.adding(-7).description), ["units": [session]])),
            ("create_plan", create(.string(today.monday.adding(371).description), ["units": [session]])), ("create_plan", create(monday, ["units": []])),
            ("create_plan", create(monday, ["repeat": [3], "units": [session]])), ("create_plan", create(monday, ["repeat": [2], "units": [session]], ["repeat": [2], "units": [session]])),
            ("change_plan", ["plan_id": nobody, "edits": [known]]), ("change_plan", edit(known, known)), ("change_plan", edit(known.with("revision", "00000000"))),
            ("change_plan", edit(known.with("unit_id", nobody))), ("change_plan", edit(known.with("type", "update"))), ("change_plan", edit(["type": "rename"])),
            ("change_plan", edit(known.with("type", "move").with("week", 9).with("weekday", 1))), ("change_plan", edit(["type": "remove_week", "week": 1])),
            ("change_plan", edit(known.with("unit_id", .string(past.id.uuidString)).with("revision", .string(past.revision(week: 1))))),
            ("set_plan_status", ["plan_id": planID, "status": "active"]), ("set_plan_status", ["plan_id": .string(world.own.plans[1].id.uuidString), "status": "paused"]),
            ("undo_change", ["change_id": nobody]), ("gibt_es_nicht", [:]),
        ]
        for (id, arguments) in calls {
            check(ActionEngine.plan(id, arguments, channel: .assistant, in: world.edit()).failure?.userText, "\(id) \(arguments.string.prefix(160))")
        }
        for (from, to) in [(today, today.adding(-1)), (today.adding(1), today.adding(2)), (today.adding(-200), today)] {
            let failure = ActionReader.run("get_sleep", ["from": .string(from.description), "to": .string(to.description)], channel: .assistant, in: world.read).failure
            check(failure?.userText, "Zeitraum \(from) bis \(to)")
        }
    }
}
