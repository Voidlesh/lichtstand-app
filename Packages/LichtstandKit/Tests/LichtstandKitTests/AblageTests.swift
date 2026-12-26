import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Dateien der eigenen Daten: beschädigt, gesperrt, voll, gelöscht. Jeder Test hat seinen eigenen Ordner.
@Suite struct AblageTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent("lichtstand-\(UUID().uuidString)", isDirectory: true)
    private var folder: URL { home.appendingPathComponent("eigene-daten", isDirectory: true) }
    private var secret: URL { home.appendingPathComponent("vertraulich", isDirectory: true).appendingPathComponent("vertraulich.json") }
    private func store() -> FileStore { FileStore(folder: folder, confidentialFolder: home.appendingPathComponent("vertraulich", isDirectory: true)) }
    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    /// Alles, was unter `home` steht, als Text.
    private func contents() throws -> String {
        try FileManager.default.subpathsOfDirectory(atPath: home.path).map { home.appendingPathComponent($0) }.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }
    private func clean() { try? FileManager.default.removeItem(at: home) }

    private func talk(_ question: String, _ lifetime: Conversation.Lifetime? = nil, at date: Date? = nil) -> Conversation {
        var talk = Conversation(at: date ?? start, lifetime: lifetime, usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "a")
        talk.items = [Conversation.Item(isQuestion: true, text: question)]; talk.chat = ChatRecord()
        return talk
    }
    private func own() throws -> UserCollections {
        var own = UserCollections()
        own.talks.put(talk("Offene Frage")); own.talks.put(talk("Geheime Frage", .hour))
        try own.memories.add("Ich trainiere morgens.", at: start, isOwn: true)
        return own
    }

    /// Vertrauliches liegt in einem eigenen Ordner. Ist nichts mehr da, gibt es auch keine Datei.
    @Test func vertraulichesLiegtFuerSich() throws {
        defer { clean() }
        var files = store(), data = UserData(own: try own())
        try files.save(data)
        #expect(exists(secret) && !exists(file("vertraulich.json")) && exists(file("gespraeche.json")))
        var again = store()
        #expect(try again.load().talks == data.own.talks)
        let isGone = data.prune(at: start.addingTimeInterval(3600))
        #expect(isGone)
        try again.save(data)
        #expect(!exists(secret) && data.own.conversations.all.count == 1)
        #expect(try !contents().contains("Geheime"))
        // Noch einmal ohne Änderung, und danach wieder eins.
        try again.save(data)
        data.change(\.talks) { $0.put(talk("Neue geheime Frage", .hour)) }
        try again.save(data)
        #expect(exists(secret))
        try again.erase()
        #expect(!exists(secret) && !exists(folder))
    }

    /// Die erste Frage kommt ohne Netz zurück, dann schaltet die Person um und sendet noch einmal. Es gilt, was zuletzt zu sehen war:
    /// in der Datei, im Export und beim Ablaufen.
    @Test(arguments: [(nil, .hour), (.hour, nil), (.hour, .hour), (.day, .halfHour), (nil, nil)] as [(Conversation.Lifetime?, Conversation.Lifetime?)])
    func umschaltenNachErsterFrageOhneNetz(_ first: Conversation.Lifetime?, _ second: Conversation.Lifetime?) throws {
        defer { clean() }
        var files = store(), data = UserData(own: UserCollections()), stage = ConversationStage.planned(.init(lifetime: first, usesMemory: first == nil))
        let id = UUID(), items = [Conversation.Item(isQuestion: true, text: "Ganz eigene Frage")]
        func ask(_ persona: Persona) { stage.begin(id: id, at: start, provider: .claude, isThorough: false, persona: persona, sharing: "a") }
        func keep() { data.change(\.talks) { $0.keep(stage, items, ChatRecord(), isLoaded: false, at: start) } }
        ask(.calm); keep(); try files.save(data)
        // Nach dem Beginn lässt sich nichts mehr umstellen.
        stage.plan.lifetime = .sixHours
        #expect(stage.plan.lifetime == first && data.own.talks[id]?.lifetime == first)

        // Die Frage steht wieder im Feld, die Einstellungen sind dieselben.
        data.change(\.talks) { $0.remove(id) }
        stage.reopen()
        #expect(stage == .planned(.init(lifetime: first, usesMemory: first == nil)))
        // Aufräumen hält das leere Gespräch nicht für abgelaufen, und leer kommt es nie in die Liste.
        #expect(!stage.hasExpired(in: data.own.talks))
        keep()
        #expect(data.own.talks.isEmpty)

        stage.plan = .init(lifetime: second, usesMemory: second == nil)
        #expect(stage.plan.lifetime == second)
        ask(.direct); keep(); try files.save(data)
        var again = store()
        let read = try again.load().talks, stored = try #require(read[id])
        #expect(stored.lifetime == second && stored.usesMemory == (second == nil) && stored.persona == .direct)
        #expect(read.kept.all.count == (second == nil ? 1 : 0) && read.confidential.all.count == (second == nil ? 0 : 1))
        #expect(exists(secret) == (second != nil))
        if second != nil { #expect(try !String(contentsOf: file("gespraeche.json"), encoding: .utf8).contains("Ganz eigene Frage")) }
        #expect(try String(decoding: UserExport(data).json(), as: UTF8.self).contains("Ganz eigene Frage") == (second == nil))
        _ = data.prune(at: start.addingTimeInterval(second?.seconds ?? 1_000_000))
        #expect((data.own.talks[id] == nil) == (second != nil) && stage.hasExpired(in: data.own.talks) == (second != nil))
    }

    /// Ein Gespräch steht nie in beiden Listen, auch wenn es die Seite wechselt.
    @Test func nieInBeidenListen() {
        var book = UserCollections().talks
        let id = UUID()
        for lifetime in [nil, .hour, nil] as [Conversation.Lifetime?] {
            book.put(Conversation(id: id, at: start, lifetime: lifetime, usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "a"))
            #expect(book.kept.all.count + book.confidential.all.count == 1 && book[id]?.lifetime == lifetime)
        }
    }

    /// Auch während die Beispieldaten zu sehen sind, laufen die eigenen ab. Eine laufende Antwort zählt als Nutzung.
    @Test func aufraeumenTrifftDieEigenenDaten() throws {
        var data = UserData(own: try own())
        let id = try #require(data.own.confidential.all.first).id
        data.change(\.settings) { $0.demoMode = true }
        var sample = UserCollections()
        sample.talks.put(talk("Beispiel", .day))
        data.show(sample: sample, for: lastDay)
        #expect(data.isDemo && data.shown.confidential.all.count == 1)
        var isGone = data.prune(at: start.addingTimeInterval(3599))
        #expect(!isGone)
        isGone = data.prune(at: start.addingTimeInterval(3600), answering: [id])
        #expect(isGone && data.own.confidential.all.count == 1)
        isGone = data.prune(at: start.addingTimeInterval(7200))
        #expect(isGone && data.own.confidential.all.isEmpty && data.shown.confidential.all.count == 1 && data.own.conversations.all.count == 1)
    }

    @Test func beschaedigteGespraeche() throws {
        defer { clean() }
        var files = store()
        try files.save(UserData(own: try own()))
        try Data("{kaputt".utf8).write(to: file("gespraeche.json")); try Data("{kaputt".utf8).write(to: secret)
        do { _ = try files.load(); Issue.record("kein Fehler") } catch let problem as FileStore.LoadProblem {
            // Der Rest bleibt, Offenes liegt als Kopie bereit, Vertrauliches ist weg.
            #expect(problem.collections.memories.lines.count == 1 && problem.damaged == ["Gespräche mit dem Assistenten"] && problem.deleted == ["Vertrauliche Gespräche"] && problem.locked.isEmpty)
            #expect(problem.localizedDescription.contains("bleibt aufgehoben. Löschst du später ein Gespräch, verschwindet auch die alte Kopie davon."))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.hasPrefix("gespraeche.json.defekt-") } && names.contains { $0.hasPrefix("sicherung-") } && !exists(secret))
        #expect(try contents().contains("Ich trainiere morgens."))
    }

    /// Der Hinweis verspricht nur, was stimmt: Wessen Kopie beim Löschen verschwindet, steht dabei.
    @Test(arguments: [("aenderungen.json", "Löschst du später Gemerktes,"), ("gedaechtnis.json", "Löschst du später Gemerktes,"), ("profil.json", nil)] as [(String, String?)])
    func hinweisZurAltenDatei(_ name: String, _ sentence: String?) throws {
        defer { clean() }
        var files = store()
        try files.save(UserData(own: try own()))
        try Data("{kaputt".utf8).write(to: file(name))
        do { _ = try files.load(); Issue.record("kein Fehler") } catch let problem as FileStore.LoadProblem {
            let text = problem.localizedDescription
            #expect(text.contains("bleibt aufgehoben.") && text.contains("Löschst du später") == (sentence != nil) && sentence.map { text.contains($0) } != false, "\(text)")
        }
    }

    /// Löscht die Person etwas, verschwinden auch die alten Kopien dieser Sammlung, aber keine andere.
    @Test func kopienVerschwindenMit() throws {
        defer { clean() }
        var files = store(), data = UserData(own: try own())
        data.change(\.meals) { $0 = [MealEntry(date: start, slot: .lunch, food: BasicFoods.all[0], grams: 100)] }
        try files.save(data)
        try Data("{kaputt".utf8).write(to: file("profil.json"))
        #expect(throws: FileStore.LoadProblem.self) { _ = try files.load() }
        try Data("Offene Frage, abgerissen".utf8).write(to: file("gespraeche.json.defekt-2026-01-01-120000"))
        try Data("Gemerkt: Ich trainiere morgens., abgerissen".utf8).write(to: file("aenderungen.json.defekt-2026-01-01-120000"))
        data.change(\.memories) { $0.removeAll() }; data.change(\.talks) { $0.removeAll() }
        try files.save(data)
        #expect(try contents().contains("Ich trainiere morgens.") && contents().contains("Offene Frage"))
        try files.removeCopies(of: ["memories", "changes", "conversations"])
        let left = try contents(), names = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
        #expect(!left.contains("Ich trainiere morgens.") && !left.contains("Offene Frage"))
        #expect(names.contains { $0.hasPrefix("sicherung-") && $0.hasSuffix("mahlzeiten.json") } && names.contains { $0.hasPrefix("profil.json.defekt-") })
        #expect(!names.contains { $0.contains("aenderungen.json") && $0 != "aenderungen.json" }, "In „Änderungen“ steht derselbe Text")
        clean()
        try files.removeCopies(of: ["memories"])      // ohne Ordner gibt es nichts zu tun
    }

    /// Gerade nicht lesbar heißt nie „leer“: Nichts wird überschrieben. Ein Ordner an der Stelle der Datei verhält sich wie eine gesperrte.
    @Test func gesperrtesWirdNieUeberschrieben() throws {
        defer { clean() }
        for url in [file("gespraeche.json"), file("gedaechtnis.json"), secret] {
            clean()
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var files = store()
            do { _ = try files.load(); Issue.record("kein Fehler") } catch let problem as FileStore.LoadProblem { #expect(problem.locked.count == 1 && problem.damaged.isEmpty) }
            #expect(throws: FileStore.SaveProblem.self) { try files.save(UserData(own: try own())) }
            var isFolder: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue)
            // Alles andere ist trotzdem gesichert.
            #expect(exists(file("profil.json")))
        }
    }

    /// Lässt sich eine Datei nicht schreiben, meldet es die Ablage, sichert den Rest und versucht es beim nächsten Mal wieder.
    @Test func schreibenScheitert() throws {
        defer { clean() }
        var files = store()
        let data = UserData(own: try own())
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data().write(to: home.appendingPathComponent("vertraulich"))      // hier kann kein Ordner entstehen
        #expect(throws: (any Error).self) { try files.save(data) }
        #expect(exists(file("gespraeche.json")) && exists(file("aenderungen.json")))
        try FileManager.default.removeItem(at: home.appendingPathComponent("vertraulich"))
        try files.save(data)
        #expect(exists(secret))
    }

    // MARK: Andere Fassungen

    private static let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Dateien/gespraeche-1.json")

    /// Die Datei in ihrer ersten Fassung. Jede spätere muss sie lesen, sie wird nie geändert.
    @Test func ersteFassungBleibtLesbar() throws {
        let list = try JSONDecoder().decode(ConversationList.self, from: Data(contentsOf: Self.sample))
        try #require(list.all.count == 2 && list.unreadable.isEmpty)
        let one = list.all[0], two = list.all[1], parts = try #require(one.items[1].parts)
        #expect(one.shownTitle == "Schlaf" && one.isPinned && one.provider == .claude && one.persona == .calm && one.usesMemory && parts.count == 4)
        #expect(one.chat?.wire.count == 2 && one.chat?.asksFirst == true && one.chat?.memories.map(\.code) == ["m1"] && one.chat?.hints.count == 1 && one.chat?.midway == nil)
        #expect(two.origin == .card("sleep") && two.chat == nil && two.items[0].staysHere && two.items[1].isEmergency && two.items[1].calls == ["112"])
        #expect(try JSONDecoder().decode(ConversationList.self, from: JSONEncoder().encode(list)) == list)
    }

    /// Kennt diese Fassung Teile eines Gesprächs nicht, bleibt die Datei vor dem ersten Überschreiben einmal als Kopie. Wer löscht, löscht auch die.
    @Test func kopieVorDemKuerzen() throws {
        let known = try JSONValue(data: Data(contentsOf: Self.sample)), first = try #require(known.items?[0]), items = try #require(first["items"]?.items)
        // Bekannte Teile mit einem Feld, das erst eine spätere Fassung kennt.
        func parts(_ list: JSONValue) -> JSONValue { first.with("items", .array([items[0], items[1].with("parts", list)])) }
        let today = DayKey(start), chart = try JSONValue(data: JSONEncoder().encode(ChartRequest(metric: .hrv, from: today.adding(-7), to: today)))
        let read: JSONValue = ["id": "10000000-0000-4000-8000-000000000001", "actionID": "get_sleep", "title": "Schlaf gelesen", "lines": [["text": "7 Std.", "neu": "Zukunft"]], "isFailed": false]
        let memory: JSONValue = ["number": 1, "text": "Fährt gern Rad.", "date": 0, "isOwn": true, "neu": "Zukunft"]
        let lost: [(String, JSONValue)] = [
            ("Feld am Diagramm", parts([["chart": ["_0": chart.with("neu", "Zukunft")]]])), ("Feld an einer gelesenen Zeile", parts([["read": ["_0": read]]])),
            ("Feld an einer gemerkten Zeile", first.with("chat", first["chat"]?.with("memories", [memory]))),
            ("Antwortstück", first.with("items", .array([items[0], items[1].with("parts", [["hologram": ["_0": "Zukunft"]]])]))), ("Eintrag", first.with("items", .array(items + [["id": "Zukunft"]]))),
            ("Anbieter", first.with("provider", "Zukunft")), ("Feld am Gespräch", first.with("neu", "Zukunft")), ("Feld am Eintrag", first.with("items", .array([items[0].with("neu", "Zukunft")]))),
            ("Feld am Verlauf", first.with("chat", first["chat"]?.with("neu", "Zukunft"))),
        ]
        func copies() throws -> [String] { try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("sicherung-") && $0.hasSuffix(".json") } }
        for (name, changed) in lost {
            clean()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let old = JSONValue.array([changed, known.items![1]]).encoded()
            try old.write(to: file("gespraeche.json"))
            var files = store(), data = UserData(own: try files.load())
            #expect(data.own.conversations.all.count == 2, "\(name)")
            try files.save(data, now: start)
            #expect(try copies().isEmpty, "\(name): Ohne Änderung wird nichts überschrieben")
            data.change(\.talks) { $0.put(talk("Neu")) }
            try files.save(data, now: start)
            let copy = try #require(try copies().first, "\(name)")
            #expect(try Data(contentsOf: file(copy)) == old && !String(contentsOf: file("gespraeche.json"), encoding: .utf8).contains("Zukunft"), "\(name)")
            data.change(\.talks) { $0.put(talk("Noch eins")) }
            try files.save(data, now: start.addingTimeInterval(60))
            #expect(try copies().count == 1, "\(name): nur einmal")
            try files.removeCopies(of: ["conversations"])
            #expect(try copies().isEmpty, "\(name)")
            // Löscht die Person, bevor überhaupt etwas überschrieben ist, entsteht keine Kopie mehr.
            try old.write(to: file("gespraeche.json"))
            data = UserData(own: try files.load())
            try files.removeCopies(of: ["conversations"])
            let gone = data.own.conversations.all[0].id
            data.change(\.talks) { $0.remove(gone) }
            try files.save(data, now: start)
            #expect(try copies().isEmpty, "\(name): Kopie nach dem Löschen")
        }
        // Was ganz lesbar oder ganz unlesbar ist, braucht keine: Das eine bleibt vollständig, das andere im Wortlaut.
        for raw in [known, .array(known.items! + [["id": "kaputt", "provider": 1]])] {
            clean()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try raw.encoded().write(to: file("gespraeche.json"))
            var files = store(), data = UserData(own: try files.load())
            data.change(\.talks) { $0.put(talk("Neu")) }
            try files.save(data)
            #expect(try copies().isEmpty)
        }
        // Von Vertraulichem entsteht nie eine Kopie.
        clean()
        try FileManager.default.createDirectory(at: secret.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONValue.array([first.with("lifetime", 1440).with("neu", "Zukunft")]).encoded().write(to: secret)
        var files = store(), data = UserData(own: try files.load())
        #expect(data.own.confidential.all.count == 1)
        data.change(\.talks) { $0.put(talk("Neu", .day)) }
        try files.save(data)
        #expect(try !contents().contains("Zukunft") && copies().isEmpty)
        clean()
    }

    /// Unlesbare Gespräche sind gezählt und lassen sich löschen, die lesbaren bleiben.
    @Test func unlesbareLoeschen() throws {
        defer { clean() }
        let known = try JSONValue(data: Data(contentsOf: Self.sample))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONValue.array(known.items! + [["id": "Zukunft 1"], ["id": "Zukunft 2"]]).encoded().write(to: file("gespraeche.json"))
        var files = store(), data = UserData(own: try files.load())
        #expect(data.own.talks.unreadable == 2)
        let before = data.own.conversations
        data.change(\.talks) { $0.removeUnreadable() }
        #expect(data.own.talks.unreadable == 0 && data.own.conversations != before && data.own.conversations.all == before.all)
        try files.save(data)
        #expect(try !contents().contains("Zukunft"))
        #expect(try store().reloaded().talks.unreadable == 0)
    }

    /// Ein unbekannter Wert kostet nur sich selbst, ein unlesbares Gespräch nur sich, und es bleibt in der Datei.
    @Test func unlesbaresNimmtNichtsMit() throws {
        let known = try JSONValue(data: Data(contentsOf: Self.sample)), first = try #require(known.items?[0])
        var items = first["items"]?.items ?? []
        items[1] = items[1].with("parts", [["hologram": ["_0": 1]], ["text": ["_0": "Bleibt."]]])
        items.append(["id": "kaputt"])
        let newer = first.with("persona", "sarkastisch").with("origin", ["brief": [:]]).with("isPinned", "ja").with("neu", 1).with("items", .array(items)).with("title", nil)
        let broken: JSONValue = ["id": "kaputt", "text": "Aus der Zukunft"]
        let list = try JSONDecoder().decode(ConversationList.self, from: JSONValue.array([newer, broken, known.items![1]]).encoded())
        #expect(list.all.count == 2 && list.unreadable == [broken])
        #expect(list.all[0].persona == .calm && list.all[0].origin == .chat && !list.all[0].isPinned && list.all[0].items.count == 2 && list.all[0].items[1].parts == [.text("Bleibt.")])
        var own = UserCollections()
        own.conversations = list; own.confidential = list
        own.talks.remove(list.all[0].id)
        let written = String(decoding: try JSONEncoder().encode(own.conversations), as: UTF8.self)
        #expect(written.contains("Aus der Zukunft"))
        // Unter den vertraulichen liefe es nie ab.
        own.settle()
        #expect(own.confidential.unreadable.isEmpty && own.conversations.unreadable.count == 1)
        // Fehlt am Verlauf eine Schutzangabe, geht er nicht weiter. Lesen kann man das Gespräch.
        for key in ["asksFirst", "memories"] {
            let bare = first.with("chat", first["chat"]?.with(key, nil))
            let one = try #require(try JSONDecoder().decode(ConversationList.self, from: JSONValue.array([bare]).encoded()).all.first)
            #expect(one.chat == nil && one.items.count == 2, "\(key)")
        }
        // Fehlt an der Frage, ob sie hinausdarf, bleibt sie hier.
        let question = try JSONDecoder().decode(Conversation.Item.self, from: (items[0].with("staysHere", nil).with("isForeign", nil)).encoded())
        #expect(question.staysHere && question.isForeign)
    }

    /// War das Gedächtnis beschädigt, bekommt keine neue Zeile eine Kennung, die ein altes Gespräch oder eine Änderung noch kennt.
    @Test func kennungenBleibenEinmalig() throws {
        defer { clean() }
        var own = try own()
        var one = talk("Alt"); one.chat = ChatRecord(memories: [Memory(number: 7, text: "Alt", date: start, isOwn: true)])
        own.talks.put(one)
        own.changes = [ChangeRecord(id: UUID(), date: start, source: .assistant, actionID: "forget", summary: "", edits: [.memory(before: Memory(number: 9, text: "Weg", date: start, isOwn: false), after: nil)], state: .applied)]
        var files = store()
        try files.save(UserData(own: own))
        try Data("{".utf8).write(to: file("gedaechtnis.json"))
        do { _ = try files.load(); Issue.record("kein Fehler") } catch let problem as FileStore.LoadProblem {
            var book = problem.collections.memories
            #expect(try book.add("Neu", at: start, isOwn: true).code == "m10")
        }
    }
}

/// Was das Gedächtnis nie aufnimmt und was aus fremdem Text hierbleibt.
@Suite struct SchutzwortTests {
    /// Jede Zeile der Prüfung vom 25.12.2026, deutsch und englisch.
    @Test(arguments: [
        "Ich habe Bluthochdruck", "RR 140/90", "Systolisch 140", "Blood pressure 140/90", "Zuletzt 135/85", "Diastolisch 90",
        "Meine Glucose ist hoch", "Nüchternzucker 110", "Langzeitzucker 6,1", "Blood sugar 110", "Mein Zucker ist hoch", "Zuckerwerte schwanken", "Du bist Diabetiker",
        "Vitamin D ist niedrig", "B12 ist niedrig", "Vitamin-B12-Mangel", "Du hast Eisenmangel", "Schilddrüsenwerte sind gut", "Die Blutuntersuchung war gut", "Der Laborbericht liegt vor", "Cholesterol 240", "Lab results are fine",
        "Iron deficiency", "Der Arztbefund liegt vor",
        "Deine Tage beginnen am 3. März", "Deine Regel ist stark", "Ihre Tage sind kurz", "Your cycle is 28 days", "Period on March 3", "Birth control pill", "Cycle length 28", "She takes the pill",
        "Nüchternglucose 110", "Hb-Wert 11", "140 zu 90", "Zuletzt 180/110 mg/dl", "Zuletzt 95/80 ml/min", "Wake-up time 6:10", "Get up time is 6:10",
        "Mein Handywecker steht auf 6:10", "Alarm um 6:10", "Wake me at six", "Weckzeit 6:10",
        "Mein Blutdruck ist hoch", "HbA1c 5,4", "Ferritin 20", "Meine Periode", "Der Wecker klingelt",
        "Meine Weckleuchte geht um 6:10 an", "Das Wecklicht beginnt um 6", "Die Weckmelodie kommt um 6:10", "Weckglasuhr um 6", "Die Laborantwort ist da", "Mein Blutsauerstoffbefund",
        "Zuletzt waren es 95 mg/dl.", "Nüchtern 5,2mmol/l",
    ]) func geschuetzt(_ text: String) { #expect(PrivateWords.hide(memory: text)) }

    /// Bewusst erlaubt: Zucker als Essen, „Regel“ und „Tage“ ohne „deine“, Zahlen, die kein Blutdruck sind.
    @Test(arguments: [
        "Ich esse zuckerfrei", "Ich mag keine Zuckerrüben", "Ich esse wenig Zucker", "Rohrzucker im Kaffee", "Traubenzucker beim Laufen", "Blutorangen mag ich", "Ich arbeite als Laborantin", "Zwei Laboranten laufen mit", "Ein Weckle zum Frühstück", "Weckmänner im November", "Weckgläser für Overnight Oats", "Mein Blutsauerstoff ist gut",
        "Ich trainiere alle zwei Tage", "In der Regel laufe ich morgens", "Ich trainiere 5/3/1", "Isst täglich 120/80 g Protein und Fett", "Ich schlafe 7/7 Nächte gut", "I cycle to work", "Drei Sätze mit 100 kg", "Vitamin C im Winter",
        "Ich stehe gern früh auf", "Mir geht es am 24/12 gut", "Your days are long", "Likes to free up time for family", "Ich laufe 10 zu 5 Minuten im Wechsel",
        "Training/Laufen am Abend", "Ich trinke 500 ml/Tag", "Kreatin 5 g am Tag",
    ]) func harmlos(_ text: String) { #expect(!PrivateWords.hide(memory: text)) }

    /// Die Vorschau endet an einer Zeile oder nach einem Wort, nie mit „entlang.…“.
    @Test func vorschauEndetSauber() {
        let line = "Du läufst gern am See entlang."
        #expect(MemoryImport("\(line)\n\(line)").preview == nil)
        #expect(MemoryImport(String(repeating: line + "\n", count: 20)).preview == Array(repeating: line, count: 8).joined(separator: "\n"))
        let long = MemoryImport(String(repeating: "laufen ", count: 100)).preview ?? ""
        #expect(long.hasSuffix("laufen …") && long.count <= 402)
    }

    @Test func restDesAbsatzesBleibtHier() {
        let cycle = MemoryImport("Du läufst gern. Dein Zyklus ist regelmäßig. Er dauert 28 Tage. Letzter Beginn am 3. März.\n\nDu magst Suppe.")
        #expect(cycle.kept == "Du läufst gern.\nDu magst Suppe." && cycle.hidden == 3)
        // Überschrift ohne Doppelpunkt, mit Leerzeilen dazwischen und zwischen den Punkten.
        for title in ["Zyklus", "Dein Zyklus", "Menstrual cycle", "## Blood pressure", "**Labor**", "Wecker:", "Cycle:"] {
            for gap in ["\n", "\n\n"] {
                let text = MemoryImport("Du läufst gern.\n\n\(title)\(gap)- Etwa 28\(gap)- Am 3. März\n\nEssen\n\n- Du magst Suppe.")
                #expect(text.kept == "Du läufst gern.\nEssen\n- Du magst Suppe.", "\(title): \(text.kept)")
            }
        }
        let english = MemoryImport("- You like running\n- Your cycle is 28 days\n- It started on March 3")
        #expect(english.kept == "- You like running" && english.hidden == 2)
    }
}

private extension FileStore {
    /// Liest wie nach einem Neustart.
    func reloaded() throws -> UserCollections { var copy = self; return try copy.load() }
}
