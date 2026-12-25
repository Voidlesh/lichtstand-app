import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Jede Antwort passt zu der Form in `Vertrag/aktionen.json`. Der Server lehnt alles andere ab, und ein Gespräch hinge dann fest.
@Suite struct FormenTests {
    /// Ungeprüfte Antworten: `ActionReader.run` würde eine falsche schon durch einen Fehler ersetzen.
    private func check(_ context: ReadContext, _ world: String) {
        for spec in ActionCatalog.all where spec.kind == .read && spec.id != "get_changes" {
            let hasPeriod = spec.schema.fields.contains { $0.name == "from" }
            let calls: [JSONValue] = switch spec.id {
            case "show_chart": ChartMetric.allCases.flatMap { metric in [7, 92].map { period($0).with("metric", .string(metric.rawValue)) } }
            case "suggest_research": [question(spec, days: 7)]
            case "get_calendar": [1, 7, 14].map(period)
            case _ where hasPeriod: [1, 7, 31, 32, 92].map(period)
            case "search_exercises": ["Kniebeuge", "Eigene", "gibt es nicht", "o"].map { ["query": .string($0)] }
            case "get_strength": [[:]] + context.sessions.flatMap(\.blocks).prefix(3).map { ["exercise_id": .string($0.exerciseID)] }.filter { (try? spec.schema.check($0)) != nil }
            default: [[:]]
            }
            for channel in ActionSpec.Channel.allCases {
                for call in calls {
                    let place = "\(world), \(spec.id), \(channel), \(call.string)"
                    do { expect(try ActionReader.answer(spec.id, call, channel, context), fits: spec.id, place) } catch ActionFailure.notFound { continue } catch ActionFailure.closed where context.isDemo && spec.id == "get_calendar" { continue } catch { Issue.record("\(place): \(error)") }
                }
            }
        }
        for area in ShareArea.allCases {
            var one = context
            one.shared = [area]
            for channel in ActionSpec.Channel.allCases {
                do { expect(try ActionReader.answer("get_overview", [:], channel, one), fits: "get_overview", "\(world), nur \(area)") } catch { Issue.record("\(error)") }
            }
            do { try AreaExport.form(area).check(AreaExport.data(area, in: context)) } catch { Issue.record("\(world), Export \(area): \(error)") }
        }
    }

    @Test func gefuellt() { check(World.shared.read, "gefüllt") }

    @Test func leer() { check(World(own: UserCollections(), records: [:]).read, "leer") }

    @Test func beispielModus() {
        let world = World.shared
        check(ReadContext(world.own, Settled(), records: world.records, output: world.output, completed: [], now: world.now, calendar: berlin, isDemo: true), "Beispiel")
    }

    /// Lange und leere Namen, Bildzeichen aus vielen Codepunkten, fremde Kennungen.
    @Test func schraegeEingaben() {
        var world = World.shared
        let names = [String(repeating: "👨‍👩‍👧‍👦", count: 60), " \n\u{202E} ", String(repeating: "ä", count: 300), "Zeile\nzwei\t\u{0}"]
        func name(_ index: Int) -> String { names[index % names.count] }
        for i in world.own.meals.indices { world.own.meals[i].food.name = name(i) }
        for i in world.own.routines.indices { world.own.routines[i].name = name(i) }
        for i in world.own.plans.indices {
            world.own.plans[i].name = name(i); world.own.plans[i].goal = name(i + 2)
            for w in world.own.plans[i].weeks.indices { for u in world.own.plans[i].weeks[w].indices { world.own.plans[i].weeks[w][u].title = name(u) } }
        }
        for day in world.records.keys { for i in world.records[day]?.workouts.indices ?? 0..<0 { world.records[day]?.workouts[i].title = name(i) } }
        for (index, id) in ["custom-\(UUID())", "custom-kurz", "Fremde Kennung", "custom-\(UUID())\n", "custom-\(UUID())"].enumerated() {
            world.own.tags.append(JournalTag(id: id, name: name(index), symbol: "book", input: .amount(unit: name(index), step: 1), isCustom: true, isShared: true))
            world.own.journal.append(JournalEntry(day: lastDay, tagID: id, value: index == 4 ? .nan : 1))
        }
        for (index, id) in ["eigen-\(UUID().uuidString)", "Böse Übung", "eigen-\(UUID().uuidString)"].enumerated() {
            world.own.customExercises.append(Exercise(id: id, name: index == 0 ? "Eigene \(name(0))" : index == 1 ? "Eigene Übung" : name(1), primary: [.chest], equipment: .other))
            let block = ExerciseBlock(exerciseID: id, sets: [StrengthSet(weightKg: 20, reps: 5, done: true)])
            world.own.sessions.append(StrengthSession(title: name(index), start: at(lastDay, 10), end: at(lastDay, 11), blocks: [block]))
            world.own.routines[0].blocks.append(block)
        }
        world.compute()
        let context = world.read
        check(context, "schräg")
        #expect(world.get("get_journal", period(7), .mcp)["tags"]?.items?.count == DefaultTags.all.count + 2)
        #expect(!world.get("get_strength").string.contains("Böse") && !world.get("get_plans").string.contains("Böse"))
    }

    @Test func fehlerPassenZurForm() throws {
        let long = String(repeating: "lang ", count: 400)
        for failure in [ActionFailure.unknown, .invalid(.both(long)), .invalid(.both(" \n")), .notShared, .notFound(.both(long)), .conflict(.both("x\ny")), .tooOld, .broken] {
            try ActionFailure.form.check(failure.reply)
        }
    }

    @Test func jedeAktionHatEineForm() {
        #expect(ActionCatalog.all.filter { $0.result == nil }.map(\.id) == ["get_changes"])
        for spec in ActionCatalog.all { if let result = spec.result { #expect(result.json["additionalProperties"] == false, "\(spec.id)") } }
    }

    @Test func kennungen() {
        let uuid = "0F1E2D3C-4B5A-4978-8796-A5B4C3D2E1F0"
        for (form, good, bad) in [
            (IDForm.object, ["0f1e2d3c", uuid, uuid.lowercased()], ["0f1e2d3", "0f1e2d3c4", "0f1e2d3g", "0f1e2d3c\n", uuid + "0", ""]),
            (.revision, ["0f1e2d3c"], [uuid, "0F1E2D3C"]),
            (.tag, ["mood", "illness", "custom-" + uuid], ["periode", "custom-", "custom-lesen", uuid, "mood ", "mood\n", "xmood"]),
            (.exercise, ["barbell-back-squat", "plank", "eigen-" + uuid], ["Böse", "eigen-" + uuid + "x", "a b", "-a", "a-", "plank\n"]),
            (.memory, ["m1", "m7", "m120"], ["m0", "m07", "7", "M7", "m", "m7\n", "m-1", "m1234567890"]),
        ] {
            for text in good { #expect(form.fits(text), "\(form) \(text)") }
            for text in bad { #expect(!form.fits(text), "\(form) \(text)") }
        }
        #expect(ExerciseLibrary.all.allSatisfy { IDForm.exercise.fits($0.id) } && DefaultTags.all.allSatisfy { IDForm.tag.fits($0.id) })
    }

    @Test func ersteNachrichtHatUebersichtUndEndetMitDerFrage() throws {
        let question = try #require(CoachQuestion(typed: "Wie war mein Tag?").outgoing)
        let texts = opening(question, World.shared).compactMap { $0["text"]?.text }
        #expect(texts.count == 3 && texts.last == "Wie war mein Tag?" && texts.first == "[Stand: Mittwoch, 17.06.2026, 19:00 Uhr]")
        #expect(try JSONValue(data: Data(texts[1].utf8)) == World.shared.get("get_overview"))
    }
}

/// Die Antwort passt zur Form, und ein zusätzliches Feld an irgendeiner Stelle passt nicht mehr.
func expect(_ value: JSONValue, fits id: String, _ place: String) {
    guard let form = ActionCatalog.find(id)?.result else { Issue.record("\(id) hat keine Form"); return }
    do { try form.check(value) } catch { Issue.record("\(place): \(error)") }
    for wrong in value.withExtraField { #expect(throws: ActionFailure.self, "\(place): zusätzliches Feld bleibt unbemerkt") { try form.check(wrong) } }
}

private extension JSONValue {
    /// Je Objekt darin eine Fassung mit einem fremden Feld. In Listen reicht das erste Element.
    var withExtraField: [JSONValue] {
        if let fields { return [with("fremd", 1)] + fields.flatMap { key, value in value.withExtraField.map { with(key, $0) } } }
        guard let items, let first = items.first else { return [] }
        return first.withExtraField.map { .array([$0] + items.dropFirst()) }
    }
}
