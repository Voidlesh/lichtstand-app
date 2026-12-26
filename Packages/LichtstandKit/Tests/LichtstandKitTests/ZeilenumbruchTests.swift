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

    /// „4 von 5“, „6 × 2“ und „28. Dez.“ bleiben ganz. „Tagen“ dahinter wäre zu viel für eine Zeile.
    @Test func verhaeltnisUndDatum() {
        #expect(LineBreaks.marked("an 4 von 5 Abenden") == "an 4\u{A0}von\u{A0}5 Abenden")
        #expect(LineBreaks.marked("3 von 14 Tagen") == "3\u{A0}von\u{A0}14 Tagen" && LineBreaks.marked("6 × 2 Minuten") == "6\u{A0}×\u{A0}2 Minuten")
        #expect(LineBreaks.marked("am 28. Dez. 2026") == "am 28.\u{A0}Dez. 2026" && LineBreaks.marked("ab 3. Januar") == "ab 3.\u{A0}Januar" && LineBreaks.marked("ab 14 °C") == "ab 14\u{A0}°C")
        #expect(LineBreaks.marked("mit 49 bis 69 % Belastung passt gut.") == "mit 49\u{A0}bis 69\u{A0}% Belastung passt gut.")
        for text in ["das war 2026. Mai", "Teil 3. Danach", "1000 von 20000", "von 5", "5 von", "× 2"] { #expect(!LineBreaks.marked(text).contains("von\u{A0}") && !LineBreaks.marked(text).contains(".\u{A0}"), "\(text)") }
    }

    /// Eingetragen wird ein Wort einmal, gelten muss es am Satzanfang und mittendrin.
    @Test func grossUndKlein() {
        #expect(LineBreaks.marked("nachfragen") == "nach\(Self.hyphen)fragen" && LineBreaks.marked("Nachfragen") == "Nach\(Self.hyphen)fragen")
        #expect(LineBreaks.longWords.allSatisfy { $0.first?.isLowercase == true })
    }

    /// Kein Teil ist selbst wieder zu lang für eine Zeile, und jedes Wort steht nur einmal da.
    @Test func langeWoerter() {
        for word in LineBreaks.longWords {
            let parts = word.split(separator: "|")
            #expect(parts.count > 1 && parts.allSatisfy { (2...11).contains($0.count) }, "\(word)")
        }
        #expect(Set(LineBreaks.longWords).count == LineBreaks.longWords.count)
    }

    /// „unge-/wöhnlich“ und „unvoll-/ständig“ lesen sich falsch: Getrennt wird zuerst nach der Vorsilbe.
    @Test func vorsilben() {
        for word in LineBreaks.longWords where !word.hasPrefix("unter") {
            for prefix in ["un", "ver", "ent"] where word.hasPrefix(prefix) { #expect(word.hasPrefix(prefix + "|"), "\(word)") }
        }
        #expect(LineBreaks.marked("ungewöhnlich") == "un\(Self.hyphen)gewöhn\(Self.hyphen)lich" && LineBreaks.marked("anvertraust") == "an\(Self.hyphen)vertraust")
    }

    /// „heute“ stand auf der Uhr allein in einer Zeile: Vom zusammengeklebten „klingelt“ zählte nur das „k“, das galt als Einheit.
    @Test func uhrzeitVorKlingelt() {
        let shown = LineBreaks.marked(LineBreaks.wake("Unklar, ob das iPhone heute um 07:00 klingelt. Sieh dort nach.")), word = "klingelt".map(String.init).joined(separator: Self.glue)
        #expect(shown == "Unklar, ob das iPhone heute um\u{A0}07:00 \(word). Sieh dort nach.")
        #expect(LineBreaks.marked(LineBreaks.wake("noch 30 Min. bis 07:00")) == "noch 30\u{A0}Min. bis 07:00")
    }

    /// In normaler Schrift bleibt ein Wort ganz, das in die nächste Zeile passt.
    @Test func trennstellenErstAbLaenge() {
        #expect(LineBreaks.marked("in Gramm umgerechnet", from: 17) == "in Gramm umgerechnet" && LineBreaks.marked("Gesundheitswerte", from: 17) == "Gesundheitswerte")
        #expect(LineBreaks.marked("Herzfrequenzvariabilität", from: 17) == "Herz\(Self.hyphen)frequenz\(Self.hyphen)varia\(Self.hyphen)bilität")
        #expect(LineBreaks.marked("„Hinzufügen“ oder 30 Tage", from: 17) == "„Hinzufügen“\(Self.gap) oder 30\u{A0}Tage")
        #expect(LineBreaks.marked("umgerechnet", from: 11) == LineBreaks.marked("umgerechnet"))
    }
}
