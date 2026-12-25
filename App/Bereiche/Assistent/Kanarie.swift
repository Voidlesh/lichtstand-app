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

/// Nur für den UI-Test (`-pruefansicht kanarie`).
struct KanarienView: View {
    /// Eine weitere geschützte Datenart ist eine weitere Zeile.
    private static let probes: [Kanarienprobe] = [.befund, .periode, .journal, .weckzeit]
    @Environment(AppModel.self) private var model
    @State private var result = "läuft"

    var body: some View {
        Text("Kanarie: \(result)").padding().task(id: model.phase == .ready) { try? await check() }
    }

    private func check() async throws {
        guard model.phase == .ready, model.today != nil else { return }
        // Zwei Anläufe: Springt zwischen den Texten die Minute, ändert sich ein Wert auch ohne Leck.
        for _ in 0..<2 {
            for probe in Self.probes { probe.clear(model) }
            let clean = texts(try await recompute())
            for probe in Self.probes where !probe.fill(model) { result = "ohne Daten"; return }
            let settled = try await recompute()
            guard Self.probes.allSatisfy({ $0.arrived(model) }) else { result = "ohne Daten"; return }
            let marked = texts(settled)
            let found = Self.probes.flatMap { $0.words }.filter { word in marked.contains { $0.localizedCaseInsensitiveContains(word) } }
            if clean == marked, found.isEmpty { result = "sauber"; return }
            result = "Leck \(found.joined(separator: ", "))"
        }
    }

    /// Auch Berechnetes muss die neuen Werte gesehen haben, sonst bliebe ein Weg über `model.output` unbemerkt.
    private func recompute() async throws -> Settled {
        while model.isRefreshing { try? await Task.sleep(for: .milliseconds(50)) }
        await model.refresh()
        return try await model.settled()
    }

    /// Alles aus der App, was an ein Sprachmodell geht: auf dem Gerät Regeln und Werte, bei Claude die ganze Anfrage
    /// mit Gesprächsverlauf aus den festen Fragen und den Rückfragen zu Hinweisen.
    private func texts(_ settled: Settled) -> [String] {
        let hints: [Briefing] = (model.today?.briefings ?? []) + [model.todayTrainingHint].compactMap { $0 }
            // Auf „Heute“ steht nur der erste Zusammenhang. Hier zählt jeder.
            + model.output.insights.map { Briefing.journal($0, on: .today, at: model.clock) }
        let asked: [CoachQuestion] = CoachFrage.allCases.map { CoachQuestion(fixed: $0.title(model)) } + hints.map { CoachQuestion(about: $0, tags: model.data.tags) }
        let talk = conversation(asked), history = talk.rounds() + asked.compactMap { CoachRound($0, answer: "Antwort") }
        let onDevice = CoachKontext.rules + "\n" + CoachKontext.text(model.coachValues(settled), size: .short)
        guard let question = CoachQuestion(typed: "Wie geht es mir?").outgoing else { return [] }
        let request = try? ClaudeCoach.body(question, context: CoachKontext.text(model.coachValues(settled), size: .full), history: history, model: .find(""), key: "test")
        let payload = request?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let sorted = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
        return [talk.isAnswering ? "Ein Sprachmodell wurde gefragt" : "", onDevice, sorted.map { String(decoding: $0, as: UTF8.self) } ?? "Anfrage fehlt \(UUID())"]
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
