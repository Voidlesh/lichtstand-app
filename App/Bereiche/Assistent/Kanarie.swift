#if DEBUG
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

/// Schreibt mit, was hinausginge, und antwortet erst mit allen Leseaktionen, danach mit einem Satz.
@MainActor private final class MitschreibServer: ChatServer {
    private(set) var bodies: [String] = []
    private var isFirst = true

    func open(_ call: ServerCall) async throws -> AsyncThrowingStream<Data, any Error> {
        bodies.append(call.body.map { String(decoding: $0, as: UTF8.self) } ?? "")
        let answer = isFirst ? NachgestellterServer.everyRead : NachgestellterServer.short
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
    func readContext() async -> ReadContext { await model.readContext() }
}

/// Nur für den UI-Test (`-pruefansicht kanarie`).
struct KanarienView: View {
    /// Eine weitere geschützte Datenart ist eine weitere Zeile.
    private static let probes: [Kanarienprobe] = [.befund, .periode, .journal]
    @Environment(AppModel.self) private var model
    @State private var result = "läuft"

    var body: some View {
        Text("Kanarie: \(result)").padding().task(id: model.phase == .ready) { await check() }
    }

    private func check() async {
        guard model.phase == .ready, model.today != nil else { return }
        // Zwei Anläufe: Springt zwischen den Texten die Minute, ändert sich ein Wert auch ohne Leck.
        for _ in 0..<2 {
            for probe in Self.probes { probe.clear(model) }
            await recompute()
            let clean = await texts()
            for probe in Self.probes where !probe.fill(model) { result = "ohne Daten"; return }
            await recompute()
            guard Self.probes.allSatisfy({ $0.arrived(model) }) else { result = "ohne Daten"; return }
            let marked = await texts()
            let found = Self.probes.flatMap { $0.words }.filter { word in marked.contains { $0.localizedCaseInsensitiveContains(word) } }
            if clean == marked, found.isEmpty { result = "sauber"; return }
            result = "Leck \(found.joined(separator: ", "))"
        }
    }

    /// Auch Berechnetes muss die neuen Werte gesehen haben, sonst bliebe ein Weg über `model.output` unbemerkt.
    private func recompute() async {
        while model.isRefreshing { try? await Task.sleep(for: .milliseconds(50)) }
        await model.refresh()
    }

    /// Alles aus der App, was an ein Sprachmodell geht: auf dem Gerät Regeln, Werte und Gesprächsverlauf, bei Claude jede
    /// Anfrage eines Gesprächs mit allen festen Fragen, den Rückfragen zu Hinweisen und jeder Leseaktion über den längsten Zeitraum.
    private func texts() async -> [String] {
        let hints: [Briefing] = (model.today?.briefings ?? []) + [model.todayTrainingHint].compactMap { $0 }
            // Auf „Heute“ steht nur der erste Zusammenhang. Hier zählt jeder.
            + model.output.insights.map { Briefing.journal($0, on: .today, at: model.clock) }
        let asked: [CoachQuestion] = CoachFrage.allCases.map { CoachQuestion(fixed: $0.title(model)) } + hints.map { CoachQuestion(about: $0, tags: model.data.tags) }
        let talk = conversation(asked), history = talk.rounds() + asked.compactMap { CoachRound($0, answer: "Antwort") }
        let onDevice = ([CoachKontext.rules, CoachKontext.text(model.coachValues)] + history.map { "\($0.question.text)\n\($0.answer)" }).joined(separator: "\n")
        let server = MitschreibServer(), host = KanarienWirt(model), engine = ChatEngine(server: server, host: host, runner: model.actions)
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
