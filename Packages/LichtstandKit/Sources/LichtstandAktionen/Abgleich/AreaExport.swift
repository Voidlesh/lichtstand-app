import Foundation
import LichtstandKit

/// Inhalt eines freigegebenen Bereichs für die eigene KI. Benutzt dieselben lesenden Aktionen, es gibt keinen zweiten Weg zu den Werten.
public enum AreaExport {
    public static let schema = 1, days = 90, maximumBytes = 256 * 1024

    /// `context.shared`: alle freigegebenen Bereiche. Einflüsse aus dem Journal stehen in `body` nur, wenn auch das Journal dabei ist.
    public static func data(_ area: ShareArea, in context: ReadContext) -> JSONValue {
        let today = context.today
        let period: JSONValue = ["from": .string(today.adding(1 - days, calendar: context.calendar).description), "to": .string(today.description)]
        func read(_ id: String, _ arguments: JSONValue = [:]) -> [String: JSONValue] {
            var all = context
            all.shared.insert(area)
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

    /// Kürzt, was über `limit` liegt, das Älteste zuerst. Der laufende Plan bleibt immer ganz.
    static func fitted(_ fields: [String: JSONValue], today: DayKey, limit: Int = maximumBytes) -> JSONValue {
        guard JSONValue.object(fields).encoded().count > limit else { return .object(fields) }
        var fields = fields
        // Ohne den Hinweis hieße eine Lücke „nicht gemessen“.
        if let guide = fields["guide"]?.text { fields["guide"] = .string(guide + " Ältere Einträge fehlen, weil es sonst zu viel wäre.") }
        func isTooBig() -> Bool { JSONValue.object(fields).encoded().count > limit }
        func drop(_ key: String, oldestBy date: String = "date", where mayGo: (JSONValue) -> Bool = { _ in true }) {
            guard let items = fields[key]?.items else { return }
            var excess = JSONValue.object(fields).encoded().count - limit, gone: Set<Int> = []
            let oldest = items.indices.filter { mayGo(items[$0]) }.sorted { (items[$0][date]?.text ?? "", $0) < (items[$1][date]?.text ?? "", $1) }
            for index in oldest where excess > 0 { excess -= items[index].encoded().count; gone.insert(index) }
            if !gone.isEmpty { fields[key] = .array(items.enumerated().filter { !gone.contains($0.offset) }.map(\.element)) }
        }
        let month = DayKey(number: today.number - 30).description
        if let days = fields["days"]?.items {
            fields["days"] = .array(days.map { day in (day["date"]?.text ?? "") < month ? day.without("meals") : day })
        }
        drop("plans", oldestBy: "start") { $0["status"]?.text != TrainingPlan.Status.active.rawValue }
        drop("workouts") { ($0["date"]?.text ?? "") < month }
        if isTooBig() { fields["strength"] = nil }
        for key in ["workouts", "entries", "days"] { drop(key) }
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
        case .journal: return common + "value: yes_no 1 oder 0, scale \(Format.range(ActionLimits.scale)), amount Menge. insights zeigen Unterschiede, keine Ursachen. not_shared zählt eigene, nicht freigegebene Einträge."
        case .body: return common + "Eine Schätzung aus Alltag, Schlaf und Fitness, keine Untersuchung. years negativ macht jünger."
        }
    }

    /// Form eines Bereichs, aus denselben Formen wie die Antworten. Unbekannte Felder sind nicht erlaubt.
    static func form(_ area: ShareArea) -> ActionSchema {
        typealias Field = ActionSchema.Field
        func fields(_ action: String) -> [Field] {
            // Der Export kennt keine Wochenmittel, dafür stehen die einzelnen Einträge immer da.
            (ActionResults.form(action)?.fields ?? []).filter { !["from", "to", "today", "weeks"].contains($0.name) }
                .map { Field($0.name, $0.schema, isRequired: area != .body, note: $0.note) }
        }
        let content: [Field]
        switch area {
        case .sleep: content = fields("get_sleep")
        case .recovery: content = fields("get_recovery")
        case .load: content = fields("get_load")
        case .stress: content = fields("get_stress")
        case .vitals: content = fields("get_vitals")
        case .nutrition: content = fields("get_nutrition")
        case .journal: content = fields("get_journal")
        case .body: content = fields("get_body_age")
        case .training: content = fields("get_workouts") + fields("get_plans") + [Field("strength", ActionResults.strength, isRequired: false)]
        }
        return .object([
            Field("schema", .integer(min: schema, max: schema)), Field("as_of", .text(max: 40)), Field("is_demo", .boolean), Field("guide", .text(max: 600)),
            Field("today", .date), Field("overview", ActionResults.overview(area)),
        ] + content)
    }
}

private extension JSONValue {
    func without(_ key: String) -> JSONValue {
        guard var fields else { return self }
        fields[key] = nil
        return .object(fields)
    }
}

extension ActionSchema {
    var fields: [Field] { if case .object(let fields) = self { return fields } else { return [] } }
}
