import Foundation
import LichtstandKit

/// Eine Zeile der Vorschau einer Planänderung.
public struct PlanChange: Sendable, Identifiable, Equatable {
    /// Stelle in der Liste `edits`.
    public let id: Int
    public let text: String
    /// Dieselbe Zeile für die Karte, jede Woche mit dem Datum ihres Montags. `text` geht an das Modell.
    public let shown: String
    /// Eine Trainingseinheit, nicht Name oder Woche des Plans.
    public let isUnit: Bool
    /// Warum sie nicht geht. `conflict`: Der Nutzer hat die Einheit inzwischen selbst geändert.
    public let issue: ActionFailure?
}

public extension [PlanChange] {
    /// „3 Einheiten“, und „2 Änderungen“, sobald Name oder Woche dabei ist. Auf der Karte, am Knopf und im Verlauf dasselbe Wort.
    var counted: String {
        let isUnits = allSatisfy(\.isUnit)
        return "\(count) " + (count == 1 ? isUnits ? "Einheit" : "Änderung" : isUnits ? "Einheiten" : "Änderungen")
    }
}

public struct PlanReview: Sendable {
    public let before: TrainingPlan, after: TrainingPlan, changes: [PlanChange]
    public var issue: ActionFailure? { changes.lazy.compactMap(\.issue).first }
}

/// Wendet `edits` der Reihe nach auf einen Plan an.
enum PlanEditor {
    /// `skipping`: vom Nutzer abgewählte Zeilen. Sie bleiben in der Vorschau, wirken aber nicht.
    static func review(_ edits: [JSONValue], of plan: TrainingPlan, skipping: Set<Int> = [], in context: EditContext) -> PlanReview {
        var editor = Editor(original: plan, plan: plan, context: context), changes: [PlanChange] = []
        for (index, edit) in edits.enumerated() {
            let before = editor
            var attempt = editor
            var text = "", issue: ActionFailure?
            do { text = try attempt.apply(edit, index: index) }
            catch { text = editor.describe(edit); issue = error as? ActionFailure ?? .unknown }
            if issue == nil, !skipping.contains(index) { editor = attempt }
            var dated = before
            dated.showsDates = true
            let shown = (try? dated.apply(edit, index: index)) ?? before.describe(edit, dated: true)
            changes.append(PlanChange(id: index, text: text, shown: shown, isUnit: edit["type"]?.text.map { ["move", "update", "add", "remove"].contains($0) } ?? false, issue: skipping.contains(index) && issue?.isConflict != true ? nil : issue))
        }
        return PlanReview(before: plan, after: editor.plan, changes: changes)
    }

    private struct Editor {
        /// Stand vor dem Aufruf: Dagegen gelten `revision` und die Kennungen.
        let original: TrainingPlan
        var plan: TrainingPlan
        let context: EditContext
        var showsDates = false

        mutating func apply(_ edit: JSONValue, index: Int) throws -> String {
            let week = edit["week"]?.int ?? 0, weekday = edit["weekday"]?.int ?? 0
            switch edit["type"]?.text {
            case "move":
                let found = try unit(edit)
                try requireOpen(week)
                plan.weeks[found.week].remove(at: found.index)
                var moved = found.unit
                moved.weekday = weekday
                plan.weeks[week - 1].append(moved)
                try checkRoom(week)
                return "\(title(moved)), \(route(found.week + 1, found.unit.weekday, week, weekday))"
            case "update":
                let found = try unit(edit)
                var changed = found.unit, parts: [String] = []
                if let title = edit["title"]?.text { parts.append("Name → „\(title)“"); changed.title = title }
                if let minutes = edit["minutes"]?.int { parts.append("\(changed.targetMinutes) → \(minutes) Min."); changed.targetMinutes = minutes }
                if let kind = edit["kind"]?.text.flatMap(WorkoutKind.init) { parts.append("\(changed.kind.name) → \(kind.name)"); changed.kind = kind }
                if let routine = edit["routine_id"] {
                    let old = routineName(changed.routineID)
                    changed.routineID = try routine.text.map { try self.routine($0) }
                    parts.append("\(old) → \(routineName(changed.routineID))")
                }
                guard !parts.isEmpty else { throw ActionFailure.invalid(.init("update braucht title, minutes, kind oder routine_id.", user: "Es fehlt, was sich an der Einheit ändern soll.")) }
                plan.weeks[found.week][found.index] = changed
                return "\(title(found.unit)), \(place(found.week + 1, found.unit.weekday)): \(parts.joined(separator: ", "))"
            case "add":
                try requireOpen(week)
                let unit = try PlanBuilder.unit(edit, id: Stable.id(context.changeID, "unit-\(index)"), in: context)
                plan.weeks[week - 1].append(unit)
                try checkRoom(week)
                return "Neu: \(unit.title), \(unit.targetMinutes) Min., \(place(week, weekday))"
            case "remove":
                let found = try unit(edit)
                plan.weeks[found.week].remove(at: found.index)
                return "Entfällt: \(title(found.unit)), \(place(found.week + 1, found.unit.weekday))"
            case "rename":
                guard edit["name"] != nil || edit["goal"] != nil else { throw ActionFailure.invalid(.init("rename braucht name oder goal.", user: "Der neue Name fehlt.")) }
                var parts: [String] = []
                if let name = edit["name"]?.text { parts.append("Name: \(from(plan.name))„\(name)“"); plan.name = name }
                if let goal = edit["goal"]?.text { parts.append("Ziel: \(from(plan.goal))„\(goal)“"); plan.goal = goal }
                return parts.joined(separator: ", ")
            case "add_week":
                guard plan.weeks.count < PlanLimits.weeks else { throw ActionFailure.invalid(.both("Ein Plan hat höchstens \(PlanLimits.weeks) Wochen.")) }
                plan.weeks.append([])
                return "\(name(plan.weeks.count)) kommt dazu"
            case "remove_week":
                try requireOpen(week)
                guard plan.weeks.count > 1 else { throw ActionFailure.invalid(.both("Die letzte Woche eines Plans bleibt.")) }
                guard !plan.weeks[week - 1].contains(where: isDone) else { throw ActionFailure.invalid(.both("Woche \(week) enthält erledigte Einheiten und bleibt.")) }
                let count = plan.weeks.remove(at: week - 1).count
                return "\(name(week)) entfällt" + (count == 0 ? "" : count == 1 ? " mit 1 Einheit" : " mit \(count) Einheiten")
            default: throw ActionFailure.invalid(.both("Unbekannte Änderung."))
            }
        }

        /// „„alt“ → “ nur auf der Karte. Der alte Name kann etwas Geschütztes nennen, das Modell bekommt ihn hier nicht.
        private func from(_ old: String) -> String { showsDates && !old.isEmpty ? "„\(old)“ → " : "" }

        private func isDone(_ unit: PlannedWorkout) -> Bool { unit.isDone || context.completed.contains(unit.id) }

        private func unit(_ edit: JSONValue) throws -> (week: Int, index: Int, unit: PlannedWorkout) {
            let text = edit["unit_id"]?.text ?? ""
            let id = try ShortID.find(text, among: original.trainingUnits.map(\.id), what: .unit)
            guard let before = original.weeks.enumerated().lazy.compactMap({ week, units in units.first { $0.id == id }.map { (week, $0) } }).first,
                  let week = plan.weeks.firstIndex(where: { $0.contains { $0.id == id } }), let index = plan.weeks[week].firstIndex(where: { $0.id == id })
            else { throw ActionFailure.notFound(.init("Die Einheit \(text) ist in dieser Liste schon entfernt.", user: "Diese Einheit ist schon entfernt.")) }
            guard !isDone(before.1) else { throw ActionFailure.invalid(.both("„\(before.1.title)“ ist schon erledigt und bleibt, wie sie ist.")) }
            guard !isPast(before.0 + 1, in: original) else { throw ActionFailure.invalid(.both("Woche \(before.0 + 1) ist vorbei und bleibt, wie sie ist.")) }
            guard edit["revision"]?.text?.lowercased() == before.1.revision(week: before.0 + 1) else {
                throw ActionFailure.conflict(.init("„\(before.1.title)“ (\(text)) wurde inzwischen geändert. Lies den Plan neu.", user: "„\(before.1.title)“ wurde inzwischen geändert."))
            }
            return (week, index, plan.weeks[week][index])
        }

        private func routineName(_ id: UUID?) -> String { id.flatMap { id in context.data.routines.first { $0.id == id }?.name }.map { "Routine „\($0)“" } ?? "ohne Routine" }
        private func routine(_ text: String) throws -> UUID { try PlanBuilder.routine(text, in: context) }

        private func requireOpen(_ week: Int) throws {
            guard plan.weeks.indices.contains(week - 1) else { throw ActionFailure.invalid(.both("Woche \(week) gibt es nicht, der Plan hat \(plan.weeks.count).")) }
            guard !isPast(week, in: plan) else { throw ActionFailure.invalid(.both("Woche \(week) ist vorbei und bleibt, wie sie ist.")) }
        }
        private func checkRoom(_ week: Int) throws {
            guard plan.weeks[week - 1].count <= PlanLimits.unitsPerWeek else { throw ActionFailure.invalid(.both("Woche \(week) hätte mehr als \(PlanLimits.unitsPerWeek) Einheiten.")) }
        }

        /// Ein laufender Plan richtet sich nach dem Kalender, ein angehaltener danach, wo es weitergeht. Ein Entwurf hat noch keine Vergangenheit.
        private func isPast(_ week: Int, in plan: TrainingPlan) -> Bool {
            switch plan.status {
            case .active: plan.start.adding(week * 7 - 1) < context.today
            case .paused, .finished: week - 1 < plan.trainingResumeWeek
            case .draft: false
            }
        }

        /// „Woche 4: Montag → Sonntag“, bei anderer Woche steht sie auf beiden Seiten.
        private func route(_ oldWeek: Int, _ oldDay: Int, _ week: Int, _ weekday: Int) -> String {
            oldWeek == week ? "\(name(week)): \(Format.weekday(oldDay)) → \(Format.weekday(weekday))" : "\(place(oldWeek, oldDay)) → \(place(week, weekday))"
        }
        private func place(_ week: Int, _ weekday: Int) -> String { "\(name(week)), \(Format.weekday(weekday))" }

        /// Der Name steht hier ohne Anführungszeichen. Nennt er etwas Geschütztes, sieht ihn nur der Nutzer auf der Karte.
        private func title(_ unit: PlannedWorkout) -> String { showsDates || !unit.title.shareable.isEmpty ? unit.title : "Einheit" }

        /// „Woche 4“, auf der Karte „Woche 4 (ab 28.12.)“. Ein angehaltener oder beendeter Plan hat kein festes Datum.
        private func name(_ week: Int) -> String {
            guard showsDates, plan.status == .active || plan.status == .draft else { return "Woche \(week)" }
            let monday = plan.start.adding((week - 1) * 7)
            return "Woche \(week) (ab \(monday.day).\(monday.month).)"
        }

        /// Für die Karte: welche Einheit gemeint ist und was jetzt gilt. Einheiten mit gleichem Namen stehen in mehreren Wochen.
        /// `nil`: Es geht um keine vorhandene Einheit.
        private func compared(_ edit: JSONValue, id: String, target: String) -> String? {
            func isMeant(_ unit: PlannedWorkout) -> Bool { unit.id.uuidString.lowercased().hasPrefix(id) }
            guard !id.isEmpty, let week = plan.weeks.firstIndex(where: { $0.contains(where: isMeant) }), let unit = plan.weeks[week].first(where: isMeant) else { return nil }
            let now = place(week + 1, unit.weekday)
            switch edit["type"]?.text {
            case "move": return "\(unit.title): jetzt \(now), Vorschlag \(target)"
            case "remove": return "\(unit.title), \(now): Vorschlag entfernen"
            case "update":
                var old: [String] = [], new: [String] = []
                if let title = edit["title"]?.text { old.append("„\(unit.title)“"); new.append("„\(title)“") }
                if let minutes = edit["minutes"]?.int { old.append("\(unit.targetMinutes) Min."); new.append("\(minutes) Min.") }
                if let kind = edit["kind"]?.text.flatMap(WorkoutKind.init) { old.append(unit.kind.name); new.append(kind.name) }
                if let routine = edit["routine_id"] { old.append(routineName(unit.routineID)); new.append(routineName(routine.text.flatMap { try? self.routine($0) })) }
                return old.isEmpty ? nil : "\(unit.title), \(now): jetzt \(old.joined(separator: ", ")), Vorschlag \(new.joined(separator: ", "))"
            default: return nil
            }
        }

        /// Text einer Zeile, die sich nicht anwenden lässt.
        func describe(_ edit: JSONValue, dated: Bool = false) -> String {
            var editor = self
            editor.showsDates = dated
            let id = edit["unit_id"]?.text?.lowercased() ?? "?"
            let title = original.trainingUnits.first { $0.id.uuidString.lowercased().hasPrefix(id) }.map(editor.title) ?? edit["title"]?.text
            let week = edit["week"]?.int.map(editor.name), day = edit["weekday"]?.int.map(Format.weekday)
            let target = [week, day].compactMap { $0 }.joined(separator: ", ")
            if dated, let line = editor.compared(edit, id: id, target: target) { return line }
            switch edit["type"]?.text {
            case "move": return "\(title ?? "Einheit") verschieben auf \(target)"
            case "update":
                let parts = [edit["title"]?.text.map { "„\($0)“" }, edit["minutes"]?.int.map { "\($0) Min." }, edit["kind"]?.text.flatMap(WorkoutKind.init)?.name, edit["routine_id"] == nil ? nil : "andere Routine"]
                return "\(title ?? "Einheit"): \(parts.compactMap { $0 }.joined(separator: ", "))"
            case "add": return "\(title ?? "Einheit") ergänzen, \(target)"
            case "remove": return "\(title ?? "Einheit") entfernen"
            case "add_week": return "Eine Woche anhängen"
            case "remove_week": return "\(target) entfernen"
            default: return "Plan umbenennen"
            }
        }
    }
}

extension ActionFailure {
    public var isConflict: Bool { if case .conflict = self { return true } else { return false } }
}

/// Baut Pläne und Einheiten aus geprüften Argumenten.
enum PlanBuilder {
    static func unit(_ value: JSONValue, id: UUID, in context: EditContext) throws -> PlannedWorkout {
        guard let title = value["title"]?.text, let kind = value["kind"]?.text.flatMap(WorkoutKind.init), let minutes = value["minutes"]?.int,
              let weekday = value["weekday"]?.int else { throw ActionFailure.invalid(.both("Der Einheit fehlen Angaben.")) }
        return PlannedWorkout(id: id, weekday: weekday, title: title, kind: kind, routineID: try value["routine_id"]?.text.map { try routine($0, in: context) }, targetMinutes: minutes)
    }

    static func routine(_ text: String, in context: EditContext) throws -> UUID { try ShortID.find(text, among: context.data.routines.map(\.id), what: .routine) }

    static func plan(_ arguments: JSONValue, in context: EditContext) throws -> TrainingPlan {
        guard let start = arguments["start"]?.text.flatMap(DayKey.init(isoText:)), let name = arguments["name"]?.text else { throw ActionFailure.invalid(.init("name und start fehlen.", user: "Name oder Beginn fehlt.")) }
        guard start.weekday == 1 else { throw ActionFailure.invalid(.init("Feld start: \(start) ist kein Montag, der Montag davor ist \(start.monday).", user: "Ein Plan beginnt immer an einem Montag.")) }
        guard start >= context.today.monday else { throw ActionFailure.invalid(.init("Feld start liegt in einer vergangenen Woche. Frühestens \(context.today.monday).", user: "Der Plan würde in einer vergangenen Woche beginnen. Bitte lass dir einen neuen Vorschlag machen.")) }
        guard start.number - context.today.number <= PlanLimits.daysAhead else { throw ActionFailure.invalid(.init("Feld start liegt mehr als \(PlanLimits.daysAhead) Tage voraus.", user: "Der Plan würde erst in mehr als einem Jahr beginnen.")) }
        let size = arguments.encoded().count
        guard size <= PlanLimits.characters else { throw ActionFailure.invalid(.init("Der Plan ist zu lang (\(size) Zeichen, höchstens \(PlanLimits.characters)). Fasse gleiche Wochen mit repeat zusammen.", user: "Der Plan ist zu lang.")) }

        let entries = arguments["weeks"]?.items ?? []
        let distinct = entries.reduce(0) { $0 + ($1["units"]?.items?.count ?? 0) }
        guard distinct <= PlanLimits.unitsPerCall else {
            throw ActionFailure.invalid(.init("Höchstens \(PlanLimits.unitsPerCall) verschiedene Einheiten, sind \(distinct). Fasse gleiche Wochen mit repeat zusammen.", user: "Höchstens \(PlanLimits.unitsPerCall) verschiedene Einheiten gehen, hier sind es \(distinct)."))
        }
        var weeks: [Int: [JSONValue]] = [:]
        for entry in entries {
            // Jeder Eintrag belegt die nächste freie Woche und alle Wochen in `repeat`.
            var next = 1
            while weeks[next] != nil { next += 1 }
            let more = (entry["repeat"]?.items ?? []).compactMap(\.int)
            for number in [next] + more.filter({ $0 != next }) {
                guard number <= PlanLimits.weeks else { throw ActionFailure.invalid(.both("Ein Plan hat höchstens \(PlanLimits.weeks) Wochen.")) }
                guard weeks[number] == nil else { throw ActionFailure.invalid(.both("Woche \(number) ist doppelt belegt.")) }
                weeks[number] = entry["units"]?.items ?? []
            }
        }
        let count = weeks.keys.max() ?? 0
        if let gap = (1...max(count, 1)).first(where: { weeks[$0] == nil }) { throw ActionFailure.invalid(.both("Woche \(gap) fehlt.")) }
        guard weeks.values.contains(where: { !$0.isEmpty }) else { throw ActionFailure.invalid(.both("Der Plan enthält keine Einheit.")) }
        let built = try (1...count).map { week in
            try (weeks[week] ?? []).enumerated().map { index, value in try unit(value, id: Stable.id(context.changeID, "week-\(week)-\(index)"), in: context) }
        }
        return TrainingPlan(id: Stable.id(context.changeID, "plan"), name: name, goal: arguments["goal"]?.text ?? "", start: start, weeks: built,
                            status: arguments["active"]?.flag == true ? .active : .draft)
    }
}
