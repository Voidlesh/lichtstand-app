import Foundation
import LichtstandKit

/// Zahlen und Zeiten in den Texten der Aktionen, auf jedem System gleich geschrieben.
enum Format {
    /// Nur so viele Stellen wie nötig: 60, 62,5.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        let rounded = (value * 100).rounded() / 100
        if let whole = Int(exactly: rounded) { return String(whole) }
        return String(rounded).replacingOccurrences(of: ".", with: ",")
    }
    static func rounded(_ value: Double, _ digits: Int) -> Double {
        let factor = pow(10.0, Double(digits))
        return (value * factor).rounded() / factor
    }
    /// „10 bis 3000“
    static func range(_ range: ClosedRange<Double>) -> String { "\(number(range.lowerBound)) bis \(number(range.upperBound))" }
    /// Dasselbe für Sätze an den Nutzer, mit Tausenderpunkt wie überall in der App: „10 bis 3.000“.
    static func shownRange(_ range: ClosedRange<Double>) -> String {
        [range.lowerBound, range.upperBound].map { bound in
            let digits = number(bound), isLong = digits.count > 3 && digits.allSatisfy(\.isNumber)
            return isLong ? "\(digits.dropLast(3)).\(digits.suffix(3))" : digits
        }.joined(separator: " bis ")
    }
    static func duration(_ minutes: Double) -> String {
        let m = Int(max(0, minutes.isFinite ? minutes : 0).rounded())
        return m < 60 ? "\(m) Min." : m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60) Std. \(m % 60) Min."
    }
    static let weekdays = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static func weekday(_ number: Int) -> String { weekdays.indices.contains(number - 1) ? weekdays[number - 1] : "Tag \(number)" }
    /// Längen, auf die ein Feld mit einem Namen oder Ziel gekürzt hinausgeht. `ForeignTexts` erkennt einen Text auch so.
    static let lengths = [80, 200]
    /// Steht hinter einem gekürzten Satz.
    static let cut = "…", nameless = "Ohne Namen"
    /// Ein Satz für ein Modell, ohne geschützte Namen und höchstens `max` Codepunkte lang.
    static func sentence(_ text: String, max: Int) -> String? {
        let clean = withoutPrivateNames(text)
        guard let whole = outgoing(clean, max: .max), whole.unicodeScalars.count > max else { return outgoing(clean, max: max) }
        return outgoing(clean, max: max - cut.unicodeScalars.count).map { $0 + cut }
    }
    /// Text aus Einträgen für die Ausgabe: höchstens `max` Codepunkte, ohne Steuerzeichen, Verstecktes und halbe Bildzeichen.
    static func outgoing(_ text: String, max: Int = 80) -> String? {
        let clean = HiddenText.blanked(text).trimmingCharacters(in: .whitespacesAndNewlines)
        var short = "", count = 0
        for character in clean {
            count += character.unicodeScalars.count
            if count > max { break }
            short.append(character)
        }
        return HiddenText.hasVisible(short) && !HiddenText.isIn(short) ? short : nil
    }

    /// Für Sätze an ein Modell: „Der Plan „…“ ist beendet“ ohne den Namen, wenn er etwas Geschütztes nennt.
    static func withoutPrivateNames(_ text: String) -> String {
        var result = "", rest = Substring(text)
        while let open = rest.firstIndex(of: "„") {
            let after = rest.index(after: open), next = rest[after...].firstIndex { $0 == "„" || $0 == "“" }
            guard let next, rest[next] == "“", PrivateWords.hide(text: String(rest[after..<next])) else { result += rest[...open]; rest = rest[after...]; continue }
            result += rest[..<after] + nameless; rest = rest[next...]
        }
        return result + rest
    }
}

/// Zeichen, die man nicht sieht. Der Server prüft wörtlich dieselbe Regel (07, Abschnitt 9): Zeilenumbrüche, Steuer- und
/// Formatzeichen und alle Variantenzeichen sind gesperrt, weil sich darin Text verstecken lässt. Erlaubt ist U+FE0F nur, wo es ein
/// Bildzeichen ausmacht, und U+200D, das Bildzeichen und manche Schriften verbindet.
enum HiddenText {
    static func isIn(_ text: String) -> Bool { !positions(Array(text.unicodeScalars)).isEmpty }

    /// Mindestens ein Zeichen, das man sieht. U+2800 ist ein leeres Muster der Blindenschrift.
    static func hasVisible(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let about = scalar.properties
            switch about.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark, .control: return false
            default: return !about.isWhitespace && !about.isDefaultIgnorableCodePoint && scalar != "\u{2800}"
            }
        }
    }

    /// Verstecktes wird zum Leerzeichen.
    static func blanked(_ text: String) -> String {
        var scalars = Array(text.unicodeScalars)
        for position in positions(scalars) { scalars[position] = " " }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func positions(_ scalars: [Unicode.Scalar]) -> [Int] {
        // Fast alle Texte: nur sichtbare lateinische Zeichen.
        guard scalars.contains(where: { $0.value < 0x20 || $0.value > 0x17E || (0x7F...0xAD).contains($0.value) }) else { return [] }
        let keys = Array(scalars.enumerated())
        var rest: [(offset: Int, element: Unicode.Scalar)] = [], index = 0
        // Tasten wie 1️⃣: Ziffer, U+FE0F, U+20E3.
        while index < keys.count {
            if index + 2 < keys.count, isKey(keys[index].element), keys[index + 1].element == "\u{FE0F}", keys[index + 2].element == "\u{20E3}" { index += 3; continue }
            rest.append(keys[index]); index += 1
        }
        var found: [Int] = []
        index = 0
        while index < rest.count {
            let scalar = rest[index].element
            if isForbidden(scalar) { found.append(rest[index].offset) }
            let isPicture = !isKey(scalar) && scalar.properties.isEmoji
            index += isPicture && index + 1 < rest.count && rest[index + 1].element == "\u{FE0F}" ? 2 : 1
        }
        return found
    }
    private static func isKey(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) || scalar == "#" || scalar == "*" }
    private static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\u{200D}" { return false }
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .lineSeparator, .paragraphSeparator: return true
        default: return scalar.properties.isVariationSelector
        }
    }
}

struct ClockTime {
    let hour: Int, minute: Int
    init?(_ text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard text.utf8.count == 5, parts.count == 2, parts.allSatisfy({ $0.utf8.count == 2 && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), hour < 24, minute < 60 else { return nil }
        self.hour = hour; self.minute = minute
    }
}

extension DayKey {
    /// Nur echte Kalendertage: „2026-02-30“ ergibt `nil`.
    init?(isoText text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.utf8.count == 10, parts.count == 3, parts.map(\.utf8.count) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]), year >= 1970, (1...12).contains(month), day >= 1 else { return nil }
        let key = DayKey(year: year, month: month, day: day)
        guard DayKey(number: key.number) == key else { return nil }
        self = key
    }
    func at(_ time: ClockTime, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)) ?? start(calendar)
    }
}

extension Date {
    func clock(_ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    /// „2026-12-23T14:38:00+01:00“
    func stamp(_ calendar: Calendar) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withInternetDateTime, .withColonSeparatorInTimeZone]
        return formatter.string(from: self)
    }
}

/// Feste Kurzwerte, auf jedem Gerät und bei jedem Start gleich (`Hasher` wäre es nicht).
enum Stable {
    /// FNV-1a mit 64 Bit.
    static func hash(_ text: String, seed: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 {
        text.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }
    static func short(_ text: String) -> String { String(String(format: "%016llx", hash(text)).prefix(8)) }
    /// Kennung für ein neues Objekt einer Änderung. Wiederholt entsteht dieselbe, also nie ein zweites Objekt.
    static func id(_ change: UUID, _ name: String) -> UUID {
        let text = change.uuidString + "/" + name
        var bytes = withUnsafeBytes(of: hash(text).bigEndian, Array.init) + withUnsafeBytes(of: hash(text, seed: 0x9e37_79b9_7f4a_7c15).bigEndian, Array.init)
        bytes[6] = bytes[6] & 0x0f | 0x80; bytes[8] = bytes[8] & 0x3f | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// Form einer Kennung, als Prüfung und als `pattern` im Schema.
public enum IDForm: Sendable, Equatable {
    /// 8 Hexzeichen oder die ganze UUID.
    case object
    /// Stand einer Einheit im Plan.
    case revision
    /// Mitgelieferter Eintrag im Journal oder `custom-<UUID>`.
    case tag
    /// Übung aus der Bibliothek oder eigene.
    case exercise
    /// Eintrag im Gedächtnis, `m7`.
    case memory

    private static let uuid = "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
    private static let tags = DefaultTags.all.map(\.id).joined(separator: "|")
    var pattern: String {
        switch self {
        case .object: "^([0-9a-fA-F]{8}|\(Self.uuid))$"
        case .revision: "^[0-9a-f]{8}$"
        case .tag: "^(custom-\(Self.uuid)|\(Self.tags))$"
        case .exercise: "^(eigen-\(Self.uuid)|[a-z0-9]+(-[a-z0-9]+)*)$"
        case .memory: "^m[1-9][0-9]{0,8}$"
        }
    }
    var expected: String {
        switch self {
        case .object: "eine Kennung mit 8 Zeichen oder die ganze"
        case .revision: "8 Zeichen aus get_plans"
        case .tag: "eine Kennung aus get_journal"
        case .exercise: "eine Kennung aus search_exercises"
        case .memory: "eine Kennung wie m7"
        }
    }
    /// Der ganze Text muss passen: `$` allein ließe einen Zeilenumbruch am Ende zu.
    func fits(_ text: String) -> Bool { text.utf8.count <= 80 && text.range(of: pattern, options: .regularExpression) == text.startIndex..<text.endIndex }
}

/// Kurze Kennungen: die ersten 8 Zeichen. Teilen sich mehrere Objekte den Anfang (die mitgelieferten Routinen), steht die ganze da.
enum ShortID {
    static func text(_ id: UUID, among all: [UUID]) -> String {
        let full = id.uuidString.lowercased(), short = String(full.prefix(8))
        return all.contains { $0 != id && $0.uuidString.lowercased().hasPrefix(short) } ? full : short
    }
    /// Was gesucht wird, für die Meldung an die KI und an Menschen.
    enum Kind {
        case plan, unit, routine, change, checkIn
        var any: String { switch self { case .plan: "Einen Plan"; case .unit: "Eine Einheit"; case .routine: "Eine Routine"; case .change: "Eine eigene Änderung"; case .checkIn: "Einen Check-in" } }
        var this: String { switch self { case .plan: "Diesen Plan"; case .unit: "Diese Einheit"; case .routine: "Diese Routine"; case .change: "Diese Änderung"; case .checkIn: "Diesen Check-in" } }
    }
    static func find(_ text: String, among all: [UUID], what: Kind) throws -> UUID {
        let wanted = text.lowercased()
        guard wanted.count >= 8 else { throw ActionFailure.invalid(.init("Kennung \(text): mindestens 8 Zeichen angeben.", user: "Das ließ sich nicht zuordnen.")) }
        let hits = Set(all.filter { $0.uuidString.lowercased().hasPrefix(wanted) })
        guard hits.count <= 1 else { throw ActionFailure.invalid(.init("Kennung \(text) ist mehrdeutig. Gib die ganze Kennung an.", user: "Das ließ sich nicht zuordnen.")) }
        guard let hit = hits.first else { throw ActionFailure.notFound(.init("\(what.any) mit der Kennung \(text) gibt es nicht.", user: "\(what.this) gibt es nicht mehr.")) }
        return hit
    }
}
