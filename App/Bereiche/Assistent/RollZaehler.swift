#if DEBUG
import SwiftUI

/// Nur im Debug-Build mit `-rollzaehler`: hält fest, wie oft das Gespräch je Runde neu entscheidet, wohin es rollt, und was sich dafür geändert hat.
/// Ein UI-Test liest das vor. Kommt das Gespräch nie zur Ruhe, wächst die Zahl weiter.
@MainActor @Observable
final class RollZaehler {
    static let shared = RollZaehler()
    private(set) var report = "0 Entscheidungen"
    @ObservationIgnored private var turn = "", count = 0, last: [String] = [], steps: [String] = [], start = Date()

    func note(turn: String, layout: [String]) {
        guard Pruefansicht.countsScrolling else { return }
        if turn != self.turn { self.turn = turn; count = 0; steps = []; last = []; start = Date() }
        count += 1
        let names = ["Runde", "sichtbar", "Fehler", "Frage", "Antwort"]
        let changed = last.isEmpty ? ["Beginn " + layout.dropFirst().joined(separator: "/")]
            : zip(names, zip(last, layout)).filter { $0.1.0 != $0.1.1 }.map { "\($0.0) \($0.1.0)→\($0.1.1)" }
        steps = (steps + ["\(String(format: "%.1f", Date().timeIntervalSince(start)))s \(changed.joined(separator: ", "))"]).suffix(12)
        last = layout
        report = "\(count) Entscheidungen: " + steps.joined(separator: " | ")
    }
}

/// Unsichtbar und nur für den Test zu lesen. Eigene Ansicht, damit das Zählen das Gespräch nicht neu zeichnet.
struct RollZaehlerAnzeige: View {
    var body: some View {
        if Pruefansicht.countsScrolling {
            Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityIdentifier("rollzaehler").accessibilityLabel(RollZaehler.shared.report)
        }
    }
}
#endif
