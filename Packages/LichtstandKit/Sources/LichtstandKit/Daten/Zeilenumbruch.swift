import Foundation

/// Unsichtbare Umbruchstellen für Text, den iOS nach englischen Regeln umbricht (`Text.ganz`). Nur für die Anzeige, nie zum Kopieren, Senden oder Vorlesen.
///
/// Englisch hält „“ für ein Zeichen am Anfang. In größter Schrift brach deshalb „„Hinzufügen“ o/der“ mitten im Wort, denn danach galt der
/// Abstand nicht als Umbruchstelle, und in „„+“, dann“ stand das Schlusszeichen allein in der nächsten Zeile.
public enum LineBreaks {
    private static let softHyphen = "\u{AD}", breakHere = "\u{200B}", keepTogether = "\u{2060}"

    /// Wörter ab 11 Buchstaben passen in größter Schrift auf dem kleinen iPhone nicht sicher in eine Zeile, mit einem Komma dahinter schon solche ab 10.
    /// `|`: Hier darf ein Trennstrich stehen.
    /// `Scripts/pruefe.sh` verlangt jedes ab 11 der Seiten mit `Text.ganz`.
    public static let longWords = [
        "Aktuali|siere", "Anmelde|verfahren", "Assis|tenten", "Atem|frequenz", "Aufwärm|satz", "Aufwärm|sätze", "Aus|geschaltet", "Aus|schalten",
        "Beispiel|daten", "Benutzer|definierten", "Bestä|tigung", "Bio|logisches", "Connec|toren", "Daten|schutz", "Doppel|tippen", "Einladungs|code",
        "Einzel|heiten", "Ein|getragen", "Ein|stellungen", "Erholungs|wert", "Geburts|datum", "Herz|frequenz|varia|bilität", "Hinter|grund", "Instal|liere",
        "Internet|verbindung", "Kohlen|hydrate", "Labor|werte", "Mittei|lungen", "Nicker|chen", "Nutzungs|regeln", "Plan|änderungen", "Schlaf|wert",
        "Schlüssel|bund", "Spazier|gang", "Tages|belastung", "Tages|verlauf", "Trainings|plan", "Unter|haltung", "Verbin|dungen", "Weck|zeiten",
        "Zurück|genommen", "Zurück|setzen", "Zusammen|gefasst", "ab|gebrochen", "aktuali|siere", "anver|traust", "auf|gebraucht", "aus|geschaltet",
        "beant|worten", "beant|wortet", "bio|logisches", "ein|gerichtet", "ein|getragen", "ein|richtest", "ein|schaltest", "ein|verstanden", "ent|scheidest",
        "ent|scheidet", "foto|grafierst", "frei|gegeben", "hier|bleiben", "kosten|losen", "persön|lichen", "unter|stützt", "ver|schlüsselt", "ver|schwinden",
        "ver|schwindet", "vor|schlagen", "weiter|fragen", "zurück|genommen", "zurück|gezogen", "zurück|holen", "zurück|nehmen", "zurück|setzen",
        "zurück|ziehen", "Über|tragung",
    ]
    private static let breaks = Dictionary(uniqueKeysWithValues: longWords.map { ($0.replacingOccurrences(of: "|", with: ""), $0.replacingOccurrences(of: "|", with: softHyphen)) })

    /// Eine Zahl bleibt bei ihrer Einheit: „30 Tagen“, „14 Tage“, „90 %“. Nur, wenn beides in größter Schrift in eine Zeile passt, sonst bräche das Wort mittendurch.
    private static func staysTogether(_ all: [Character], at space: Int) -> Bool {
        let start = all[..<space].lastIndex(where: \.isWhitespace).map { $0 + 1 } ?? 0
        let unit = all[(space + 1)...].prefix { $0.isLetter || $0 == "%" }
        return !unit.isEmpty && space - start + 1 + unit.count <= 10
    }

    public static func marked(_ text: String) -> String {
        var shown = "", word = "", before: Character?
        let all = Array(text)
        func close() { shown += word.count > 9 ? breaks[word] ?? word : word; word = "" }
        for (index, character) in all.enumerated() {
            defer { before = character }
            if character.isLetter { word.append(character); continue }
            close()
            if character == " ", before?.isNumber == true, staysTogether(all, at: index) { shown += "\u{A0}"; continue }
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
