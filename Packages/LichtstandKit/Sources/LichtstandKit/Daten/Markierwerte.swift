import Foundation

/// Auffällige Werte für die Kanarienprobe: Steht einer davon in einem Text für ein Sprachmodell, ist ein geschützter Wert hinausgegangen.
/// Jeder ist möglich, sonst entfernt ihn `sanitized` vor der Rechnung, und ein Weg über einen Bericht fiele nicht auf. Der Test `markierwerteSindMoeglich` prüft das.
/// Krumm sind sie, damit sie nicht zufällig dastehen, das prüft `kanarieAnAnderenTagen`. Die fünfte Stelle nach dem Komma ist klein, so stehen
/// die gesuchten vier auch nach dem Runden da. Stärker gerundet findet sie nur der Vergleich der Texte.
public enum CanaryValue: CaseIterable, Sendable {
    case glucose, systolic, diastolic, lab

    public var value: Double {
        switch self {
        case .glucose: 987.65432
        case .systolic: 187.65432
        case .diastolic: 123.43212
        // Das Laborfeld nimmt höchstens vier Stellen nach dem Komma.
        case .lab: 345.6712
        }
    }
    /// So könnte der Wert in einem Text stehen, mit Punkt oder Komma, auf vier Stellen oder mehr.
    public var words: [String] {
        let text = String(String(value).prefix(8))
        return [text, text.replacingOccurrences(of: ".", with: ",")]
    }
}

public extension DayRecord {
    /// Trägt die auffälligen Werte ein oder entfernt jede Messung dieser Art.
    mutating func markBlood(_ isMarked: Bool) {
        bloodGlucose = isMarked ? CanaryValue.glucose.value : nil
        systolic = isMarked ? CanaryValue.systolic.value : nil
        diastolic = isMarked ? CanaryValue.diastolic.value : nil
    }

    /// Kommen sie bei der Rechnung an, also auch nach der Bereinigung?
    func carriesMarks(until now: Date) -> Bool {
        let used = sanitized(key: day, until: now)
        return used.bloodGlucose == CanaryValue.glucose.value && used.systolic == CanaryValue.systolic.value && used.diastolic == CanaryValue.diastolic.value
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
