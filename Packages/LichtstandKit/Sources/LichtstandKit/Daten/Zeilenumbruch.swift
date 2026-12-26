import Foundation

/// Unsichtbare Umbruchstellen für Text, den iOS nach englischen Regeln umbricht (`Text.ganz`). Nur für die Anzeige, nie zum Kopieren, Senden oder Vorlesen.
///
/// Englisch hält „“ für ein Zeichen am Anfang. In größter Schrift brach deshalb „„Hinzufügen“ o/der“ mitten im Wort, denn danach galt der
/// Abstand nicht als Umbruchstelle, und in „„+“, dann“ stand das Schlusszeichen allein in der nächsten Zeile.
public enum LineBreaks {
    private static let softHyphen = "\u{AD}", breakHere = "\u{200B}", keepTogether = "\u{2060}"

    private static let breaks: [String: String] = {
        var all: [String: String] = [:]
        for word in longWords {
            let shown = word.replacingOccurrences(of: "|", with: softHyphen), plain = word.replacingOccurrences(of: "|", with: "")
            all[plain] = shown
            all[plain.prefix(1).uppercased() + plain.dropFirst()] = shown.prefix(1).uppercased() + shown.dropFirst()
        }
        return all
    }()

    /// So viele Zeichen passen in größter Schrift sicher in eine Zeile. Hält mehr zusammen, bräche ein Wort mittendurch.
    public static let longest = 10
    private static let months: Set<String> = ["Jan", "Feb", "März", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez", "Januar", "Februar", "April", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]

    /// Eine Zahl bleibt bei ihrer Einheit („30 Tagen“, „90 %“), ein Tag bei seinem Monat („28. Dez.“), und „4 von 5“ und „6 × 2“ bleiben ganz.
    private static func staysTogether(_ all: [Character], at space: Int) -> Bool {
        func start(before end: Int) -> Int { all[..<end].lastIndex(where: \.isWhitespace).map { $0 + 1 } ?? 0 }
        func end(after space: Int) -> Int { all[(space + 1)...].firstIndex(where: \.isWhitespace) ?? all.count }
        /// „4 von 5“ um das Wort in der Mitte herum.
        func isRatio(_ from: Int, _ to: Int) -> Bool {
            guard from > 1, to < all.count, all[from - 1] == " ", all[to] == " ", ["von", "×"].contains(String(all[from..<to])) else { return false }
            let last = end(after: to)
            return all[from - 2].isNumber && to + 1 < last && all[to + 1].isNumber && last - start(before: from - 1) <= longest
        }
        let left = start(before: space), right = end(after: space)
        guard left < space, space + 1 < right else { return false }
        if isRatio(left, space) || isRatio(space + 1, right) { return true }
        // Das Ende von „3 von 14“ hält nicht auch noch „Tagen“, das wäre zu lang.
        if left > 1, all[left - 1] == " ", isRatio(start(before: left - 1), left - 1) { return false }
        // `WeckerText` klebt Wörter mit unsichtbaren Zeichen zusammen, „klingelt“ hieße sonst nur „k“ und gälte als Einheit.
        let unit = all[(space + 1)..<right].filter { String($0) != keepTogether }.prefix { $0.isLetter || $0 == "%" || $0 == "°" }
        guard !unit.isEmpty, space - left + 1 + unit.count <= longest else { return false }
        return all[space - 1].isNumber || all[space - 1] == "." && (2...3).contains(space - left) && all[space - 2].isNumber && months.contains(String(unit))
    }

    /// `letters`: Erst Wörter ab dieser Länge bekommen ihre Trennstellen. iOS trennt an jeder, sobald der Teil davor noch in die Zeile passt, auch wenn das Wort ganz in die nächste passte („umgerech-/net“).
    public static func marked(_ text: String, from letters: Int = longest) -> String {
        var shown = "", word = "", before: Character?
        let all = Array(text)
        func close() { shown += word.count >= letters ? breaks[word] ?? word : word; word = "" }
        for (index, character) in all.enumerated() {
            defer { before = character }
            if character.isLetter { word.append(character); continue }
            close()
            if character == " ", staysTogether(all, at: index) { shown += "\u{A0}"; continue }
            guard character == "“" else { shown.append(character); continue }
            // Nach Buchstaben und Ziffern hält das Zeichen von selbst, nach einem Leerzeichen beginnt es etwas Englisches.
            if let before, !before.isLetter, !before.isNumber, !before.isWhitespace { shown += keepTogether }
            shown.append(character)
            if all.indices.contains(index + 1), all[index + 1] == " " { shown += breakHere }
        }
        close()
        return shown
    }

    /// Texte zum Wecker: Diese kurzen Wörter, Uhrzeiten und Dauern trennt nichts.
    public static func wake(_ text: String) -> String {
        ["Lichtstand", "Allgemein", "klingelt", "öffnen"].reduce(text) { $0.replacingOccurrences(of: $1, with: $1.map(String.init).joined(separator: keepTogether)) }
            .replacingOccurrences(of: #"\b(um|ab|für) (\d\d:\d\d)"#, with: "$1\u{00A0}$2", options: .regularExpression)
            .replacingOccurrences(of: #"(\d) (Std\.|Min\.|Stunden|Minuten|Tage?n?)"#, with: "$1\u{00A0}$2", options: .regularExpression)
    }
}
