import Foundation

/// Unsichtbare Umbruchstellen für Text, den iOS nach englischen Regeln umbricht (`Text.ganz`). Nur für die Anzeige, nie zum Kopieren, Senden oder Vorlesen.
///
/// Englisch hält „“ für ein Zeichen am Anfang. In größter Schrift brach deshalb „„Hinzufügen“ o/der“ mitten im Wort, denn danach galt der
/// Abstand nicht als Umbruchstelle, und in „„+“, dann“ stand das Schlusszeichen allein in der nächsten Zeile.
public enum LineBreaks {
    private static let softHyphen = "\u{AD}", breakHere = "\u{200B}", keepTogether = "\u{2060}"

    /// Wörter ab 13 Buchstaben passen in größter Schrift nicht in eine Zeile. `|`: Hier darf ein Trennstrich stehen.
    /// `Scripts/pruefe.sh` verlangt jedes solche Wort der Seiten mit `Text.ganz`.
    public static let longWords = [
        "Anmelde|verfahren", "Aus|geschaltet", "Benutzer|definierten", "Beispiel|daten", "Einladungs|code", "Ein|stellungen", "Erholungs|wert",
        "Herzfrequenz|variabilität", "Internet|verbindung", "Kohlen|hydrate", "Nutzungs|regeln", "Plan|änderungen", "Schlüssel|bund", "Tages|belastung",
        "Trainings|plan", "Zurück|genommen", "Zusammen|gefasst", "aus|geschaltet", "ein|verstanden", "foto|grafierst", "ver|schlüsselt",
        "zurück|genommen", "zurück|gezogen",
    ]
    private static let breaks = Dictionary(uniqueKeysWithValues: longWords.map { ($0.replacingOccurrences(of: "|", with: ""), $0.replacingOccurrences(of: "|", with: softHyphen)) })

    public static func marked(_ text: String) -> String {
        var shown = "", word = "", before: Character?
        let all = Array(text)
        func close() { shown += word.count > 12 ? breaks[word] ?? word : word; word = "" }
        for (index, character) in all.enumerated() {
            defer { before = character }
            if character.isLetter { word.append(character); continue }
            close()
            guard character == "“" else { shown.append(character); continue }
            // Nach Buchstaben und Ziffern hält das Zeichen von selbst, nach einem Leerzeichen beginnt es etwas Englisches.
            if let before, !before.isLetter, !before.isNumber, !before.isWhitespace { shown += keepTogether }
            shown.append(character)
            if all.indices.contains(index + 1), all[index + 1] == " " { shown += breakHere }
        }
        close()
        return shown
    }
}
