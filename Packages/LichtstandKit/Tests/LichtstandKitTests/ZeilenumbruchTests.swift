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
            let shown = LineBreaks.marked(text).filter { !"\(Self.gap)\(Self.glue)\(Self.hyphen)".contains($0) }
            #expect(shown.replacingOccurrences(of: "\u{A0}", with: " ") == text)
        }
        #expect(LineBreaks.marked("Say “hello” to it") == "Say “hello” to it" && LineBreaks.marked("Ohne Zeichen.") == "Ohne Zeichen.")
    }

    /// „30“ und „Tagen“ standen in der Zustimmung in zwei Zeilen. Zusammen zu lang für eine Zeile bleibt trennbar.
    @Test func zahlUndEinheit() {
        #expect(LineBreaks.marked("in der Regel nach 30 Tagen, nur") == "in der Regel nach 30\u{A0}Tagen, nur")
        #expect(LineBreaks.marked("höchstens 14 Tage auf einmal") == "höchstens 14\u{A0}Tage auf einmal" && LineBreaks.marked("90 % davon") == "90\u{A0}% davon")
        #expect(LineBreaks.marked("„Lauf, 30 Minuten“") == "„Lauf, 30\u{A0}Minuten“")
        for text in ["1500 Kilometer", "10 Kalendertage", "Tag 3 ", "um 3 ", "3 „a“", "14\nTage"] { #expect(!LineBreaks.marked(text).contains("\u{A0}"), "\(text)") }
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
