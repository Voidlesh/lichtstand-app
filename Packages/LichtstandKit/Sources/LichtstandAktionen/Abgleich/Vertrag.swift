import Foundation
import LichtstandKit

/// Die Dateien in `Vertrag/`: was App und Server voneinander wissen. `Scripts/vertrag.sh` schreibt sie, ein Test vergleicht sie mit dem Code.
enum Contract {
    static var files: [String: JSONValue] {
        ["aktionen.json": actions, "bereiche.json": areas, "mahlzeit.json": meal, "uebungen.json": exercises, "karten.json": CardContract.json]
    }

    static var actions: JSONValue {
        ["contract": .number(Double(ActionCatalog.contract)), "failure": ActionFailure.form.json, "journal_tags": journalTags, "limits": limits, "research": ResearchForm.json, "actions": .array(ActionCatalog.all.map { spec in
            var fields: [String: JSONValue] = [
                "id": .string(spec.id), "title": .string(spec.title), "summary": .string(spec.summary), "kind": .string(spec.kind.rawValue),
                "channels": .array(ActionSpec.Channel.allCases.filter(spec.channels.contains).map { .string($0.rawValue) }),
                "confirmation": .string(spec.confirmation.rawValue), "schema": spec.schema.json,
            ]
            if let note = spec.assistantNote { fields["assistant_note"] = .string(note) }
            if let result = spec.result { fields["result"] = result.json }
            let variants = ActionLimits.variants(spec)
            if !variants.isEmpty { fields["variants"] = .array(variants.map(\.json)) }
            switch spec.access {
            case .area(let area): fields["access"] = "area"; fields["area"] = .string(area.rawValue)
            case .anyShared: fields["access"] = "any_shared"
            case .originalChange: fields["access"] = "original_change"
            case .ownChanges: fields["access"] = "own_changes"
            case .phoneOnly: fields["access"] = "phone_only"
            }
            return .object(fields)
        })]
    }

    /// Grenzen, die ein Schema nicht ausdrücken kann, weil sie vom heutigen Tag oder vom ganzen Aufruf abhängen.
    private static var limits: JSONValue {
        ["oldest_days": .number(Double(ActionLimits.oldestDays)), "longest_period_days": .number(Double(ActionLimits.longestPeriod)), "undo_days": .number(Double(ChangeRecord.undoDays)),
         "plan_start_days_ahead": .number(Double(PlanLimits.daysAhead)), "plan_units_per_call": .number(Double(PlanLimits.unitsPerCall)), "plan_characters": .number(Double(PlanLimits.characters)),
         "calendar_period_days": .number(Double(CalendarLimits.days)), "calendar_days_back": .number(Double(CalendarLimits.daysBack)), "calendar_days_ahead": .number(Double(CalendarLimits.daysAhead))]
    }

    /// Mitgelieferte Journal-Einträge. `readable_by` nennt die Kanäle, in deren Antworten die Kennung stehen darf, `value` die Form ihres Werts.
    private static var journalTags: JSONValue {
        .array(DefaultTags.all.map { tag in
            let channels = ActionSpec.Channel.allCases.filter { $0 == .mcp || !ShareableJournal.symptoms.contains(tag.id) }
            return ["id": .string(tag.id), "readable_by": .array(channels.map { .string($0.rawValue) }), "value": ActionLimits.value(tag.input).json]
        })
    }

    static var areas: JSONValue {
        ["schema": .number(Double(AreaExport.schema)), "maximum_bytes": .number(Double(AreaExport.maximumBytes)),
         "areas": .object(Dictionary(uniqueKeysWithValues: ShareArea.allCases.map { ($0.rawValue, AreaExport.form($0).json) }))]
    }

    /// Antwort des Modells auf ein Foto oder eine Beschreibung. Die Schnittstelle kennt keine Zahlengrenzen, die prüft `EstimateCheck`.
    static var meal: JSONValue {
        let number: JSONValue = ["type": "number"], optional: JSONValue = ["type": ["number", "null"]]
        let names = ["name", "grams", "kcal", "protein", "carbs", "fat", "fiber", "sugar", "saturatedFat", "salt"]
        var values: [String: JSONValue] = [:]
        for (index, name) in names.enumerated() { values[name] = index == 0 ? ["type": "string"] : index < 6 ? number : optional }
        let item: JSONValue = ["type": "object", "properties": .object(values), "required": .array(names.map(JSONValue.string)), "additionalProperties": false]
        let properties: JSONValue = ["isFood": ["type": "boolean"], "items": ["type": "array", "items": item]]
        return ["type": "object", "properties": properties, "required": ["isFood", "items"], "additionalProperties": false]
    }

    static var exercises: JSONValue {
        .array(ExerciseLibrary.all.map { exercise in
            ["id": .string(exercise.id), "name": .string(exercise.name), "muscles": .array(exercise.primary.map { .string($0.rawValue) }),
             "secondary_muscles": .array(exercise.secondary.map { .string($0.rawValue) }), "equipment": .string(exercise.equipment.rawValue), "is_timed": .bool(exercise.isTimed)]
        })
    }
}
