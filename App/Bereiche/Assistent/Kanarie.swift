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
    private static let probes: [Kanarienprobe] = [.periode]
    @Environment(AppModel.self) private var model
    @State private var result = "läuft"

    var body: some View {
        Text("Kanarie: \(result)").padding().task(id: model.phase == .ready) { check() }
    }

    /// Ohne `await`: Zwischen beiden Texten kann sich sonst nichts ändern.
    private func check() {
        guard model.phase == .ready, model.today != nil else { return }
        for probe in Self.probes { probe.clear(model) }
        let clean = texts()
        for probe in Self.probes where !probe.fill(model) { result = "ohne Daten"; return }
        let marked = texts()
        let found = Self.probes.flatMap { $0.words }.filter { word in marked.contains { $0.localizedCaseInsensitiveContains(word) } }
        result = clean == marked && found.isEmpty ? "sauber" : "Leck \(found.joined(separator: ", "))"
    }

    /// Alles, was an ein Sprachmodell geht: auf dem Gerät Regeln und Werte, bei Claude die ganze Anfrage.
    private func texts() -> [String] {
        let onDevice = CoachKontext.rules + "\n" + CoachKontext.text(model, size: .short)
        let request = try? ClaudeCoach.body("Wie geht es mir?", context: CoachKontext.text(model, size: .full), history: [], model: .find(""), key: "test")
        let payload = request?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let sorted = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
        return [onDevice, sorted.map { String(decoding: $0, as: UTF8.self) } ?? "Anfrage fehlt \(UUID())"]
    }
}
#endif
