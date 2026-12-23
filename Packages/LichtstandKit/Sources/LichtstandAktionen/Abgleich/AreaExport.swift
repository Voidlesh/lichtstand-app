import Foundation
import LichtstandKit

/// Inhalt eines freigegebenen Bereichs für die eigene KI. Benutzt dieselben lesenden Aktionen, es gibt keinen zweiten Weg zu den Werten.
public enum AreaExport {
    public static let schema = 1, days = 90, maximumBytes = 256 * 1024

    public static func data(_ area: ShareArea, in context: ReadContext) -> JSONValue {
        let today = context.today
        let period: JSONValue = ["from": .string(today.adding(1 - days, calendar: context.calendar).description), "to": .string(today.description)]
        func read(_ id: String, _ arguments: JSONValue = [:]) -> [String: JSONValue] {
            var all = context
            all.shared = [area]
            guard case .success(let value) = ActionReader.run(id, arguments, channel: .mcp, in: all) else { return [:] }
            return (value.fields ?? [:]).filter { !["from", "to", "today"].contains($0.key) }
        }
        var fields: [String: JSONValue]
        switch area {
        case .sleep: fields = read("get_sleep", period)
        case .recovery: fields = read("get_recovery", period)
        case .load: fields = read("get_load", period)
        case .stress: fields = read("get_stress", period)
        case .vitals: fields = read("get_vitals", period)
        case .nutrition: fields = read("get_nutrition", period)
        case .journal: fields = read("get_journal", period)
        case .body: fields = read("get_body_age")
        case .training:
            fields = read("get_workouts", period).merging(read("get_plans")) { first, _ in first }
            fields["strength"] = .object(read("get_strength"))
        }
        fields["schema"] = .number(Double(schema)); fields["as_of"] = .string(context.now.stamp(context.calendar)); fields["is_demo"] = .bool(context.isDemo)
        fields["guide"] = .string(guide(area)); fields["today"] = .string(today.description)
        fields["overview"] = ActionReader.overview(area, .mcp, context)
        return fitted(fields, today: today)
    }

    /// Zu groß: zuerst fallen Mahlzeiten weg, die älter als 30 Tage sind, dann die Kraftwerte.
    static func fitted(_ fields: [String: JSONValue], today: DayKey, limit: Int = maximumBytes) -> JSONValue {
        var fields = fields
        func isTooBig() -> Bool { JSONValue.object(fields).encoded().count > limit }
        if isTooBig(), let days = fields["days"]?.items {
            let oldest = DayKey(number: today.number - 30).description
            fields["days"] = .array(days.map { day in
                guard var values = day.fields, (values["date"]?.text ?? "") < oldest else { return day }
                values["meals"] = nil
                return .object(values)
            })
        }
        if isTooBig() { fields["strength"] = nil }
        return .object(fields)
    }

    static func guide(_ area: ShareArea) -> String {
        let common = "Fehlende Werte wurden nicht gemessen, sie sind nicht 0. Einheiten stehen im Feldnamen. Heute ist noch nicht vollständig. "
        switch area {
        case .sleep: return common + "Eine Nacht zählt zu dem Tag, an dem man aufwacht. score 0 bis 100, höher ist besser. need_min ist der persönliche Bedarf, debt_min das gewichtete Defizit der letzten 14 Nächte."
        case .recovery: return common + "score 0 bis 100, höher ist besser. parts sind die Bestandteile mit ihren Punkten."
        case .load: return common + "score 0 bis 100 wächst über den Tag, target_low bis target_high ist das Tagesziel. form ist fitness minus fatigue."
        case .stress: return common + "stress 0 bis 100, niedriger ist ruhiger. energy 0 bis 100, höher ist besser."
        case .vitals: return common + "usual ist der persönliche übliche Bereich. Keine Diagnose daraus ableiten."
        case .training: return common + "Einheiten ändern nur mit id und revision. weekday 1 ist Montag. done heißt erledigt."
        case .nutrition: return common + "Ein Tag ohne kcal wurde nicht eingetragen, er heißt nicht gefastet. goals sind die Tagesziele."
        case .journal: return common + "value: yes_no 1 oder 0, scale 1 bis 5, amount Menge. insights zeigen Unterschiede, keine Ursachen. not_shared zählt eigene, nicht freigegebene Einträge."
        case .body: return common + "Eine Schätzung aus Alltag, Schlaf und Fitness, keine Untersuchung. years negativ macht jünger."
        }
    }

    /// Form eines Bereichs, aus denselben Spalten wie der Inhalt. Unbekannte Felder sind nicht erlaubt.
    static func form(_ area: ShareArea) -> ActionSchema {
        typealias Field = ActionSchema.Field
        func list<Row>(_ name: String, _ table: Table<Row>, isRequired: Bool = true) -> Field { Field(name, .list(table.schema, min: 0, max: nil), isRequired: isRequired) }
        let overview: ActionSchema, content: [Field]
        switch area {
        case .sleep: overview = Tables.sleep.schema; content = [list("days", Tables.sleep)]
        case .recovery: overview = Tables.recovery.schema; content = [list("days", Tables.recovery)]
        case .load: overview = Tables.load.schema; content = [list("days", Tables.load)]
        case .stress: overview = Tables.stress.schema; content = [list("days", Tables.stress)]
        case .vitals: overview = Tables.vitals.schema; content = [list("days", Tables.vitals)]
        case .nutrition: overview = Tables.nutritionToday.schema; content = [list("days", Tables.nutrition)]
        case .journal:
            overview = Tables.journalToday.schema
            content = [list("tags", Tables.tag), list("entries", Tables.entry), list("insights", Tables.insight), Field("not_shared", .integer(min: 0, max: nil))]
        case .body:
            // Ohne genug Daten gibt es noch kein biologisches Alter, dann fehlt alles.
            overview = Self.optional(Tables.bodyShort.schema); content = Self.optional(Tables.body.schema).fields
        case .training:
            overview = Tables.trainingToday.schema
            content = [list("workouts", Tables.workout), list("plans", Tables.plan), list("routines", Tables.routine),
                       Field("strength", .object([list("exercises", Tables.lift), list("muscles", Tables.muscle)]), isRequired: false)]
        }
        return .object([
            Field("schema", .integer(min: schema, max: schema)), Field("as_of", .text(max: 40)), Field("is_demo", .boolean), Field("guide", .text(max: 600)),
            Field("today", .date), Field("overview", overview),
        ] + content)
    }

    private static func optional(_ schema: ActionSchema) -> ActionSchema { .object(schema.fields.map { .init($0.name, $0.schema, isRequired: false, note: $0.note) }) }
}

extension ActionSchema {
    var fields: [Field] { if case .object(let fields) = self { return fields } else { return [] } }
}
