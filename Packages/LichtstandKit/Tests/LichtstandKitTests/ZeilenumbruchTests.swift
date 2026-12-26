import Foundation
import LichtstandKit
import Testing

/// Unsichtbare Umbruchstellen in `Text.ganz`. Dass iOS sie befolgt, misst `umbruchwache()` im Bedientest.
@Suite struct ZeilenumbruchTests {
    private static let gap = "\u{200B}", glue = "\u{2060}", hyphen = "\u{AD}"

    /// Die Sätze, die in größter Schrift mitten im Wort brachen.
    @Test func schlusszeichen() {
        #expect(LineBreaks.marked("Tippe auf „Hinzufügen“ oder „Add“, dann") == "Tippe auf „Hinzufügen“\(Self.gap) oder „Add“, dann")
        #expect(LineBreaks.marked("Tippe auf „+“, dann") == "Tippe auf „+\(Self.glue)“, dann")
        #expect(LineBreaks.marked("„Wie geht es?“ steht da") == "„Wie geht es?\(Self.glue)“\(Self.gap) steht da")
        #expect(LineBreaks.marked("„Benutzerdefinierten Connector“") == "„Benutzer\(Self.hyphen)definierten Connector“")
    }

    /// Ohne die Zeichen bleibt genau der alte Text, und was keine braucht, ändert sich nicht.
    @Test func amWortlautAendertSichNichts() {
        for text in ["", "“", "a", "Heute 7 Std. 8 Min. · eingeschlafen 00:20", "Say “hello” to it", "„90“ %", "Zeile\n„zwei“ Ende", "Deine Einstellungen, zurückgenommen."] {
            #expect(LineBreaks.marked(text).filter { !"\(Self.gap)\(Self.glue)\(Self.hyphen)".contains($0) } == text)
        }
        #expect(LineBreaks.marked("Say “hello” to it") == "Say “hello” to it" && LineBreaks.marked("Ohne Zeichen.") == "Ohne Zeichen.")
    }

    /// Kein Teil ist selbst wieder zu lang für eine Zeile, und jedes Wort steht nur einmal da.
    @Test func langeWoerter() {
        for word in LineBreaks.longWords {
            let parts = word.split(separator: "|")
            #expect(parts.count > 1 && parts.allSatisfy { (2...11).contains($0.count) }, "\(word)")
        }
        #expect(Set(LineBreaks.longWords).count == LineBreaks.longWords.count)
    }
}
