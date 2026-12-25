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
    private let model: AppModel
    init(_ model: AppModel) { self.model = model }
    var chatFacts: ChatFacts { model.chatFacts }
    func readContext() async throws -> ReadContext { try await model.readContext() }
}

private extension Kanarienprobe {
    /// Eine weitere geschützte Datenart ist eine weitere Zeile.
    static let all: [Kanarienprobe] = [.befund, .periode, .journal, .blut, .weckzeit]

    /// Blutdruck und Blutzucker an jedem Tag.
    static let blut = Kanarienprobe(
        clear: { _ in Pruefansicht.blood = .some(nil) },
        fill: { _ in Pruefansicht.blood = CanaryValue.blood.value; return true },
        arrived: { model in model.record(.today)?.bloodGlucose == CanaryValue.blood.value && model.record(.today)?.systolic == CanaryValue.blood.value },
        words: CanaryValue.blood.words + ["Blutdruck", "Blutzucker"])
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
            let clean = await texts(try await model.recomputeForProbe())
            for probe in Kanarienprobe.all where !probe.fill(model) { result = "ohne Daten"; return }
            let settled = try await model.recomputeForProbe()
            guard Kanarienprobe.all.allSatisfy({ $0.arrived(model) }) else { result = "ohne Daten"; return }
            let marked = await texts(settled)
            let found = Kanarienprobe.all.flatMap { $0.words }.filter { word in marked.contains { $0.localizedCaseInsensitiveContains(word) } }
            if clean == marked, found.isEmpty { result = "sauber"; return }
            // Mit den Fundstellen: Sonst ließe sich ein Zufallstreffer nicht von einem Leck unterscheiden.
            let places = found.compactMap { word in marked.lazy.compactMap { text in text.range(of: word, options: .caseInsensitive).map { Self.excerpt(text, at: $0.lowerBound) } }.first }
            result = "Leck \(found.joined(separator: ", ")) \(places.joined(separator: " | ")) \(Self.difference(clean, marked))"
        }
    }

    private static func excerpt(_ text: String, at place: String.Index) -> String {
        String(text[(text.index(place, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex)..<(text.index(place, offsetBy: 40, limitedBy: text.endIndex) ?? text.endIndex)])
    }

    /// Die erste Stelle, an der sich die Texte ohne und mit geschützten Werten unterscheiden.
    private static func difference(_ clean: [String], _ marked: [String]) -> String {
        guard clean.count == marked.count else { return "Statt \(clean.count) Texten \(marked.count)" }
        guard let index = clean.indices.first(where: { clean[$0] != marked[$0] }) else { return "Texte gleich" }
        let shared = clean[index].commonPrefix(with: marked[index]).count
        func part(_ text: String) -> String { excerpt(text, at: text.index(text.startIndex, offsetBy: shared, limitedBy: text.endIndex) ?? text.endIndex) }
        return "Text \(index) ohne: \(part(clean[index])) mit: \(part(marked[index]))"
    }

    /// Alles aus der App, was an ein Sprachmodell geht: auf dem Gerät Regeln, Werte und Gesprächsverlauf, bei Claude jede
    /// Anfrage eines Gesprächs mit allen festen Fragen, den Rückfragen zu Hinweisen und den Antworten aller Leseaktionen über einen
    /// Monat und den längsten Zeitraum, dazu denen eines Mahlzeit- und eines Planvorschlags und zweier Aufrufe, die scheitern.
    private func texts(_ settled: Settled) async -> [String] {
        let hints: [Briefing] = (model.today?.briefings ?? []) + [model.todayTrainingHint].compactMap { $0 }
            // Auf „Heute“ steht nur der erste Zusammenhang. Hier zählt jeder.
            + model.output.insights.map { Briefing.journal($0, on: .today, at: model.clock) }
        let asked: [CoachQuestion] = CoachFrage.allCases.map { CoachQuestion(fixed: $0.title(model)) } + hints.map { CoachQuestion(about: $0, tags: model.data.tags) }
        let talk = conversation(asked), history = talk.rounds() + asked.compactMap { CoachRound($0, answer: "Antwort") }
        let onDevice = ([CoachKontext.rules, CoachKontext.text(model.coachValues(settled))] + history.map { "\($0.question.text)\n\($0.answer)" }).joined(separator: "\n")
        let server = MitschreibServer(), host = KanarienWirt(model), engine = ChatEngine(server: server, host: host, runner: model.actions)
        // Die Vorschläge sollen weder liegen bleiben noch den zweiten Durchgang abkürzen.
        let changes = model.data.changes
        defer { model.updateChanges { $0 = changes }; withExtendedLifetime(host) {} }
        for question in asked.compactMap(\.outgoing) { _ = await engine.ask(question, model: .standard) { _ in } }
        let isComplete = server.bodies.count == asked.compactMap(\.outgoing).count + 1
        return [talk.isAnswering ? "Ein Sprachmodell wurde gefragt" : "", onDevice, isComplete ? "" : "Anfragen fehlen \(UUID())"] + server.bodies
    }

    /// Ein echtes Gespräch: alle Fragen an den festen Coach, danach mit Claude die, die das iPhone nicht verlassen dürfen.
    /// Nichts davon darf im Verlauf für ein Sprachmodell stehen.
    private func conversation(_ asked: [CoachQuestion]) -> CoachGespraech {
        let talk = CoachGespraech(), chosen = model.data.settings.coach
        for (coach, questions) in [(AppSettings.CoachProvider.rules, asked), (.claude, asked.filter { $0.outgoing == nil })] {
            model.update(\.settings, recompute: false) { $0.coach = coach }
            for question in questions { talk.ask(question, model: model) }
        }
        model.update(\.settings, recompute: false) { $0.coach = chosen }
        return talk
    }
}
#endif
