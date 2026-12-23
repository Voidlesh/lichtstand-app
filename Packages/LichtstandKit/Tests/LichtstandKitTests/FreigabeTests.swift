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
                    let arguments: JSONValue = hasPeriod ? period(days) : spec.id == "search_exercises" ? ["query": "Kniebeuge"] : [:]
                    switch ActionReader.run(spec.id, arguments, channel: channel, in: context) {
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
    private func marked() -> World {
        var world = world
        for day in world.records.keys {
            world.records[day]?.systolic = 7771; world.records[day]?.diastolic = 7772; world.records[day]?.bloodGlucose = 7773
        }
        // Ein Tag, an dem nur der Blutdruck gemessen wurde, darf nicht einmal als leerer Tag auftauchen.
        world.records[lastDay.adding(-118)] = nil
        world.own.profile.name = "Kanarienname"
        let marker = LabMarker.own(name: "Kanarienwert", unit: "mg/dl")
        world.own.labMarkers = [marker]
        world.own.labResults = [LabResult(markerID: "ldl", day: lastDay, value: 7774, unit: "mg/dl"), LabResult(markerID: marker.id, day: lastDay, value: 7775, unit: "mg/dl")]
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
        #expect(before.count > 60 && before.keys.sorted() == after.keys.sorted())
        // Gleicher Text heißt: kein geschützter Wert kommt vor und keiner hat etwas verschoben.
        for (name, text) in after {
            guard let old = before[name], text != old else { continue }
            let at = max(0, zip(text, old).prefix { $0 == $1 }.count - 60)
            Issue.record("\(name) ändert sich durch geschützte Werte: „\(old.dropFirst(at).prefix(120))“ wird „\(text.dropFirst(at).prefix(120))“")
        }
    }

    /// Was der Coach an ein Sprachmodell gibt, auf dem Gerät oder bei Claude.
    @Test func kanarieImCoach() {
        let marked = marked()
        let values = CoachValues(marked.own, records: marked.records, output: marked.output, completed: [], needsHealthAccess: false)
        #expect(values.days.count > 100 && !values.insights.isEmpty && values.training != nil && values.biologicalAge != nil)
        let text = String(reflecting: values.days.values.sorted { $0.day < $1.day }.suffix(3)) + String(reflecting: values.insights) + String(reflecting: values.training)
        for word in (7771...7775).map({ "\($0).0" }) + ["Kanarie", "kanarie"] + hiddenNames { #expect(!text.contains(word), "\(word)") }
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
        guard case .notFound(let text) = write.failure else { Issue.record("Schreiben auf Verborgenes"); return }
        #expect(!text.contains("Periode"))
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
        let coach = CoachValues(world.own, records: world.records, output: world.output, completed: [], needsHealthAccess: false)
        for (name, text) in assistant.merging(["Coach": String(reflecting: coach.insights)], uniquingKeysWith: { $1 }) {
            for word in ["illness", "\"pain\"", "Krank", "Schmerz"] { #expect(!text.contains(word), "\(name): \(word)") }
        }
        let own = world.get("get_journal", period(7), .mcp).string
        #expect(own.contains("illness") && own.contains("\"pain\""))
    }

    @Test func verborgeneNamen() {
        for name in hiddenNames + ["REGEL", "regel", "Mens", "Schwangerschaftstest", "Hämoglobin", "HbA1c", "Zwischenblutung"] { #expect(PrivateWords.hide(entryNamed: name), "\(name)") }
        for name in ["Sauna", "Regelmäßig gegessen", "Tagebuch", "Arbeit", "Schlafzyklus App", "Vitamin D", "Eisen", "Menschen getroffen"] { #expect(!PrivateWords.hide(entryNamed: name), "\(name)") }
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
            #expect(data["is_demo"] == false && data["as_of"] == "2026-06-17T19:00:00+02:00" && data["schema"] == 1)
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

    // MARK: Vertrag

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
            } else {
                #expect(json["messages"]?.items?.isEmpty == false && json["contract"]?.int == ActionCatalog.contract, "\(name)")
                try checkOpening(json["messages"]?.items?.first, name)
                try checkResults(json["messages"]?.items ?? [], name)
                for message in json["messages"]?.items ?? [] { for block in message["content"]?.items ?? [] where block["type"] == "tool_use" { try checkCall(block["name"], block["input"], isValid: true, name) } }
            }
        }
        for area in ShareArea.allCases { #expect(names.contains("bereich-\(area.rawValue).json")) }
    }

    private func checkCall(_ name: JSONValue?, _ input: JSONValue?, isValid: Bool, _ file: String) throws {
        let spec = try #require(name?.text.flatMap(ActionCatalog.find), "\(file): unbekannte Aktion"), input = try #require(input)
        if isValid { do { try spec.schema.check(input) } catch { Issue.record("\(file), \(spec.id): \(error)") } }
        else { #expect(throws: ActionFailure.self, "\(file), \(spec.id)") { try spec.schema.check(input) } }
    }

    /// Übersicht als JSON in einem eigenen Block, die Frage zuletzt.
    private func checkOpening(_ message: JSONValue?, _ file: String) throws {
        let texts = (message?["content"]?.items ?? []).compactMap { $0["text"]?.text }
        let values = texts.compactMap { try? JSONValue(data: Data($0.utf8)) }.filter { $0.fields != nil }
        #expect(texts.count >= 3 && texts.last?.hasSuffix("?") == true && values.count == 1, "\(file)")
        expect(try #require(values.first, "\(file)"), fits: "get_overview", file)
    }

    private func checkResults(_ messages: [JSONValue], _ file: String) throws {
        let blocks = messages.flatMap { $0["content"]?.items ?? [] }
        for block in blocks where block["type"] == "tool_result" {
            let call = try #require(blocks.first { $0["type"] == "tool_use" && $0["id"] == block["tool_use_id"] }, "\(file)")
            expect(try JSONValue(data: Data((block["content"]?.text ?? "").utf8)), fits: call["name"]?.text ?? "", file)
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
            let opening: JSONValue = ["role": "user", "content": .array(ChatOpening.blocks("Wie habe ich diese Woche geschlafen?", in: world.read))]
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
