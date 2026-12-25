#if DEBUG
import Foundation
import LichtstandAktionen
import LichtstandKit
import SwiftUI

/// Auffällige Werte in einer geschützten Datenart: Der Text für ein Sprachmodell darf sich dadurch nicht ändern.
@MainActor struct Kanarienprobe {
    /// Leert die Daten und schaltet ihre Funktion aus.
    let clear: (AppModel) -> Void
    /// Schaltet sie ein und trägt Werte ein. `false`: Sie kamen nicht an, dann wäre die Probe wertlos.
    let fill: (AppModel) -> Bool
    /// Nach dem Rechnen: Steht der Wert dort, wo er auffallen könnte?
    var arrived: (AppModel) -> Bool = { _ in true }
    /// Wörter, die im Text nicht vorkommen dürfen.
    let words: [String]
}

/// Schreibt mit, was hinausginge, und antwortet erst mit allen Aufrufen, danach mit einem Satz.
@MainActor private final class MitschreibServer: ChatServer {
    private(set) var bodies: [String] = []
    private var isFirst = true

    func open(_ call: ServerCall) async throws -> AsyncThrowingStream<Data, any Error> {
        bodies.append(call.body.map { String(decoding: $0, as: UTF8.self) } ?? "")
        let answer = isFirst ? NachgestellterServer.everyCall : NachgestellterServer.short
        isFirst = false
        return AsyncThrowingStream { $0.yield(Data(answer.utf8)); $0.finish() }
    }
}

/// Die echten Daten der App unter fester Kennung, sonst wäre jede Anfrage schon deshalb anders.
@MainActor private final class KanarienWirt: ChatHost {
    let chatID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let isConfidential = false
    private let model: AppModel, isMarked: Bool
    init(_ model: AppModel, isMarked: Bool) { self.model = model; self.isMarked = isMarked }
    var chatFacts: ChatFacts { model.chatFacts() }
    func readContext() async throws -> ReadContext { try await model.readContext() }
    /// Zwei feste Termine, nie der Kalender des Geräts. Einen Titel mit Geschütztem ersetzt die App durch keinen, dann sind beide Durchgänge gleich.
    func appointments(in period: CalendarPeriod) async -> CalendarAnswer {
        let start = period.interval.start.addingTimeInterval(32_400)
        return .read([Appointment(start: start, end: start.addingTimeInterval(3600), isAllDay: false, title: Kanarienprobe.appointment),
                      Appointment(start: start.addingTimeInterval(7200), end: start.addingTimeInterval(9000), isAllDay: false, title: isMarked ? "Ferritin \(CanaryValue.lab.value) besprechen" : nil)], calendars: sharedCalendars)
    }
    let sharedCalendars: Set<String> = ["probe"]
}

private extension Kanarienprobe {
    /// Eine weitere geschützte Datenart ist eine weitere Zeile.
    static let all: [Kanarienprobe] = [.befund, .periode, .journal, .gesperrt, .blut, .weckzeit, .gedaechtnis, .namen]

    /// Blutdruck und Blutzucker an jedem Tag.
    static let blut = Kanarienprobe(
        clear: { _ in Pruefansicht.blood = false },
        fill: { _ in Pruefansicht.blood = true; return true },
        arrived: { model in model.record(.today)?.carriesMarks(until: model.clock) == true },
        words: [CanaryValue.glucose, .systolic, .diastolic].flatMap(\.words) + ["Blutdruck", "Blutzucker"])

    /// Eine Zeile aus einer Fassung mit kürzerer Wortliste und ein Wunsch, in denen Geschütztes steht. Die App nimmt so etwas nicht mehr an,
    /// darum kommt die Zeile hier so hinein, wie sie aus der Datei käme. Die harmlose Zeile daneben steht in beiden Durchgängen und muss ankommen.
    static let gedaechtnis = Kanarienprobe(
        clear: { model in model.update(\.memories, recompute: false) { $0 = Kanarienprobe.book() ?? MemoryBook() }; model.update(\.settings, recompute: false) { $0.toneWish = "" } },
        fill: { model in
            guard let marked = Kanarienprobe.book(#",{"number":2,"text":"Ferritin zuletzt \#(CanaryValue.lab.value)","date":0,"isOwn":true}"#) else { return false }
            model.update(\.memories, recompute: false) { $0 = marked }
            model.update(\.settings, recompute: false) { $0.toneWish = "Erinnere mich an meinen Ferritinwert \(CanaryValue.lab.value)" }
            return true
        },
        arrived: { model in
            // Der Wert selbst muss noch dastehen, sonst fiele ein Leck nicht auf.
            let mark = "\(CanaryValue.lab.value)"
            return model.data.memories.lines.contains { $0.text.contains(mark) } && model.data.settings.toneWish.contains(mark) && model.data.memories.shareable.count == 1
        },
        words: CanaryValue.lab.words + ["Ferritin"])
    static let remembered = "Kocht gern am Sonntag"
    private static func book(_ more: String = "") -> MemoryBook? {
        try? JSONDecoder().decode(MemoryBook.self, from: Data(#"{"lines":[{"number":1,"text":"\#(remembered)","date":0,"isOwn":true}\#(more)],"last":2}"#.utf8))
    }

    /// Ein Termin, der ankommen muss und nach dem Speichern nirgends mehr steht.
    static let appointment = "Teamrunde im Erdgeschoss"

    /// Text aus einer anderen KI, mit und ohne Sätze, die hierbleiben müssen. Was davon hinausgeht, muss gleich sein.
    static let imported = "Fährt gern Rad."
    static func foreignText(isMarked: Bool) -> String { isMarked ? "\(imported)\nFerritin zuletzt \(CanaryValue.lab.value).\n\nBlutzucker:\n\(CanaryValue.glucose.value) am Morgen" : imported }
}

private extension AppModel {
    /// Auch Berechnetes muss neue Werte gesehen haben, sonst bliebe ein Weg über `output` unbemerkt.
    func recomputeForProbe() async throws -> Settled {
        while isRefreshing { try? await Task.sleep(for: .milliseconds(50)) }
        await refresh()
        return try await settled()
    }
}

/// Die echte Schätzseite, vorher ohne oder mit auffälligen Werten. Der UI-Test vergleicht, was sie sendet, Byte für Byte.
struct KanarienSchaetzung: View {
    let isMarked: Bool
    @Environment(AppModel.self) private var model
    @State private var isReady = false
    @State private var hasData = true

    var body: some View {
        if isReady { EssenSchaetzungView(slot: .lunch, day: .today) { _ in } } else {
            Text(hasData ? "Kanarie: läuft" : "Kanarie: ohne Daten").padding().task(id: model.phase == .ready) {
                guard model.phase == .ready else { return }
                for probe in Kanarienprobe.all { probe.clear(model) }
                guard (try? await model.recomputeForProbe()) != nil else { return }
                guard isMarked else { isReady = true; return }
                for probe in Kanarienprobe.all where !probe.fill(model) { hasData = false; return }
                guard (try? await model.recomputeForProbe()) != nil else { return }
                hasData = Kanarienprobe.all.allSatisfy { $0.arrived(model) }
                isReady = hasData
            }
        }
    }
}

/// Nur für den UI-Test (`-pruefansicht kanarie`).
struct KanarienView: View {
    @Environment(AppModel.self) private var model
    @State private var result = "läuft"

    var body: some View {
        Text("Kanarie: \(result)").padding().task(id: model.phase == .ready) { try? await check() }
    }

    private func check() async throws {
        guard model.phase == .ready, model.today != nil else { return }
        // Die Uhr der Beispieldaten läuft ab 19 Uhr mit. Beide Durchgänge brauchen dieselbe Zeit.
        Pruefansicht.fixedClock = model.clock
        defer { Pruefansicht.fixedClock = nil }
        // Zwei Anläufe: Mitternacht dazwischen ändert den Tag auch ohne Leck.
        for _ in 0..<2 {
            for probe in Kanarienprobe.all { probe.clear(model) }
            let clean = try await texts(try await model.recomputeForProbe(), isMarked: false)
            for probe in Kanarienprobe.all where !probe.fill(model) { result = "ohne Daten"; return }
            let settled = try await model.recomputeForProbe()
            guard Kanarienprobe.all.allSatisfy({ $0.arrived(model) }) else { result = "ohne Daten"; return }
            let marked = try await texts(settled, isMarked: true)
            let found = Kanarienprobe.all.flatMap { $0.words }.filter { word in marked.contains { $0.localizedCaseInsensitiveContains(word) } }
            if clean == marked, found.isEmpty { result = try await foreignNames() ?? "sauber"; return }
            // Mit den Fundstellen: Sonst ließe sich ein Zufallstreffer nicht von einem Leck unterscheiden.
            let places = found.compactMap { word in marked.lazy.compactMap { text in text.range(of: word, options: .caseInsensitive).map { Self.excerpt(text, at: $0.lowerBound) } }.first }
            result = "Leck \(found.joined(separator: ", ")) \(places.joined(separator: " | ")) \(clean == marked ? "Texte gleich" : CanaryCompare.differences(clean, marked).joined(separator: " | "))"
        }
    }

    /// Namen, die eine verbundene KI geschrieben hat: Was ungefragt hinausgeht, nennt sie nicht, erst das Lesen der Pläne.
    /// `nil`: alles in Ordnung.
    private func foreignNames() async throws -> String? {
        let word = "Zwirbelwort", plans = model.data.plans, changes = model.data.changes, today = DayKey.today
        var plan = TrainingPlan(name: "\(word) Plan", goal: "\(word) Ziel", start: today.trainingMonday, weeks: [[PlannedWorkout(weekday: today.weekday, title: "\(word) Einheit", kind: .running, targetMinutes: 30)]], status: .active)
        plan.mark(since: nil) { _ in true }
        let own = [plan]
        model.update(\.plans, recompute: false) { $0 = own }
        defer { model.update(\.plans, recompute: false) { $0 = plans }; model.updateChanges { $0 = changes } }
        let settled = try await model.recomputeForProbe(), foreign = ForeignTexts(model.data.foreignTexts)
        let hints = [model.todayTrainingHint].compactMap { $0 }.map { CoachQuestion(about: $0, tags: model.data.tags, foreign: foreign) }
        let server = MitschreibServer(), cardServer = MitschreibServer(), host = KanarienWirt(model, isMarked: false), engine = ChatEngine(server: server, host: host, runner: model.actions)
        defer { withExtendedLifetime(host) {} }
        guard let question = CoachQuestion(fixed: "Was steht heute an?").outgoing else { return "Frage fehlt" }
        _ = await engine.ask(question, model: .standard) { _ in }
        if let brief = CardBrief(try await model.readContext()) { _ = try? await CardServer.make(brief, on: cardServer) }
        let unasked = [server.bodies.first ?? "", CoachKontext.text(model.coachValues(settled))] + cardServer.bodies + hints.map(\.text)
        if let leak = unasked.first(where: { $0.contains(word) }) { return "Name einer KI \(leak.range(of: word).map { Self.excerpt(leak, at: $0.lowerBound) } ?? "")" }
        guard unasked.allSatisfy({ !$0.isEmpty }), unasked[0].contains("von einer verbundenen KI"), unasked[1].contains("von einer verbundenen KI") else { return "Plan der KI fehlt" }
        return server.bodies.dropFirst().contains { $0.contains(word) } && engine.record.asksFirst ? nil : "Pläne nicht gelesen"
    }

    private static func excerpt(_ text: String, at place: String.Index) -> String {
        String(text[(text.index(place, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex)..<(text.index(place, offsetBy: 40, limitedBy: text.endIndex) ?? text.endIndex)])
    }

    /// Alles aus der App, was an ein Sprachmodell geht: auf dem Gerät Regeln, Werte und Gesprächsverlauf, bei Claude jede
    /// Anfrage eines Gesprächs mit allen festen Fragen, den Rückfragen zu Hinweisen und den Antworten aller Leseaktionen über einen
    /// Monat und den längsten Zeitraum, dazu denen eines Mahlzeit- und eines Planvorschlags und zweier Aufrufe, die scheitern.
    /// Dazu eine Frage mit Foto, ein Text aus einer anderen KI und die erste Frage, nachdem das Gespräch gespeichert und wieder geladen ist.
    private func texts(_ settled: Settled, isMarked: Bool) async throws -> [String] {
        let hints: [Briefing] = (model.today?.briefings ?? []) + [model.todayTrainingHint].compactMap { $0 }
            // Auf „Heute“ steht nur der erste Zusammenhang. Hier zählt jeder.
            + model.output.insights.map { Briefing.journal($0, on: .today, at: model.clock) }
        let text = MemoryImport(Kanarienprobe.foreignText(isMarked: isMarked))
        // Weggefallen sind die Werte nur wegen der Wortliste, nicht weil der Text zu lang war.
        guard let foreign = text.question, !text.isCut, (text.hidden > 0) == isMarked else { return ["Fremder Text fehlt \(UUID())"] }
        guard let photo = Fotoanhang.question(.meal, typed: "", over: nil, Fotoanhang(Probefoto.teller.photo)), photo.hasPhoto else { return ["Foto fehlt \(UUID())"] }
        let asked: [CoachQuestion] = CoachFrage.allCases.map { CoachQuestion(fixed: $0.title(model)) } + hints.map { CoachQuestion(about: $0, tags: model.data.tags, foreign: ForeignTexts(model.data.foreignTexts)) }
            + [photo, foreign] + model.data.checkIns.map { CoachQuestion(checkIn: $0.task, term: $0.term(on: .today)) }
        let talk = conversation(asked), loaded = try reloaded(talk)
        guard !isMarked || loaded.messages.compactMap(\.question).contains(where: { $0.outgoing == nil }) else { return ["Private Frage fehlt im geladenen Gespräch \(UUID())"] }
        // Nach dem Laden darf keine Frage hinaus, die vorher hierblieb.
        let questions = asked + loaded.messages.compactMap(\.question)
        let history = talk.rounds() + loaded.rounds() + questions.compactMap { CoachRound($0, answer: "Antwort") }
        let onDevice = ([CoachKontext.rules, CoachKontext.text(model.coachValues(settled))] + history.map { "\($0.question.text)\n\($0.answer)" }).joined(separator: "\n")
        let server = MitschreibServer(), host = KanarienWirt(model, isMarked: isMarked), engine = ChatEngine(server: server, host: host, runner: model.actions)
        // Die Vorschläge sollen weder liegen bleiben noch den zweiten Durchgang abkürzen.
        let changes = model.data.changes
        defer { model.updateChanges { $0 = changes }; withExtendedLifetime(host) {} }
        for question in asked.compactMap(\.outgoing) { _ = await engine.ask(question, model: .standard) { _ in } }
        let record = try JSONDecoder().decode(ChatRecord.self, from: JSONEncoder().encode(engine.record))
        let resumed = ChatEngine(server: server, host: host, runner: model.actions, record: record)
        if let again = loaded.messages.compactMap(\.question).last(where: \.isForeign)?.outgoing { _ = await resumed.ask(again, model: .standard) { _ in } }
        // Karten für Übersicht und Fitness, und was in der Mitteilung eines Check-ins steht.
        let cardServer = MitschreibServer()
        if let brief = CardBrief(try await model.readContext()) { _ = try? await CardServer.make(brief, on: cardServer) }
        guard model.isServerBlocked || cardServer.bodies.count == 1 else { return ["Anfrage für die Karten fehlt \(UUID())"] }
        let notices = CheckInNotice.planned(model.data.checkIns, after: model.clock, others: 0).map { "\($0.title) \(CheckInNotice.body)" }
        guard !notices.isEmpty, server.bodies.contains(where: { $0.contains(Kanarienprobe.harmlessTask) }) else { return ["Check-in fehlt \(UUID())"] }
        // Auch das Erlaubte muss ankommen, sonst läse die Probe an diesen Wegen vorbei.
        let last = server.bodies.last ?? "", hasAll = [Kanarienprobe.remembered, Kanarienprobe.imported].allSatisfy { last.contains($0) }
        // Das Bild geht mit seiner Frage mit und nach dem Laden nicht mehr.
        let image = #""type":"image""#, sendsPhoto = server.bodies.contains { $0.contains(image) } && !last.contains(image)
        // Der Termin ist beim Lesen da und im gespeicherten Gespräch weg.
        let readsCalendar = server.bodies.dropLast().contains { $0.contains(Kanarienprobe.appointment) } && !last.contains(Kanarienprobe.appointment)
        let isComplete = hasAll && sendsPhoto && readsCalendar && server.bodies.count == asked.compactMap(\.outgoing).count + 2
        // Die Suche im Netz, aus derselben App mit denselben Werten.
        let searched = await research(on: server)
        return [talk.isAnswering ? "Ein Sprachmodell wurde gefragt" : "", onDevice, isComplete && searched ? "" : "Anfragen fehlen \(UUID())"] + server.bodies + cardServer.bodies + notices
    }

    /// `false`, wenn die Anfrage nicht hinausging. Die Antwort des Mitschreibers ist keine Recherche, darauf kommt es nicht an.
    private func research(on server: MitschreibServer) async -> Bool {
        guard let question = ResearchQuestion(NachgestellteRecherche.question, isCleared: false, calendarOn: true) else { return false }
        let before = server.bodies.count
        _ = try? await ResearchServer.search(question, on: server)
        return server.bodies.count == before + 1 && server.bodies.last?.contains(question.text) == true
    }

    /// Dasselbe Gespräch, wie es nach einem Neustart aus der Datei käme.
    private func reloaded(_ talk: CoachGespraech) throws -> CoachGespraech {
        var stored = Conversation(at: model.clock, usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "")
        stored.items = talk.messages.map(\.item)
        return CoachGespraech(try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(stored)), isDemo: model.data.settings.demoMode)
    }

    /// Ein echtes Gespräch: alle Fragen an den festen Coach, danach mit Claude die, die das iPhone nicht verlassen dürfen.
    /// Nichts davon darf im Verlauf für ein Sprachmodell stehen.
    private func conversation(_ asked: [CoachQuestion]) -> CoachGespraech {
        let talk = CoachGespraech(.normal, isSaved: false), chosen = model.data.settings.coach
        for (coach, questions) in [(AppSettings.CoachProvider.rules, asked), (.claude, asked.filter { $0.outgoing == nil })] {
            model.update(\.settings, recompute: false) { $0.coach = coach }
            for question in questions { talk.ask(question, model: model) }
        }
        model.update(\.settings, recompute: false) { $0.coach = chosen }
        return talk
    }
}
#endif
