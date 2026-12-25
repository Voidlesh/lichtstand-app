import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Was die App verlassen darf: Geschützte Werte stehen in keiner Ausgabe, und jede Ausgabe passt zum Schema.
@Suite struct FreigabeTests {
    private let world = World.shared

    /// Alles, was lesende Aktionen und der Export liefern, je Kanal und über alle Zeiträume.
    private func outputs(_ world: World) -> [String: String] {
        var result: [String: String] = [:]
        let context = world.read
        for spec in ActionCatalog.all where spec.kind == .read {
            for channel in ActionSpec.Channel.allCases where spec.channels.contains(channel) && spec.id != "get_changes" {
                let hasPeriod = spec.schema.fields.contains { $0.name == "from" }
                for days in hasPeriod ? [1, 7, 31, 32, 92] : [0] {
                    // Ein Diagramm braucht mindestens zwei Tage.
                    if spec.id == "show_chart", days < ChartMetric.fewestDays { continue }
                    switch ActionReader.run(spec.id, question(spec, days: days), channel: channel, in: context) {
                    case .success(let value): result["\(spec.id) \(channel) \(days)"] = value.string
                    case .failure(let failure): Issue.record("\(spec.id): \(failure)")
                    }
                }
            }
        }
        for area in ShareArea.allCases { result["Export \(area)"] = AreaExport.data(area, in: context).string }
        return result
    }

    /// Auffällige Werte in allem, was geschützt ist, danach neu gerechnet.
    func marked(_ given: World? = nil, on lastDay: DayKey = lastDay) -> World {
        var world = given ?? world
        let lab = CanaryValue.lab.value
        for day in world.records.keys { world.records[day]?.markBlood(true) }
        // Ein Tag, an dem nur der Blutdruck gemessen wurde, darf nicht einmal als leerer Tag auftauchen.
        world.records[lastDay.adding(-118)] = nil
        world.own.profile.name = "Kanarienname"
        let marker = LabMarker.own(name: "Kanarienwert", unit: "mg/dl")
        world.own.labMarkers = [marker]
        world.own.labResults = [LabResult(markerID: "ldl", day: lastDay, value: lab, unit: "mg/dl"), LabResult(markerID: marker.id, day: lastDay, value: lab, unit: "mg/dl")]
        world.own.cycle = (0..<5).map { CycleEntry(day: lastDay.adding(-$0), mark: .heavy) }
        for (index, name) in hiddenNames.enumerated() {
            let id = "custom-" + UUID().uuidString
            // Auch ausdrücklich freigegeben und mit einem gefundenen Zusammenhang.
            world.own.tags.append(JournalTag(id: id, name: name, symbol: "drop", isCustom: true, isShared: true))
            for back in 0..<80 { world.own.journal.append(JournalEntry(day: lastDay.adding(-back), tagID: id, value: Double(back % 2))) }
        }
        world.compute()
        world.output.insights += world.own.tags.suffix(hiddenNames.count).map { insight($0) }
        return world
    }
    private let hiddenNames = ["Periode", "Regelschmerzen", "Ferritin", "Zyklustag", "Blutzucker gemessen", "Meine Tage", "Pille", "PMS", "Verhütung", "Laborwerte", "Blutdruck hoch"]

    private func insight(_ tag: JournalTag) -> JournalInsight {
        JournalInsight(tagID: tag.id, tagName: tag.name, outcome: .sleep, difference: 7.7, differenceText: "Nach „\(tag.name)“ mehr", daysWith: 40, daysWithout: 40, certainty: 0.99, isHelpful: true)
    }

    @Test func kanarie() {
        var clean = world
        clean.records[lastDay.adding(-118)] = nil
        clean.compute()
        let before = outputs(clean), marked = marked(), after = outputs(marked)
        #expect(marked.carriesMarks(on: lastDay))
        #expect(before.count > 60 && before.keys.sorted() == after.keys.sorted())
        // Gleicher Text heißt: kein geschützter Wert kommt vor und keiner hat etwas verschoben.
        for (name, text) in after {
            guard let old = before[name], text != old else { continue }
            let at = max(0, zip(text, old).prefix { $0 == $1 }.count - 60)
            Issue.record("\(name) ändert sich durch geschützte Werte: „\(old.dropFirst(at).prefix(120))“ wird „\(text.dropFirst(at).prefix(120))“")
        }
    }

    /// Dasselbe mit frischen Beispieldaten an anderen Tagen und zu anderen Uhrzeiten, dazu ein Gespräch mit Claude mit jeder Leseaktion und jeder
    /// erlaubten Rückfrage. „777“ stand hier an sieben von acht Tagen zufällig im Text: Eine Markierung, die ohne geschützte Werte vorkommt, taugt nicht.
    @MainActor @Test(arguments: [(DayKey(year: 2026, month: 12, day: 24), 23.25), (DayKey(year: 2026, month: 12, day: 25), 19), (DayKey(year: 2027, month: 3, day: 28), 20.7), (DayKey(year: 2027, month: 8, day: 31), 23.98)])
    func kanarieAnAnderenTagen(_ day: DayKey, _ hour: Double) async throws {
        let now = at(day, hour), demo = DemoData.make(days: 120, now: now, calendar: berlin)
        var clean = World(own: UserCollections(demo: demo), records: demo.input.records)
        clean.now = now
        clean.records[day.adding(-118)] = nil
        // Die Anzahl nicht freigegebener Einträge geht hinaus. Beide Seiten haben deshalb einen, verschieden sind Name und Antworten.
        var filled = clean
        clean.own.tags.append(JournalTag(id: "custom-" + UUID().uuidString, name: "Fenster geputzt", symbol: "leaf", isCustom: true))
        let secret = JournalTag(id: "custom-" + UUID().uuidString, name: "Zwirbelkur", symbol: "leaf", isCustom: true)
        filled.own.tags.append(secret)
        for back in 0..<80 { filled.own.journal.append(JournalEntry(day: day.adding(-back), tagID: secret.id, value: Double(back % 2))) }
        clean.compute()
        let marked = marked(filled, on: day)
        #expect(marked.carriesMarks(on: day))
        let before = try await everything(clean, on: day), after = try await everything(marked, on: day)
        #expect(before.count == after.count && before.count > 4 && (before.last?.count ?? 0) > 100_000)
        for (index, (old, new)) in zip(before, after).enumerated() {
            for word in CanaryValue.allCases.flatMap(\.words) {
                #expect(!old.contains(word), "Text \(index): „\(word)“ steht auch ohne geschützte Werte da")
                #expect(!new.contains(word), "Text \(index): „\(word)“ geht hinaus")
            }
            for word in ["Zwirbelkur", secret.id] { #expect(!new.contains(word), "Text \(index): „\(word)“ geht hinaus") }
        }
        for difference in CanaryCompare.differences(before, after) { Issue.record("Geschützte Werte ändern \(difference)") }
        #expect(before == after)
    }

    /// Ein unmöglicher Markierwert fiele vor der Rechnung weg oder käme gar nicht ins Laborfeld: Die Probe wäre dann blind und trotzdem grün.
    @Test func markierwerteSindMoeglich() throws {
        var record = DayRecord(day: lastDay)
        #expect(!record.carriesMarks(until: at(lastDay, 22)))
        record.markBlood(true)
        #expect(record.carriesMarks(until: at(lastDay, 22)))
        for marker in [try #require(LabCatalog.find("ldl")), LabMarker.own(name: "Kanarienwert", unit: "mg/dl")] {
            var field = LabDraft(marker: marker)
            field.text = "\(CanaryValue.lab.value)"
            #expect(field.result(on: lastDay, last: nil)?.value == CanaryValue.lab.value, "\(marker.id)")
        }
        for value in CanaryValue.allCases { #expect(value.words.contains(String(format: "%.4f", value.value)), "\(value) ist gerundet nicht zu finden") }
        let words = CanaryValue.allCases.flatMap(\.words)
        #expect(Set(words).count == 2 * CanaryValue.allCases.count && words.allSatisfy { $0.count == 8 })
    }

    /// Alle Abweichungen, jede einmal, höchstens zehn, auch wenn dazwischen etwas dazukam oder fehlt.
    @Test func alleAbweichungen() {
        let old = #"{"a":1,"b":2,"c":3,"d":4,"e":5,"f":6,"g":7,"h":8,"i":9}"#
        #expect(CanaryCompare.differences([old], [old]).isEmpty)
        #expect(CanaryCompare.differences([old], [old, old]) == ["Statt 1 Texten 2"])
        let new = old.replacingOccurrences(of: #""b":2"#, with: #""b":20"#).replacingOccurrences(of: #""g":7,"#, with: "")
        let found = CanaryCompare.differences([old, old], [new, new])
        #expect(found.count == 2 && found[0].contains(#""b":20,“"#) && found[1].contains(#""g":7,“ wird"#), "\(found)")
        #expect(CanaryCompare.differences([old], [old + "x"]).count == 1 && CanaryCompare.differences([""], [old]).count == 1)
        let many = (0..<100).map { "\($0),a,b,c," }.joined(), changed = (0..<100).map { "\($0 + 1000),a,b,c," }.joined()
        #expect(CanaryCompare.differences([many], [changed]).count == 10)
    }

    /// Was der Assistent liest, der Export für die eigene KI und jede Anfrage eines Gesprächs, wie in der Kanarienprobe der App.
    @MainActor private func everything(_ world: World, on day: DayKey) async throws -> [String] {
        let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
        let app = FakeApp(world), questions = ["Wie geht es mir?"].compactMap { CoachQuestion(typed: $0).outgoing }
            + (world.output.days[day]?.briefings ?? []).compactMap { CoachQuestion(about: $0, tags: world.own.tags, foreign: .none).outgoing }
        var calls: [(String, String, String)] = []
        for spec in ActionCatalog.all where spec.kind == .read && spec.channels.contains(.assistant) {
            for days in spec.schema.fields.contains(where: { $0.name == "from" }) ? [31, ActionLimits.longestPeriod] : [0] {
                let input: JSONValue = days == 0 ? [:] : ["from": .string(day.adding(1 - days).description), "to": .string(day.description)]
                calls.append(("t\(calls.count)", spec.id, input.string))
            }
        }
        let server = ScriptedServer([Script.calls(calls)] + questions.map { _ in Script.says("Gut.") }), engine = ChatEngine(server: server, host: app, runner: app.actions)
        for question in questions { #expect(await engine.ask(question, model: .standard) { _ in }.state == .done) }
        let export = ShareArea.allCases.map { AreaExport.data($0, in: world.read).string }
        return [rendered(coach.days), rendered(coach.insights)] + export + server.bodies.map(\.string)
    }

    /// Was der Coach an ein Sprachmodell gibt, auf dem Gerät oder bei Claude.
    @Test func kanarieImCoach() {
        let marked = marked()
        let values = CoachValues(marked.own, Settled(), records: marked.records, output: marked.output, completed: [], needsHealthAccess: false)
        #expect(values.days.count > 100 && !values.insights.isEmpty && values.training != nil && values.biologicalAge != nil)
        let text = String(reflecting: values.days.values.sorted { $0.day < $1.day }.suffix(3)) + String(reflecting: values.insights) + String(reflecting: values.training)
        for word in CanaryValue.allCases.flatMap(\.words) + ["Kanarie", "kanarie"] + hiddenNames { #expect(!text.contains(word), "\(word)") }
    }

    /// Die Weckzeit, auch auf dem Umweg über Bettzeit, Energieverlauf und Hinweise. Beide Male ist ein Wecker gestellt, nur zu verschiedenen Zeiten.
    @Test func kanarieWeckzeit() throws {
        let early = try alarmed(6, 7), late = try alarmed(7, 53)
        #expect(early.output.days[lastDay]?.energy?.forecast.map(\.value) != late.output.days[lastDay]?.energy?.forecast.map(\.value))

        let before = outputs(early), after = outputs(late)
        #expect(before.count > 60 && before.keys.sorted() == after.keys.sorted())
        for (name, text) in after where text != before[name] { Issue.record("\(name) ändert sich durch die Weckzeit") }

        // Mit Wecker fehlen die Zeiten der kommenden Nacht, ohne ihn sind es die des Berichts.
        func coming(_ world: World) -> [ShareableSleep.Tonight?] {
            let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
            return [world.read.days[lastDay]?.sleep?.tonight, coach.days[lastDay]?.sleep?.tonight]
        }
        for plan in coming(early) { #expect(plan != nil && plan?.times == nil) }
        var off = world
        off.own.wakeAlarm.isOn = false
        off.compute()
        let usual = try #require(off.output.days[lastDay]?.sleep?.tonight)
        for plan in coming(off) { #expect(plan?.times?.bedtime == usual.bedtime && plan?.times?.wakeTime == usual.wakeTime && plan?.needMinutes == usual.needMinutes) }

        // Auch was noch in keinem Text steht: Kein Feld der Tage, aus denen Aktionen und Assistent lesen, hängt an der Weckzeit.
        func fields(_ world: World) -> (actions: String, coach: String) {
            let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
            return (rendered(world.read.days), rendered(coach.days))
        }
        let first = fields(early), second = fields(late)
        #expect(first.actions.count > 10_000 && first.coach.count > 10_000)
        // Nur die erste Abweichung: Am ganzen Text scheitert die Ausgabe des Testlaufs.
        for (name, one, other) in [("Aktionen und Export", first.actions, second.actions), ("Der Assistent", first.coach, second.coach)] {
            let same = one == other
            #expect(same, "\(name): Weckzeit in „\(String(other.dropFirst(max(0, zip(one, other).prefix { $0 == $1 }.count - 60)).prefix(120)))“")
        }

        func questions(_ world: World) -> [String] {
            (world.output.days[lastDay]?.briefings ?? []).compactMap { CoachQuestion(about: $0, tags: world.own.tags, foreign: .none).outgoing?.text }
        }
        #expect(!questions(early).isEmpty && questions(early) == questions(late))
    }

    /// Das ganze Gespräch mit Claude bei zwei Weckzeiten: Übersicht, Ergebnisse aller Aktionen, Verlauf und die Zeilen „gelesen“ sind gleich.
    @MainActor @Test func kanarieWeckzeitImGespraech() async throws {
        var shown: [[String]] = [], sent: [[String]] = []
        for (hour, minute) in [(6, 7), (7, 53)] {
            let world = try alarmed(hour, minute)
            sent.append(try await conversation(world) { shown.append($0) })
        }
        #expect(sent[0].count == 6 && (sent[0].last?.count ?? 0) > 100_000 && shown.count == 2 && shown[0].count > 10)
        for (name, all) in [("Anfrage", sent), ("Gelesen-Zeile", shown)] {
            #expect(all[0].count == all[1].count)
            for (old, new) in zip(all[0], all[1]) where old != new {
                let at = max(0, zip(new, old).prefix { $0 == $1 }.count - 80)
                Issue.record("\(name) ändert sich durch die Weckzeit: „\(old.dropFirst(at).prefix(160))“ wird „\(new.dropFirst(at).prefix(160))“")
            }
        }
    }

    /// Ein Stand, dessen Schlafplan und Energieverlauf einem Wecker zu dieser Zeit folgen.
    private func alarmed(_ hour: Int, _ minute: Int) throws -> World {
        var world = world
        world.setAlarm(hour, minute)
        world.compute()
        // Sonst hätte der Wecker den Plan nicht erreicht, und die Probe wäre wertlos.
        let plan = try #require(world.output.days[lastDay]?.sleep?.tonight), ring = Double(hour) + Double(minute) / 60
        #expect(plan.followsAlarm && abs(plan.wakeTime.timeIntervalSince(at(lastDay.adding(1), ring))) < 1)
        return world
    }

    /// Alle Felder als Text. Wörterbücher sortiert, ihre Reihenfolge ist sonst zufällig.
    private func rendered(_ value: Any) -> String {
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return "\(value)" }
        let parts = mirror.children.map { ($0.label ?? "") + ":" + rendered($0.value) }
        return "(" + (mirror.displayStyle == .dictionary || mirror.displayStyle == .set ? parts.sorted() : parts).joined(separator: ",") + ")"
    }

    /// Namen, die keine Wortliste kennt: Ein eigener Eintrag geht nur freigegeben an ein Sprachmodell.
    @Test func nichtFreigegebeneEinblickeBleibenHier() {
        var world = world
        let names = ["Zwirbelkur", "Kurbad", "Lesen"]
        for name in names { world.own.tags.append(JournalTag(id: "custom-" + UUID().uuidString, name: name, symbol: "book", isCustom: true, isShared: name == "Lesen")) }
        #expect(!PrivateWords.hide(entryNamed: "Zwirbelkur") && !PrivateWords.hide(entryNamed: "Kurbad"))
        world.output.insights += world.own.tags.suffix(names.count).map(insight)
        let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
        #expect(coach.insights.map(\.tagName).filter(names.contains) == ["Lesen"])
        #expect(Set(coach.insights.map(\.tagID)) == Set(world.read.journal.readable(in: .assistant).insights.map(\.tagID)))
    }

    /// Ein Hinweis aus nicht freigegebenen Einträgen: Die Rückfrage dazu geht an kein Sprachmodell, auch später im Verlauf nicht.
    @Test func rueckfragenZuHinweisenBleibenHier() throws {
        func tag(_ name: String, isShared: Bool = false) -> JournalTag { JournalTag(id: "custom-" + UUID().uuidString, name: name, symbol: "book", isCustom: true, isShared: isShared) }
        let symptoms = try ["illness", "pain"].map { id in try #require(DefaultTags.all.first { $0.id == id }) }, alcohol = try #require(DefaultTags.all.first { $0.id == "alcohol" })
        let cases: [(tag: JournalTag, leaves: Bool)] = [(tag("Zwirbelkur"), false), (tag("Insulin"), false), (tag("Periode", isShared: true), false), (tag("Lesen", isShared: true), true), (alcohol, true)]
            + symptoms.map { ($0, false) }
        for (tag, leaves) in cases {
            var world = world
            world.own.tags.removeAll { $0.id == tag.id }
            world.own.tags.append(tag)
            let nights = world.output.days.compactMap { day, report in report.sleep.map { (day: day, score: $0.score) } }.filter { $0.day > lastDay.adding(-80) }
            let middle = nights.map(\.score).sorted()[nights.count / 2]
            world.own.journal = nights.map { JournalEntry(day: $0.day.adding(-1), tagID: tag.id, value: $0.score < middle ? 1 : 0) }
            world.compute()
            let briefings = world.output.days.values.flatMap(\.briefings) + world.output.insights.map { Briefing.journal($0, on: lastDay, at: world.now) }
            #expect(briefings.contains { $0.topic == .journal && $0.text.contains("„\(tag.name)“") }, "\(tag.name) kommt in keinem Hinweis vor")
            var found = 0
            for briefing in briefings {
                let question = CoachQuestion(about: briefing, dated: "Mo., 15.06.", tags: world.own.tags, foreign: .none), names = briefing.text.contains("„\(tag.name)“")
                if names { found += 1 }
                #expect((question.outgoing != nil) == (leaves || !names) && (CoachRound(question, answer: "Antwort") != nil) == (leaves || !names), "\(briefing.text)")
                #expect(question.text.contains(briefing.text) && question.outgoing.map { $0.text == question.text } ?? true)
            }
            #expect(found > 0)
            // Freigabe entzogen, umbenannt oder Herkunft unbekannt: Der Satz bleibt ebenfalls hier.
            let hint = try #require(briefings.last { $0.topic == .journal })
            var renamed = world.own.tags, unknown = hint
            renamed[renamed.count - 1].name = "Etwas anderes"; renamed[renamed.count - 1].isShared = false
            unknown.insight = nil
            #expect(CoachQuestion(about: hint, tags: renamed, foreign: .none).outgoing == nil && CoachQuestion(about: hint, tags: [], foreign: .none).outgoing == nil)
            #expect(CoachQuestion(about: unknown, tags: world.own.tags, foreign: .none).outgoing == nil)
        }
    }

    /// Ändernde Aktionen, ihre Fehler und die Zeilen im Verlauf hängen nicht an geschützten Werten.
    @Test func kanarieBeimAendern() throws {
        let marked = marked(), id = UUID(), today: JSONValue = .string(lastDay.description)
        let file = Self.folder.appendingPathComponent("beispiele/aufrufe.json")
        let samples: [JSONValue] = try JSONValue(data: Data(contentsOf: file))["calls"]?.items ?? []
        var calls: [(String, JSONValue)] = samples.map { ($0["name"]?.text ?? "", $0["input"] ?? [:]) }
        calls += [
            ("log_drink", ["kind": "water", "amount": 300]), ("set_journal_entry", ["tag_id": "mood", "date": today, "value": 4]),
            ("set_journal_entry", ["tag_id": .string(marked.own.tags.last?.id ?? ""), "date": today, "value": 1]),
            ("log_workout", ["kind": "yoga", "date": today, "time": "08:00", "minutes": 30]), ("undo_change", ["change_id": "00000000"]),
        ]
        var done = 0
        func texts(_ name: String, _ input: JSONValue, _ world: World) -> String {
            switch ActionEngine.plan(name, input, channel: .mcp, in: world.edit(id)) {
            case .success(let outcome): done += 1; return outcome.summary + outcome.proposal + outcome.reply.string
            case .failure(let failure): return failure.reply.string
            }
        }
        for (name, input) in calls where ActionCatalog.find(name)?.kind == .write { #expect(texts(name, input, world) == texts(name, input, marked), "\(name)") }
        #expect(done >= 6)
    }

    // MARK: Jeder Ausgang zum Server

    /// Ein ganzes Gespräch mit jeder Aktion des Assistenten, gültig und ungültig, samt Übernehmen, Verwerfen, Zurücknehmen, Abriss,
    /// neuer Fassung und neuem Tag. Liefert jede Anfrage im Wortlaut. `reading`: was das Gespräch als „gelesen“ zeigt.
    @MainActor private func conversation(_ world: World, reading: ([String]) -> Void = { _ in }) async throws -> [String] {
        let app = FakeApp(world), file = Self.folder.appendingPathComponent("beispiele/aufrufe.json")
        var calls: [(String, String)] = (try JSONValue(data: Data(contentsOf: file))["calls"]?.items ?? []).map { ($0["name"]?.text ?? "", ($0["input"] ?? [:]).string) }
        for spec in ActionCatalog.all where spec.kind == .read && spec.channels.contains(.assistant) && spec.schema.fields.contains(where: { $0.name == "from" }) {
            calls += [31, 92].map { (spec.id, question(spec, days: $0).string) }
        }
        let tools = calls.enumerated().map { ("t\($0)", $1.0, $1.1) }, half = tools.count / 2
        let revised = ServerProblem(["code": "revision_changed", "revision": "2.2"], status: 409)
        let server = ScriptedServer([
            Script.calls(Array(tools.prefix(half))), .problem(ServerProblem(.offline)), .problem(revised), Script.calls(Array(tools.dropFirst(half))), Script.says("Fertig."), Script.says("Gern."),
        ])
        let engine = ChatEngine(server: server, host: app, runner: app.actions)
        _ = await engine.ask(try #require(CoachQuestion(typed: "Alles bitte").outgoing), model: .thorough) { _ in }
        let reply = await engine.retry(model: .thorough) { _ in }
        #expect(reply.state == .done)
        reading(reply.parts.compactMap { part in
            guard case .read(let read) = part else { return nil }
            return read.title + read.lines.map { "\n\($0.title ?? ""): \($0.text)" }.joined()
        })
        for (index, record) in app.changes.filter({ $0.state == .waiting }).enumerated() {
            if index % 2 == 0, case .done(let done) = await app.actions.accept(record.id) { engine.note(AppHint(.accepted, done)) }
            else { await app.actions.decline(record.id); engine.note(AppHint(.declined, record)) }
        }
        for record in app.changes where record.state == .applied { if case .done = await app.actions.undo(record.id) { engine.note(AppHint(.undone, record)) } }
        app.world.now += 20_000
        _ = await engine.ask(try #require(CoachQuestion(typed: "Danke").outgoing), model: .thorough) { _ in }
        #expect(server.calls.count == 6)
        return server.bodies.map(\.string)
    }

    /// Alle Anfragen an den Server. Hier steht zu jeder, was hinausgeht. Ein neuer Fall ohne Zeile übersetzt nicht.
    @MainActor @Test func jederAusgangZumServer() async throws {
        var clean = world
        clean.records[lastDay.adding(-118)] = nil
        clean.compute()
        for kind in ServerCall.Kind.allCases {
            switch kind {
            case .chat:
                let before = try await conversation(clean), after = try await conversation(marked())
                #expect(before.count == after.count && before[0].count > 1500 && (before.last?.count ?? 0) > 100_000)
                for (old, new) in zip(before, after) where old != new {
                    let at = max(0, zip(new, old).prefix { $0 == $1 }.count - 80)
                    Issue.record("Geschützte Werte ändern das Gespräch: „\(old.dropFirst(at).prefix(160))“ wird „\(new.dropFirst(at).prefix(160))“")
                }
            case .meal: // Kennt keine eigenen Daten, nur Beschreibung und Foto.
                #expect(ServerCall.meal("Brot", photo: nil)?.content == ["kind": "meal", "contract": .number(Double(ActionCatalog.contract)), "messages": [["role": "user", "content": [["type": "text", "text": "Schätze diese Mahlzeit: Brot"]]]]])
            case .research: // Nur die Frage, neben Art und Fassung.
                let question = try #require(ResearchQuestion("Hilft Magnesium?"))
                #expect(ServerCall.research(question).content == ["kind": "research", "contract": .number(Double(ActionCatalog.contract)), "question": "Hilft Magnesium?"])
            case .cards:
                let old = try #require(CardBrief(clean.read)), new = try #require(CardBrief(marked().read))
                #expect(ServerCall.cards(old) == ServerCall.cards(new) && ServerCall.cards(new).consent == .claude, "Geschützte Werte ändern die Anfrage für die Karten")
            case .account: #expect(ServerCall.account.content == nil && ServerCall.account.path == "/functions/v1/account")
            case .deleteAccount: #expect(ServerCall.deleteAccount.content == nil && ServerCall.deleteAccount.method == "DELETE")
            case .signUp: #expect(ServerCall.signUp(try #require(InviteCode("ABCDEFGH23"))).content == ["data": ["invite": "ABCDEFGH23"]])
            case .refresh: #expect(ServerCall.refresh("r").content == ["refresh_token": "r"])
            case .putArea: // Alle Bereiche im Wortlaut, samt dem Kennzeichen für den Vergleich.
                let other = marked()
                #expect(other.carriesMarks(on: lastDay))
                for area in ShareArea.allCases {
                    let old = AreaExport.data(area, in: clean.read), new = AreaExport.data(area, in: other.read)
                    #expect(ServerCall.putArea(area, old, sharing: 3) == ServerCall.putArea(area, new, sharing: 3) && SyncState.mark(old) == SyncState.mark(new), "\(area)")
                    let call = try #require(ServerCall.putArea(area, new, sharing: 3))
                    #expect(Set(call.content?.fields?.keys.map { $0 } ?? []) == ["schema", "as_of", "sharing", "data"] && call.path == "/functions/v1/sync/areas/\(area.rawValue)")
                }
            // Alles Weitere kennt nur Kennungen des Servers, Namen von Bereichen und die Zahl von der Seite.
            case .deleteArea: #expect(ServerCall.deleteArea(.sleep).content == nil && ServerCall.deleteArea(.sleep).path == "/functions/v1/sync/areas/sleep")
            case .deleteCopy: #expect(ServerCall.deleteCopy.content == nil && ServerCall.deleteCopy.path == "/functions/v1/sync")
            case .newPairing: #expect(ServerCall.newPairing.content == nil)
            case .pairing: #expect(ServerCall.pairing.content == nil)
            case .confirmPairing: #expect(ServerCall.confirmPairing(42).content == ["number": 42])
            case .authorization: #expect(ServerCall.authorization("a-1")?.content == nil && ServerCall.authorization("a/../b") == nil && ServerCall.authorization("") == nil)
            case .consentToClient: #expect(ServerCall.consentToClient("a-1")?.content == ["action": "approve"])
            case .approvePairing: #expect(ServerCall.approvePairing([.sleep, .training], writing: [.training], redirect: "r").content == ["areas": ["sleep", "training"], "write_areas": ["training"], "redirect_url": "r"])
            case .denyPairing: #expect(ServerCall.denyPairing.content == nil)
            case .connections: #expect(ServerCall.connections.content == nil)
            case .changeConnection:
                let raw: JSONValue = ["id": "3F2504E0-4F89-11D3-9A0C-0305E82C3301", "client_id": "3f2504e0-4f89-11d3-9a0c-0305e82c3302", "created_at": "2026-06-17T10:00:00Z"]
                let call = ServerCall.changeConnection(try #require(AIConnection(raw)), [.load], writing: [])
                #expect(call.content == ["areas": ["load"], "write_areas": []] && call.path == "/functions/v1/connect/connections/3f2504e0-4f89-11d3-9a0c-0305e82c3301")
            case .changes: #expect(ServerCall.changes.content == nil && ServerCall.changes.path == "/functions/v1/sync/changes")
            // Der Typ kennt nur feste Zustände und Gründe, keinen Text.
            case .reportChange:
                let call = ServerCall.reportChange(try #require(UUID(uuidString: "3F2504E0-4F89-11D3-9A0C-0305E82C3301")), ChangeReport(.needsConfirmation, .conflict))
                #expect(call.content == ["state": "needs_confirmation", "reason": "conflict"] && call.path == "/functions/v1/sync/changes/3f2504e0-4f89-11d3-9a0c-0305e82c3301")
                #expect(ServerCall.reportChange(UUID(), ChangeReport(.applied, .conflict)).content == ["state": "applied"])
            case .deleteConnection: #expect(ServerCall.deleteConnection("a")?.content == nil)
            case .revokeClient: #expect(ServerCall.revokeClient("a")?.path == "/auth/v1/user/oauth/grants?client_id=a" && ServerCall.revokeClient("a&b=c") == nil)
            }
        }
    }

    /// Eigene Einträge ohne Freigabe, deren Name in keiner Wortliste steht: Weder Name noch Kennung noch Zusammenhang gehen hinaus.
    @MainActor @Test func eigeneEintraegeOhneFreigabeErreichenDenServerNie() async throws {
        var world = world
        let names = ["Zwirbelkur", "Insulin", "Regelbeschwerden"], shared = JournalTag(id: "custom-" + UUID().uuidString, name: "Lesen", symbol: "book", isCustom: true, isShared: true)
        world.own.tags += names.map { JournalTag(id: "custom-" + UUID().uuidString, name: $0, symbol: "book", isCustom: true) } + [shared]
        for tag in world.own.tags.suffix(4) { for back in 0..<80 { world.own.journal.append(JournalEntry(day: lastDay.adding(-back), tagID: tag.id, value: Double(back % 2))) } }
        world.compute()
        world.output.insights += world.own.tags.suffix(4).map(insight)
        let sent = try await conversation(world).joined()
        for tag in world.own.tags.suffix(4).dropLast() { #expect(!sent.contains(tag.name) && !sent.contains(tag.id), "\(tag.name)") }
        #expect(sent.contains("Lesen") && sent.contains(shared.id))
    }

    /// Alkohol und Rauchen stammen aus dem Journal und gehen nur mit ihm hinaus.
    @Test func koerperOhneJournalNenntKeineGewohnheiten() {
        var world = world
        for back in 0..<60 { for id in ["alcohol", "smoking"] { world.own.journal.append(JournalEntry(day: lastDay.adding(-back), tagID: id, value: 2)) } }
        world.compute()
        var context = world.read
        func markers(_ value: JSONValue) -> [String] { (value["markers"]?.items ?? []).compactMap { $0["name"]?.text } }
        #expect(markers(AreaExport.data(.body, in: context)).filter(["Alkohol", "Rauchen"].contains).count == 2)
        context.shared.remove(.journal)
        let left = markers(AreaExport.data(.body, in: context))
        #expect(!left.isEmpty && !left.contains("Alkohol") && !left.contains("Rauchen"))
        for channel in ActionSpec.Channel.allCases {
            guard case .success(let value) = ActionReader.run("get_body_age", [:], channel: channel, in: context) else { Issue.record("keine Antwort"); continue }
            #expect(markers(value) == left)
        }
    }

    @Test func umbenanntBleibtVerborgen() {
        var world = world
        world.own.tags.append(JournalTag(id: "custom-aaaaaaaa-0000-4000-8000-000000000000", name: "Lesen", symbol: "book", isCustom: true, isShared: true))
        world.own.journal.append(JournalEntry(day: lastDay, tagID: "custom-aaaaaaaa-0000-4000-8000-000000000000", value: 1))
        world.output.insights = world.own.tags.suffix(1).map(insight)
        #expect(world.get("get_journal", period(3)).string.contains("custom-aaaa") && world.get("get_journal", period(3))["insights"]?.items?.count == 1)
        // Nach dem Umbenennen gilt der neue Name, auch für schon gerechnete Zusammenhänge und beim Schreiben.
        world.own.tags[world.own.tags.count - 1].name = "Periode"
        #expect(!world.get("get_journal", period(3), .mcp).string.contains("custom-aaaa"))
        let write = ActionEngine.plan("set_journal_entry", ["tag_id": "custom-aaaaaaaa-0000-4000-8000-000000000000", "date": .string(lastDay.description), "value": 1], channel: .assistant, in: world.edit())
        guard case .notFound(let reason) = write.failure else { Issue.record("Schreiben auf Verborgenes"); return }
        #expect(!reason.model.contains("Periode") && !reason.user.contains("Periode"))
        // Auch ein umbenannter mitgelieferter Eintrag.
        world.own.tags[0].name = "Zyklus"
        #expect(!world.get("get_journal", period(3), .mcp).string.contains("\"\(world.own.tags[0].id)\""))
    }

    @Test func nichtFreigegebeneZaehlenNurAlsAnzahl() {
        var world = world
        let before = world.get("get_journal", period(7))["not_shared"]?.int ?? -1
        world.own.tags += [JournalTag(id: "custom-bbbbbbbb-0000-4000-8000-000000000000", name: "Tagebuch geführt", symbol: "book", isCustom: true), JournalTag(id: "custom-cccccccc-0000-4000-8000-000000000000", name: "Eisprung", symbol: "drop", isCustom: true)]
        world.own.journal.append(JournalEntry(day: lastDay, tagID: "custom-bbbbbbbb-0000-4000-8000-000000000000", value: 1))
        let after = world.get("get_journal", period(7))
        #expect(after["not_shared"]?.int == before + 1 && !after.string.contains("custom-") && !after.string.contains("Tagebuch"))
        #expect(ActionEngine.plan("set_journal_entry", ["tag_id": "custom-bbbbbbbb-0000-4000-8000-000000000000", "date": .string(lastDay.description), "value": 1], channel: .mcp, in: world.edit()).failure != nil)
    }

    @Test func beschwerdenLiestNurDieEigeneKI() {
        var world = world
        for id in ["illness", "pain"] { world.own.journal.append(JournalEntry(day: lastDay, tagID: id, value: 1)) }
        world.output.insights = world.own.tags.filter { ["illness", "pain"].contains($0.id) }.map(insight)
        // Jede lesende Aktion des Assistenten, dazu der Text für ein Sprachmodell. Der Export geht nur an die eigene KI.
        let assistant = outputs(world).filter { $0.key.contains(" assistant ") }
        #expect(assistant.count > 20)
        let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
        for (name, text) in assistant.merging(["Coach": String(reflecting: coach.insights)], uniquingKeysWith: { $1 }) {
            for word in ["illness", "\"pain\"", "Krank", "Schmerz"] { #expect(!text.contains(word), "\(name): \(word)") }
        }
        let own = world.get("get_journal", period(7), .mcp).string
        #expect(own.contains("illness") && own.contains("\"pain\""))
    }

    @Test func verborgeneNamen() {
        for name in hiddenNames + ["REGEL", "regel", "Mens", "Schwangerschaftstest", "Hämoglobin", "HbA1c", "Zwischenblutung"] { #expect(PrivateWords.hide(entryNamed: name), "\(name)") }
        for name in ["Sauna", "Regelmäßig gegessen", "Tagebuch", "Arbeit", "Schlafzyklus App", "Vitamin D", "Eisen", "Menschen getroffen"] { #expect(!PrivateWords.hide(entryNamed: name), "\(name)") }
        for name in ["Mens", "Pille", "Blutung", "Blutungen", "Tage", "Regel", "Meine Tage", "Meine Regel stark", "Lauf mit Mens-Schmerzen"] { #expect(PrivateWords.hide(text: name), "\(name)") }
        for name in ["5 Tage Split", "Regel Nummer 1", "Drei-Tage-Plan", "Menschenkette", "Pillen sortieren"] { #expect(!PrivateWords.hide(text: name), "\(name)") }
        // Eine Liste für Namen und Gedächtnis: Was dort hierbleibt, bleibt es auch als Name von Eintrag, Mahlzeit, Training oder Plan.
        for name in ["Antibabypille", "Minipille", "Regelbeschwerden", "Regelkrämpfe", "Nüchternzucker 95", "Langzeitzucker", "RR 140/90", "140 zu 90", "Insulin", "Mein Zucker", "Wecker 6:10", "Arztbefund", "Glucose 95 mg/dl"] {
            #expect(PrivateWords.hide(entryNamed: name) && PrivateWords.hide(text: name) && PrivateWords.hide(memory: name), "\(name)")
        }
        for name in ["Periodisierung", "Regeneration", "Regelmäßig laufen", "Zuckerfreier Joghurt", "Apfel mit Zimtzucker", "Blutorangensaft", "Blutsauerstoff", "Laugenweckle", "Pupillen", "5/3/1 Kniebeuge", "Kamillentee", "Schlafpille"] {
            #expect(!PrivateWords.hide(entryNamed: name) && !PrivateWords.hide(text: name) && !PrivateWords.hide(memory: name), "\(name)")
        }
        // Die Einheit verrät es auch hinter einem harmlosen Namen.
        func tag(_ unit: String) -> JournalTag { JournalTag(id: "custom-x", name: "Oberer Wert", symbol: "book", input: .amount(unit: unit, step: 1), isCustom: true, isShared: true) }
        for unit in ["mmHg", "mg/dl", "mg / dL", "mmol/l"] { #expect(PrivateWords.hide(tag(unit)), "\(unit)") }
        for unit in ["Min.", "Seiten", "mg", "ml", "km"] { #expect(!PrivateWords.hide(tag(unit)), "\(unit)") }
    }

    /// Fremder Text kann in keinem festen Feld stehen: Die Form lässt nur die Namen der App durch.
    @Test func festeNamenStattFreitext() throws {
        for (area, list) in [(ShareArea.body, "markers"), (.recovery, "days")] {
            let good = AreaExport.data(area, in: world.read), first = try #require(good[list]?.items?.first)
            let foreign: JSONValue = ["name": "Blutzucker nüchtern", "points": 128]
            let bad = area == .body ? first.with("name", "Blutzucker nüchtern") : first.with("parts", [foreign])
            #expect(throws: ActionFailure.self, "\(area)") { try AreaExport.form(area).check(good.with(list, [bad])) }
        }
        let training = AreaExport.data(.training, in: world.read), today = try #require(training["overview"])
        #expect(throws: ActionFailure.self) { try AreaExport.form(.training).check(training.with("overview", today.with("phase", "Zyklustag 14"))) }
    }

    /// Das Ziel eines Plans ist eigener Text. Nennt es etwas Geschütztes, geht es nicht hinaus, der Plan schon.
    @Test func planzielOhneGeschuetztes() throws {
        for (goal, stays) in [("Locker an drei Tagen", true), ("Blutdruck senken", false), ("Training nach Zyklus", false)] {
            var world = planWorld()
            world.own.plans[0].goal = goal
            let plan = try #require(AreaExport.data(.training, in: world.read)["plans"]?.items?.first { $0["name"] == "Laufplan" })
            #expect((plan["goal"]?.text == goal) == stays, "\(goal)")
        }
    }

    /// Auch Namen, die man selbst vergibt, auf beiden Wegen: Export und jede lesende Aktion, für den Assistenten wie für die eigene KI.
    @Test func eigeneNamenOhneGeschuetztes() throws {
        for word in ["Zyklus", "Blutdruck", "Menstruation", "Mens", "Pille", "Blutung", "Blutungen", "Meine Tage", "Ferritin"] {
            let world = named("\(word) Zwirbel"), all = outputs(world)
            #expect(all.count > 60)
            for (name, text) in all { #expect(!text.contains("Zwirbel"), "\(word) in \(name)") }
            let coach = CoachValues(world.own, Settled(), records: world.records, output: world.output, completed: [], needsHealthAccess: false)
            #expect(!rendered(coach.days).contains("Zwirbel") && !rendered(coach.training as Any).contains("Zwirbel") && !rendered(coach.plan as Any).contains("Zwirbel"), "\(word) im Assistenten")
        }
        // Harmlose Namen bleiben, sonst prüfte das hier nichts.
        let all = outputs(named("5 Tage Zwirbel"))
        for name in ["Export training", "Export nutrition", "get_plans assistant 0", "get_nutrition mcp 7", "get_overview mcp 0"] { #expect(all[name]?.contains("Zwirbel") == true, "\(name)") }
    }

    /// Alles, was einen Namen vom Nutzer trägt.
    private func named(_ name: String) -> World {
        var world = world
        world.own.plans = planWorld().own.plans
        world.own.plans[0].name = "\(name) Plan"; world.own.plans[0].goal = "\(name) Ziel"
        for week in world.own.plans[0].weeks.indices { for unit in world.own.plans[0].weeks[week].indices { world.own.plans[0].weeks[week][unit].title = "\(name) Einheit" } }
        world.own.routines = [Routine(name: "\(name) Routine", blocks: [])]
        for index in world.own.meals.indices.suffix(20) { world.own.meals[index].food.name = "\(name) Essen"; world.own.meals[index].food.brand = "\(name) Marke" }
        world.own.customExercises = [Exercise(id: "custom-" + UUID().uuidString, name: "\(name) Übung", primary: [.chest], equipment: .bodyweight)]
        for day in world.records.keys { for index in world.records[day]?.workouts.indices ?? 0..<0 { world.records[day]?.workouts[index].title = "\(name) Training" } }
        world.compute()
        return world
    }

    /// Auch was eine Änderung zurückmeldet, nennt sie nicht, weder im Ergebnis noch im Grund einer Ablehnung. Die Karte für den Nutzer schon.
    @Test func geschuetzteNamenBeimAendernBleibenHier() throws {
        var world = planWorld()
        world.own.plans[0].name = "Zyklus Zwirbel"; world.own.plans[0].weeks[1][1].title = "Pille Zwirbel"
        let plan = try #require(world.get("get_plans")["plans"]?.items?.first), unit = try #require(plan["weeks"]?.items?[1]["units"]?.items?.last)
        #expect(plan["name"] == nil && unit["title"] == nil)
        let edit: JSONValue = ["type": "update", "unit_id": unit["id"] ?? .null, "revision": unit["revision"] ?? .null, "minutes": 45]
        for (edits, isFine) in [([edit], true), ([edit.with("revision", "00000000")], false), ([edit, ["type": "remove_week", "week": 9]], false)] {
            let input: JSONValue = ["plan_id": plan["id"] ?? .null, "edits": .array(edits)]
            for channel in ActionSpec.Channel.allCases where ActionCatalog.find("change_plan")?.channels.contains(channel) == true {
                switch ActionEngine.plan("change_plan", input, channel: channel, in: world.edit()) {
                case .success(let outcome): #expect(isFine && !outcome.reply.string.contains("Zwirbel"), "\(outcome.reply.string)")
                case .failure(let failure): #expect(!isFine && !failure.reply.string.contains("Zwirbel"), "\(failure.reply.string)")
                }
            }
        }
    }

    /// Ein gestrichener Titel steckt auch nicht in der Kennung der Einheit. Alles Übrige ist bekannt, er ließe sich sonst erraten.
    @Test func gestricheneNamenStehenInKeinerKennung() throws {
        func revisions(_ title: String) throws -> (export: [String], unit: PlannedWorkout) {
            var world = planWorld()
            world.own.plans[0].weeks[1][0].title = title
            let units = AreaExport.data(.training, in: world.read)["plans"]?.items?.first { $0["name"] == "Laufplan" }?["weeks"]?.items?.flatMap { $0["units"]?.items ?? [] } ?? []
            return (units.compactMap { $0["revision"]?.text }, world.own.plans[0].weeks[1][0])
        }
        let first = try revisions("Lauf trotz Zyklus"), second = try revisions("Pille danach"), open = try revisions("Lauf 2a")
        #expect(first.export.count == 8 && first.export == second.export && open.export != first.export)
        // Dieselbe Rechnung prüft beim Ändern, ob die Einheit noch die gelesene ist.
        #expect(first.export.contains(first.unit.revision(week: 2)))
    }

    // MARK: Werte

    @Test func fehlendesFehltUndNullBleibtNull() throws {
        var world = world
        world.records[lastDay]?.steps = 0; world.records[lastDay]?.caffeineMg = 0; world.records[lastDay]?.waterMl = nil; world.records[lastDay]?.vo2Max = nil
        world.own.meals = []
        world.compute()
        let load = try #require(world.get("get_load", period(1))["days"]?.items?.first), food = try #require(world.get("get_nutrition", period(1))["days"]?.items?.first)
        #expect(load["steps"] == 0 && food["caffeine_mg"] == 0 && food["water_ml"] == nil && food["kcal"] == nil && food["meals"] == nil && food["goals"] != nil)
        #expect(world.get("get_vitals", period(1))["days"]?.items?.first?["vo2max"] == nil)
        #expect(planWorld().get("get_sleep", period(7))["days"] == [] && planWorld().get("get_body_age") == [:])
    }

    @Test func wochenmittelNurFuerDenAssistenten() throws {
        #expect(world.get("get_sleep", period(31))["days"]?.items?.count == 31 && world.get("get_sleep", period(32), .mcp)["days"]?.items?.count == 32)
        let weeks = try #require(world.get("get_sleep", period(32))["weeks"]?.items), days = try #require(world.get("get_sleep", period(3), .mcp)["days"]?.items)
        #expect(world.get("get_sleep", period(32))["days"] == nil && weeks.last?["days"]?.int == 3)
        let mean = days.compactMap { $0["asleep_min"]?.double }.reduce(0, +) / 3
        #expect(abs((weeks.last?["asleep_min"]?.double ?? 0) - mean) < 0.06)
    }

    @Test func zahlenGleichenDenBerichten() throws {
        let day = try #require(world.output.days[lastDay]), sleep = try #require(world.get("get_sleep", period(1))["days"]?.items?.first)
        #expect(sleep["score"]?.double == day.sleep?.score.rounded() && sleep["need_min"]?.double == day.sleep?.needMinutes.rounded())
        #expect(sleep["wake_time"]?.text == day.sleep?.wakeTime.clock(berlin))
        #expect(world.get("get_body_age")["age_years"]?.double == world.output.bioAge.map { $0.chronological.rounded(.down) })
        #expect(world.get("search_exercises", ["query": "curl"])["exercises"]?.items?.count == 20)
    }

    // MARK: Export

    @Test func exportPasstZumSchemaUndZurUebersicht() throws {
        let overview = world.get("get_overview", [:], .mcp)
        for area in ShareArea.allCases {
            for world in [world, planWorld()] {
                let data = AreaExport.data(area, in: world.read)
                do { try AreaExport.form(area).check(data) } catch { Issue.record("\(area): \(error)") }
            }
            let data = AreaExport.data(area, in: world.read), bytes = data.encoded().count
            #expect(bytes < AreaExport.maximumBytes, "\(area): \(bytes) Byte")
            #expect(data["overview"] == overview["areas"]?[area.rawValue], "\(area)")
            #expect(data["is_demo"] == false && data["as_of"] == "2026-06-17T19:00:00+02:00" && data["schema"] == 2 && data["guide"] == nil)
        }
        #expect(AreaExport.data(.sleep, in: world.read)["days"]?.items?.count == 90)
        #expect(throws: ActionFailure.self) { try AreaExport.form(.sleep).check(AreaExport.data(.sleep, in: world.read).with("bloodPressure", 120)) }
    }

    @Test func zuGrosserExportVerliertZuerstAlteMahlzeiten() throws {
        let full = AreaExport.data(.nutrition, in: world.read), bytes = full.encoded().count
        let cut = AreaExport.fitted(full.fields ?? [:], today: lastDay, limit: bytes - 1)
        let days = try #require(cut["days"]?.items)
        #expect(days.count == full["days"]?.items?.count)
        #expect(days.allSatisfy { ($0["date"]?.text ?? "") >= lastDay.adding(-30).description || $0["meals"] == nil } && days.contains { $0["meals"] != nil })
        let training = AreaExport.data(.training, in: world.read)
        #expect(training["strength"] != nil && AreaExport.fitted(training.fields ?? [:], today: lastDay, limit: 10)["strength"] == nil)
    }

    /// Was fehlt, kann auch gekürzt sein: Keine Beschreibung für die eigene KI sagt, es sei nicht gemessen oder eingetragen, ohne das zu nennen.
    @Test func gekuerztHeisstNichtNichtEingetragen() {
        let summaries = ActionCatalog.all.filter { $0.access != .ownChanges && $0.channels.contains(.mcp) && $0.kind == .read }.map(\.summary)
        let gaps = summaries.filter { $0.contains(#/(nicht|nichts|nie|kein\w*) (gemessen|eingetragen|erfasst|vorhanden|getrackt)/#) }
        #expect(gaps.count >= 2 && gaps.allSatisfy { $0.contains("gekürzt") }, "\(gaps)")
        #expect(!summaries.contains { $0.contains(#/\b[Aa]lle Trainings/#) })
    }

    /// Journal und Pläne verlieren zuerst das Älteste, der laufende Plan bleibt ganz, und der Text sagt es dazu.
    @Test func zuGrosserExportVerliertDasAeltesteZuerst() throws {
        let journal = AreaExport.data(.journal, in: world.read), all = try #require(journal["entries"]?.items)
        let limit = journal.encoded().count * 2 / 3, short = AreaExport.fitted(journal.fields ?? [:], today: lastDay, limit: limit)
        let left = try #require(short["entries"]?.items)
        #expect(short.encoded().count <= limit && !left.isEmpty && left == Array(all.suffix(left.count)) && short["tags"] == journal["tags"])
        #expect(short["is_shortened"] == true && journal["is_shortened"] == nil)

        var world = planWorld()
        for weeks in 1...4 {
            var old = world.own.plans[0]
            old.id = UUID(); old.name = "Alt \(weeks)"; old.start = lastDay.monday.adding(-70 * weeks); old.status = .finished
            world.own.plans.insert(old, at: 0)
        }
        let training = AreaExport.data(.training, in: world.read)
        func names(_ limit: Int) throws -> [String] {
            let cut = AreaExport.fitted(training.fields ?? [:], today: lastDay, limit: limit)
            try AreaExport.form(.training).check(cut)
            return (cut["plans"]?.items ?? []).compactMap { $0["name"]?.text }
        }
        #expect(try names(training.encoded().count - 1).contains("Alt 1") && !names(training.encoded().count - 1).contains("Alt 4"))
        #expect(try names(10) == ["Laufplan"])
    }

    /// Was `search_exercises` liefert, lässt sich wieder als Filter benutzen.
    @Test func gefundeneMuskelnSindWiederEinFilter() throws {
        let hit = try #require(world.get("search_exercises", ["query": "Kniebeuge"])["exercises"]?.items?.first)
        let muscle = try #require(hit["muscles"]?.items?.first)
        #expect(world.get("search_exercises", ["query": "Kniebeuge", "muscle": muscle])["exercises"]?.items?.contains(hit) == true)
    }

    // MARK: Vertrag

    /// Eine verbundene KI bekommt `waiting_for_iphone`, nie die Antworten des Assistenten, und bei ihr geschieht nichts sofort.
    @Test func beschreibungenPassenZuBeidenKanaelen() {
        let shared = ActionCatalog.all.filter { $0.channels.contains(.mcp) }
        for spec in shared {
            #expect(!spec.summary.contains("shown_to_user") && !spec.summary.contains("state:") && !spec.summary.contains("sofort") && !spec.summary.contains("Gespräch"), "\(spec.id)")
        }
        #expect(shared.filter { $0.assistantNote?.contains("shown_to_user") == true }.map(\.id) == ["log_drink", "set_journal_entry", "log_workout", "save_routine", "undo_change"])
        // Mit „ändern ohne Nachfrage“ fragt niemand mehr. Eine Mahlzeit bestätigt die Person immer.
        for spec in shared where spec.kind == .write && spec.id != "log_meal" {
            for promise in ["bestätigt", "Bestätigung", "Zustimmung", "Vorschlag", "vorgeschlagen", "chlägt"] { #expect(!spec.summary.contains(promise), "\(spec.id): \(promise)") }
        }
        #expect(ActionCatalog.all.allSatisfy { $0.assistantNote == nil || $0.channels.contains(.assistant) })
    }

    /// Je Fassung der Fingerabdruck von Katalog und Bereichen. Liegt eine Fassung auf `main`, bleibt ihre Zeile für immer:
    /// Dann braucht jede Änderung die nächste Nummer und eine neue Zeile. `Scripts/pruefe.sh` vergleicht zusätzlich mit `main`.
    private static let fingerprints = [1: "2e6d883b", 2: "65bef429", 3: "6a21fcff", 4: "297a993c", 6: "9688bd1b", 7: "bdc893ce", 8: "50a8df23"]
    @Test func geaenderterVertragBrauchtEineNeueNummer() {
        let print = Stable.short(Contract.actions.string + Contract.areas.string)
        #expect(Self.fingerprints[ActionCatalog.contract] == print,
                "Katalog oder Bereiche sind anders, neu ist \(print). Lösung: Liegt Fassung \(ActionCatalog.contract) schon auf main, die Nummer erhöhen und eine Zeile ergänzen, sonst die Zeile ersetzen.")
    }

    /// `Scripts/vertrag.sh` setzt `VERTRAG_SCHREIBEN`, dann entstehen die Dateien neu. Sonst müssen sie zum Code passen.
    @Test func vertragIstGleichDemCode() throws {
        for (name, value) in Contract.files {
            let url = Self.folder.appendingPathComponent(name)
            if ProcessInfo.processInfo.environment["VERTRAG_SCHREIBEN"] != nil {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try (value.encoded(pretty: true) + Data("\n".utf8)).write(to: url)
            }
            let saved = try? JSONValue(data: Data(contentsOf: url))
            #expect(saved == value, "Vertrag/\(name) ist veraltet. Lösung: Scripts/vertrag.sh ausführen und bei neuem Inhalt die Nummer erhöhen.")
        }
    }
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Vertrag").standardizedFileURL

    @Test func beispielePassenZumCode() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.appendingPathComponent("beispiele").path).sorted()
        #expect(names.count >= 12)
        for name in names {
            let data = try Data(contentsOf: Self.folder.appendingPathComponent("beispiele/\(name)"))
            if name.contains("recherche") { try checkResearch(data, name); continue }
            if name.hasSuffix(".sse") { try checkStream(String(decoding: data, as: UTF8.self), name); continue }
            let json = try JSONValue(data: data)
            if name.hasPrefix("aufrufe") {
                for call in json["calls"]?.items ?? [] { try checkCall(call["name"], call["input"], isValid: call["valid"]?.flag ?? true, name) }
                #expect(Set((json["calls"]?.items ?? []).compactMap { $0["name"]?.text }) == Set(ActionCatalog.all.map(\.id)))
            } else if name.hasPrefix("bereich-") {
                let area = try #require(ShareArea(rawValue: String(name.dropFirst(8).dropLast(5))))
                do { try AreaExport.form(area).check(json) } catch { Issue.record("\(name): \(error)") }
            } else if name.hasPrefix("mahlzeit") {
                #expect(EstimateCheck.review(try JSONDecoder().decode(MealEstimate.self, from: data), own: []).dropped == 0, "\(name)")
            } else if name.hasPrefix("karten") {
                let brief = try #require(try cardBrief()), given = json["cards"]?.items?.count
                #expect(given != nil && brief.cards(in: data)?.count == given, "\(name): Eine Karte besteht die Prüfung nicht")
            } else if name == "anfrage-karten.json" {
                #expect(json["kind"] == "cards" && json["contract"]?.int == ActionCatalog.contract); #expect(try cardBrief() != nil)
            } else {
                #expect(json["messages"]?.items?.isEmpty == false && json["contract"]?.int == ActionCatalog.contract, "\(name)")
                try checkOpening(json["messages"]?.items?.first, name)
                try checkResults(json["messages"]?.items ?? [], name)
                for message in json["messages"]?.items ?? [] { for block in message["content"]?.items ?? [] where block["type"] == "tool_use" { try checkCall(block["name"], block["input"], isValid: true, name) } }
            }
        }
        for area in ShareArea.allCases { #expect(names.contains("bereich-\(area.rawValue).json")) }
    }

    private func cardBrief() throws -> CardBrief? {
        let request = try JSONValue(data: Data(contentsOf: Self.folder.appendingPathComponent("beispiele/anfrage-karten.json"))), content = request["messages"]?.items?.first?["content"]?.items
        #expect(content?.count == 1)
        return CardBrief(checked: try JSONValue(data: Data((content?.first?["text"]?.text ?? "").utf8)))
    }

    private func checkCall(_ name: JSONValue?, _ input: JSONValue?, isValid: Bool, _ file: String) throws {
        let spec = try #require(name?.text.flatMap(ActionCatalog.find), "\(file): unbekannte Aktion"), input = try #require(input)
        if isValid { do { try spec.schema.check(input) } catch { Issue.record("\(file), \(spec.id): \(error)") } }
        else { #expect(throws: ActionFailure.self, "\(file), \(spec.id)") { try spec.schema.check(input) } }
    }

    /// Recherche im Netz: eine Anfrage mit nur der Frage, eine Absage vor dem Strom und Ströme mit einem einzigen Ereignis.
    private func checkResearch(_ data: Data, _ file: String) throws {
        if file == "anfrage-recherche.json" {
            let question = try #require(ResearchQuestion("Hilft Magnesium beim Einschlafen?")), json = try JSONValue(data: data)
            try ResearchForm.request.check(json)
            #expect(ServerCall.research(question).content == json)
        } else if file.hasSuffix(".json") {
            #expect(ServerProblem(try JSONValue(data: data), status: 503) == ServerProblem(.researchOff))
        } else {
            var reader = EventReader()
            let events = reader.take(data)
            guard file != "recherche-abgerissen.sse" else { #expect(events.isEmpty); return }
            #expect(events.map(\.name) == ["lichtstand"], "\(file)")
            let last = try JSONValue(data: Data((events.first?.data ?? "").utf8))
            guard file != "recherche-gestoert.sse" else { #expect(ServerProblem(last) == ServerProblem(.unavailable)); return }
            #expect(last["type"] == "done" && Quota(last["quota"]) != nil, "\(file)")
            try ResearchForm.answer.check(try #require(last["answer"]))
            let isEmergency = file == "recherche-notfall.sse"
            #expect(last["answer"]?["sources"]?.items?.isEmpty == (isEmergency || file == "recherche-ohne-quellen.sse"), "\(file)")
            #expect(last["answer"]?["needs_help"]?.flag == (isEmergency ? true : nil), "\(file)")
        }
    }

    /// Übersicht als JSON in einem eigenen Block, die Frage zuletzt.
    private func checkOpening(_ message: JSONValue?, _ file: String) throws {
        let texts = (message?["content"]?.items ?? []).compactMap { $0["text"]?.text }
        let values = texts.compactMap { try? JSONValue(data: Data($0.utf8)) }.filter { $0.fields != nil }
        let isCheckIn = file == "anfrage-check-in.json"
        #expect(texts.count >= 3 && values.count == 1 && (isCheckIn ? texts.dropLast().last?.hasPrefix("[Check-in:") : texts.last?.hasSuffix("?")) == true, "\(file)")
        expect(try #require(values.first, "\(file)"), fits: "get_overview", file)
    }

    private func checkResults(_ messages: [JSONValue], _ file: String) throws {
        let blocks = messages.flatMap { $0["content"]?.items ?? [] }
        for block in blocks where block["type"] == "tool_result" {
            let call = try #require(blocks.first { $0["type"] == "tool_use" && $0["id"] == block["tool_use_id"] }, "\(file)")
            let answer = try JSONValue(data: Data((block["content"]?.text ?? "").utf8))
            if block["is_error"] == true { try ActionFailure.form.check(answer) } else { expect(answer, fits: call["name"]?.text ?? "", file) }
        }
    }

    /// Setzt die Stücke eines Stroms zusammen und prüft jeden Aufruf darin.
    private func checkStream(_ text: String, _ file: String) throws {
        var calls: [Int: (name: String, json: String)] = [:], types: [String] = []
        for event in text.components(separatedBy: "\n\n") {
            guard let line = event.split(separator: "\n").first(where: { $0.hasPrefix("data: ") }) else { continue }
            let value = try JSONValue(data: Data(line.dropFirst(6).utf8)), index = value["index"]?.int ?? -1
            types.append(value["type"]?.text ?? "")
            if value["content_block"]?["type"] == "tool_use" { calls[index] = (value["content_block"]?["name"]?.text ?? "", "") }
            if let part = value["delta"]?["partial_json"]?.text { calls[index]?.json += part }
        }
        #expect(types.first == "message_start", "\(file)")
        try checkEnd(text, file)
        guard types.contains("message_stop") else { return }
        for (_, call) in calls { try checkCall(.string(call.name), JSONValue(data: Data((call.json.isEmpty ? "{}" : call.json).utf8)), isValid: true, file) }
    }

    /// Jeder nicht abgerissene Strom endet mit `event: lichtstand`, entweder `done` mit Kontingent oder `error` mit Grund.
    private func checkEnd(_ text: String, _ file: String) throws {
        let ends = text.components(separatedBy: "\n\n").filter { $0.hasPrefix("event: lichtstand\n") }
        guard file != "strom-abgerissen.sse" else { #expect(ends.isEmpty, "\(file)"); return }
        let last = try #require(text.trimmingCharacters(in: .newlines).components(separatedBy: "\n\n").last), end = try #require(ends.first, "\(file)")
        #expect(ends.count == 1 && end == last, "\(file)")
        let value = try JSONValue(data: Data(end.dropFirst("event: lichtstand\ndata: ".count).utf8))
        guard value["type"] == "done" else {
            #expect(value["type"] == "error" && value["code"]?.text?.isEmpty == false, "\(file)")
            return
        }
        let quota = value["quota"], used = try #require(quota?["used"]?.double, "\(file)"), reset = try #require(quota?["resets_at"]?.text, "\(file)")
        #expect((0...1).contains(used) && reset.hasSuffix("Z") && ISO8601DateFormatter().date(from: reset) != nil, "\(file)")
    }

    /// Erzeugt die Beispiele der Bereiche aus erfundenen Werten, nur wenn sie fehlen: Ihre Kennungen sind zufällig.
    @Test func bereichsbeispiele() throws {
        guard ProcessInfo.processInfo.environment["VERTRAG_SCHREIBEN"] != nil else { return }
        let folder = Self.folder.appendingPathComponent("beispiele")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = folder.appendingPathComponent("anfrage-erste-frage.json"), next = folder.appendingPathComponent("anfrage-nach-werkzeug.json")
        if !FileManager.default.fileExists(atPath: first.path) {
            let question = try #require(CoachQuestion(typed: "Wie habe ich diese Woche geschlafen?").outgoing)
            let opening: JSONValue = ["role": "user", "content": .array(opening(question, world))]
            let request: JSONValue = ["kind": "chat", "contract": .number(Double(ActionCatalog.contract)), "model": "standard", "persona": "calm", "messages": [opening]]
            try (request.encoded(pretty: true) + Data("\n".utf8)).write(to: first)
            // Dasselbe Gespräch eine Runde später.
            let old = try JSONValue(data: Data(contentsOf: next)), rest = (old["messages"]?.items ?? []).dropFirst()
            try (old.with("messages", .array([opening] + rest)).encoded(pretty: true) + Data("\n".utf8)).write(to: next)
        }
        for area in ShareArea.allCases {
            let url = folder.appendingPathComponent("bereich-\(area.rawValue).json")
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            var data = AreaExport.data(area, in: world.read).with("is_demo", false)
            // Zwei Tage und je zwei Einträge reichen als Beispiel.
            for key in ["days", "workouts", "entries"] { if let items = data[key]?.items { data = data.with(key, .array(Array(items.suffix(2)))) } }
            for key in ["routines", "tags", "insights", "markers"] { if let items = data[key]?.items { data = data.with(key, .array(Array(items.prefix(2)))) } }
            if let plan = data["plans"]?.items?.first { data = data.with("plans", [plan.with("weeks", .array(Array((plan["weeks"]?.items ?? []).prefix(2))))]) }
            if let strength = data["strength"] {
                var short = strength
                for key in ["exercises", "muscles"] { short = short.with(key, .array(Array((strength[key]?.items ?? []).prefix(2)))) }
                data = data.with("strength", short)
            }
            try (data.encoded(pretty: true) + Data("\n".utf8)).write(to: url)
        }
    }
}
