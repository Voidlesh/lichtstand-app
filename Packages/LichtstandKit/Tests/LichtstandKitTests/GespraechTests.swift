import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Nachgestellter Server für das Gespräch: antwortet der Reihe nach und merkt sich jede Anfrage.
final class ScriptedServer: ChatServer, @unchecked Sendable {
    enum Step { case stream(String), problem(ServerProblem), hang }
    private let lock = NSLock()
    private var steps: [Step], sent: [ServerCall] = []
    /// Läuft, sobald eine Anfrage ankommt.
    var onCall: (@Sendable () -> Void)?
    init(_ steps: [Step]) { self.steps = steps }

    var calls: [ServerCall] { lock.withLock { sent } }
    var bodies: [JSONValue] { calls.compactMap(\.content) }

    func open(_ call: ServerCall) async throws -> AsyncThrowingStream<Data, any Error> {
        let step = lock.withLock { () -> Step in sent.append(call); return steps.isEmpty ? .problem(ServerProblem(.unavailable)) : steps.removeFirst() }
        onCall?()
        switch step {
        case .problem(let problem): throw problem
        case .stream(let text): return pieces(Data(text.utf8))
        case .hang: return AsyncThrowingStream { _ in }
        }
    }
}

func pieces(_ data: Data, seed: UInt64 = 7) -> AsyncThrowingStream<Data, any Error> {
    AsyncThrowingStream { continuation in
        for piece in chopped(data, seed: seed) { continuation.yield(piece) }
        continuation.finish()
    }
}
/// Zerlegt in zufällige Stücke von 1 bis 40 Byte, bei gleichem `seed` immer gleich.
func chopped(_ data: Data, seed: UInt64) -> [Data] {
    var state = seed, rest = data[...], result: [Data] = []
    while !rest.isEmpty {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let count = min(Int(state >> 33) % 40 + 1, rest.count)
        result.append(Data(rest.prefix(count))); rest = rest.dropFirst(count)
    }
    return result
}

/// Baut Ströme wie der Server.
enum Script {
    static func block(_ index: Int, _ value: JSONValue, _ deltas: [JSONValue], isClosed: Bool = true) -> String {
        event("content_block_start", ["type": "content_block_start", "index": .number(Double(index)), "content_block": value])
            + deltas.map { event("content_block_delta", ["type": "content_block_delta", "index": .number(Double(index)), "delta": $0]) }.joined()
            + (isClosed ? event("content_block_stop", ["type": "content_block_stop", "index": .number(Double(index))]) : "")
    }
    static func event(_ name: String, _ data: JSONValue) -> String { "event: \(name)\ndata: \(data.string)\n\n" }
    static func text(_ index: Int, _ text: String) -> String { block(index, ["type": "text", "text": ""], [["type": "text_delta", "text": .string(text)]]) }
    static func thinking(_ index: Int, _ text: String) -> String {
        block(index, ["type": "thinking", "thinking": "", "signature": ""], [["type": "thinking_delta", "thinking": .string(text)], ["type": "signature_delta", "signature": "U2lnbmF0dXI="]])
    }
    static func tool(_ index: Int, _ id: String, _ name: String, _ input: String) -> String {
        let half = input.index(input.startIndex, offsetBy: input.count / 2)
        return block(index, ["type": "tool_use", "id": .string(id), "name": .string(name), "input": [:]],
                     [["type": "input_json_delta", "partial_json": .string(String(input[..<half]))], ["type": "input_json_delta", "partial_json": .string(String(input[half...]))]])
    }
    static func answer(_ blocks: [String], _ stop: String, revision: String = "2.1") -> ScriptedServer.Step {
        .stream(": start\n\n" + event("message_start", ["type": "message_start", "message": ["role": "assistant"]]) + blocks.joined()
            + event("message_delta", ["type": "message_delta", "delta": ["stop_reason": .string(stop)]]) + event("message_stop", ["type": "message_stop"])
            + event("lichtstand", ["type": "done", "revision": .string(revision), "quota": ["used": 0.42, "resets_at": "2026-06-21T22:00:00Z"]]))
    }
    static func says(_ text: String) -> ScriptedServer.Step { answer([thinking(0, "Kurz überlegt."), self.text(1, text)], "end_turn") }
    static func calls(_ tools: [(String, String, String)]) -> ScriptedServer.Step {
        answer([thinking(0, "Ich sehe nach.")] + tools.enumerated().map { tool($0 + 1, $1.0, $1.1, $1.2) }, "tool_use")
    }
    static let sleep = #"{"from":"2026-06-15","to":"2026-06-17"}"#
}

@Suite struct StromTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Vertrag/beispiele").standardizedFileURL
    private func file(_ name: String) throws -> Data { try Data(contentsOf: Self.folder.appendingPathComponent(name)) }
    private func read(_ chunks: [Data]) -> Result<ServerAnswer, ServerProblem> {
        var reader = AnswerReader()
        for chunk in chunks { _ = reader.take(chunk) }
        do { return .success(try reader.finish()) } catch { return .failure(error as? ServerProblem ?? ServerProblem(.internal)) }
    }

    /// Jeder Beispielstrom, am Stück und in vielen zufälligen Zerlegungen, auch mit den Zeilenenden anderer Systeme.
    @Test func beispielstroeme() throws {
        let expected: [String: Result<ServerAnswer.Stop, ServerProblem>] = [
            "strom-text.sse": .success(.finished), "strom-werkzeug.sse": .success(.tools), "strom-zwei-werkzeuge.sse": .success(.tools), "strom-eintragen.sse": .success(.tools),
            "strom-diagramm.sse": .success(.tools), "strom-merken.sse": .success(.tools), "strom-vorschlagen.sse": .success(.tools), "strom-kalender.sse": .success(.tools),
            "strom-ablehnung.sse": .success(.refused), "strom-zu-lang.sse": .success(.cut), "strom-schema-verletzt.sse": .success(.schemaFailed),
            "strom-abgerissen.sse": .failure(ServerProblem(.interrupted)), "strom-ueberlastet.sse": .failure(ServerProblem(.overloaded)), "strom-zeitlimit.sse": .failure(ServerProblem(.timeout)),
        ]
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasPrefix("strom-") }
        #expect(Set(names) == Set(expected.keys))
        for name in names {
            let data = try file(name), whole = read([data])
            #expect(whole.map(\.stop) == expected[name], "\(name)")
            for seed in 1...40 { #expect(read(chopped(data, seed: UInt64(seed))) == whole, "\(name), Zerlegung \(seed)") }
            let windows = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: "\r\n").utf8)
            #expect(read(chopped(windows, seed: 3)) == whole, "\(name) mit CRLF")
        }
    }

    @Test func bloeckeBleibenVollstaendig() throws {
        let answer = try read([try file("strom-werkzeug.sse")]).get()
        #expect(answer.content.map { $0["type"]?.text } == ["thinking", "text", "tool_use"])
        #expect(answer.content[0] == ["type": "thinking", "thinking": "Ich lese zuerst die Nächte dieser Woche.", "signature": "RXJmdW5kZW5lcyBCZWlzcGllbA=="])
        #expect(answer.calls == [ToolCall(id: "toolu_beispiel_1", name: "get_sleep", input: ["from": "2026-06-15", "to": "2026-06-17"])])
        #expect(answer.revision == "3.1" && answer.quota?.percent == 12)
    }

    /// Ein Abriss an jeder Stelle: nie eine gültige Antwort.
    @Test func abrissAnJederStelle() throws {
        let data = try file("strom-eintragen.sse")
        for end in stride(from: 0, to: data.count - 1, by: 7) { #expect(read([data.prefix(end)]) == .failure(ServerProblem(.interrupted)), "nach \(end) Byte") }
    }

    @Test func kaputteEingabeWirdNieAusgefuehrt() throws {
        for input in [#"{"kind": "water", "amount": 30"#, "[1, 2]", "nein"] {
            guard case .stream(let text) = Script.calls([("a", "log_drink", input)]) else { return }
            #expect(try read([Data(text.utf8)]).get().stop == .schemaFailed, "\(input)")
        }
        guard case .stream(let open) = Script.answer([Script.tool(0, "a", "log_drink", "{}")], "end_turn") else { return }
        #expect(try read([Data(open.utf8)]).get().stop == .schemaFailed)
    }
}

/// Hält die App bis zum Ende des Tests, so wie in der App das Gespräch seinen Wirt.
@MainActor private final class Kept { var hosts: [AnyObject] = [] }

@MainActor @Suite struct GespraechTests {
    private let kept = Kept()
    private func question(_ text: String) throws -> OutgoingText { try #require(CoachQuestion(typed: text).outgoing) }
    private func engine(_ steps: [ScriptedServer.Step], _ given: FakeApp? = nil, patience: Duration = .seconds(60)) -> (ChatEngine, ScriptedServer, FakeApp) {
        let server = ScriptedServer(steps), app = given ?? FakeApp(World.shared)
        kept.hosts.append(app)
        return (ChatEngine(server: server, host: app, runner: app.actions, patience: patience), server, app)
    }

    /// Dieselben Regeln wie `checkQuestion` im Server.
    private func check(_ server: ScriptedServer, _ place: SourceLocation = #_sourceLocation) {
        for body in server.bodies {
            #expect(Set((body.fields ?? [:]).keys).isSubset(of: ["kind", "contract", "model", "persona", "messages", "revision"]), sourceLocation: place)
            let messages = body["messages"]?.items ?? [], roles = messages.map { $0["role"]?.text }
            #expect(roles == messages.indices.map { $0 % 2 == 0 ? "user" : "assistant" } && roles.count % 2 == 1, "\(roles)", sourceLocation: place)
            for (index, message) in messages.enumerated() {
                let blocks = message["content"]?.items ?? []
                #expect(!blocks.isEmpty, sourceLocation: place)
                for block in blocks where block["type"] == "tool_use" {
                    let name = block["name"]?.text ?? ""
                    #expect(ActionCatalog.find(name)?.channels.contains(.assistant) == true, "Der Server kennt „\(name)“ nicht", sourceLocation: place)
                }
                let calls = index == 0 ? [] : (messages[index - 1]["content"]?.items ?? []).filter { $0["type"] == "tool_use" && message["role"] == "user" }
                let results = blocks.filter { $0["type"] == "tool_result" }
                #expect(results.map { $0["tool_use_id"] } == calls.map { $0["id"] }, "Jeder Aufruf hat genau ein Ergebnis", sourceLocation: place)
                #expect(Array(blocks.prefix(results.count)) == results, "Ergebnisse stehen vorn", sourceLocation: place)
                for (call, result) in zip(calls, results) {
                    let id = call["name"]?.text ?? "", value = (try? JSONValue(data: Data((result["content"]?.text ?? "").utf8))) ?? .null
                    let form = result["is_error"]?.flag == true ? ActionFailure.form : ActionCatalog.find(id)?.result
                    #expect(throws: Never.self, "\(id): \(value.string)", sourceLocation: place) { try form?.check(value) }
                }
            }
        }
    }
    /// Jede Anfrage beginnt genau mit der davor.
    private func onlyGrows(_ server: ScriptedServer) -> Bool {
        let all = server.bodies.map { $0["messages"]?.items ?? [] }
        return zip(all, all.dropFirst()).allSatisfy { Array($1.prefix($0.count)) == $0 }
    }

    @Test func dreiWerkzeugrunden() async throws {
        let (engine, server, app) = engine([
            Script.calls([("t1", "get_sleep", Script.sleep), ("t2", "get_recovery", Script.sleep)]),
            Script.calls([("t3", "log_drink", #"{"kind":"water","amount":300}"#), ("t4", "get_overview", "{}")]),
            Script.calls([("t5", "get_plans", "{}")]), Script.says("Du hast gut geschlafen."), Script.says("Gern."),
        ])
        var states: [ChatReply.State] = []
        let reply = await engine.ask(try question("Wie habe ich geschlafen?"), model: .thorough) { states.append($0.state) }
        #expect(reply.state == .done && reply.text == "Du hast gut geschlafen.")
        let shown = reply.parts.map { part in switch part { case .read(let read): read.title; case .change: "Änderung"; case .text: "Text"; case .chart: "Diagramm"; case .research: "Suche" } }
        #expect(shown == ["Schlaf der letzten 3 Tage gelesen", "Erholung der letzten 3 Tage gelesen", "Änderung", "Übersicht von heute gelesen", "Trainingspläne und Routinen gelesen", "Text"], "\(shown)")
        #expect(app.drinks.count == 1 && states.contains(.thinking) && states.contains(.writing))
        #expect(engine.quota?.percent == 42)
        let before = engine.log.wire
        _ = await engine.ask(try question("Danke!"), model: .thorough) { _ in }
        #expect(server.calls.count == 5 && onlyGrows(server) && Array(engine.log.wire.prefix(before.count)) == before)
        check(server)
        #expect(server.bodies.first?["revision"] == nil && server.bodies.dropFirst().allSatisfy { $0["revision"] == "2.1" && $0["model"] == "thorough" })
    }

    /// Ein Name, den es nicht gibt oder den nur eine eigene KI benutzen darf, käme im Verlauf nie durch den Server. Die ganze Antwort
    /// fällt weg, auch gültige Aufrufe daneben, und das Modell bekommt einen zweiten Versuch.
    @Test func unbekanntesWerkzeugKommtNieInDenVerlauf() async throws {
        let hidden = ActionCatalog.all.first { !$0.channels.contains(.assistant) }?.id ?? "gibt_es_nicht"
        for name in ["gibt_es_nicht", hidden] {
            let wrong = Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#), ("t2", name, "{}")])
            let (engine, server, app) = engine([wrong, Script.says("Gern."), wrong, wrong, Script.says("Ja.")])
            #expect(await engine.ask(try question("Trag Wasser ein"), model: .standard) { _ in }.state == .done && app.drinks.isEmpty)
            let failed = await engine.ask(try question("Noch mal"), model: .standard) { _ in }
            #expect(failed.state == .failed(ServerProblem(.schemaFailed), isTorn: false) && failed.parts.isEmpty && app.drinks.isEmpty)
            #expect(await engine.ask(try question("Und jetzt?"), model: .standard) { _ in }.state == .done && server.calls.count == 5)
            check(server)
        }
    }

    /// „Geschrieben, bevor du das zurückgenommen hast“ stimmt nur, wenn es der Nutzer war und der Text davor entstand.
    @Test func ueberholterText() async throws {
        for (isByUser, expected) in [(true, ChatReply.Outdated.undone), (false, .undoneByAssistant)] {
            let app = FakeApp()
            guard case .done(let entry) = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: .assistant) else { Issue.record("nicht eingetragen"); return }
            #expect(ChatReply.outdated([.change(entry.id), .text("Steht drin.")], at: 1, changes: app.changes) == nil)
            let answer = isByUser ? await app.actions.undo(entry.id) : await app.actions.run("undo_change", ["change_id": .string(entry.id.uuidString)], from: .assistant)
            guard case .done(let undo) = answer else { Issue.record("nicht zurückgenommen"); return }
            // Eingetragen, geschrieben, zurückgenommen, wieder geschrieben: Nur der erste Text ist überholt.
            let parts: [ChatReply.Part] = [.change(entry.id), .text("Steht drin."), .change(undo.id), .text("Ich habe es korrigiert.")]
            #expect(ChatReply.outdated(parts, at: 1, changes: app.changes) == expected)
            #expect(ChatReply.outdated(parts, at: 3, changes: app.changes) == (isByUser ? .undone : nil))
            #expect(ChatReply.outdated([.text("Moment."), .change(entry.id)], at: 0, changes: app.changes) == nil)
        }
        let app = FakeApp()
        guard case .waiting(let plan) = await app.actions.run("set_plan_status", ["plan_id": .string(app.world.own.plans[0].id.uuidString), "status": "paused"], from: .assistant) else { Issue.record("wartet nicht"); return }
        let parts: [ChatReply.Part] = [.change(plan.id), .text("Schau ihn dir an.")]
        #expect(ChatReply.outdated(parts, at: 1, changes: app.changes) == nil)
        await app.actions.decline(plan.id)
        #expect(ChatReply.outdated(parts, at: 1, changes: app.changes) == .decided)
    }

    /// Wird ein Eintrag abgelehnt, liest Claude Feldnamen und Grenzen, ein Mensch den Satz ohne sie.
    @Test func ablehnungInZweiFassungen() async throws {
        let (engine, server, app) = engine([Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300,"date":"2099-01-01"}"#)]), Script.says("Das liegt in der Zukunft.")])
        let reply = await engine.ask(try question("Trag für 2099 Wasser ein"), model: .standard) { _ in }
        #expect(reply.state == .done && reply.effects(in: app.changes).isEmpty && app.drinks.isEmpty)
        let sent = server.bodies.last?.string ?? "", human = "Der Tag liegt in der Zukunft."
        #expect(sent.contains("Feld date liegt in der Zukunft") && !sent.contains(human), "\(sent)")
        guard case .failed(let shown, let failure) = await app.actions.run("log_drink", ["kind": "water", "amount": 300, "date": "2099-01-01"], from: .rules) else { Issue.record("nicht abgelehnt"); return }
        #expect(shown == human && failure.reply.string.contains("Feld date"))
    }

    // MARK: Neues Gespräch

    /// Eingetragen, dann endet das Gespräch: Die Frage kommt nicht zurück ins Feld, sonst stünde das Wasser doppelt da.
    @Test func neuesGespraechTraegtNichtsDoppeltEin() async throws {
        for code in [ServerProblem.Code.conversationTooLong, .invalidRequest] {
            let (engine, _, app) = engine([Script.says("Gern."), Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#)]), .problem(ServerProblem(code))])
            let first = await engine.ask(try question("Hallo"), model: .standard) { _ in }
            let text = "Wie war mein Schlaf? Und trag 300 ml Wasser ein."
            let failed = await engine.ask(try question(text), model: .standard) { _ in }
            #expect(failed.state == .failed(ServerProblem(code), isTorn: false) && app.drinks.count == 1)
            let restart = ChatRestart(question: text, reply: failed, earlier: [first], changes: app.changes, isTooLong: code == .conversationTooLong, plan: .normal)
            #expect(restart.draft.isEmpty && restart.note == "Schon erledigt: „300 ml Wasser eingetragen“. Frag nur noch nach dem, was fehlt.", "\(restart)")
            #expect((restart.carry?.text == "Gern.") == (code == .conversationTooLong))
            // Zurückgenommen ist die Frage wieder offen.
            guard case .done = await app.actions.undo(try #require(app.changes.first).id) else { Issue.record("nicht zurückgenommen"); return }
            let undone = ChatRestart(question: text, reply: failed, earlier: [], changes: app.changes, isTooLong: false, plan: .normal)
            #expect(undone == ChatRestart(question: text, reply: nil, earlier: [], changes: [], isTooLong: false, plan: .normal) && undone.draft == text && undone.note == nil)
        }
    }

    @Test func wartenderVorschlagSperrtDieFrageAuch() async throws {
        let meal = #"{"items":[{"name":"Porridge","grams":250,"kcal":120,"protein":5,"carbs":18,"fat":3}],"slot":"breakfast"}"#
        let (engine, _, app) = engine([Script.calls([("t1", "log_meal", meal)]), .problem(ServerProblem(.conversationTooLong))])
        let failed = await engine.ask(try question("Ich hatte Porridge"), model: .standard) { _ in }
        let restart = ChatRestart(question: "Ich hatte Porridge", reply: failed, earlier: [], changes: app.changes, isTooLong: true, plan: .normal)
        #expect(restart.draft.isEmpty && restart.carry == nil && restart.note?.hasPrefix("Wartet in den Einstellungen") == true, "\(restart)")
    }

    /// Was Claude geschrieben hat, löst nie die Notfallantwort aus: Geprüft wird nur die Frage, hinaus geht beides.
    @Test func kurzfassungBleibtGetrennt() async throws {
        let (engine, server, _) = engine([Script.says("Bei **Schmerzen** hör auf. " + String(repeating: "Lauf locker. ", count: 40)), Script.says("Ja.")])
        let reply = await engine.ask(try question("Hallo"), model: .standard) { _ in }
        let carry = try #require(ChatRestart(question: "Und morgen?", reply: nil, earlier: [reply], changes: [], isTooLong: true, plan: .normal).carry)
        #expect(carry.text.hasPrefix("Bei Schmerzen hör auf.") && carry.text.count <= 302 && carry.text.hasSuffix(" …"))
        let asked = CoachQuestion(typed: "Und morgen?")
        #expect(QuestionTopic.priority(asked.text, calendarOn: false) == nil)
        _ = await engine.ask(try #require(asked.outgoing).following(carry, in: .normal, sharing: []), model: .standard) { _ in }
        #expect(server.bodies.last?["messages"]?.items?.last?["content"]?.items?.last?["text"]?.text == "Zuletzt hast du geschrieben: „\(carry.text)“\nUnd morgen?")
        #expect(asked.outgoing?.following(nil, in: .normal, sharing: []) == asked.outgoing)
    }

    /// Nach dem Ende hält nichts mehr den Wirt fest, sonst bliebe der ganze Verlauf bis zum Ende der App im Speicher.
    @Test func gespraechGibtDenSpeicherFrei() async throws {
        @MainActor final class Host: ChatHost {
            let chatID = UUID(), app: FakeApp, server: ScriptedServer
            private(set) lazy var engine = ChatEngine(server: server, host: self, runner: app.actions)
            init(_ app: FakeApp, _ server: ScriptedServer) { self.app = app; self.server = server }
            let isConfidential = false
            var chatFacts: ChatFacts { app.chatFacts }
            func readContext() async throws -> ReadContext { try await app.readContext() }
            func appointments(in period: CalendarPeriod) async -> CalendarAnswer { await app.appointments(in: period) }
            var sharedCalendars: Set<String> { app.sharedCalendars }
        }
        weak var left: Host?
        let app = FakeApp(World.shared), asked = try question("Schlaf?")
        do {
            let host = Host(app, ScriptedServer([Script.calls([("t1", "get_sleep", Script.sleep)]), Script.says("Gut.")]))
            left = host
            #expect(await host.engine.ask(asked, model: .standard) { _ in }.state == .done)
        }
        #expect(left == nil)
    }

    // MARK: Zustimmung

    /// Was ein Block einer Anfrage enthält, in den Worten der Zustimmung. `nil`: Dafür gibt es keinen Satz.
    private func consent(_ block: JSONValue, _ role: String, isMeal: Bool = false, questions: Set<String>) -> Set<SharedWithClaude>? {
        let areas: Set<String> = ["sleep", "recovery", "load", "stress", "vitals", "nutrition", "body", "journal", "training"]
        guard role == "user" else { return [.talk] }
        switch block["type"]?.text {
        case "tool_result": return [.reads]
        case "image": return [isMeal ? .food : .photo]
        case "text":
            let text = block["text"]?.text ?? ""
            if questions.contains(text) { return [.talk] }
            if text.hasPrefix("[Hinweis der App: ") { return [.talk] }
            if CheckInRun.isLead(text) { return [.checkIns] }
            if text.hasPrefix("[Stand: ") { return [.day] }
            if text.hasPrefix("Schätze d") { return [.food] }
            if text.hasPrefix("[Gedächtnis. ") || text.hasPrefix("[Wunsch zum Ton, ") { return [.memory] }
            if text.hasPrefix("["), text.hasSuffix("]") {
                let parts = text.dropFirst().dropLast().components(separatedBy: ". ").map { part -> SharedWithClaude? in part.hasPrefix("Person: ") ? .person : part.hasPrefix("Zuletzt geöffnete Seite: ") ? .page : nil }
                return parts.contains(nil) ? nil : Set(parts.compactMap { $0 })
            }
            if let value = try? JSONValue(data: Data(text.utf8)), CardBrief(checked: value) != nil { return [.cards] }
            guard let value = try? JSONValue(data: Data(text.utf8)), Set((value.fields ?? [:]).keys) == ["as_of", "today", "is_demo", "areas"] else { return nil }
            return Set((value["areas"]?.fields ?? [:]).keys).isSubset(of: areas) ? [.day] : nil
        default: return nil
        }
    }

    /// Jeder Block einer fertigen Anfrage steht in der Zustimmung, und kein Satz der Zustimmung ist erfunden.
    @Test func zustimmungNenntJedenBlock() async throws {
        let given = FakeApp(World.shared)
        try given.world.own.memories.add("Ich trainiere morgens.", at: given.clock, isOwn: true)
        given.world.own.settings.toneWish = "Bitte kurz."
        let (engine, server, app) = engine([Script.calls([("t1", "get_sleep", Script.sleep), ("t2", "log_drink", #"{"kind":"water","amount":300}"#)]), Script.says("Gut."), Script.says("Ja."), Script.says("Gern."), Script.says("Suppe.")], given)
        let asked: Set<String> = ["Schlaf?", "Und morgen?", "Fass meine Woche zusammen.", "Was ist das?"]
        _ = await engine.ask(try question("Schlaf?"), model: .standard) { _ in }
        engine.note(AppHint(.undone, try #require(app.changes.first)))
        _ = await engine.ask(try question("Und morgen?"), model: .standard) { _ in }
        _ = await engine.ask(try #require(CoachQuestion(checkIn: "Fass meine Woche zusammen.", term: CheckIn.Term(day: lastDay.adding(-1), hour: 20, minute: 0)).outgoing), model: .standard) { _ in }
        let brief = try #require(CardBrief(given.world.read)), cards = try #require(ServerCall.cards(brief).content)
        // Das kleinste Bild, das als Foto durchgeht: Anfang, Größe 1 × 1, Bilddaten, Ende.
        let photo = OutgoingPhoto(Data([0xFF, 0xD8, 0xFF, 0xC0, 0, 11, 8, 0, 1, 0, 1, 1, 1, 0x11, 0, 0xFF, 0xDA, 0, 8, 1, 1, 0, 0, 63, 0, 0x12, 0xFF, 0xD9]))
        _ = await engine.ask(try #require(CoachQuestion(typed: "Was ist das?", over: nil, photo: photo).outgoing), model: .standard) { _ in }
        #expect(server.bodies.count == 5)
        let meals = [ServerCall.meal("Brot", photo: nil), ServerCall.meal("", photo: photo), ServerCall.meal("Brot", photo: photo)].compactMap { $0?.content }
        #expect(photo != nil && meals.count == 3)
        var named: Set<SharedWithClaude> = []
        for body in server.bodies + meals + [cards] {
            for message in body["messages"]?.items ?? [] {
                for block in message["content"]?.items ?? [] {
                    let found = consent(block, message["role"]?.text ?? "", isMeal: body["kind"]?.text == "meal", questions: asked)
                    #expect(found != nil, "Ohne Satz in der Zustimmung: \(block.string.prefix(200))")
                    named.formUnion(found ?? [])
                }
            }
        }
        // Die Recherche ist eine eigene Anfrage ohne Gespräch: neben Art und Fassung nur die Frage.
        #expect(ServerCall.research(try #require(ResearchQuestion("Hilft Magnesium?"))).content?.fields?.keys.sorted() == ["contract", "kind", "question"])
        named.insert(.research)
        #expect(named == Set(SharedWithClaude.allCases))
        for text in ["[Ort: Berlin]", "[Person: 40 Jahre. Ort: Berlin]", "Noch etwas", #"{"areas":{"lab":{}},"as_of":"","is_demo":false,"today":""}"#] {
            #expect(consent(["type": "text", "text": .string(text)], "user", questions: asked) == nil, "\(text)")
        }
        #expect(ShownPage.allCases.map(\.rawValue) == ["Heute", "Schlaf", "Erholung", "Belastung", "Stress", "Energie", "Vitalwerte", "Ernährung", "Tagebuch", "Training", "Körper"], "Seiten mit geschützten Werten und der Wecker bekommen keinen Fall")
    }

    /// Kein Netz, Abriss, Zeitgrenze: nichts im Verlauf, nichts ausgeführt, und der neue Versuch schickt dasselbe.
    @Test func abrissUndNeuerVersuch() async throws {
        guard case .stream(let whole) = Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#)]) else { return }
        let torn = String(whole.prefix(whole.count - 60))
        guard case .stream(let text) = Script.says("Dein Schlaf war gut.") else { return }
        let half = String(text.prefix(text.range(of: "event: message_delta")!.lowerBound.utf16Offset(in: text)))
        let (engine, server, app) = engine([.problem(ServerProblem(.offline)), .stream(torn), .stream(half), Script.says("Alles gut.")])
        let first = await engine.ask(try question("Trag 300 ml Wasser ein"), model: .standard) { _ in }
        #expect(first.state == .failed(ServerProblem(.offline), isTorn: false))
        let second = await engine.retry(model: .standard) { _ in }
        #expect(second.state == .failed(ServerProblem(.interrupted), isTorn: false) && app.drinks.isEmpty && app.changes.isEmpty)
        let third = await engine.retry(model: .standard) { _ in }
        #expect(third.state == .failed(ServerProblem(.interrupted), isTorn: true) && third.text == "Dein Schlaf war gut.")
        #expect(engine.log.wire.isEmpty)
        let last = await engine.retry(model: .standard) { _ in }
        #expect(last.state == .done && last.text == "Alles gut.")
        #expect(Set(server.bodies.map(\.string)).count == 1)
        check(server)
    }

    /// Fällt die Verbindung nach einem Eintrag aus, läuft er beim neuen Versuch nicht noch einmal.
    @Test func eintragLaeuftNurEinmal() async throws {
        let (engine, server, app) = engine([Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#)]), .problem(ServerProblem(.timeout)), Script.says("Eingetragen."), Script.says("Ja.")])
        let first = await engine.ask(try question("300 ml Wasser"), model: .standard) { _ in }
        #expect(first.state == .failed(ServerProblem(.timeout), isTorn: false) && first.parts.count == 1)
        // Statt es noch einmal zu versuchen, kommt eine andere Frage. Das offene Ergebnis geht mit.
        let next = await engine.ask(try question("Und jetzt?"), model: .standard) { _ in }
        #expect(next.state == .done && app.drinks.count == 1)
        check(server)
        #expect(onlyGrows(server) == false && server.bodies.last?["messages"]?.items?.last?["content"]?.items?.count == 3, "Ergebnis, neuer Stand, Frage")
    }

    /// Abgeschnitten, abgelehnt oder nicht zum Schema passend: Ein offener Aufruf läuft nie.
    @Test func offenesWerkzeugLaeuftNie() async throws {
        let drink = Script.tool(1, "t1", "log_drink", #"{"kind":"water","amount":300}"#)
        for (stop, code, requests) in [("max_tokens", ServerProblem.Code.cut, 1), ("refusal", .refused, 1), ("schema_enforcement_failed", .schemaFailed, 2), ("end_turn", .schemaFailed, 2)] {
            let (engine, server, app) = engine(Array(repeating: Script.answer([Script.text(0, "Ich trage"), drink], stop), count: 3))
            let reply = await engine.ask(try question("300 ml Wasser"), model: .standard) { _ in }
            #expect(reply.state == .failed(ServerProblem(code), isTorn: false), "\(stop): \(reply.state)")
            #expect(app.drinks.isEmpty && app.changes.isEmpty && engine.log.wire.isEmpty && server.calls.count == requests, "\(stop)")
            #expect(ServerProblem(code).remedies.contains(.withoutClaude))
            #expect(Set(server.bodies.map(\.string)).count == 1, "Die verworfene Antwort steht nicht im Verlauf")
        }
    }

    @Test func abgeschnittenerTextBleibtImVerlauf() async throws {
        let (engine, server, _) = engine([Script.answer([Script.text(0, "Sehr lang")], "max_tokens"), Script.says("Weiter.")])
        let reply = await engine.ask(try question("Erzähl"), model: .standard) { _ in }
        #expect(reply.state == .failed(ServerProblem(.cut), isTorn: false) && reply.text == "Sehr lang" && engine.log.wire.count == 2)
        _ = await engine.ask(try question("Weiter"), model: .standard) { _ in }
        check(server)
    }

    /// Eine abgelehnte Frage steckt die nächste nicht an, und ein Ergebnis von davor geht nicht verloren.
    @Test func ablehnungFaelltAusDemVerlauf() async throws {
        let (engine, server, _) = engine([Script.says("Hallo."), Script.calls([("t1", "get_sleep", Script.sleep)]), Script.answer([], "refusal"), Script.says("Gut.")])
        _ = await engine.ask(try question("Hallo"), model: .standard) { _ in }
        let before = engine.log.wire
        let refused = await engine.ask(try question("Etwas Verbotenes"), model: .standard) { _ in }
        #expect(refused.state == .failed(ServerProblem(.refused), isTorn: false) && engine.log.wire == before)
        _ = await engine.ask(try question("Wie war mein Schlaf?"), model: .standard) { _ in }
        #expect(server.bodies.last?.string.contains("Verbotenes") == false)
        check(server)
    }

    @Test func neueRegelnAufDemServer() async throws {
        let changed = ServerProblem(try JSONValue(data: Data(#"{"type":"error","code":"revision_changed","revision":"2.2"}"#.utf8)), status: 409)
        let (engine, server, _) = engine([Script.calls([("t1", "get_sleep", Script.sleep)]), .problem(changed), Script.says("Gut."), .problem(changed), .problem(changed)])
        let reply = await engine.ask(try question("Schlaf?"), model: .standard) { _ in }
        #expect(reply.state == .done && server.calls.count == 3 && reply.parts.count == 2)
        #expect(server.bodies[1].string.contains("signature") && !server.bodies[2].string.contains("signature") && server.bodies[2]["revision"] == "2.2")
        check(server)
        // Nur ein stiller Versuch, keine Schleife.
        let again = await engine.ask(try question("Und?"), model: .standard) { _ in }
        #expect(again.state == .failed(changed, isTorn: false) && server.calls.count == 5)
    }

    @Test func hoechstensAchtRunden() async throws {
        let (engine, server, _) = engine((0..<12).map { Script.calls([("t\($0)", "get_sleep", Script.sleep)]) } )
        let reply = await engine.ask(try question("Alles"), model: .standard) { _ in }
        #expect(reply.state == .failed(ServerProblem(.tooManySteps), isTorn: false) && reply.parts.count == 8 && server.calls.count == 9)
        _ = await engine.ask(try question("Nur gestern"), model: .standard) { _ in }
        check(server)
    }

    /// Mahlzeit und Plan warten. Das Modell erfährt sofort, dass die Karte da ist, und bei der nächsten Frage, was daraus wurde.
    @Test func vorschlagWartetUndHinweisKommtNach() async throws {
        let meal = #"{"items":[{"name":"Porridge","grams":250,"kcal":120,"protein":5,"carbs":18,"fat":3}],"slot":"breakfast"}"#
        let plan = "{\"name\":\"Laufplan\",\"start\":\"\(lastDay.monday)\",\"active\":true,\"weeks\":[{\"units\":[{\"weekday\":1,\"title\":\"Lauf\",\"kind\":\"running\",\"minutes\":30}]}]}"
        let (engine, server, app) = engine([Script.calls([("t1", "log_meal", meal), ("t2", "create_plan", plan)]), Script.says("Schau dir die Karten an."), Script.says("Prima."), Script.says("Ja.")], FakeApp(planWorld()))
        let before = app.editable
        let reply = await engine.ask(try question("Porridge und ein Plan"), model: .standard) { _ in }
        #expect(app.editable == before && app.changes.count == 2 && app.changes.allSatisfy { $0.state == .waiting })
        #expect(server.bodies[1].string.contains("shown_to_user") && !server.bodies[1].string.contains("Vorschlag"))
        let ids = reply.parts.compactMap { part -> UUID? in if case .change(let id) = part { id } else { nil } }
        #expect(ids.count == 2)
        guard case .done(let mealRecord) = await app.actions.accept(ids[0]), case .done(let planRecord) = await app.actions.accept(ids[1], asDraft: true) else { Issue.record("nicht übernommen"); return }
        #expect(app.world.own.plans.first { $0.name == "Laufplan" && $0.weeks.count == 1 }?.status == .draft && app.world.own.plans.contains { $0.status == .active })
        engine.note(AppHint(.accepted, mealRecord)); engine.note(AppHint(.savedAsDraft, planRecord))
        var other = mealRecord
        other.source = .rules
        engine.note(AppHint(.accepted, other))
        _ = await engine.ask(try question("Danke"), model: .standard) { _ in }
        let texts = server.bodies[2]["messages"]?.items?.last?["content"]?.items?.compactMap { $0["text"]?.text }
        #expect(texts == ["[Hinweis der App: Mahlzeit übernommen]", "[Hinweis der App: Plan als Entwurf gesichert]",
                           "[Stand: Mittwoch, 17.06.2026, 19:00 Uhr. Werte haben sich seit dem vorigen Stand geändert, lies sie neu nach.]", "Danke"])
        _ = await engine.ask(try question("Ok"), model: .standard) { _ in }
        #expect(server.bodies[3]["messages"]?.items?.last?["content"]?.items?.count == 1)
        check(server)
    }

    /// Auf der Prüfseite berichtigt: Eingetragen wird genau das Berichtigte, unter denselben Kennungen, und „Rückgängig“ nimmt alles zurück.
    @Test func berichtigteMahlzeit() async throws {
        let item = { (name: String) in "{\"name\":\"\(name)\",\"grams\":100,\"kcal\":120,\"protein\":5,\"carbs\":18,\"fat\":3}" }
        let (engine, _, app) = engine([Script.calls([("t1", "log_meal", "{\"items\":[\(item("Zwirbelbrei")),\(item("Zwirbelsaft"))],\"slot\":\"breakfast\"}")]), Script.says("Da.")])
        _ = await engine.ask(try question("Brei"), model: .standard) { _ in }
        let record = try #require(app.changes.first), food = Food(id: "own-1", name: "Eigener Brei", per100g: Nutrients(kcal: 200)), count = app.world.own.meals.count
        guard case .failed = await app.actions.accept(record.id, meals: []) else { Issue.record("leer übernommen"); return }
        #expect(app.state(record.id) == .waiting && app.world.own.meals.count == count)
        guard case .done(let done) = await app.actions.accept(record.id, meals: [MealEntry(date: app.clock, slot: .lunch, food: food, grams: 250)]) else { Issue.record("nicht übernommen"); return }
        #expect(done.summary == "Mittagessen: Eigener Brei, 500 kcal" && app.world.own.meals.count == count + 1 && app.meals[done.id]?.grams == 250)
        guard case .done = await app.actions.undo(done.id) else { Issue.record("nicht zurückgenommen"); return }
        #expect(app.world.own.meals.count == count && app.meals.isEmpty)
    }

    @Test func neuerTagUndLangePauseBekommenEinenStand() async throws {
        let (engine, server, app) = engine(Array(repeating: Script.says("Ja."), count: 5))
        func last() -> [String] { server.bodies.last?["messages"]?.items?.last?["content"]?.items?.compactMap { $0["text"]?.text } ?? [] }
        _ = await engine.ask(try question("Eins"), model: .standard) { _ in }
        #expect(last().first == "[Stand: Mittwoch, 17.06.2026, 19:00 Uhr. Werte von 18:42 Uhr.]" && last().last == "Eins" && last()[1].contains("Zuletzt geöffnete Seite: Schlaf"))
        app.world.now += 1800
        _ = await engine.ask(try question("Zwei"), model: .standard) { _ in }
        #expect(last() == ["Zwei"])
        app.world.now += 1801
        _ = await engine.ask(try question("Drei"), model: .standard) { _ in }
        #expect(last() == ["[Stand: Mittwoch, 17.06.2026, 20:00 Uhr. Werte von 19:42 Uhr.]", "Drei"])
        app.world.now = at(lastDay, 23.9)
        _ = await engine.ask(try question("Vier"), model: .standard) { _ in }
        app.world.now += 1200
        _ = await engine.ask(try question("Fünf"), model: .standard) { _ in }
        #expect(last().count == 2 && last()[0].contains("Donnerstag, 18.06.2026") && last()[0].contains("Werte von 17.06.2026, "), "\(last())")
        #expect(onlyGrows(server))
        check(server)
    }

    // MARK: Frische Werte

    private func texts(_ server: ScriptedServer) -> [String] { server.bodies.last?["messages"]?.items?.last?["content"]?.items?.compactMap { $0["text"]?.text } ?? [] }
    /// Wasser von heute in jeder Übersicht, die mit der letzten Anfrage hinausging, die vom Anfang zuerst.
    private func water(_ server: ScriptedServer) -> [Double] {
        var found: [Double] = []
        for message in server.bodies.last?["messages"]?.items ?? [] {
            for block in message["content"]?.items ?? [] {
                let text: String? = block["type"] == "tool_result" ? block["content"]?.text : block["text"]?.text
                guard let text, let value = try? JSONValue(data: Data(text.utf8)) else { continue }
                if let water = value["areas"]?["nutrition"]?["water_ml"]?.double { found.append(water) }
            }
        }
        return found
    }

    /// Eintragen und lesen, in derselben Antwort und in der Runde danach: Claude bekommt jedes Mal den Stand samt Eintrag.
    @Test func lesenGleichNachDemEintrag() async throws {
        let drink = #"{"kind":"water","amount":300}"#
        let (engine, server, _) = engine([Script.calls([("t1", "log_drink", drink), ("t2", "get_overview", "{}"), ("t3", "log_drink", drink)]), Script.calls([("t4", "get_overview", "{}")]), Script.says("Gern.")])
        #expect(await engine.ask(try question("Trag Wasser ein. Wie viel ist es heute?"), model: .standard) { _ in }.state == .done)
        let found = water(server), before = try #require(found.first)
        #expect(before > 0 && found == [before, before + 300, before + 600], "\(found)")
        check(server)
    }

    /// Zwischen zwei Fragen trägt jemand selbst etwas ein: Claude erfährt, dass die Übersicht vom Anfang nicht mehr gilt. Sonst nichts Neues.
    @Test func eintragNebenDemGespraech() async throws {
        let (engine, server, app) = engine(Array(repeating: Script.says("Ja."), count: 4))
        _ = await engine.ask(try question("Eins"), model: .standard) { _ in }
        app.world.now += 1200
        _ = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: .rules)
        _ = await engine.ask(try question("Zwei"), model: .standard) { _ in }
        #expect(texts(server) == ["[Stand: Mittwoch, 17.06.2026, 19:20 Uhr. Werte haben sich seit dem vorigen Stand geändert, lies sie neu nach.]", "Zwei"], "\(texts(server))")
        _ = await engine.ask(try question("Drei"), model: .standard) { _ in }
        #expect(texts(server) == ["Drei"])
        // Was Claude nicht lesen darf, verrät sich auch nicht über den Hinweis.
        app.world.own.journal.append(JournalEntry(day: lastDay, tagID: "pain", value: 1))
        _ = await engine.ask(try question("Vier"), model: .standard) { _ in }
        #expect(texts(server) == ["Vier"] && onlyGrows(server))
        check(server)
    }

    /// Auch was an anderen Tagen dazukommt oder sich ändert, macht das bisher Gelesene ungültig.
    @Test func aenderungAnAnderenTagen() async throws {
        let changed = "[Stand: Mittwoch, 17.06.2026, 19:00 Uhr. Werte haben sich seit dem vorigen Stand geändert, lies sie neu nach.]"
        let food = Food(id: "own-1", name: "Eigener Brei", per100g: Nutrients(kcal: 200)), yesterday = lastDay.adding(-1)
        let changes: [(String, (inout World) -> Void)] = [
            ("Essen gestern", { $0.own.meals.append(MealEntry(date: at(yesterday, 12), slot: .lunch, food: food, grams: 250)) }),
            ("Plan, anderer Wochentag", { $0.own.plans[0].weeks[2][1].targetMinutes = 45 }),
            ("Wasser gestern", { world in
                world.records[yesterday, default: DayRecord(day: yesterday)].waterMl = 900
                world.compute()
            }),
            ("Journal gestern", { $0.own.journal.append(JournalEntry(day: yesterday, tagID: "alcohol", value: 1)) }),
            ("Eigene Übung", { $0.own.customExercises.append(ExerciseLibrary.all[0]) }),
        ]
        let (engine, server, app) = engine(Array(repeating: Script.says("Ja."), count: changes.count * 2 + 3))
        _ = await engine.ask(try question("Eins"), model: .standard) { _ in }
        for (name, change) in changes {
            change(&app.world)
            _ = await engine.ask(try question("Und jetzt?"), model: .standard) { _ in }
            #expect(texts(server) == [changed, "Und jetzt?"], "\(name): \(texts(server))")
            _ = await engine.ask(try question("Danke"), model: .standard) { _ in }
            #expect(texts(server) == ["Danke"], "\(name)")
        }
        // Nicht freigegeben: Davon erfährt Claude auch über andere Tage nichts.
        app.world.own.tags.append(JournalTag(id: "tag-zwirbel", name: "Zwirbel", symbol: "tag", isCustom: true))
        app.world.own.journal += [JournalEntry(day: yesterday, tagID: "tag-zwirbel", value: 1), JournalEntry(day: yesterday, tagID: "pain", value: 1)]
        _ = await engine.ask(try question("Vier"), model: .standard) { _ in }
        #expect(texts(server) == ["Vier"], "\(texts(server))")
        // Über Mitternacht sagt das Datum allein nicht, dass gestern etwas nachgetragen wurde.
        app.world.now = at(lastDay.adding(1), 0.1)
        app.world.own.meals.append(MealEntry(date: at(lastDay, 12), slot: .lunch, food: food, grams: 100))
        _ = await engine.ask(try question("Fünf"), model: .standard) { _ in }
        #expect(texts(server).first?.contains("Donnerstag, 18.06.2026") == true && texts(server).first?.contains("Werte haben sich") == true, "\(texts(server))")
        #expect(onlyGrows(server))
        check(server)
    }

    /// Laborwerte, Zyklus, Blutdruck und Blutzucker, mitten im Gespräch eingetragen, oder ein Wecker gestellt: Claude erfährt nicht einmal, dass sich etwas geändert hat.
    @Test func geschuetztesLoestKeinenStandAus() async throws {
        let marker = LabMarker.own(name: "Kanarienwert", unit: "mg/dl"), yesterday = lastDay.adding(-1)
        let changes: [(String, (inout World) -> Void)] = [
            ("Zyklus eingeschaltet", { $0.own.settings.cycle.isOn = true }),
            ("Periode", { $0.own.cycle += [CycleEntry(day: lastDay, mark: .heavy), CycleEntry(day: yesterday, mark: .heavy)] }),
            ("Eigener Laborwert", { $0.own.labMarkers.append(marker) }),
            ("Befund", { $0.own.labResults += [LabResult(markerID: "ldl", day: lastDay, value: CanaryValue.lab.value, unit: "mg/dl"), LabResult(markerID: marker.id, day: yesterday, value: CanaryValue.lab.value, unit: "mg/dl")] }),
            ("Blutdruck und Blutzucker", { world in
                for day in [lastDay, yesterday] { world.records[day]?.markBlood(true) }
            }),
            ("Wecker gestellt", { $0.setAlarm(6, 7) }),
            ("Wecker verstellt", { $0.setAlarm(7, 53) }),
            ("Wecker ausgeschaltet", { $0.own.wakeAlarm.isOn = false }),
        ]
        let (engine, server, app) = engine(Array(repeating: Script.says("Ja."), count: changes.count + 1))
        _ = await engine.ask(try question("Eins"), model: .standard) { _ in }
        for (name, change) in changes {
            change(&app.world); app.world.compute()
            if name == "Wecker verstellt" { #expect(app.world.output.days[lastDay]?.sleep?.tonight.followsAlarm == true) }
            _ = await engine.ask(try question("Und jetzt?"), model: .standard) { _ in }
            #expect(texts(server) == ["Und jetzt?"], "\(name): \(texts(server))")
        }
        let sent = server.bodies.map(\.string).joined()
        for word in ["Kanarienwert", marker.id] + CanaryValue.allCases.flatMap(\.words) { #expect(!sent.contains(word), "\(word)") }
        check(server)
    }

    /// Fehlende Messwerte haben einen Grund, und Claude kennt ihn. Ist er behoben, erfährt Claude auch das.
    @Test func grundFehlenderWerte() async throws {
        let (engine, server, app) = engine(Array(repeating: Script.says("Ja."), count: 5))
        let note = "Fehlende Werte heißen nicht, dass nichts gemessen oder eingetragen wurde. Nenne diesen Grund.]"
        app.gap = .notLoaded
        _ = await engine.ask(try question("Eins"), model: .standard) { _ in }
        #expect(texts(server).first == "[Stand: Mittwoch, 17.06.2026, 19:00 Uhr. Die Messwerte aus Apple Health ließen sich nicht laden. " + note, "\(texts(server))")
        _ = await engine.ask(try question("Zwei"), model: .standard) { _ in }
        #expect(texts(server) == ["Zwei"])
        app.gap = .noAccess
        _ = await engine.ask(try question("Drei"), model: .standard) { _ in }
        #expect(texts(server).count == 2 && texts(server)[0].contains("Werte haben sich") && texts(server)[0].hasSuffix("Für Messwerte aus Apple Health fehlt noch der Zugriff. " + note), "\(texts(server))")
        app.gap = nil
        _ = await engine.ask(try question("Vier"), model: .standard) { _ in }
        #expect(texts(server).count == 2 && texts(server)[0].hasSuffix("geändert, lies sie neu nach.]"), "\(texts(server))")
        #expect(onlyGrows(server))
        check(server)
    }

    /// Kein Netz, selbst eingetragen, nochmal versucht: Die Frage geht mit den neuen Werten hinaus.
    @Test func neuerVersuchMitNeuenWerten() async throws {
        let sleep = Script.calls([("t1", "get_sleep", Script.sleep)])
        let (engine, server, app) = engine([.problem(ServerProblem(.offline)), sleep, .problem(ServerProblem(.offline)), Script.says("Gern.")])
        _ = await engine.ask(try question("Wie viel Wasser?"), model: .standard) { _ in }
        let before = try #require(water(server).first)
        _ = await app.actions.run("log_drink", ["kind": "water", "amount": 300], from: .rules)
        _ = await engine.retry(model: .standard) { _ in }
        #expect(water(server) == [before + 300] && server.bodies[1]["messages"]?.items?.count == 1)
        // Auch mitten in der Antwort, wenn schon etwas gelesen ist.
        _ = await app.actions.run("log_drink", ["kind": "water", "amount": 200], from: .rules)
        #expect(await engine.retry(model: .standard) { _ in }.state == .done)
        #expect(texts(server).count == 1 && texts(server)[0].contains("Werte haben sich"))
        check(server)
    }

    /// Die Rechnung wird nie fertig: Das Gespräch zeigt weiter, dass es arbeitet, und lässt sich trotzdem anhalten, vor der Frage und beim Lesen.
    @Test func anhaltenWaehrendGerechnetWird() async throws {
        let app = FakeApp(planWorld(), isSlow: true)
        let (engine, server, _) = engine([Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#), ("t2", "get_overview", "{}")]), Script.says("Gern."), Script.says("Ja.")], app)
        let asked = try question("Trag Wasser ein. Wie viel ist es heute?")
        var states: [ChatReply.State] = []
        let first = Task { @MainActor in await engine.ask(asked, model: .standard) { states.append($0.state) } }
        while app.drinks.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        while await app.gate.count == 0 { await Task.yield() }
        #expect(states.last == .thinking)
        first.cancel()
        let stopped = try #require(await inTime { await first.value }, "Beim Lesen lässt sich nicht anhalten")
        #expect(stopped.state == .stopped && stopped.effects(in: app.changes).count == 1 && server.calls.count == 1)
        let second = Task { @MainActor in await engine.ask(asked, model: .standard) { _ in } }
        try await Task.sleep(for: .milliseconds(20))
        second.cancel()
        #expect(await inTime { await second.value }?.state == .stopped && server.calls.count == 1, "Vor der Frage lässt sich nicht anhalten")
        await app.gate.open()
        #expect(await engine.ask(try question("Und jetzt?"), model: .standard) { _ in }.state == .done)
        check(server)
    }

    /// Apple Health antwortet nicht: Lesen endet nach der Frist, und Claude erfährt, dass die Werte fehlen, nicht „nichts eingetragen“.
    @Test func werteLadenNicht() async throws {
        let app = FakeApp(planWorld(), isSlow: true)
        let (engine, server, _) = engine([Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#), ("t2", "get_overview", "{}")]), Script.says("Die Werte sind gerade nicht geladen."), Script.says("Ja.")], app, patience: .milliseconds(200))
        let asked = try question("Trag Wasser ein. Wie viel ist es heute?")
        let reply = try #require(await inTime { await engine.ask(asked, model: .standard) { _ in } }, "Das Lesen wartet ohne Ende")
        #expect(reply.state == .done && app.drinks.count == 1)
        let results = server.bodies[1]["messages"]?.items?.last?["content"]?.items ?? []
        #expect(results.count == 2 && results.map { $0["is_error"]?.flag ?? false } == [false, true])
        #expect(results.last?.string.contains("gerade nicht geladen") == true)
        let read = reply.parts.compactMap { if case .read(let activity) = $0 { activity } else { nil } }
        #expect(read.map(\.title) == ["Übersicht von heute nicht gelesen"] && read.first?.lines.map(\.text) == ["Die Werte sind gerade nicht geladen."])
        // Schon vor der Frage: Nichts geht hinaus, und ein neuer Versuch klappt, sobald die Werte da sind.
        let second = try #require(await inTime { await engine.ask(asked, model: .standard) { _ in } }, "Die Frage wartet ohne Ende")
        #expect(second.state == .failed(ServerProblem(.notLoaded), isTorn: false) && server.calls.count == 2)
        await app.gate.open()
        _ = try await app.recalculation.settled()
        #expect(await engine.ask(asked, model: .standard) { _ in }.state == .done && server.calls.count == 3)
        check(server)
    }

    /// Frage A ging ohne Netz zurück ins Feld, für Frage B fehlen gerade die Werte: „Nochmal versuchen“ sendet B, nie A.
    @Test(arguments: [false, true]) func neuerVersuchSendetDieLetzteFrage(_ hasHistory: Bool) async throws {
        let app = FakeApp(planWorld())
        let (engine, server, _) = engine((hasHistory ? [Script.says("Hallo.")] : []) + [.problem(ServerProblem(.offline)), Script.says("Antwort auf B.")], app, patience: .milliseconds(200))
        if hasHistory { _ = await engine.ask(try question("Guten Morgen"), model: .standard) { _ in } }
        let a = await engine.ask(try question("Frage Apfel"), id: UUID(), model: .standard) { _ in }
        #expect(a.state == .failed(ServerProblem(.offline), isTorn: false))
        app.duringRead = { try? await Task.sleep(for: .seconds(5)) }
        let b = await engine.ask(try question("Frage Birne"), id: UUID(), model: .standard) { _ in }
        #expect(b.state == .failed(ServerProblem(.notLoaded), isTorn: false))
        app.duringRead = nil
        let again = await engine.retry(model: .standard) { _ in }
        let sent = server.bodies.last?.string ?? ""
        #expect(again.state == .done && sent.contains("Frage Birne") && !sent.contains("Frage Apfel"))
        #expect(!hasHistory || sent.contains("Guten Morgen"))
    }

    /// Nach leerem Kontingent sendet „Nochmal versuchen“ genau die Frage, die im Gespräch steht.
    @Test func nachDemKontingentGehtDieFrageHinaus() async throws {
        let app = FakeApp(planWorld()), id = UUID()
        let (engine, server, _) = engine([.problem(ServerProblem(.quotaUsed, resetsAt: Date().addingTimeInterval(600))), Script.says("Antwort auf A.")], app)
        let first = await engine.ask(try question("Frage Apfel"), id: id, model: .standard) { _ in }
        guard case .failed(let problem, _) = first.state else { Issue.record("\(first.state)"); return }
        #expect(problem.code == .quotaUsed && engine.openQuestion == id)
        let sent = server.bodies.count, again = await engine.retry(model: .standard) { _ in }
        #expect(again.state == .done && server.bodies.count == sent + 1 && server.bodies.last?.string.contains("Frage Apfel") == true)
    }

    /// Eine zurückgelegte Frage hinterlässt nichts, und was davor war, bleibt.
    @Test func zurueckgelegteFrageIstWeg() async throws {
        let app = FakeApp(planWorld()), first = UUID(), a = UUID(), b = UUID()
        let (engine, server, _) = engine([Script.says("Hallo."), .problem(ServerProblem(.offline)), .problem(ServerProblem(.overloaded)), Script.says("Antwort auf A.")], app, patience: .milliseconds(200))
        engine.withdraw()      // vor der ersten Frage folgenlos
        _ = await engine.ask(try question("Guten Morgen"), id: first, model: .standard) { _ in }
        let before = engine.record
        engine.withdraw()      // nach einer fertigen Antwort auch
        #expect(engine.record == before && before.wire.count == 2)
        _ = await engine.ask(try question("Frage Apfel"), id: a, model: .standard) { _ in }
        #expect(engine.openQuestion == a)
        engine.withdraw()
        #expect(engine.record == before && engine.openQuestion == nil)
        // A steht gescheitert im Gespräch, B geht zurück ins Feld: Offen ist wieder A.
        _ = await engine.ask(try question("Frage Apfel"), id: a, model: .standard) { _ in }
        app.duringRead = { try? await Task.sleep(for: .seconds(5)) }
        _ = await engine.ask(try question("Frage Birne"), id: b, model: .standard) { _ in }
        app.duringRead = nil
        #expect(engine.openQuestion == b)
        engine.withdraw()
        #expect(engine.openQuestion == a)
        let again = await engine.retry(model: .standard) { _ in }
        let sent = server.bodies.last?.string ?? ""
        #expect(again.state == .done && sent.contains("Frage Apfel") && !sent.contains("Frage Birne"))
    }

    /// Ein Vorschlag wartet im Gespräch, einer der eigenen KI daneben, und die nächste Frage kommt ohne Netz zurück: Beide warten unverändert weiter,
    /// der eigene lässt sich genau einmal übernehmen, und der fremde kommt in diesem Gespräch nicht vor.
    @Test func zurueckgelegteFrageNebenOffenenVorschlaegen() async throws {
        let app = FakeApp(planWorld()), plan = app.world.own.plans[0].id.uuidString
        var foreign = ChangeRecord(id: UUID(), date: app.clock, source: .connection(id: UUID(), name: "Claude"), actionID: "create_plan", summary: "Zwirbelplan", state: .waiting,
                                   arguments: ["name": "Zwirbelplan"])
        foreign.outside = .init()
        app.updateChanges { $0.put(foreign) }
        let (engine, server, _) = engine([Script.calls([("t1", "set_plan_status", "{\"plan_id\":\"\(plan)\",\"status\":\"paused\"}")]), Script.says("Schau es dir an."),
                                          .problem(ServerProblem(.offline)), Script.says("Gut.")], app)
        let first = await engine.ask(try question("Halte den Plan an"), id: UUID(), model: .standard) { _ in }
        let own = try #require(first.effects(in: app.changes).first), before = app.changes, record = engine.record
        #expect(first.state == .done && own.state == .waiting && first.effects(in: app.changes).count == 1 && before.count == 2)

        let failed = await engine.ask(try question("Frage Birne"), id: UUID(), model: .standard) { _ in }
        #expect(failed.state == .failed(ServerProblem(.offline), isTorn: false) && failed.effects(in: app.changes).isEmpty)
        let restart = ChatRestart(question: "Frage Birne", reply: failed, earlier: [first], changes: app.changes, isTooLong: false, plan: .normal)
        #expect(restart.draft == "Frage Birne" && restart.note == nil)
        engine.withdraw()
        #expect(app.changes == before && engine.record == record && engine.openQuestion == nil)

        guard case .done = await app.actions.accept(own.id) else { Issue.record("nicht übernommen"); return }
        #expect(app.state(own.id) == .applied && app.world.own.plans[0].status == .paused && app.changes.first { $0.id == foreign.id } == foreign)
        #expect(await engine.ask(try question("Frage Kirsche"), id: UUID(), model: .standard) { _ in }.state == .done)
        let sent = server.bodies.last?.string ?? ""
        #expect(sent.contains("Frage Kirsche") && !sent.contains("Frage Birne") && !server.bodies.contains { $0.string.contains("Zwirbelplan") })
        check(server)
    }

    /// Frage A hat etwas eingetragen, das Claude noch nicht bestätigt bekam. Kommt danach Frage B zurück, gehört das Ergebnis nicht zu ihr,
    /// geht aber mit der nächsten Frage hinaus.
    @Test func offenesBleibtBeiSeinerFrage() async throws {
        let app = FakeApp(planWorld())
        let (engine, server, _) = engine([Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#)]), Script.answer([], "end_turn"), .problem(ServerProblem(.offline)), Script.says("Gut.")], app)
        #expect(await engine.ask(try question("300 ml Wasser"), id: UUID(), model: .standard) { _ in }.state == .done)
        #expect(await engine.ask(try question("Frage Birne"), id: UUID(), model: .standard) { _ in }.state == .failed(ServerProblem(.offline), isTorn: false))
        engine.withdraw()
        #expect(engine.record.open.count == 1 && engine.record.midway == nil && engine.openQuestion == nil)
        #expect(await engine.ask(try question("Frage Kirsche"), id: UUID(), model: .standard) { _ in }.state == .done)
        let sent = server.bodies.last?.string ?? ""
        #expect(sent.contains("tool_result") && sent.contains("Frage Kirsche") && !sent.contains("Frage Birne") && app.drinks.count == 1)
        check(server)
    }

    @Test func abbrechen() async throws {
        let (engine, server, app) = engine([.hang, Script.calls([("t1", "log_drink", #"{"kind":"water","amount":300}"#)]), Script.says("Gut.")])
        let asked = try question("300 ml Wasser")
        let task = Task { @MainActor in await engine.ask(asked, model: .standard) { _ in } }
        server.onCall = { task.cancel() }
        #expect(await task.value.state == .stopped)
        // Während der Aufruf hereinkommt: Es wird nichts mehr eingetragen, und das Gespräch geht trotzdem weiter.
        server.onCall = nil
        let second = Task { @MainActor in
            await engine.retry(model: .standard) { reply in if reply.state == .thinking, server.calls.count == 2 { withUnsafeCurrentTask { $0?.cancel() } } }
        }
        #expect(await second.value.state == .stopped && app.drinks.isEmpty)
        let last = await engine.ask(try question("Doch nicht"), model: .standard) { _ in }
        #expect(last.state == .done)
        check(server)
    }

    // MARK: Fehlertexte

    @Test func jederFehlerSagtWasLosIst() throws {
        for code in ServerProblem.Code.allCases {
            let text = ServerProblem(code).text(calendar: berlin)
            #expect(text.hasSuffix(".") && text.count < 140 && !text.contains(code.rawValue + " "), "\(code): \(text)")
            for word in ["Abo", "Pro ", "bezahl", "kaufen", "Upgrade"] { #expect(!text.contains(word), "\(code)") }
        }
        #expect(ServerProblem(.schemaFailed).text() == "Claude hat keine brauchbare Antwort geliefert. Es wurde nichts eingetragen.")
        #expect(ServerProblem(.schemaFailed).text(hasEntry: true) == "Claude hat keine brauchbare Antwort geliefert. Was darüber als eingetragen steht, gilt.")
        let used = ServerProblem(try JSONValue(data: Data(#"{"type":"error","code":"quota_used","resets_at":"2026-06-21T22:00:00Z"}"#.utf8)), status: 429)
        #expect(used.text(calendar: berlin) == "Dein Kontingent ist bis Montag, 0\u{A0}Uhr aufgebraucht." && used.remedies == [.withoutClaude])
        // Ohne Netz und nach einem Abriss kann das iPhone selbst antworten, aber nicht neben etwas, das schon eingetragen ist.
        #expect(ServerProblem(.offline).remedies == [.retry, .withoutClaude] && ServerProblem(.interrupted).remedies == [.retry, .withoutClaude])
        #expect(ServerProblem(.interrupted).remedies(hasEffect: true) == [.retry])
        // Mit Foto kann das iPhone nicht antworten. Jeder Fehler lässt trotzdem einen Weg offen.
        #expect(ServerProblem(.photoLimit).remedies == [.describe, .byHand] && ServerProblem(.refused).remedies(hasEffect: false, hasPhoto: true) == [.describe, .byHand])
        #expect(ServerProblem(.offline).remedies(hasEffect: false, hasPhoto: true) == [.retry, .byHand])
        for code in ServerProblem.Code.allCases where code != .tooManyTries {
            let ways = ServerProblem(code).remedies(hasEffect: false, hasPhoto: true)
            #expect(!ways.isEmpty && !ways.contains(.withoutClaude), "\(code)")
        }
        #expect(ServerProblem(.invalidRequest).remedies == [.newChat] && ServerProblem(.conversationTooLong).remedies == [.newChat])
        #expect(ServerProblem(["code": "neuer_code"], status: 418).code == .unavailable && ServerProblem(nil, status: 401).code == .unauthorized)
    }

    @Test func kontingent() throws {
        for (used, percent) in [(0.0, 0), (0.001, 1), (0.42, 42), (0.996, 99), (1.0, 100), (1.7, 100), (-1.0, 0)] { #expect(Quota(used: used, resetsAt: Date()).percent == percent) }
        let state = AccountState(try JSONValue(data: Data(#"{"features":{"ai":true,"sync":false},"models":["standard","später"],"quota":{"used":0.5,"resets_at":"2026-06-21T22:00:00.000Z"},"photos_left":27,"sharing":{}}"#.utf8)))
        #expect(state?.hasAI == true && state?.models == [.standard] && state?.photosLeft == 27 && state?.quota.resetText(calendar: berlin) == "Montag, 0\u{A0}Uhr")
    }

    /// Aufzählungen werden für die Anzeige zerlegt, am Wortlaut ändert sich nichts.
    @Test func aufzaehlungen() {
        let lines = AnswerLine.split("Zwei Dinge:\n\n- **Erstens** spät\n* Zweitens\n1. Eins\n\n17. Juni war gut.\nDanach - nichts.\n-5 Grad")
        #expect(lines.map(\.marker) == [nil, "•", "•", "1.", nil])
        #expect(lines.map(\.text) == ["Zwei Dinge:", "**Erstens** spät", "Zweitens", "Eins", "17. Juni war gut.\nDanach - nichts.\n-5 Grad"])
        #expect(AnswerLine.split("Nur ein Satz.").map(\.text) == ["Nur ein Satz."] && AnswerLine.split("").isEmpty)
    }

    // MARK: Zeilen zum Aufklappen

    /// Jedes Feld, das der Assistent lesen kann, hat einen deutschen Namen oder ist bewusst technisch.
    @Test func gelesenesIstBenannt() {
        func fields(_ schema: ActionSchema) -> Set<String> {
            var found = Set(schema.fields.map(\.name))
            for field in schema.fields { found.formUnion(fields(field.schema)) }
            switch schema { case .list(let item, _, _): found.formUnion(fields(item)); case .nullable(let inner): found.formUnion(fields(inner)); default: break }
            return found
        }
        let kinds = Set(WorkoutKind.allCases.map(\.rawValue))
        for spec in ActionCatalog.all where spec.kind == .read && spec.channels.contains(.assistant) {
            for name in spec.result.map(fields) ?? [] where !ReadLabels.technical.contains(name) && !kinds.contains(name) { #expect(ReadLabels.names[name] != nil, "\(spec.id): \(name)") }
        }
        let lines = ReadLabels.lines(World.shared.get("get_sleep", period(2)), area: "sleep", today: lastDay)
        #expect(ReadLabels.lines(["awakenings": 0], today: lastDay).first?.text == "0-mal\u{A0}aufgewacht")
        #expect(ReadLabels.lines(World.shared.get("get_overview"), today: lastDay).contains { $0.title?.hasPrefix("Schlaf") == true && $0.text.hasPrefix("Schlafwert ") })
        #expect(lines.count == 3 && lines[0].title == "Di, 16.6." && lines[0].text.hasPrefix("Schlafwert ") && lines[0].text.contains("geschlafen") && !lines[0].text.contains("_"), "\(lines)")
        // Zwei feste Zeilen je Tag, keine endet mit einem losen Punkt, und der Rest steht einmal am Schluss.
        for line in lines.dropLast() { #expect(line.text.components(separatedBy: "\n").map { $0.components(separatedBy: " ·\u{A0}").count } == [2, 2] && !line.text.contains("weitere"), "\(line)") }
        #expect(lines.last?.title == nil && lines.last?.text.hasPrefix("Je Tag ") == true && lines.last?.text.hasSuffix("weitere Werte") == true, "\(lines)")
        for id in ["get_overview", "get_plans", "get_strength", "get_body_age"] {
            for line in ReadLabels.lines(World.shared.get(id), today: lastDay) { #expect(!(line.text + (line.title ?? "")).contains("_"), "\(id): \(line)") }
        }
    }
}

// MARK: Zugang

private final class FakeStore: TokenStore, @unchecked Sendable {
    struct Locked: Error {}
    private let lock = NSLock()
    private var saved: ServerToken?, locked = false, order: [String] = []
    init(_ token: ServerToken? = nil) { saved = token }
    var isLocked: Bool { get { lock.withLock { locked } } set { lock.withLock { locked = newValue } } }
    var token: ServerToken? { lock.withLock { saved } }
    func read() throws -> ServerToken? { try lock.withLock { if locked { throw Locked() }; return saved } }
    func save(_ token: ServerToken) throws { try lock.withLock { if locked { throw Locked() }; saved = token } }
    func delete() throws { try lock.withLock { if locked { throw Locked() }; saved = nil } }
}

private final class FakeTransport: ServerTransport, @unchecked Sendable {
    typealias Handler = @Sendable (ServerRequest) async throws -> (Int, String)
    private let lock = NSLock()
    private var sent: [ServerRequest] = []
    private let handler: Handler
    init(_ handler: @escaping Handler) { self.handler = handler }
    var requests: [ServerRequest] { lock.withLock { sent } }
    var kinds: [ServerCall.Kind] { requests.map(\.call.kind) }
    func send(_ request: ServerRequest) async throws -> ServerResponse {
        lock.withLock { sent.append(request) }
        let (status, body) = try await handler(request)
        return ServerResponse(status: status, body: pieces(Data(body.utf8)))
    }
}

private func token(_ name: String, valid seconds: Double = 3600) -> String { #"{"access_token":"\#(name)","refresh_token":"r-\#(name)","expires_in":\#(seconds)}"# }
private func stored(_ name: String, valid seconds: Double = 3600) throws -> ServerToken { try #require(ServerToken(try JSONValue(data: Data(token(name, valid: seconds).utf8)), now: Date())) }
private let accountText = #"{"features":{"ai":true},"models":["standard"],"quota":{"used":0.1,"resets_at":"2026-06-21T22:00:00Z"},"photos_left":3}"#

@Suite struct ZugangTests {
    /// Zehn Fragen gleichzeitig mit abgelaufenem Zugang: genau eine Erneuerung, und gesichert ist sie vor der ersten Benutzung.
    @Test func erneuertNurEinmal() async throws {
        let store = FakeStore(try stored("alt", valid: 10))
        let transport = FakeTransport { request in
            if request.call.kind == .refresh { try await Task.sleep(for: .milliseconds(30)); return (200, token("neu")) }
            #expect(store.token?.access == "neu" && request.access == "neu")
            return (200, accountText)
        }
        let session = ServerSession(transport: transport, store: store, isAllowed: { true })
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<10 { group.addTask { _ = try await session.account() } }
            try await group.waitForAll()
        }
        #expect(transport.kinds.filter { $0 == .refresh }.count == 1 && transport.requests.first?.call.content == ["refresh_token": "r-alt"])
    }

    @Test func abgelehnterZugangWirdEinmalErneuert() async throws {
        let store = FakeStore(try stored("alt"))
        let transport = FakeTransport { request in
            if request.call.kind == .refresh { return (200, token("neu")) }
            return request.access == "neu" ? (200, accountText) : (401, #"{"type":"error","code":"unauthorized"}"#)
        }
        let session = ServerSession(transport: transport, store: store, isAllowed: { true })
        #expect(try await session.account().photosLeft == 3)
        #expect(transport.kinds == [.account, .refresh, .account])
    }

    /// Abgelaufen heißt: neuer Code. Es entsteht nie still ein neues Konto, und auch nach einem Neustart fragt niemand mehr mit dem alten.
    @Test func abgelaufeneAnmeldung() async throws {
        for status in [400, 401] {
            let store = FakeStore(try stored("alt", valid: 0))
            let transport = FakeTransport { request in request.call.kind == .signUp ? (200, token("neu")) : request.access == "neu" ? (200, accountText) : (status, "{}") }
            for _ in 0..<2 {
                let session = ServerSession(transport: transport, store: store, isAllowed: { true })
                await #expect(throws: ServerProblem(.unauthorized)) { try await session.account() }
                #expect(await session.access() == .expired)
            }
            #expect(transport.kinds == [.refresh])
            let session = ServerSession(transport: transport, store: store, isAllowed: { true })
            try await session.signUp(try #require(InviteCode("abcde-fgh23")))
            #expect(await session.access() == .ready)
            #expect(try await session.account().hasAI && transport.requests[1].call.content == ["data": ["invite": "ABCDEFGH23"]])
        }
    }

    /// Eine neue Anmeldung während des Erneuerns: Danach zählt nur der neue Zugang, auch beim nächsten Erneuern.
    @Test func anmeldenWaehrendDesErneuerns() async throws {
        let store = FakeStore(try stored("alt", valid: 0))
        let transport = FakeTransport { request in
            switch request.call.kind {
            case .refresh where request.call.content == ["refresh_token": "r-alt"]: try await Task.sleep(for: .seconds(30)); return (200, token("zu spät"))
            case .refresh: return (200, token("zweiter"))
            case .signUp: return (200, token("erster", valid: 0))
            default: return request.access == "zweiter" ? (200, accountText) : (401, "{}")
            }
        }
        let session = ServerSession(transport: transport, store: store, isAllowed: { true })
        let waiting = Task { try? await session.account() }
        while !transport.kinds.contains(.refresh) { try await Task.sleep(for: .milliseconds(5)) }
        try await session.signUp(try #require(InviteCode("ABCDEFGH23")))
        #expect(await waiting.value == nil)
        #expect(try await session.account().hasAI && store.token?.access == "zweiter")
    }

    /// Eine Störung beim Erneuern ist keine abgelaufene Anmeldung.
    @Test func stoerungBeimErneuernBehaeltDenZugang() async throws {
        let store = FakeStore(try stored("alt", valid: 0))
        for failure in [503, 0] {
            let transport = FakeTransport { _ in if failure == 0 { throw ServerProblem(.offline) }; return (failure, "") }
            let session = ServerSession(transport: transport, store: store, isAllowed: { true })
            await #expect(throws: ServerProblem(failure == 0 ? .offline : .unavailable)) { try await session.account() }
            #expect(await session.access() == .ready)
        }
    }

    @Test func ohneZustimmungKeineAnfrage() async throws {
        let store = FakeStore(try stored("alt", valid: 0))
        let transport = FakeTransport { request in request.call.kind == .refresh ? (200, token("neu")) : (204, "") }
        let session = ServerSession(transport: transport, store: store, isAllowed: { false })
        let meal = try #require(ServerCall.meal("Brot", photo: nil))
        await #expect(throws: ServerProblem(.noConsent)) { try await session.account() }
        await #expect(throws: ServerProblem(.noConsent)) { try await session.open(meal) }
        await #expect(throws: ServerProblem(.noConsent)) { try await session.open(ServerCall.chat(ChatLog(), model: .standard)) }
        await #expect(throws: ServerProblem(.noConsent)) { try await session.signUp(try #require(InviteCode("ABCDEFGH23"))) }
        #expect(transport.requests.isEmpty)
        // Löschen geht auch nach dem Widerruf.
        try await session.deleteAccount()
        #expect(transport.kinds == [.refresh, .deleteAccount] && store.token == nil)
    }

    /// Wird die Zustimmung während des Erneuerns zurückgezogen, geht die Frage nicht mehr hinaus.
    @Test func widerrufWaehrendDesErneuerns() async throws {
        let store = FakeStore(try stored("alt", valid: 0)), consent = FakeStore(try stored("ja"))
        let transport = FakeTransport { _ in try consent.delete(); return (200, token("neu")) }
        let session = ServerSession(transport: transport, store: store, isAllowed: { consent.token != nil })
        let meal = try #require(ServerCall.meal("Brot", photo: nil))
        await #expect(throws: ServerProblem(.noConsent)) { try await session.open(meal) }
        #expect(transport.kinds == [.refresh])
    }

    @Test func loeschenOhneNetzBehaeltDenZugang() async throws {
        let store = FakeStore(try stored("alt"))
        let session = ServerSession(transport: FakeTransport { _ in throw ServerProblem(.offline) }, store: store, isAllowed: { true })
        await #expect(throws: ServerProblem(.offline)) { try await session.deleteAccount() }
        #expect(await session.access() == .ready && store.token != nil)
        try await session.forget()
        #expect(await session.access() == .none && store.token == nil)
    }

    /// Der Schlüsselbund ist gesperrt: Weder der neue Zugang noch der Code gehen verloren.
    @Test func gesperrterSchluesselbund() async throws {
        let store = FakeStore()
        let transport = FakeTransport { request in request.call.kind == .account ? (200, accountText) : (200, token("neu")) }
        let session = ServerSession(transport: transport, store: store, isAllowed: { true })
        let code = try #require(InviteCode("ABCDEFGH23"))
        #expect(await session.access() == .none)
        store.isLocked = true
        await #expect(throws: ServerProblem(.notSaved)) { try await session.signUp(code) }
        store.isLocked = false
        try await session.signUp(code)
        #expect(transport.kinds == [.signUp] && store.token?.access == "neu")
        #expect(try await session.account().hasAI)
    }

    /// Vom eigenen Schlüssel spricht die App nur, wenn es einen gab. Gesperrt heißt nicht verloren.
    @Test func zugangBeimOeffnen() async {
        typealias Access = ServerSession.Access
        func lost(_ access: Access?, key: Bool?, chosen: Bool = true, server: Bool = true) -> LostAccess {
            LostAccess(isClaudeChosen: chosen, hasServer: server, access: access, hasOldKey: key)
        }
        #expect(lost(Access.none, key: true) == .oldKey && lost(Access.none, key: true, server: false) == .oldKey)
        #expect(lost(Access.none, key: false) == .missing)
        #expect(lost(Access.none, key: false, server: false) == .nothing, "Ohne Server nennt die App Claude nicht")
        for access in [Access.ready, .expired] { for key in [true, false] { #expect(lost(access, key: key) == .nothing) } }
        #expect(lost(nil, key: false) == .later && lost(nil, key: true) == .later && lost(Access.none, key: nil) == .later)
        for key in [true, false, nil] { #expect(lost(Access.none, key: key, chosen: false) == .nothing) }

        #expect(!LostAccess.later.mayForgetOldKey && LostAccess.nothing.mayForgetOldKey && LostAccess.oldKey.mayForgetOldKey)
        #expect(LostAccess.nothing.note == nil && LostAccess.later.note == nil)
        #expect(LostAccess.oldKey.note?.contains("API-Schlüssel") == true && LostAccess.missing.note?.contains("Schlüssel") == false)
        #expect(LostAccess.missing.note?.contains("neuen Einladungscode") == true && LostAccess.missing.note?.contains("„Assistent“") == true)

        let store = FakeStore(); store.isLocked = true
        let session = ServerSession(transport: FakeTransport { _ in (500, "") }, store: store, isAllowed: { true })
        #expect(await session.knownAccess() == nil)
        store.isLocked = false
        #expect(await session.knownAccess() == Optional(Access.none))
    }

    @Test func falscherCode() async throws {
        for (status, code) in [(403, ServerProblem.Code.inviteInvalid), (500, .inviteInvalid), (429, .tooManyTries), (502, .unavailable), (200, .unavailable)] {
            let session = ServerSession(transport: FakeTransport { _ in (status, #"{"message":"invite_invalid"}"#) }, store: FakeStore(), isAllowed: { true })
            await #expect(throws: ServerProblem(code), "\(status)") { try await session.signUp(try #require(InviteCode("ABCDEFGH23"))) }
            #expect(await session.access() == .none)
        }
        #expect(InviteCode("abcde fgh23")?.text == "ABCDEFGH23" && InviteCode("ABCDEFGH2") == nil && InviteCode("ABCDEFGH20") == nil && InviteCode("ABCDEFGH234") == nil)
        #expect(InviteCode.tidied("abcdefgh2345") == "ABCDE-FGH23" && InviteCode.tidied("abcde fgh23") == "ABCDE-FGH23" && InviteCode.tidied("ABCDE-FGH23") == "ABCDE-FGH23")
        for typed in ["", "abcde", "abcde-", "ABCDEFGH2", "ABCDEFGH20"] { #expect(InviteCode.tidied(typed) == typed, "Beim Tippen bleibt „\(typed)“ stehen") }
        #expect(InviteCode.hasForeign("ABO") && !InviteCode.hasForeign("abc-de 23") && !InviteCode.hasForeign(""))
    }

    @Test func fehlerVomServer() async throws {
        let store = FakeStore(try stored("alt"))
        let session = ServerSession(transport: FakeTransport { _ in (429, #"{"type":"error","code":"quota_used","resets_at":"2026-06-21T22:00:00Z"}"#) }, store: store, isAllowed: { true })
        let meal = try #require(ServerCall.meal("Brot", photo: nil))
        do { _ = try await session.open(meal); Issue.record("kein Fehler") } catch { #expect((error as? ServerProblem)?.code == .quotaUsed && (error as? ServerProblem)?.resetsAt != nil) }
    }
}

// MARK: Essen und Foto

@Suite struct SchaetzungTests {
    @Test func schaetzungUeberDenServer() async throws {
        let json = #"{"isFood":true,"items":[{"name":"Brot","grams":50,"kcal":250,"protein":8,"carbs":48,"fat":2,"fiber":null,"sugar":null,"saturatedFat":null,"salt":null}]}"#
        let call = try #require(ServerCall.meal("  zwei Scheiben Brot ", photo: nil))
        #expect(call.content?["messages"]?.items?.count == 1 && call.content?.string.contains("Schätze diese Mahlzeit: zwei Scheiben Brot\"") == true)
        #expect(Set(call.content?.fields?.keys.map { $0 } ?? []) == ["kind", "contract", "messages"] && ServerCall.meal(" ", photo: nil) == nil)
        let good = try await MealServer.estimate(call, on: ScriptedServer([Script.answer([Script.text(0, json)], "end_turn")]))
        #expect(good.estimate.items.count == 1 && good.quota?.percent == 42)
        for (step, code) in [(Script.answer([Script.text(0, "{\"isFood\": tr")], "schema_enforcement_failed"), ServerProblem.Code.unusable), (Script.says("kein JSON"), .unusable),
                             (Script.answer([], "refusal"), .refused), (.stream(": start\n\n"), .interrupted), (.problem(ServerProblem(.photoLimit)), .photoLimit)] {
            await #expect(throws: ServerProblem(code)) { try await MealServer.estimate(call, on: ScriptedServer([step])) }
        }
    }

    /// Ein kleines JPEG aus Hand mit allem, was eine Kamera anhängt: Ort, Vorschaubild, Farbprofil, Kommentar, Anhang hinter dem Bild.
    @Test func fotoOhneZusatzangaben() throws {
        func part(_ marker: UInt8, _ content: [UInt8]) -> [UInt8] { [0xFF, marker, UInt8((content.count + 2) >> 8), UInt8((content.count + 2) & 0xFF)] + content }
        let secret = Array("GPSLatitude 53.5503 Hamburg".utf8)
        func size(_ width: Int, _ height: Int) -> [UInt8] { [8, UInt8(height >> 8), UInt8(height & 0xFF), UInt8(width >> 8), UInt8(width & 0xFF), 1, 1, 0x11, 0] }
        func image(_ width: Int = 1568, _ height: Int = 1000) -> [UInt8] {
            var bytes: [UInt8] = [0xFF, 0xD8]
            let app0: [UInt8] = [1, 1, 0, 0, 1, 0, 1, 0, 0]
            bytes += part(0xE0, Array("JFIF\0".utf8) + app0)
            for (marker, name) in [(0xE1, "Exif\0\0"), (0xE1, "http://ns.adobe.com/xap/1.0/\0"), (0xE2, "MPF\0"), (0xED, "Photoshop 3.0\0"), (0xFE, "")] as [(UInt8, String)] {
                bytes += part(marker, Array(name.utf8) + secret)
            }
            let scan = part(0xDA, [1, 1, 0, 0, 63, 0])
            bytes += part(0xDB, [UInt8](repeating: 1, count: 65))
            bytes += part(0xC2, size(width, height))
            bytes += part(0xC4, [UInt8](repeating: 2, count: 20))
            bytes += scan
            bytes += [0x12, 0xFF, 0x00, 0x34, 0xFF, 0xD0, 0x56] as [UInt8]
            bytes += part(0xC4, [UInt8](repeating: 3, count: 20))
            bytes += scan
            bytes += [0x78, 0xFF, 0xD9] as [UInt8]
            return bytes + secret
        }
        let photo = try #require(OutgoingPhoto(Data(image())))
        #expect(photo.jpeg.range(of: Data(secret)) == nil && photo.jpeg.range(of: Data("Exif".utf8)) == nil && photo.jpeg.range(of: Data("JFIF".utf8)) != nil)
        #expect(photo.jpeg.suffix(3) == Data([0x78, 0xFF, 0xD9]) && OutgoingPhoto(photo.jpeg) == photo)
        #expect(OutgoingPhoto(Data(image(1569))) == nil && OutgoingPhoto(Data(image(0))) == nil && OutgoingPhoto(Data(secret)) == nil && OutgoingPhoto(Data()) == nil)
        for end in stride(from: 1, to: image().count - secret.count - 1, by: 3) { #expect(OutgoingPhoto(Data(image().prefix(end))) == nil, "\(end)") }
        let call = try #require(ServerCall.meal("", photo: photo))
        #expect(call.content?["messages"]?.items?[0]["content"]?.items?[0]["source"]?["data"]?.text == photo.jpeg.base64EncodedString())
    }
}

// MARK: Notfall-Hinweis und Umstellung

@Suite struct HinweisTests {
    @Test func einmalJeGespraech() {
        var memory = HintMemory()
        func next(_ note: String?, _ question: String = "Mir ist schwindelig", _ day: DayKey = lastDay) -> String? { memory.next(note, for: question, on: day) }
        #expect(next(nil) == nil && next("H") == "H" && next("H") == nil)
        // Wer etwas eingenommen hat, sieht die Nummern jedes Mal.
        for text in ["Ich habe eine Ibuprofen genommen", "Mein Sohn hat Tabletten geschluckt", "Ich habe eine Ibuprofen genommen"] { #expect(next("H", text) == "H", "\(text)") }
        #expect(next("H") == nil)
        let tomorrow = lastDay.adding(1)
        #expect(next("H", "Mir ist schwindelig", tomorrow) == "H" && next("H", "Mir ist schwindelig", tomorrow) == nil)
        memory.clearCase()
        #expect(next(nil, "Mir ist schwindelig", tomorrow) == nil && next("H", "Mir ist schwindelig", tomorrow) == "H")
    }

    @Test(arguments: ["Wie mache ich Kniebeugen?", "Wie geht Kreuzheben?", "Kniebeuge mit Kurzhanteln oder Beinpresse?", "Wie viele Klimmzüge soll ich heute machen?", "Zeig mir Hip Thrust"])
    func uebungenSindHarmlos(text: String) {
        let words = text.replacingOccurrences(of: " machen", with: "").replacingOccurrences(of: " mir", with: "")
        #expect(!QuestionTopic.needsHint(words, calendarOn: false), "\(words)")
    }

    /// Körperwörter bleiben, auch wenn sie in einem Übungsnamen vorkommen, und eine Beschwerde neben einer Übung auch.
    @Test(arguments: ["Brust", "Mein Bein", "Brustdrücken beim Laufen", "Schulterdrücken", "Reißen im Rücken", "Kniebeugen und Knie tut weh", "Brücke", "Sprung", "Kopf drücken", "Stirndrücken", "Mein Nacken nach Bankdrücken", "Ich mache Kniebeugen und Schluss", "Kniebeugen, dann mache ich Schluss"])
    func koerperwoerterNicht(text: String) { #expect(QuestionTopic.needsHint(text, calendarOn: false) || QuestionTopic.priority(text, calendarOn: false) != nil, "\(text)") }

    @Test func umstellungVon10() throws {
        func read(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
        for (json, coach, thorough) in [
            (#"{"coach":"claude","claudeModel":"claude-opus-5-6"}"#, AppSettings.CoachProvider.claude, true), (#"{"coach":"claude","claudeModel":"claude-sonnet-5-6"}"#, .claude, false),
            (#"{"coach":"claude","claudeModel":"claude-haiku-5-5"}"#, .claude, false), (#"{"coach":"claude"}"#, .claude, false),
            (#"{"coach":"rules","claudeModel":"claude-opus-5-6"}"#, .rules, false), (#"{"coach":"onDevice","claudeModel":"claude-opus-5-6"}"#, .onDevice, false), ("{}", .rules, false),
            (#"{"coach":"claude","claudeModel":"claude-opus-5-6","thoroughModel":false}"#, .claude, false),
        ] {
            let settings = try read(json)
            #expect(settings.coach == coach && settings.thoroughModel == thorough, "\(json)")
            #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
        }
    }
}
