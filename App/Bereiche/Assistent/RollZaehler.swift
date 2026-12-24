#if DEBUG
import SwiftUI

/// Nur im Debug-Build mit `-rollzaehler`: zählt mit, ob das Gespräch nach dem Senden zur Ruhe kommt. Ein UI-Test liest den Bericht vor.
/// Bewusst nicht beobachtbar: Das Zählen darf nichts neu zeichnen.
@MainActor
final class RollZaehler {
    static let shared = RollZaehler()
    /// Wie oft in dieser Runde gerollt wurde.
    var rolled = 0
    /// Wie oft das Gespräch und die Aktionszeilen gezeichnet wurden, seit die App läuft.
    private(set) var conversation = 0, line = 0
    private var turn = "", layouts = 0, last: [String] = [], steps: [String] = [], start = Date()
    private var tick = Date(), longestGap = 0.0

    func drewConversation() { conversation += 1 }
    func drewLine() { line += 1 }

    /// Eine neue Lage. Auch nach dem Rollen, sonst bliebe eine Schleife danach unbemerkt.
    func moved(turn: String, layout: [String]) {
        guard Pruefansicht.countsScrolling else { return }
        if turn != self.turn { self.turn = turn; rolled = 0; layouts = 0; steps = []; last = []; start = Date(); longestGap = 0 }
        layouts += 1
        let names = ["Runde", "sichtbar", "Fehler", "Frage", "Antwort"]
        let changed = last.isEmpty ? ["Beginn " + layout.dropFirst().joined(separator: "/")]
            : zip(names, zip(last, layout)).filter { $0.1.0 != $0.1.1 }.map { "\($0.0) \($0.1.0)→\($0.1.1)" }
        steps = (steps + ["\(seconds(Date().timeIntervalSince(start))) \(changed.joined(separator: ", "))"]).suffix(12)
        last = layout
    }

    /// Jede Sekunde aufgerufen. Kommt der Aufruf viel später, stand die Oberfläche so lange still.
    func report() -> String {
        let now = Date()
        longestGap = max(longestGap, now.timeIntervalSince(tick)); tick = now
        return "gerollt=\(rolled) lagen=\(layouts) gespraech=\(conversation) zeile=\(line) stillstand=\(seconds(longestGap)) | " + steps.joined(separator: " | ")
    }

    private func seconds(_ value: Double) -> String { String(format: "%.1fs", value) }
}

/// Unsichtbar und nur für den Test zu lesen.
struct RollZaehlerAnzeige: View {
    var body: some View {
        if Pruefansicht.countsScrolling {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Color.clear.accessibilityElement().accessibilityIdentifier("rollzaehler").accessibilityLabel(RollZaehler.shared.report())
            }
            .frame(width: 1, height: 1)
        }
    }
}
#endif
