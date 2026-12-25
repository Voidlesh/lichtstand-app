import Foundation
import LichtstandKit

/// Grund einer Ablehnung in zwei Fassungen. Die für die KI nennt Felder und Kennungen, die App bekommt nur die für Menschen zu sehen.
public struct Reason: Equatable, Sendable {
    let model: String
    public let user: String
    init(_ model: String, user: String) { self.model = model; self.user = user }
    /// Ein Satz ohne Feldnamen und Kennungen, der für beide passt.
    static func both(_ text: String) -> Reason { Reason(text, user: text) }
}

public enum ActionFailure: Error, Equatable, Sendable {
    case unknown, invalid(Reason), notShared, notFound(Reason), conflict(Reason), tooOld
    /// Der Kalender ist für den Assistenten zu. Anders als `notShared` nennt der Satz, woran es liegt.
    case closed(Reason)
    /// Die eigene Antwort passt nicht zu ihrer Form. Der Server ließe sie nicht durch, und das Gespräch hinge fest.
    case broken
    /// Kein Eintrag ging. `reply` hat die Form einer gewöhnlichen Antwort und nennt den Grund je Eintrag.
    case refused(JSONValue, user: String)
    /// Es ließ sich nicht sichern, es ist nichts geschehen.
    case notSaved
    /// Apple Health lässt den Eintrag nicht löschen. Es ist nichts geschehen.
    case notDeleted
    /// Die verbundene KI ist getrennt, oder ihr fehlt inzwischen das Recht. Es ist nichts geschehen.
    case notAllowed

    private var reason: Reason {
        switch self {
        case .unknown: .both("Diese Aktion gibt es nicht.")
        case .invalid(let reason), .notFound(let reason), .conflict(let reason), .closed(let reason): reason
        case .notShared: .both("Dieser Bereich ist nicht freigegeben.")
        case .tooOld: .both("Das ist länger als \(ChangeRecord.undoDays) Tage her und lässt sich nicht mehr zurücknehmen.")
        case .broken: .both("Diese Werte lassen sich gerade nicht lesen.")
        case .refused(_, let user): .both(user)
        case .notSaved: .both("Das ließ sich gerade nicht sichern, es ist nichts geändert.")
        case .notDeleted: .both("Das ließ sich in Apple Health nicht löschen, es ist nichts geändert.")
        case .notAllowed: .both("Diese KI darf hier nichts mehr ändern. Es ist nichts geändert.")
        }
    }
    /// Ein Satz für Menschen. Die KI bekommt `reply`.
    public var userText: String { reason.user }
    /// Kurze Kennung für die Antwort an ein Modell.
    public var code: String {
        switch self {
        case .unknown: "unknown"
        case .invalid: "invalid"
        case .notShared, .closed: "not_shared"
        case .notFound: "not_found"
        case .conflict, .refused: "conflict"
        case .tooOld: "too_old"
        case .broken, .notSaved, .notDeleted: "internal"
        case .notAllowed: "not_allowed"
        }
    }
    /// Antwort an das Modell, wenn eine Aktion nicht ging.
    public var reply: JSONValue {
        if case .refused(let reply, _) = self { return reply }
        return ["error": .string(code), "message": .string(Format.outgoing(Format.withoutPrivateNames(reason.model), max: Self.longestText) ?? code)]
    }
    static let longestText = 600
    static let form: ActionSchema = {
        let all: [ActionFailure] = [.unknown, .invalid(.both("")), .notShared, .notFound(.both("")), .conflict(.both("")), .tooOld, .broken]
        return .object([.init("error", .choice(all.map(\.code))), .init("message", .text(max: longestText))])
    }()
}

/// Form von Argumenten und Antworten. Prüft Werte und schreibt sich selbst als JSON-Schema, beides aus derselben Angabe.
public indirect enum ActionSchema: Sendable, Equatable {
    /// `max` zählt Codepunkte wie JSON-Schema, nicht sichtbare Zeichen.
    case text(max: Int?), id(IDForm), choice([String]), date, time, boolean
    case number(min: Double?, max: Double?), integer(min: Int?, max: Int?)
    case list(ActionSchema, min: Int, max: Int?)
    case object([Field])
    /// Mehrere Formen, unterschieden durch den Text im Feld `key`.
    case oneOf(key: String, [Variant])
    case nullable(ActionSchema)

    public struct Field: Sendable, Equatable {
        public let name: String, schema: ActionSchema, isRequired: Bool, note: String?
        public init(_ name: String, _ schema: ActionSchema, isRequired: Bool = true, note: String? = nil) {
            self.name = name; self.schema = schema; self.isRequired = isRequired; self.note = note
        }
    }
    public struct Variant: Sendable, Equatable {
        public let name: String, fields: [Field]
        public init(_ name: String, _ fields: [Field]) { self.name = name; self.fields = fields }
    }

    // MARK: Prüfen

    /// Sagt genau, welches Feld falsch ist und was dort stehen darf.
    public func check(_ value: JSONValue, at path: String = "") throws {
        func fail(_ expected: String, _ user: String) -> ActionFailure {
            .invalid(.init("\(path.isEmpty ? "Die Argumente" : "Feld \(path)"): erwartet \(expected).", user: "\(FieldName.german(path)): \(user)."))
        }
        switch self {
        case .text(let limit):
            guard let text = value.text else { throw fail("Text", "Hier fehlt ein Text") }
            guard HiddenText.hasVisible(text) else { throw fail("Text mit mindestens einem sichtbaren Zeichen", "Hier fehlt ein Text") }
            guard limit.map({ text.unicodeScalars.count <= $0 }) ?? true else { throw fail("höchstens \(limit ?? 0) Zeichen, sind \(text.unicodeScalars.count)", "höchstens \(limit ?? 0) Zeichen") }
            guard !HiddenText.isIn(text) else { throw fail("Text ohne Zeilenumbrüche, Steuerzeichen und versteckte Zeichen", "Zeilenumbrüche und unsichtbare Zeichen gehen hier nicht") }
        case .id(let form): guard let text = value.text, form.fits(text) else { throw fail(form.expected, "nicht gefunden") }
        case .choice(let allowed):
            guard let text = value.text, allowed.contains(text) else { throw fail("eines von \(allowed.joined(separator: ", "))", "Diese Auswahl gibt es nicht") }
        case .date: guard value.text.flatMap(DayKey.init(isoText:)) != nil else { throw fail("ein Datum als JJJJ-MM-TT", "Das ist kein gültiger Tag") }
        case .time: guard value.text.flatMap(ClockTime.init) != nil else { throw fail("eine Uhrzeit als HH:MM", "Das ist keine gültige Uhrzeit") }
        case .boolean: guard value.flag != nil else { throw fail("true oder false", "Hier geht nur Ja oder Nein") }
        case .number(let low, let high):
            guard let number = value.double, number.isFinite else { throw fail("eine Zahl", "Hier fehlt eine Zahl") }
            guard number >= low ?? number, number <= high ?? number else { throw fail(Self.range(low, high) + ", ist \(Format.number(number))", Self.range(low, high)) }
        case .integer(let low, let high):
            guard let number = value.int else { throw fail("eine ganze Zahl", "Hier fehlt eine ganze Zahl") }
            let range = Self.range(low.map(Double.init), high.map(Double.init))
            guard number >= low ?? number, number <= high ?? number else { throw fail(range + ", ist \(number)", range) }
        case .list(let item, let low, let high):
            guard let items = value.items else { throw fail("eine Liste", "Hier fehlen Einträge") }
            guard items.count >= low else { let least = "mindestens \(low) \(low == 1 ? "Eintrag" : "Einträge")"; throw fail(least, least) }
            guard items.count <= high ?? items.count else { throw fail("höchstens \(high ?? 0) Einträge, sind \(items.count)", "höchstens \(high ?? 0) Einträge") }
            for (index, element) in items.enumerated() { try item.check(element, at: "\(path)[\(index)]") }
        case .object(let fields): try Self.check(value, fields: fields, at: path, fail: fail)
        case .oneOf(let key, let variants):
            guard let kind = value[key]?.text, let variant = variants.first(where: { $0.name == kind }) else {
                throw ActionFailure.invalid(.init("Feld \(Self.join(path, key)): erwartet eines von \(variants.map(\.name).joined(separator: ", ")).", user: "Diese Art der Änderung gibt es nicht."))
            }
            try Self.check(value, fields: [Field(key, .choice([kind]))] + variant.fields, at: path, fail: fail)
        case .nullable(let schema): if value != .null { try schema.check(value, at: path) }
        }
    }

    private static func check(_ value: JSONValue, fields: [Field], at path: String, fail: (String, String) -> ActionFailure) throws {
        guard let given = value.fields else { throw fail("ein Objekt", "Hier fehlen Angaben") }
        if let extra = given.keys.sorted().first(where: { name in !fields.contains { $0.name == name } }) {
            throw ActionFailure.invalid(.init("Feld \(join(path, extra)) gibt es nicht. Möglich: \(fields.map(\.name).joined(separator: ", ")).", user: "Eine der Angaben kennt Lichtstand nicht."))
        }
        for field in fields {
            guard let value = given[field.name] else {
                if field.isRequired { throw ActionFailure.invalid(.init("Feld \(join(path, field.name)) fehlt.", user: "\(FieldName.german(field.name)): Die Angabe fehlt.")) }
                continue
            }
            try field.schema.check(value, at: join(path, field.name))
        }
    }

    private static func join(_ path: String, _ name: String) -> String { path.isEmpty ? name : path + "." + name }
    private static func range(_ low: Double?, _ high: Double?) -> String {
        switch (low, high) {
        case (let low?, let high?): "\(Format.number(low)) bis \(Format.number(high))"
        case (let low?, nil): "mindestens \(Format.number(low))"
        case (nil, let high?): "höchstens \(Format.number(high))"
        default: "eine Zahl"
        }
    }

    // MARK: Als JSON-Schema

    public var json: JSONValue {
        switch self {
        case .text(let limit):
            var fields: [String: JSONValue] = ["type": "string", "minLength": 1]
            if let limit { fields["maxLength"] = .number(Double(limit)) }
            return .object(fields)
        case .id(let form): return ["type": "string", "pattern": .string(form.pattern)]
        case .choice(let allowed): return ["type": "string", "enum": .array(allowed.map(JSONValue.string))]
        case .date: return ["type": "string", "pattern": "^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$"]
        case .time: return ["type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"]
        case .boolean: return ["type": "boolean"]
        case .number(let low, let high): return Self.limits("number", low, high)
        case .integer(let low, let high): return Self.limits("integer", low.map(Double.init), high.map(Double.init))
        case .list(let item, let low, let high):
            var fields: [String: JSONValue] = ["type": "array", "items": item.json]
            if low > 0 { fields["minItems"] = .number(Double(low)) }
            if let high { fields["maxItems"] = .number(Double(high)) }
            return .object(fields)
        case .object(let fields): return Self.object(fields, constant: nil)
        case .oneOf(let key, let variants): return ["anyOf": .array(variants.map { Self.object($0.fields, constant: (key, $0.name)) })]
        case .nullable(let schema): return ["anyOf": [schema.json, ["type": "null"]]]
        }
    }

    private static func limits(_ type: String, _ low: Double?, _ high: Double?) -> JSONValue {
        var fields: [String: JSONValue] = ["type": .string(type)]
        if let low { fields["minimum"] = .number(low) }
        if let high { fields["maximum"] = .number(high) }
        return .object(fields)
    }

    private static func object(_ fields: [Field], constant: (key: String, value: String)?) -> JSONValue {
        var properties: [String: JSONValue] = [:]
        for field in fields {
            var schema = field.schema.json.fields ?? [:]
            if let note = field.note { schema["description"] = .string(note) }
            properties[field.name] = .object(schema)
        }
        if let constant { properties[constant.key] = ["type": "string", "enum": [.string(constant.value)]] }
        let required = (constant.map { [$0.key] } ?? []) + fields.filter(\.isRequired).map(\.name)
        return ["type": "object", "properties": .object(properties), "required": .array(required.map(JSONValue.string)), "additionalProperties": false]
    }
}
