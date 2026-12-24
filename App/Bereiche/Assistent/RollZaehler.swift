#if DEBUG
import SwiftUI

/// Nur im Debug-Build mit `-rollzaehler`: zählt mit, ob das Gespräch nach dem Senden zur Ruhe kommt. Ein UI-Test liest den Bericht vor.
/// Bewusst nicht beobachtbar, und der Bericht entsteht erst beim Lesen: Das Messen darf nichts neu zeichnen und keine Animation anstoßen.
@MainActor
final class RollZaehler {
    static let shared = RollZaehler()
    /// Wie oft in dieser Runde wirklich gerollt wurde.
    private(set) var rolled = 0
    /// Wie oft das Gespräch und die Aktionszeilen gezeichnet wurden, seit die App läuft.
    private(set) var conversation = 0, line = 0
    private var turn = "", layouts = 0, last: [String] = [], steps: [String] = [], start = Date()
    private var phase = ScrollPhase.idle, phaseStart = Date()

    func drewConversation() { conversation += 1 }
    func drewLine() { line += 1 }
    func roll(_ how: String) { rolled += 1; note(how) }

    /// Bleibt die Phase lange `animating`, endet eine Animation nicht.
    func moved(to new: ScrollPhase) {
        if phase != .idle { note("\(name) \(seconds(since: phaseStart))") }
        phase = new; phaseStart = Date()
    }

    /// Eine neue Lage. Auch nach dem Rollen, sonst bliebe eine Schleife danach unbemerkt.
    func moved(turn: String, layout: [String]) {
        guard Pruefansicht.countsScrolling else { return }
        if turn != self.turn { self.turn = turn; rolled = 0; layouts = 0; steps = []; last = []; start = Date() }
        layouts += 1
        let names = ["Runde", "sichtbar", "Fehler", "Frage", "Antwort"]
        note(last.isEmpty ? "Beginn " + layout.dropFirst().joined(separator: "/")
            : zip(names, zip(last, layout)).filter { $0.1.0 != $0.1.1 }.map { "\($0.0) \($0.1.0)→\($0.1.1)" }.joined(separator: ", "))
        last = layout
    }

    func report() -> String {
        "gerollt=\(rolled) lagen=\(layouts) gespraech=\(conversation) zeile=\(line) phase=\(name) seit=\(seconds(since: phaseStart)) | " + steps.joined(separator: " | ")
    }

    private var name: String {
        switch phase {
        case .idle: "idle"
        case .tracking: "tracking"
        case .interacting: "interacting"
        case .decelerating: "decelerating"
        case .animating: "animating"
        }
    }
    private func note(_ text: String) { steps = (steps + ["\(seconds(since: start)) \(text)"]).suffix(12) }
    private func seconds(since date: Date) -> String { String(format: "%.1fs", Date().timeIntervalSince(date)) }
}

/// Unsichtbar und nur für den Test zu lesen.
struct RollZaehlerAnzeige: View {
    var body: some View { if Pruefansicht.countsScrolling { Bericht().frame(width: 1, height: 1) } }

    private struct Bericht: UIViewRepresentable {
        func makeUIView(context: Context) -> Feld {
            let field = Feld()
            field.isAccessibilityElement = true; field.accessibilityIdentifier = "rollzaehler"; field.isUserInteractionEnabled = false
            return field
        }
        func updateUIView(_ field: Feld, context: Context) {}
    }

    private final class Feld: UIView {
        override var accessibilityLabel: String? {
            get { MainActor.assumeIsolated { RollZaehler.shared.report() } }
            set {}
        }
    }
}
#endif
