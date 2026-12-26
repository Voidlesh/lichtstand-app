import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Wörter der App bleiben, was sie sind, auch wenn eine verbundene KI fast dasselbe schreibt oder eine andere App denselben Sport kennt.
@MainActor @Suite struct HerkunftAppWorteTests {
    /// Jeder Name, den Lichtstand einem Training aus Apple Health gibt, steht so in Übersicht und Rückfrage.
    @Test func namenAusAppleHealth() throws {
        let names = NamedSport.allCases.map(\.rawValue)
        #expect(names.count >= 35)
        var world = planWorld(), record = DayRecord(day: lastDay)
        record.workouts = names.enumerated().map { index, name in
            Workout(kind: .other, start: at(lastDay, 6 + Double(index) / 6), end: at(lastDay, 6 + Double(index) / 6 + 0.1), title: name)
        }
        world.records[lastDay] = record
        let overview = world.get("get_overview").string, foreign = ForeignTexts(world.own, workouts: record.workouts)
        for name in names {
            #expect(overview.contains("\"title\":\"\(name)\""), "\(name) in der Übersicht")
            let hint = Briefing(id: "x", topic: .load, title: "Anstrengung fehlt", text: "Für „\(name)“ gibt es keinen Puls.", date: world.now)
            #expect(CoachQuestion(about: hint, tags: world.own.tags, foreign: foreign).text.contains("Für „\(name)“ gibt"), "\(name) in der Rückfrage")
        }
    }

    /// Schreibt eine verbundene KI „Laufen!“ oder „-“, bleiben eigene Einträge eigen: beim Lesen, in der Übersicht, in Rückfragen und beim Sichern.
    @Test(arguments: ["Laufen!", "Laufen 🏃", "laufen.", "-", "– / –", "Boxen 🥊"]) func fastEinWortDerApp(_ text: String) async throws {
        let matrix = HerkunftMatrixTests(), word = text.hasPrefix("Boxen") ? "Boxen" : "Laufen"
        var world = HerkunftMatrixTests.world(.note, "Matte", isFromAI: false)
        // Von der KI ist nur das Ziel des Entwurfs. Alles andere heißt von selbst so.
        world.own.plans[1].goal = text; world.own.plans[1].mark(since: nil) { $0 == text }
        world.own.plans[0].weeks[1][1].title = word; world.own.plans[0].weeks[0][0].title = word; world.own.routines[0].name = word
        let run = Workout(kind: .running, start: at(lastDay, 7), end: at(lastDay, 8), title: word)
        var record = DayRecord(day: lastDay)
        record.workouts = [run]; world.records[lastDay] = record
        for call in HerkunftMatrixTests.calls(world) where call.0 != "get_calendar" {
            let answer = try await matrix.answer(call, world)
            // Beim Lesen der Pläne steht das Ziel wirklich da.
            if text.lowercased().hasPrefix(word.lowercased()), call.0 == "get_plans" { #expect(answer.isForeign, "\(text) steht in get_plans"); continue }
            #expect(!answer.isForeign, "\(text) in \(call.0) \(call.1.string): \(answer.text.prefix(400))")
        }
        let overview = world.get("get_overview").string
        #expect(overview.contains("\"title\":\"\(word)\"") && !overview.contains("verbundenen KI"))
        let hint = Briefing(id: "x", topic: .load, title: "Anstrengung fehlt", text: "Für „\(word)“ gibt es keinen Puls.", date: world.now)
        #expect(CoachQuestion(about: hint, tags: world.own.tags, foreign: ForeignTexts(world.own, workouts: [run])).text.contains("Für „\(word)“ gibt"))
        var data = UserData(own: world.own)
        data.change(\.manualWorkouts) { $0.append(Workout(kind: .running, start: at(lastDay, 9), end: at(lastDay, 10), title: word, isManual: true)) }
        #expect(data.own.manualWorkouts.last?.textsFromAI == nil)
    }
}
