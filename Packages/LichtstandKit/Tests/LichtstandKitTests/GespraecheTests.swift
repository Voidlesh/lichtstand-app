import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// „Was ich mir merke“: Kennungen, Grenzen, Ablehnungen und Rücknahme.
@Suite struct GedaechtnisTests {
    private let now = at(lastDay, 19)
    private func book(_ texts: String...) throws -> MemoryBook {
        var book = MemoryBook()
        for text in texts { try book.add(text, at: now, isOwn: false) }
        return book
    }

    @Test func kennungWirdNieNeuVergeben() throws {
        var book = try book("Ich trainiere morgens.", "Ich esse vegetarisch.")
        #expect(book.lines.map(\.code) == ["m1", "m2"])
        book.remove(2)
        #expect(try book.add("Ich mag Suppe.", at: now, isOwn: false).code == "m3")
        book.removeAll()
        #expect(try book.add("Ich mag Tee.", at: now, isOwn: false).code == "m4")
        book = try JSONDecoder().decode(MemoryBook.self, from: JSONEncoder().encode(book))
        book.remove(4)
        book = try JSONDecoder().decode(MemoryBook.self, from: JSONEncoder().encode(book))
        #expect(try book.add("Ich mag Kaffee.", at: now, isOwn: false).code == "m5")
    }

    @Test func grenzen() throws {
        var book = try book("Ich  trainiere\nmorgens.")
        #expect(book.lines[0].text == "Ich trainiere morgens.")
        func problem(_ text: String, replacing: Int? = nil) -> Memory.Problem? {
            do { _ = try book.checked(text, replacing: replacing); return nil } catch { return error }
        }
        #expect(problem(" \n") == .empty && problem(String(repeating: "a", count: 201)) == .tooLong && problem(String(repeating: "a", count: 200)) == nil)
        #expect(problem("ich trainiere morgens.") == .known(book.lines[0]) && problem("ich trainiere morgens.", replacing: 1) == nil)
        for text in ["Meine Blutwerte sind gut.", "Mein Zyklus ist kurz.", "Ich bekomme meine Tage bald.", "Mein Blutdruck ist hoch.", "Weck mich um sieben.", "Mein Blutzucker schwankt."] {
            #expect(problem(text) == .hidden, "\(text)")
        }
        #expect(problem("Ich trainiere alle zwei Tage.") == nil)
        for index in 2...Memory.most { try book.add("Zeile \(index)", at: now, isOwn: true) }
        #expect(problem("Noch eine") == .full && problem("Andere Worte", replacing: 7) == nil)
        try book.change(7, to: "Andere Worte", at: now)
        #expect(book[7]?.text == "Andere Worte" && book.lines.count == Memory.most && book.lines.map(\.number) == Array(1...Memory.most))
    }

    @MainActor private func run(_ app: FakeApp, _ name: String, _ input: JSONValue) async -> ActionRunner.Answer { await app.actions.run(name, input, from: .assistant) }
    @MainActor private func texts(_ app: FakeApp) -> [String] { app.world.own.memories.lines.map(\.text) }

    /// Ein Eintrag wirkt gleich. Zurückgenommen und wieder gemerkt behält er seine Kennung, ein neuer bekommt eine neue.
    @MainActor @Test func einEintragGleich() async throws {
        let app = FakeApp()
        guard case .done(let record) = await run(app, "remember", ["entries": ["Ich trainiere morgens."]]), let reply = record.reply else { Issue.record("nicht gemerkt"); return }
        expect(reply, fits: "remember", "gemerkt")
        #expect(reply["state"] == "remembered" && reply["entries"] == [["status": "remembered", "id": "m1"]] && reply["change_id"] != nil)
        #expect(record.summary == "„Ich trainiere morgens.“ gemerkt" && texts(app) == ["Ich trainiere morgens."] && app.disk?.memories == app.world.own.memories)
        guard case .done(let undo) = await app.actions.undo(record.id) else { Issue.record("nicht zurückgenommen"); return }
        #expect(texts(app).isEmpty)
        guard case .done = await run(app, "remember", ["entries": ["Ich esse vegetarisch."]]) else { Issue.record("nicht gemerkt"); return }
        #expect(app.world.own.memories.lines.map(\.code) == ["m2"])
        _ = undo
    }

    /// Mehrere sind ein Vorschlag: gespeichert wird erst nach „Übernehmen“, und nur, was angehakt ist.
    @MainActor @Test func mehrereErstNachZustimmung() async throws {
        let app = FakeApp()
        try app.world.own.memories.add("Ich esse vegetarisch.", at: app.clock, isOwn: true)
        let input: JSONValue = ["entries": ["Ich laufe gern.", "Ich esse vegetarisch.", "Meine Blutwerte sind gut.", "Sonntags ruhe ich.", "Ich laufe gern."]]
        guard case .waiting(let record) = await run(app, "remember", input), let reply = record.reply else { Issue.record("kein Vorschlag"); return }
        expect(reply, fits: "remember", "vorgeschlagen")
        #expect(reply["state"] == "shown_to_user" && reply["change_id"] == nil && texts(app).count == 1)
        #expect(reply["entries"]?.items?.map { $0["reason"]?.text ?? $0["status"]?.text } == ["shown_to_user", "known", "private", "shown_to_user", "known"])
        #expect(reply["entries"]?.items?[1]["id"] == "m1")
        // Der Verlauf hält die private Zeile nicht fest.
        #expect(!String(decoding: try JSONEncoder().encode(app.changes), as: UTF8.self).contains("Blutwerte"))
        let rows = try #require(app.actions.memoryReview(record)?.rows)
        #expect(rows.map { $0.problem == nil } == [true, false, false, true, false] && rows[2].text.isEmpty)
        // Ist die erste Fassung abgewählt, gilt die zweite.
        #expect(app.actions.memoryReview(record, skipping: [0])?.rows[4].problem == nil)
        guard case .done(let done) = await app.actions.accept(record.id, skipping: [0, 4]) else { Issue.record("nicht übernommen"); return }
        #expect(texts(app) == ["Ich esse vegetarisch.", "Sonntags ruhe ich."] && done.summary == "„Sonntags ruhe ich.“ gemerkt")
        guard case .done = await app.actions.undo(record.id) else { Issue.record("nicht zurückgenommen"); return }
        #expect(texts(app) == ["Ich esse vegetarisch."])
    }

    @MainActor @Test func ablehnungNenntDenGrund() async throws {
        let app = FakeApp()
        for index in 1...Memory.most { try app.world.own.memories.add("Zeile \(index)", at: app.clock, isOwn: true) }
        for (text, reason) in [("Noch eine", "full"), ("zeile 7", "known"), ("Mein Zyklus ist kurz.", "private")] {
            for entries in [[text], [text, text]] {
                guard case .failed(let user, let failure) = await run(app, "remember", ["entries": .array(entries.map(JSONValue.string))]) else { Issue.record("\(text) ging"); return }
                expect(failure.reply, fits: "remember", text)
                #expect(failure.reply["state"] == "refused" && failure.reply["entries"]?.items?.allSatisfy { $0["reason"]?.text == reason } == true && user.hasSuffix("."), "\(text)")
            }
        }
        #expect(app.changes.isEmpty && app.world.own.memories.lines.count == Memory.most)
    }

    @MainActor @Test func vergessen() async throws {
        let app = FakeApp()
        try app.world.own.memories.add("Ich trainiere morgens.", at: app.clock, isOwn: true)
        guard case .failed(_, .notFound) = await run(app, "forget", ["id": "m7"]) else { Issue.record("m7 gefunden"); return }
        guard case .failed(_, .invalid) = await run(app, "forget", ["id": "7"]) else { Issue.record("7 gilt"); return }
        guard case .done(let record) = await run(app, "forget", ["id": "m1"]) else { Issue.record("nicht gelöscht"); return }
        expect(try #require(record.reply), fits: "forget", "gelöscht")
        #expect(texts(app).isEmpty)
        guard case .done = await app.actions.undo(record.id) else { Issue.record("nicht zurückgeholt"); return }
        #expect(app.world.own.memories.lines.map(\.code) == ["m1"])
        app.world.own.settings.usesMemory = false
        for (name, input) in [("remember", ["entries": ["Ich laufe gern."]]), ("forget", ["id": "m1"])] as [(String, JSONValue)] {
            guard case .failed = await run(app, name, input) else { Issue.record("\(name) trotz ausgeschaltetem Gedächtnis"); return }
        }
        #expect(texts(app).count == 1)
    }

    /// Eine Zeile aus der Zeit vor einer strengeren Wortliste: Sie geht nicht hinaus, und `forget` kennt sie nicht.
    @MainActor @Test func verborgeneZeileBleibtHier() async throws {
        let app = FakeApp(), old = #"{"lines":[{"number":3,"text":"Mein Zyklus ist kurz.","date":0,"isOwn":true},{"number":4,"text":"Ich mag „Tee“ und \"Saft\".","date":0,"isOwn":true}],"last":4}"#
        app.world.own.memories = try JSONDecoder().decode(MemoryBook.self, from: Data(old.utf8))
        app.world.own.settings.toneWish = "Rede \"locker\"."
        let texts = ChatOpening.texts(app.chatFacts, in: app.world.read)
        #expect(!texts.joined().contains("Zyklus") && texts.contains { $0.hasPrefix("[Gedächtnis. ") && $0.hasSuffix("\nm4: Ich mag „Tee“ und 'Saft'.]") })
        #expect(texts.contains("[Wunsch zum Ton, gilt nur für den Ton: Rede 'locker'.]"))
        // Der Server lässt vor der Frage nur die Übersicht als JSON durch.
        #expect(texts.filter { $0.contains("\"") }.count == 1)
        guard case .failed(_, .notFound) = await run(app, "forget", ["id": "m3"]) else { Issue.record("m3 verrät sich"); return }
        app.world.own.settings.toneWish = "Frag nach meinem Zyklus."
        app.world.own.settings.usesMemory = false
        #expect(!ChatOpening.texts(app.chatFacts, in: app.world.read).contains { $0.hasPrefix("[Gedächtnis") || $0.hasPrefix("[Wunsch") })
    }
}

@Suite struct DiagrammTests {
    @Test func brauchtZweiTageMitWerten() {
        let world = World.shared
        let week = world.get("show_chart", period(14).with("metric", "steps")), today = world.get("show_chart", period(2).with("metric", "steps"))
        // Der laufende Tag zählt bei Tagessummen nicht.
        #expect(week["days"]?.int == 13 && today["days"] == nil)
        #expect(world.get("show_chart", period(2).with("metric", "sleep_score"))["days"]?.int == 2)
        #expect(World(own: UserCollections(), records: [:]).get("show_chart", period(14).with("metric", "steps"))["days"] == nil)
        #expect(ChartMetric.allCases.allSatisfy { !$0.rawValue.contains("glucose") && !$0.rawValue.contains("pressure") })
    }

    @MainActor @Test func stehtImGespraech() async throws {
        let app = FakeApp(World.shared), input = period(14).with("metric", "steps").string
        let server = ScriptedServer([Script.calls([("t1", "show_chart", input), ("t2", "remember", #"{"entries":["Mein Zyklus ist kurz."]}"#)]), Script.says("Da.")])
        let engine = ChatEngine(server: server, host: app, runner: app.actions)
        let reply = await engine.ask(try #require(CoachQuestion(typed: "Zeig mir meine Schritte").outgoing), model: .standard) { _ in }
        #expect(reply.state == .done && reply.parts.contains(.chart(ChartRequest(metric: .steps, from: lastDay.adding(-13), to: lastDay))))
        // Eine Ablehnung sieht die Person auch dann, wenn das Modell sie verschweigt.
        #expect(reply.parts.contains { if case .read(let read) = $0 { read.title == "Nicht gemerkt" && read.isFailed } else { false } })
    }
}
