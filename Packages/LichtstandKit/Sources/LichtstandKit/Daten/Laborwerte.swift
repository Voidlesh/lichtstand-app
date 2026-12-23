import Foundation

/// Laborwerte aus dem Befund: Typen, Eingabeprüfung und Schreibweise. Kein Wert wird gedeutet, nur gegen den Bereich aus dem Befund gestellt.

/// Einheit eines Laborwerts. Grundeinheit = Wert × scale + offset.
public struct LabUnit: Codable, Sendable, Hashable {
    public var name: String, scale: Double, offset: Double
    public init(_ name: String, _ scale: Double = 1, plus offset: Double = 0) { self.name = name; self.scale = scale; self.offset = offset }
    public func toBase(_ value: Double) -> Double { value * scale + offset }
    public func fromBase(_ base: Double) -> Double { (base - offset) / scale }
    /// Rechnet wie die andere Einheit, nur der Name ist anders (ng/ml und µg/l).
    func computesLike(_ other: LabUnit) -> Bool { abs(scale - other.scale) < 1e-12 && abs(offset - other.offset) < 1e-12 }
}

public struct LabMarker: Codable, Sendable, Identifiable, Hashable {
    public enum Group: String, Codable, Sendable, CaseIterable {
        case blood, differential, sugar, lipids, liver, kidney, minerals, vitamins, inflammation, hormones, own

        public var title: String {
            switch self {
            case .blood: return "Blutbild"
            case .differential: return "Weiße Blutkörperchen"
            case .sugar: return "Zucker"
            case .lipids: return "Blutfette"
            case .liver: return "Leber, Eiweiß und Muskeln"
            case .kidney: return "Nieren"
            case .minerals: return "Mineralstoffe und Eisen"
            case .vitamins: return "Vitamine"
            case .inflammation: return "Entzündung"
            case .hormones: return "Hormone"
            case .own: return "Eigene Werte"
            }
        }
    }

    public var id: String, name: String, short: String, group: Group
    /// Erste = Grundeinheit und Vorauswahl.
    public var units: [LabUnit]
    /// Grenzen in der Grundeinheit, nur gegen Tippfehler. Nie anzeigen, nie als Bewertung benutzen.
    public var low: Double, high: Double
    /// Übliche Größenordnung in der Grundeinheit, nur um vertauschte Einheiten zu bemerken. Nie anzeigen.
    public var anchor: Double?
    public var note: String
    public var isOwn: Bool { id.hasPrefix("eigen-") }

    public func unit(_ name: String) -> LabUnit? { units.first { $0.name == name } }

    /// `nil`, wenn eine der Einheiten unbekannt ist.
    public func convert(_ value: Double, from: String, to: String) -> Double? {
        if from == to { return value }
        guard let source = unit(from), let target = unit(to) else { return nil }
        return source.computesLike(target) ? value : target.fromBase(source.toBase(value))
    }

    public static func own(name: String, unit: String) -> LabMarker {
        LabMarker(id: "eigen-" + UUID().uuidString, name: name, short: name, group: .own, units: [LabUnit(unit)], low: 0, high: 1_000_000_000, anchor: nil, note: "")
    }

    /// Falls ein gespeicherter Eintrag auf einen fehlenden Wert zeigt, damit nichts verschwindet.
    public static func unknown(id: String, unit: String) -> LabMarker {
        LabMarker(id: id, name: "Unbekannter Wert", short: "?", group: .own, units: [LabUnit(unit)], low: 0, high: 1_000_000_000, anchor: nil, note: "")
    }
}

/// „<0,6“ steht im Befund, wenn das Labor nicht genauer messen kann.
public enum LabBound: String, Codable, Sendable {
    case exact, below, above, atMost, atLeast
    public var sign: String {
        switch self { case .exact: return ""; case .below: return "<"; case .above: return ">"; case .atMost: return "≤"; case .atLeast: return "≥" }
    }
}

public enum LabPosition: String, Sendable { case below, within, above }

public struct LabResult: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, markerID: String, day: DayKey
    /// `digits`: eingetippte Nachkommastellen, 0 bis 4.
    public var value: Double, digits: Int
    public var bound: LabBound, unit: String
    /// Aus dem Befund, in `unit`.
    public var rangeLow: Double?, rangeHigh: Double?

    public init(id: UUID = UUID(), markerID: String, day: DayKey, value: Double, digits: Int = 0,
                bound: LabBound = .exact, unit: String, rangeLow: Double? = nil, rangeHigh: Double? = nil) {
        self.id = id; self.markerID = markerID; self.day = day; self.value = value; self.digits = digits
        self.bound = bound; self.unit = unit; self.rangeLow = rangeLow; self.rangeHigh = rangeHigh
    }

    public var hasRange: Bool { rangeLow != nil || rangeHigh != nil }

    /// Lage zum Bereich aus dem Befund, Grenzen gehören dazu. `nil` ohne Bereich oder wenn eine Grenze im offenen Teil liegt.
    public var position: LabPosition? {
        guard hasRange else { return nil }
        switch bound {
        case .exact:
            if let low = rangeLow, value < low { return .below }
            if let high = rangeHigh, value > high { return .above }
            return .within
        case .below, .atMost:
            // Gemessen wird nie unter null: Eine Untergrenze 0 begrenzt nichts.
            if let low = rangeLow, low > 0 { return value < low || (bound == .below && value == low) ? .below : nil }
            if let high = rangeHigh, value <= high { return .within }
            return nil
        case .above, .atLeast:
            if let high = rangeHigh { return value > high || (bound == .above && value == high) ? .above : nil }
            if let low = rangeLow, value >= low { return .within }
            return nil
        }
    }
}

public extension [LabResult] {
    /// Höchstens ein Eintrag je Wert und Tag: ersetzt gleiche `id` und gleiches Paar aus Wert und Tag, neueste zuerst.
    mutating func save(_ new: [LabResult]) {
        for result in new {
            removeAll { $0.id == result.id || ($0.markerID == result.markerID && $0.day == result.day) }
            append(result)
        }
        sort { $0.day != $1.day ? $0.day > $1.day : $0.markerID < $1.markerID }
    }
}

// MARK: Zahlen lesen

/// Eine Zahl, wie sie im Befund steht: deutsches Komma, „<“ und „>“. Mehrdeutiges wird nie geraten.
public struct LabNumber: Sendable, Equatable {
    public var value: Double, digits: Int, bound: LabBound
    public enum Problem: Error, Equatable, Sendable {
        case notANumber, tooManyDigits, tooLong
        /// Tausender oder Komma? Die möglichen Lesarten, so wie man sie ins Feld schreibt.
        case ambiguous([String])
    }

    public static func parse(_ text: String) -> Result<LabNumber, Problem> {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var bound = LabBound.exact, sign = ""
        if let first = rest.first, "<≤>≥".contains(first) {
            bound = first == "<" ? .below : first == "≤" ? .atMost : first == ">" ? .above : .atLeast
            sign = String(first)
            rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        // Leerraum mitten in der Zahl: nur saubere Dreiergruppen, und auch die erst nach Rückfrage.
        if rest.contains(where: \.isWhitespace) {
            let halves = rest.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let groups = halves[0].split(omittingEmptySubsequences: false, whereSeparator: { $0 == " " || $0 == "\u{a0}" || $0 == "\u{202f}" }).map(String.init)
            guard halves.count <= 2, groups.count > 1, groups.allSatisfy(isDigits), isGrouped(groups),
                  halves.count == 1 || isDigits(halves[1]) else { return .failure(.notANumber) }
            return .failure(.ambiguous([sign + groups.joined() + (halves.count > 1 ? "," + halves[1] : "")]))
        }
        let allowed = rest.allSatisfy { "0123456789.,".contains($0) }
        let parts = rest.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard allowed, parts.count <= 2, rest.contains(where: { "0123456789".contains($0) }) else { return .failure(.notANumber) }

        var whole = parts[0], fraction = parts.count > 1 ? parts[1] : ""
        let groups = whole.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count > 1 {
            guard !fraction.contains("."), groups.count == 1 || isGrouped(groups) else { return .failure(.notANumber) }
            whole = groups.joined()
        } else if groups.count == 2 {
            if groups[1].count == 3, (1...3).contains(groups[0].count), groups[0] != "0" {
                return .failure(.ambiguous([sign + groups.joined(separator: ","), sign + groups.joined()]))
            }
            whole = groups[0]; fraction = groups[1]
        } else if groups.count > 2 {
            guard isGrouped(groups) else { return .failure(.notANumber) }
            return .failure(.ambiguous([sign + groups.joined()]))
        }
        guard fraction.count <= 4 else { return .failure(.tooManyDigits) }
        guard whole.count <= 9 else { return .failure(.tooLong) }
        guard let value = Double((whole.isEmpty ? "0" : whole) + "." + (fraction.isEmpty ? "0" : fraction)) else { return .failure(.notANumber) }
        return .success(LabNumber(value: value, digits: fraction.count, bound: bound))
    }

    private static func isDigits(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy { "0123456789".contains($0) } }

    /// Saubere Dreiergruppen wie in „1.234.567“.
    private static func isGrouped(_ groups: [String]) -> Bool {
        (1...3).contains(groups[0].count) && groups.dropFirst().allSatisfy { $0.count == 3 }
    }
}

// MARK: Zahlen zeigen

public enum LabText {
    /// Wie eingetippt: „<0,60“.
    public static func value(_ result: LabResult) -> String { result.bound.sign + Text.number(result.value, result.digits) }

    /// Umgerechnet: ab 100 ohne, ab 10 eine, ab 1 zwei, darunter drei Nachkommastellen.
    public static func converted(_ value: Double) -> String { Text.number(value, convertedDigits(value)) }

    static func convertedDigits(_ value: Double) -> Int {
        let size = abs(value)
        return size >= 100 || size == 0 ? 0 : size >= 10 ? 1 : size >= 1 ? 2 : 3
    }

    /// „3,5 bis 5,1“, „bis 5“, „ab 40“, `nil` ohne Bereich.
    public static func range(low: Double?, high: Double?) -> String? {
        func text(_ v: Double) -> String { Text.number(v, shortDigits(v)) }
        switch (low, high) {
        case let (low?, high?): return "\(text(low)) bis \(text(high))"
        case let (nil, high?): return "bis \(text(high))"
        case let (low?, nil): return "ab \(text(low))"
        case (nil, nil): return nil
        }
    }

    /// So viele Stellen wie nötig, höchstens vier, ohne Endnullen.
    static func shortDigits(_ value: Double) -> Int {
        var digits = 0
        while digits < 4 {
            let scaled = value * pow(10, Double(digits))
            if abs(scaled - scaled.rounded()) < 1e-6 { break }
            digits += 1
        }
        return digits
    }

    /// Für Textfelder, ohne Tausenderpunkt.
    public static func input(_ value: Double, digits: Int) -> String {
        String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: Eine Zeile beim Eintragen

/// Teil der Zeile, in dem gerade getippt wird.
public enum LabPart: String, Sendable, Hashable, Codable { case value, low, high }

public enum LabIssue: Equatable, Sendable {
    case number(LabNumber.Problem), range(LabPart, LabNumber.Problem), rangeReversed, implausible, zero
    /// Vorschläge für die Einheit. `canKeep`: Der Wert lässt sich auch so sichern.
    case maybeUnit([String], canKeep: Bool)
    /// Diese drei sind Rückfragen und mit „Stimmt so“ zu bestätigen.
    case rangeSuspicious, maybeAbsolute, maybeFemtoliter

    public var canKeep: Bool {
        switch self {
        case .maybeUnit(_, let canKeep): return canKeep
        case .rangeSuspicious, .maybeAbsolute, .maybeFemtoliter: return true
        default: return false
        }
    }
}

public struct LabDraft: Sendable, Hashable, Identifiable {
    public var marker: LabMarker
    public var unit: String { didSet { if unit != oldValue { keepsUnit = false } } }
    public var text = "" { didSet { if text != oldValue { keepsUnit = false } } }
    public var lowText = "" { didSet { if lowText != oldValue { keepsUnit = false } } }
    public var highText = "" { didSet { if highText != oldValue { keepsUnit = false } } }
    /// Nutzer hat „Stimmt so“ getippt. Jede spätere Änderung fragt neu.
    public var keepsUnit = false
    /// Bereich, wie er auf Wunsch von einem früheren Befund kam, und dessen Tag.
    private var carried: [String]?
    public private(set) var carriedDay: DayKey?
    public var id: String { marker.id }

    /// Die Einheit vom letzten Eintrag, sonst die erste. Ein Bereich kommt nie von selbst.
    public init(marker: LabMarker, last: LabResult? = nil) {
        self.marker = marker
        unit = last.flatMap { marker.unit($0.unit) }?.name ?? marker.units.first?.name ?? ""
    }

    /// Zum Bearbeiten.
    public init(_ result: LabResult, marker: LabMarker) {
        self.marker = marker
        unit = result.unit
        text = result.bound.sign + LabText.input(result.value, digits: result.digits)
        lowText = Self.rangeInput(result.rangeLow); highText = Self.rangeInput(result.rangeHigh)
    }

    private static func rangeInput(_ value: Double?) -> String { value.map { LabText.input($0, digits: LabText.shortDigits($0)) } ?? "" }

    /// Wertfeld leer; ein Bereich allein zählt nicht.
    public var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }
    public var hasRangeText: Bool { !(lowText + highText).allSatisfy(\.isWhitespace) }
    public var rangeIsCarried: Bool { carried == [lowText, highText] }

    /// Übernimmt den Bereich eines früheren Befunds, umgerechnet in die gewählte Einheit. Getipptes bleibt.
    public mutating func adopt(_ earlier: LabResult) {
        guard !hasRangeText, earlier.hasRange, marker.unit(earlier.unit) != nil else { return }
        func text(_ value: Double?) -> String {
            guard let value, let converted = marker.convert(value, from: earlier.unit, to: unit) else { return "" }
            return converted == value ? Self.rangeInput(value) : LabText.input(converted, digits: LabText.convertedDigits(converted))
        }
        lowText = text(earlier.rangeLow); highText = text(earlier.rangeHigh)
        carried = [lowText, highText]; carriedDay = earlier.day
    }

    /// Wechsel durch den Nutzer: Die Ziffern bleiben, ein übernommener Bereich wird mit umgerechnet, ein getippter nicht.
    public mutating func changeUnit(to name: String) {
        guard name != unit, marker.unit(name) != nil else { return }
        if rangeIsCarried {
            lowText = converted(lowText, to: name); highText = converted(highText, to: name)
            carried = [lowText, highText]
        }
        unit = name
    }

    private func converted(_ field: String, to name: String) -> String {
        guard case .success(let number) = LabNumber.parse(field), let value = marker.convert(number.value, from: unit, to: name) else { return field }
        if value == number.value { return field }
        return LabText.input(value, digits: LabText.convertedDigits(value))
    }

    /// Reihenfolge beim Eintragen: Wert, „von“, „bis“. Ein schon gefüllter Bereich wird übersprungen. `nil`: nächster Wert.
    public func part(after part: LabPart) -> LabPart? {
        switch part {
        case .value: return isEmpty || hasRangeText ? nil : .low
        case .low: return .high
        case .high: return nil
        }
    }

    /// Bereichsfeld: leer ist erlaubt. „bis“ darf mit „<“ abgeschrieben sein, „von“ mit „>“.
    private func limit(_ part: LabPart) -> Result<Double?, LabNumber.Problem> {
        let field = part == .low ? lowText : highText
        if field.allSatisfy(\.isWhitespace) { return .success(nil) }
        switch LabNumber.parse(field) {
        case .failure(let problem): return .failure(problem)
        case .success(let number):
            let fits: [LabBound] = part == .low ? [.exact, .above, .atLeast] : [.exact, .below, .atMost]
            return fits.contains(number.bound) ? .success(number.value) : .failure(.notANumber)
        }
    }

    /// Erstes Problem der Zeile. `last`: letzter eigener Eintrag mit genauer Zahl.
    public func issue(last: LabResult?) -> LabIssue? {
        if isEmpty { return nil }
        let number: LabNumber
        switch LabNumber.parse(text) {
        case .failure(let problem): return .number(problem)
        case .success(let value): number = value
        }
        var bounds: [Double?] = []
        for part in [LabPart.low, .high] {
            switch limit(part) {
            case .failure(let problem): return .range(part, problem)
            case .success(let value): bounds.append(value)
            }
        }
        let low = bounds[0], high = bounds[1]
        if let low, let high, low >= high { return .rangeReversed }
        guard let chosen = marker.unit(unit) else { return nil }
        let others = marker.units.filter { !$0.computesLike(chosen) }
        let limits = marker.low...marker.high
        if !limits.contains(chosen.toBase(number.value)) {
            let fitting = Self.distinct(others.filter { limits.contains($0.toBase(number.value)) })
            if !fitting.isEmpty { return .maybeUnit(fitting, canKeep: false) }
            return number.value == 0 ? .zero : .implausible
        }
        if keepsUnit { return nil }
        // RDW gibt es auch in fl (RDW-SD), Lymphozyten auch als absolute Zahl. Beides ist hier nicht gemeint.
        if marker.id == "rdw", max(number.value, high ?? 0) > 25 { return .maybeFemtoliter }
        if marker.id == "lymphocytes", high.map({ $0 <= 10 }) ?? (number.value < 5) { return .maybeAbsolute }
        if number.bound == .exact, let units = swapped(number.value, last: last, chosen: chosen, others: others) { return .maybeUnit(units, canKeep: true) }
        guard let anchor = marker.anchor, low != nil || high != nil else { return nil }
        if let units = swapped(low, high, anchor: anchor, chosen: chosen, others: others) { return .maybeUnit(units, canKeep: true) }
        if let top = [low, high].compactMap({ $0 }).max(), chosen.toBase(top) > anchor * 6 || chosen.toBase(top) < anchor / 6 { return .rangeSuspicious }
        return nil
    }

    private static func distinct(_ units: [LabUnit]) -> [String] {
        var seen: [LabUnit] = []
        for unit in units where !seen.contains(where: { $0.computesLike(unit) }) { seen.append(unit) }
        return seen.map(\.name)
    }

    /// Passt der eingetragene Bereich zu einer anderen Einheit viel besser zur üblichen Größenordnung?
    private func swapped(_ low: Double?, _ high: Double?, anchor: Double, chosen: LabUnit, others: [LabUnit]) -> [String]? {
        let middle: Double
        if let low, let high, low != 0 { middle = (low + high) / 2 } else { middle = high ?? low ?? 0 }
        guard middle > 0 else { return nil }
        func distance(_ u: LabUnit) -> Double { let base = u.toBase(middle); return base > 0 ? abs(log(base / anchor)) : .infinity }
        let current = distance(chosen)
        guard current > log(1.4), let best = others.min(by: { distance($0) < distance($1) }), distance(best) < current / 2 else { return nil }
        return [best.name]
    }

    /// Passt der Wert selbst in einer anderen Einheit viel besser? Verglichen wird mit dem letzten eigenen Wert,
    /// sonst, mit weiter Schwelle, mit der üblichen Größenordnung. Nur eine Rückfrage, krankhafte Werte sind echt.
    private func swapped(_ value: Double, last: LabResult?, chosen: LabUnit, others: [LabUnit]) -> [String]? {
        guard value > 0 else { return nil }
        var reference = marker.anchor, far = log(8.0), near = log(3.0)
        if let last, last.bound == .exact, last.value > 0, let lastUnit = marker.unit(last.unit), lastUnit.toBase(last.value) > 0 {
            reference = lastUnit.toBase(last.value); far = log(1.4); near = log(1.3)
        }
        guard let reference else { return nil }
        func distance(_ u: LabUnit) -> Double { let base = u.toBase(value); return base > 0 ? abs(log(base / reference)) : .infinity }
        let current = distance(chosen)
        guard current > far, let best = others.min(by: { distance($0) < distance($1) }), distance(best) < min(near, current / 3) else { return nil }
        return [best.name]
    }

    /// `nil` bei leerer Zeile oder Problem.
    public func result(on day: DayKey, id: UUID = UUID(), last: LabResult?) -> LabResult? {
        guard !isEmpty, issue(last: last) == nil, case .success(let number) = LabNumber.parse(text),
              case .success(let low) = limit(.low), case .success(let high) = limit(.high) else { return nil }
        return LabResult(id: id, markerID: marker.id, day: day, value: number.value, digits: number.digits, bound: number.bound, unit: unit,
                         rangeLow: low, rangeHigh: high)
    }
}
