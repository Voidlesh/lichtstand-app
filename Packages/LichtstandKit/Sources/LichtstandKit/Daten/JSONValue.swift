import Foundation

/// Beliebiges JSON. Argumente und Antworten der Aktionen, damit App, Server und Tests dieselbe Form lesen.
public enum JSONValue: Sendable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public subscript(key: String) -> JSONValue? { if case .object(let fields) = self { return fields[key] } else { return nil } }
    public var text: String? { if case .string(let text) = self { return text } else { return nil } }
    public var double: Double? { if case .number(let number) = self { return number } else { return nil } }
    public var int: Int? { double.flatMap { Int(exactly: $0) } }
    public var flag: Bool? { if case .bool(let flag) = self { return flag } else { return nil } }
    public var items: [JSONValue]? { if case .array(let items) = self { return items } else { return nil } }
    public var fields: [String: JSONValue]? { if case .object(let fields) = self { return fields } else { return nil } }

    /// Immer dieselbe Schreibweise für denselben Inhalt.
    public func encoded(pretty: Bool = false) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted] : [.sortedKeys, .withoutEscapingSlashes]
        // Unendlich und NaN gibt es in JSON nicht, sie werden beim Schreiben zu `null`.
        return (try? encoder.encode(self)) ?? Data("null".utf8)
    }
    public init(data: Data) throws { self = try JSONDecoder().decode(JSONValue.self, from: data) }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let flag = try? c.decode(Bool.self) { self = .bool(flag) }
        else if let number = try? c.decode(Double.self) { self = .number(number) }
        else if let text = try? c.decode(String.self) { self = .string(text) }
        else if let items = try? c.decode([JSONValue].self) { self = .array(items) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let flag): try c.encode(flag)
        case .number(let number):
            if let whole = Int(exactly: number) { try c.encode(whole) } else if number.isFinite { try c.encode(number) } else { try c.encodeNil() }
        case .string(let text): try c.encode(text)
        case .array(let items): try c.encode(items)
        case .object(let fields): try c.encode(fields)
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
                     ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last })) }
}
