import Foundation
import LichtstandAktionen
import LichtstandHealth
import LichtstandKit

/// Verbindet den Ablauf der Aktionen (`ActionRunner` im Modul `LichtstandAktionen`) mit den Daten der App und Apple Health.
extension AppModel: ActionHost {
    var changes: [ChangeRecord] { data.changes }
    var editable: EditableData { data.editable }
    var allCompletedUnits: Set<UUID> { data.plans.reduce(into: []) { $0.formUnion(completedUnits(in: $1)) } }

    /// Was Aktionen von den eigenen Daten kennen. Gefüllt wird es im Modul `LichtstandAktionen`.
    func editContext(for changeID: UUID, from source: ChangeRecord.Source) -> EditContext {
        EditContext(data, workouts: allWorkouts, completed: allCompletedUnits, changeID: changeID, source: source, now: clock)
    }

    // Für das Gespräch mit Claude.
    func chatFacts(usesMemory: Bool = true, isConfidential: Bool = false) -> ChatFacts {
        let isDemo = data.settings.demoMode
        return ChatFacts(data, page: lastPage, valuesFrom: isDemo ? clock : lastRefresh, gap: isDemo ? nil : needsHealthAccess ? .noAccess : cache.loaded == nil ? .notLoaded : nil,
                         usesMemory: usesMemory, isConfidential: isConfidential)
    }

    /// Die Werte von jetzt, samt allem, was eben erst eingetragen wurde.
    func readContext() async throws -> ReadContext {
        let settled = try await settled()
        return ReadContext(data, settled, records: records, output: output, workouts: allWorkouts, completed: allCompletedUnits, now: clock, isDemo: isServerBlocked)
    }

    /// Was in Hinweisen nicht mit Namen hinausgeht: Texte einer verbundenen KI und Titel anderer Apps.
    var foreignTexts: ForeignTexts { ForeignTexts(data, workouts: allWorkouts) }

    func updateChanges(_ change: (inout [ChangeRecord]) -> Void) { update(\.changes, recompute: false, change) }
    func apply(_ edits: [Edit]) { update(\.editable, recompute: false, isMarked: true) { data in for edit in edits { data.apply(edit) } } }
    func report(_ problem: String) { notice = problem }

    func writeMealToHealth(_ meal: MealEntry) async -> Bool {
        guard !data.settings.demoMode else { return false }
        do { return try await health.saveMeal(meal, isRepeatable: true) } catch {
            reportUnsynced("Die Mahlzeit", error)
            // Ohne Recht oder ohne Apple Health wurde nichts versucht. Bei jedem anderen Fehler ist es offen.
            switch error { case HealthProblem.writeDenied, HealthProblem.notAsked, HealthProblem.unavailable: return false; default: return true }
        }
    }

    func deleteMealsFromHealth(_ ids: [UUID]) async throws {
        if !data.settings.demoMode { try await health.deleteMeals(ids) }
    }

    // Änderungen einer verbundenen KI. Beispieldaten kennen keinen Server.
    func rights(of connection: UUID) -> ConnectionRights? { isServerBlocked ? .forDemo : Abgleich.shared.engine?.rights(of: connection) }
    func clearance(for record: ChangeRecord) async -> String? { isServerBlocked ? nil : await Abgleich.shared.clearance() }
    func outsideChanged() { if !isServerBlocked { Abgleich.shared.takeChanges() } }

    /// Eine von Hand geänderte Mahlzeit liegt jetzt in Apple Health. „Rückgängig“ muss sie dann auch dort löschen.
    func noteMealInHealth(_ id: UUID) {
        guard data.changes.contains(where: { $0.created(meal: id) }) else { return }
        updateChanges { list in
            for i in list.indices where list[i].created(meal: id) { list[i].mealsInHealth?.append(id) }
        }
    }
}
