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
    case exact, below, above
    public var sign: String { switch self { case .exact: return ""; case .below: return "<"; case .above: return ">" } }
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

    /// Lage zum Bereich aus dem Befund, Grenzen gehören dazu. `nil` ohne Bereich oder wenn „<“ und „>“ nichts Sicheres sagen.
    public var position: LabPosition? {
        guard hasRange else { return nil }
        switch bound {
        case .exact:
            if let low = rangeLow, value < low { return .below }
            if let high = rangeHigh, value > high { return .above }
            return .within
        case .below:
            if let low = rangeLow { return value <= low ? .below : nil }
            if let high = rangeHigh, value <= high { return .within }
            return nil
        case .above:
            if let high = rangeHigh { return value >= high ? .above : nil }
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

/// Eine Zahl, wie sie im Befund steht: deutsches Komma, Tausenderpunkt, „<“ und „>“.
public struct LabNumber: Sendable, Equatable {
    public var value: Double, digits: Int, bound: LabBound
    public enum Problem: Error, Equatable, Sendable { case notANumber, tooManyDigits, ambiguousDot }

    public static func parse(_ text: String) -> Result<LabNumber, Problem> {
        var rest = text.filter { !$0.isWhitespace }
        var bound = LabBound.exact
        if let first = rest.first, "<≤>≥".contains(first) {
            bound = "<≤".contains(first) ? .below : .above
            rest.removeFirst()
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
            if groups[1].count == 3, (1...3).contains(groups[0].count), groups[0] != "0" { return .failure(.ambiguousDot) }
            whole = groups[0]; fraction = groups[1]
        } else if groups.count > 2 {
            guard isGrouped(groups) else { return .failure(.notANumber) }
            whole = groups.joined()
        }
        guard fraction.count <= 4 else { return .failure(.tooManyDigits) }
        guard let value = Double((whole.isEmpty ? "0" : whole) + "." + (fraction.isEmpty ? "0" : fraction)) else { return .failure(.notANumber) }
        return .success(LabNumber(value: value, digits: fraction.count, bound: bound))
    }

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
        return size >= 100 ? 0 : size >= 10 ? 1 : size >= 1 ? 2 : 3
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

public enum LabIssue: Equatable, Sendable {
    case number(LabNumber.Problem), range, rangeReversed, implausible
    /// Vorschlag einer Einheit, als einziges bestätigbar.
    case maybeUnit(String)
}

public struct LabDraft: Sendable, Hashable, Identifiable {
    public var marker: LabMarker
    public var unit: String { didSet { if unit != oldValue { keepsUnit = false } } }
    public var text = "" { didSet { if text != oldValue { keepsUnit = false } } }
    public var lowText = "" { didSet { if lowText != oldValue { keepsUnit = false } } }
    public var highText = "" { didSet { if highText != oldValue { keepsUnit = false } } }
    /// Nutzer hat „Stimmt so“ getippt. Jede spätere Änderung fragt neu.
    public var keepsUnit = false
    /// Bereich, wie er vom letzten Eintrag kam.
    private var carried: [String]?
    public var id: String { marker.id }

    /// Einheit und Bereich vom letzten Eintrag, sonst die erste Einheit.
    public init(marker: LabMarker, last: LabResult? = nil) {
        self.marker = marker
        let known = last.flatMap { marker.unit($0.unit) }
        unit = known?.name ?? marker.units.first?.name ?? ""
        guard let last, known != nil, last.hasRange else { return }
        lowText = Self.rangeInput(last.rangeLow); highText = Self.rangeInput(last.rangeHigh)
        carried = [lowText, highText]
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
    public var rangeIsCarried: Bool { carried == [lowText, highText] }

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

    /// Bereichsfeld: leer ist erlaubt, „<“ und „>“ nicht.
    private static func limit(_ field: String) -> (value: Double?, isValid: Bool) {
        if field.allSatisfy(\.isWhitespace) { return (nil, true) }
        guard case .success(let number) = LabNumber.parse(field), number.bound == .exact else { return (nil, false) }
        return (number.value, true)
    }

    /// Erstes Problem der Zeile.
    public func issue(last: LabResult?) -> LabIssue? {
        if isEmpty { return nil }
        let number: LabNumber
        switch LabNumber.parse(text) {
        case .failure(let problem): return .number(problem)
        case .success(let value): number = value
        }
        let low = Self.limit(lowText), high = Self.limit(highText)
        if !low.isValid || !high.isValid { return .range }
        if let a = low.value, let b = high.value, a >= b { return .rangeReversed }
        guard let chosen = marker.unit(unit) else { return nil }
        let others = marker.units.filter { !$0.computesLike(chosen) }
        let limits = marker.low...marker.high
        if !limits.contains(chosen.toBase(number.value)) {
            let fitting = others.filter { limits.contains($0.toBase(number.value)) }
            // Nur ein Vorschlag, wenn genau eine Umrechnung passt, und „Stimmt so“ hilft hier nicht.
            if !keepsUnit, let first = fitting.first, fitting.allSatisfy({ $0.computesLike(first) }) { return .maybeUnit(first.name) }
            return .implausible
        }
        if keepsUnit { return nil }
        if low.value != nil || high.value != nil {
            guard let anchor = marker.anchor else { return nil }
            return swapped(low.value, high.value, anchor: anchor, chosen: chosen, others: others)
        }
        return swapped(number.value, comparedTo: last, chosen: chosen, others: others)
    }

    /// Passt der eingetragene Bereich zu einer anderen Einheit viel besser zur üblichen Größenordnung?
    private func swapped(_ low: Double?, _ high: Double?, anchor: Double, chosen: LabUnit, others: [LabUnit]) -> LabIssue? {
        let middle: Double
        if let low, let high, low != 0 { middle = (low + high) / 2 } else { middle = high ?? low ?? 0 }
        guard middle > 0 else { return nil }
        func distance(_ u: LabUnit) -> Double { let base = u.toBase(middle); return base > 0 ? abs(log(base / anchor)) : .infinity }
        let current = distance(chosen)
        guard current > log(1.4), let best = others.min(by: { distance($0) < distance($1) }), distance(best) < current / 2 else { return nil }
        return .maybeUnit(best.name)
    }

    /// Passt der Wert in einer anderen Einheit viel besser zum letzten genauen Eintrag?
    private func swapped(_ value: Double, comparedTo last: LabResult?, chosen: LabUnit, others: [LabUnit]) -> LabIssue? {
        guard let last, last.bound == .exact, last.value > 0, value > 0, let lastUnit = marker.unit(last.unit) else { return nil }
        let before = lastUnit.toBase(last.value)
        guard before > 0 else { return nil }
        func distance(_ u: LabUnit) -> Double { let base = u.toBase(value); return base > 0 ? abs(log(base / before)) : .infinity }
        guard distance(chosen) > log(2), let best = others.min(by: { distance($0) < distance($1) }), distance(best) < log(1.3) else { return nil }
        return .maybeUnit(best.name)
    }

    /// `nil` bei leerer Zeile oder Problem.
    public func result(on day: DayKey, id: UUID = UUID(), last: LabResult?) -> LabResult? {
        guard !isEmpty, issue(last: last) == nil, case .success(let number) = LabNumber.parse(text) else { return nil }
        return LabResult(id: id, markerID: marker.id, day: day, value: number.value, digits: number.digits, bound: number.bound, unit: unit,
                         rangeLow: Self.limit(lowText).value, rangeHigh: Self.limit(highText).value)
    }
}
