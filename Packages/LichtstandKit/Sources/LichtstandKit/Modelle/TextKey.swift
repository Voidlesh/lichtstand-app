import Foundation

/// Womit Texte einer verbundenen KI verglichen werden: nur Buchstaben und Ziffern, ohne Groß und Klein, ohne Akzente, in einer Unicode-Form.
/// Leerraum, Satzzeichen, Anführungszeichen, Bildzeichen und Unsichtbares ändern daran nichts. So übersteht der Vergleich jede Umformung,
/// beim Sichern wie auf dem Weg hinaus. Ein Text ohne Buchstaben und Ziffern zählt mit den Zeichen, die man sieht.
public struct TextKey: Hashable, Sendable {
    fileprivate let scalars: [Unicode.Scalar], isWords: Bool

    /// `nil`: Es ist nichts zu sehen, dann gibt es auch nichts zu vergleichen.
    public init?(_ text: String) {
        let plain = Self.plain(text), words = plain.filter(Self.isWord)
        isWords = !words.isEmpty; scalars = isWords ? words : plain.filter(Self.isSign)
        if scalars.isEmpty { return nil }
    }

    fileprivate static func plain(_ text: String) -> [Unicode.Scalar] {
        text.decomposedStringWithCompatibilityMapping.unicodeScalars.flatMap { Array($0.properties.lowercaseMapping.unicodeScalars) }
    }
    fileprivate static func isWord(_ scalar: Unicode.Scalar) -> Bool {
        let about = scalar.properties
        return !about.isDefaultIgnorableCodePoint && !isMark(scalar) && (about.isAlphabetic || about.numericType != nil)
    }
    /// Akzente fallen weg, sie trennen auch kein Wort.
    fileprivate static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory { case .nonspacingMark, .enclosingMark: true; default: false }
    }
    fileprivate static func isSign(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .lineSeparator, .paragraphSeparator, .spaceSeparator, .nonspacingMark, .enclosingMark: false
        default: !scalar.properties.isDefaultIgnorableCodePoint
        }
    }
}

/// Ein Satz, in dem solche Texte stehen können, in derselben Schreibweise.
public struct KeyedLine: Sendable {
    private let words: [Unicode.Scalar], signs: [Unicode.Scalar]
    /// Stellen in `words`, an denen ein Wort beginnt, und das Ende.
    private let starts: Set<Int>

    public init(_ text: String) {
        let plain = TextKey.plain(text)
        var words: [Unicode.Scalar] = [], starts: Set<Int> = [], isNew = true
        for scalar in plain {
            if TextKey.isWord(scalar) {
                if isNew { starts.insert(words.count) }
                words.append(scalar); isNew = false
            } else if !TextKey.isMark(scalar) { isNew = true }
        }
        starts.insert(words.count)
        self.words = words; self.starts = starts; signs = plain.filter(TextKey.isSign)
    }

    /// Als ganze Wörter, nicht als Teil eines längeren: „Lauf“ steht nicht in „Laufplan“.
    public func holds(_ key: TextKey) -> Bool {
        let line = key.isWords ? words : signs, part = key.scalars
        guard part.count <= line.count else { return false }
        return (0...(line.count - part.count)).contains { start in
            (!key.isWords || starts.contains(start) && starts.contains(start + part.count)) && line[start..<(start + part.count)].elementsEqual(part)
        }
    }

    /// Für einen gekürzten Satz: Er hört mitten im Text auf.
    public func ends(in key: TextKey) -> Bool {
        let line = key.isWords ? words : signs
        return line.indices.contains { start in (!key.isWords || starts.contains(start)) && key.scalars.starts(with: line[start...]) }
    }
}
