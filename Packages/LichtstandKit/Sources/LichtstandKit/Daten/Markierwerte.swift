import Foundation

/// Auffällige Zahlen für die Kanarienprobe: Steht eine davon in einem Text für ein Sprachmodell, ist ein geschützter Wert hinausgegangen.
/// Acht Ziffern, weil kurze wie 777 zufällig in Kennungen („2777de20“) und Summen („2777 kcal“) stehen. Der Test `kanarieAnAnderenTagen` prüft das.
public enum CanaryValue: Int, CaseIterable, Sendable {
    /// Blutdruck und Blutzucker.
    case blood = 77_712_345
    /// Laborwerte.
    case lab = 88_823_456

    public var value: Double { Double(rawValue) }
    /// So könnte die Zahl in einem Text stehen: am Stück, mit Punkten oder mit Kommas.
    public var words: [String] {
        let digits = String(rawValue)
        return [digits] + [".", ","].map { [digits.prefix(2), digits.dropFirst(2).prefix(3), digits.suffix(3)].joined(separator: $0) }
    }
}

/// Vergleicht die Texte ohne und mit geschützten Werten und nennt jede Abweichung, nicht nur die erste: Jeder Lauf auf einem Mac ist teuer.
public enum CanaryCompare {
    /// Höchstens `limit` verschiedene Abweichungen. Jede Anfrage wiederholt den Verlauf, dieselbe zählt deshalb nur einmal.
    public static func differences(_ clean: [String], _ marked: [String], limit: Int = 10) -> [String] {
        var found: [String] = [], seen: Set<String> = []
        if clean.count != marked.count { found.append("Statt \(clean.count) Texten \(marked.count)") }
        for (index, (old, new)) in zip(clean, marked).enumerated() where old != new {
            for (one, other) in pairs(parts(old), parts(new)) where found.count < limit && seen.insert("\(one)|\(other)").inserted {
                found.append("Text \(index): „\(one)“ wird „\(other)“")
            }
        }
        return found
    }

    /// Zerlegt an Kommas, Klammern und Zeilen, so stehen Name und Wert zusammen. Das Trennzeichen bleibt am Stück, sonst ginge ein Unterschied darin unter.
    private static func parts(_ text: String) -> [Substring] {
        var result: [Substring] = [], start = text.startIndex
        for place in text.indices where ",{}[]\n".contains(text[place]) {
            let next = text.index(after: place)
            result.append(text[start..<next]); start = next
        }
        return result + [text[start...]]
    }

    private static func pairs(_ old: [Substring], _ new: [Substring]) -> [(String, String)] {
        var result: [(String, String)] = [], i = 0, j = 0
        while i < old.count || j < new.count {
            if i < old.count, j < new.count, old[i] == new[j] { i += 1; j += 1; continue }
            let (skipped, added) = nextMatch(old[i...], new[j...])
            // Mit den zwei Stücken davor, damit zu sehen ist, wo es steht.
            let before = old[max(0, i - 2)..<i].joined()
            func shown(_ parts: ArraySlice<Substring>) -> String { String((before + parts.joined()).prefix(200)) }
            result.append((shown(old[i..<(i + skipped)]), shown(new[j..<(j + added)])))
            i += skipped; j += added
        }
        return result
    }

    /// Wie viele Stücke auf beiden Seiten zu überspringen sind, bis wieder drei gleiche folgen. Sonst alles bis zum Ende.
    private static func nextMatch(_ old: ArraySlice<Substring>, _ new: ArraySlice<Substring>) -> (Int, Int) {
        for distance in 1...120 where distance <= old.count + new.count {
            for skipped in max(0, distance - new.count)...max(0, min(distance, old.count)) where distance - skipped <= new.count && skipped <= old.count {
                let a = old.dropFirst(skipped).prefix(3), b = new.dropFirst(distance - skipped).prefix(3)
                if a.elementsEqual(b), !a.isEmpty || (skipped == old.count && distance - skipped == new.count) { return (skipped, distance - skipped) }
            }
        }
        return (old.count, new.count)
    }
}
