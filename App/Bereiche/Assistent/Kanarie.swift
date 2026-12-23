#if DEBUG
import LichtstandKit
import SwiftUI

/// Auffällige Werte in einer geschützten Datenart: Der Text für ein Sprachmodell darf sich dadurch nicht ändern.
@MainActor struct Kanarienprobe {
    /// Leert die Daten und schaltet ihre Funktion aus.
    let clear: (AppModel) -> Void
    /// Schaltet sie ein und trägt Werte ein. `false`: Sie kamen nicht an, dann wäre die Probe wertlos.
    let fill: (AppModel) -> Bool
    /// Wörter, die im Text nicht vorkommen dürfen.
    let words: [String]
}

/// Nur für den UI-Test (`-pruefansicht kanarie`).
struct KanarienView: View {
    /// Eine weitere geschützte Datenart ist eine weitere Zeile.
    private static let probes: [Kanarienprobe] = [.befund, .periode]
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
            let clean = texts()
            for probe in Self.probes where !probe.fill(model) { result = "ohne Daten"; return }
            await recompute()
            let marked = texts()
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

    /// Alles aus der App, was an ein Sprachmodell geht: auf dem Gerät Regeln und Werte, bei Claude die ganze Anfrage
    /// mit Gesprächsverlauf aus den festen Fragen und den Rückfragen zu Hinweisen.
    private func texts() -> [String] {
        let hints = (model.today?.briefings ?? []) + [model.todayTrainingHint].compactMap { $0 }
        let asked = CoachFrage.allCases.map { $0.title(model) }
            + hints.map { "Was bedeutet der Hinweis „\($0.title)“ für mich? \($0.text)" }
        let history = asked.map { CoachRunde(question: $0, answer: RegelCoach.answer($0, model: model).text) }
        let onDevice = CoachKontext.rules + "\n" + CoachKontext.text(model.coachValues, size: .short)
        let request = try? ClaudeCoach.body("Wie geht es mir?", context: CoachKontext.text(model.coachValues, size: .full), history: history, model: .find(""), key: "test")
        let payload = request?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let sorted = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
        return [onDevice, sorted.map { String(decoding: $0, as: UTF8.self) } ?? "Anfrage fehlt \(UUID())"]
    }
}
#endif
