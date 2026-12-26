import Foundation

/// Womit Texte einer verbundenen KI verglichen werden: nur Buchstaben und Ziffern, ohne Groß und Klein, ohne Akzente, in einer Unicode-Form.
/// Leerraum, Satzzeichen, Anführungszeichen, Bildzeichen und Unsichtbares ändern daran nichts. So übersteht der Vergleich jede Umformung,
/// beim Sichern wie auf dem Weg hinaus. Ein Text ohne Buchstaben und Ziffern zählt mit seinen Bildzeichen, und einer nur aus Satzzeichen
/// ab `fewestMarks` Zeichen mit allen: Darin stünde sonst unbemerkt eine Nachricht in Morsezeichen.
/// Ob ein Text zu einer Menge solcher Schlüssel gehört, sagt nur `Set.holds`: Ein Wort der App gehört nie dazu.
public struct TextKey: Hashable, Sendable {
    fileprivate enum Form { case words, pictures, visible }
    fileprivate let scalars: [Unicode.Scalar], form: Form

    /// Kürzere wie „-“ und „– / –“ stehen auch sonst überall.
    private static let fewestMarks = 8

    /// `nil`: Es gibt nichts zu vergleichen, der Text ist unsichtbar oder besteht nur aus wenigen Satzzeichen.
    public init?(_ text: String) {
        let plain = Self.plain(text), words = plain.filter(Self.isWord)
        if !words.isEmpty { self.init(scalars: words, form: .words); return }
        let pictures = plain.filter(Self.isPicture)
        if !pictures.isEmpty { self.init(scalars: pictures, form: .pictures); return }
        // Gezählt wird im Original: „…“ ist ein Zeichen, zerlegt wären es drei.
        guard text.unicodeScalars.count(where: Self.isVisible) >= Self.fewestMarks else { return nil }
        self.init(scalars: plain.filter(Self.isVisible), form: .visible)
    }
    /// Für einen Satz: Gleicht der Text bis auf Zeichen einem Wort der App, zählen auch die. Sonst träfe „Laufen!“ jedes „Laufen“.
    public static func inSentence(_ text: String) -> TextKey? {
        guard let key = TextKey(text), !AppWords.contains(text) else { return nil }
        return AppWords.keys.contains(key) ? TextKey(scalars: plain(text).filter(isVisible), form: .visible) : key
    }
    private init(scalars: [Unicode.Scalar], form: Form) { self.scalars = scalars; self.form = form }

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
    /// Bildzeichen, Blindenschrift und Buchstaben in Kästchen. Satzzeichen, Pfeile, Rechen- und Währungszeichen nicht.
    fileprivate static func isPicture(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory { case .otherSymbol, .unassigned, .privateUse: isVisible(scalar); default: false }
    }
    fileprivate static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .lineSeparator, .paragraphSeparator, .spaceSeparator, .nonspacingMark, .enclosingMark: false
        default: !scalar.properties.isDefaultIgnorableCodePoint
        }
    }
}

public extension Set<TextKey> {
    /// Ob dieser Text dazugehört. Die eine Stelle für Vermerken, Lesen, Ersetzen und Kopieren: Was wörtlich ein Wort der App ist, gilt nie als fremd.
    func holds(_ text: String) -> Bool {
        guard !isEmpty, let key = TextKey(text), contains(key) else { return false }
        return !AppWords.contains(text)
    }
}

/// Ein Satz, in dem solche Texte stehen können, in derselben Schreibweise.
public struct KeyedLine: Sendable {
    /// `starts`: Stellen, an denen ein Wort oder ein Zeichen beginnt, und das Ende.
    private struct Line: Sendable { var scalars: [Unicode.Scalar] = [], starts: Set<Int> = [] }
    private var words = Line(), pictures = Line(), visible = Line()

    public init(_ text: String) {
        var isNew = true
        func add(_ scalar: Unicode.Scalar, to line: inout Line, isStart: Bool) {
            if isStart { line.starts.insert(line.scalars.count) }
            line.scalars.append(scalar)
        }
        for scalar in TextKey.plain(text) where !TextKey.isMark(scalar) {
            let isWord = TextKey.isWord(scalar)
            if isWord { add(scalar, to: &words, isStart: isNew) }
            if TextKey.isPicture(scalar) { add(scalar, to: &pictures, isStart: true) }
            if TextKey.isVisible(scalar) { add(scalar, to: &visible, isStart: isNew || !isWord) }
            isNew = !isWord
        }
        words.starts.insert(words.scalars.count); pictures.starts.insert(pictures.scalars.count); visible.starts.insert(visible.scalars.count)
    }
    private func line(for key: TextKey) -> Line { switch key.form { case .words: words; case .pictures: pictures; case .visible: visible } }

    /// Als ganze Wörter, nicht als Teil eines längeren: „Lauf“ steht nicht in „Laufplan“.
    public func holds(_ key: TextKey) -> Bool {
        let line = line(for: key), part = key.scalars
        return line.starts.contains { start in line.starts.contains(start + part.count) && line.scalars[start..<(start + part.count)].elementsEqual(part) }
    }

    /// Für einen gekürzten Satz, ohne sein „…“: Er hört mitten im Text auf.
    public func ends(in key: TextKey) -> Bool {
        let line = line(for: key)
        return line.starts.contains { $0 < line.scalars.count && key.scalars.starts(with: line.scalars[$0...]) }
    }
}
