import Foundation
import LichtstandHealth
import LichtstandKit
import Observation

/// Zustand des freiwilligen Zykluskalenders. Die Daten laufen getrennt von den Tageswerten.
@MainActor @Observable
final class ZyklusStand {
    fileprivate(set) var report: CycleReport?            // nil = ausgeschaltet
    fileprivate(set) var needsAccess = false
    fileprivate(set) var isLoaded = false
    fileprivate(set) var problem: String?
    @ObservationIgnored fileprivate var values = CycleData()   // aus Apple Health
    @ObservationIgnored fileprivate var isWriting = false

    func forget() {
        values = CycleData(); report = nil; problem = nil; isLoaded = false; needsAccess = false
    }
}

extension AppModel {
    func setCycleOn(_ on: Bool) async {
        update(\.settings, recompute: false) { $0.cycle.isOn = on }
        guard on else { observeHealth(); refreshCycle(); return }
        refreshCycle()
        if !userData.isDemo {
            do { try await health.requestCycleAuthorization() } catch { notice = error.localizedDescription }
        }
        observeHealth()
        await refresh()
    }

    func requestCycleAccess() async {
        do { try await health.requestCycleAuthorization() } catch { notice = error.localizedDescription; return }
        observeHealth()
        await refresh()
    }

    /// Speichert sofort lokal und reicht dann nach Apple Health weiter: So geht beim Absturz nichts verloren.
    func enterCycle(_ mark: CycleMark?, on day: DayKey) async {
        guard data.settings.cycle.isOn, day <= .today else { return }
        // Ein Löschauftrag bleibt stehen, solange der Tag in Apple Health liegt oder gerade dorthin unterwegs ist.
        let keeps = !userData.isDemo && (cycle.values.own[day] != nil || cycle.isWriting)
        update(\.cycle, recompute: false) { $0.set(mark, on: day, keepsDeletion: keeps) }
        refreshCycle()
        await handOverCycle(reports: true)
    }

    /// `nil` = ausgeschaltet oder Beispieldaten.
    func loadCycle() async -> Result<CycleData, Error>? {
        guard data.settings.cycle.isOn, !userData.isDemo else { return nil }
        cycle.needsAccess = await health.needsCycleAuthorization()
        do { return .success(try await health.loadCycle()) } catch { return .failure(error) }
    }

    /// Fehler beim Lesen behalten die alten Werte, der Rest der App lädt weiter.
    func takeCycle(_ loaded: Result<CycleData, Error>?) {
        if data.settings.cycle.isOn, let loaded {
            switch loaded {
            case .success(let values): cycle.values = values; cycle.problem = nil
            case .failure(let error): cycle.problem = error.localizedDescription
            }
            cycle.isLoaded = true
        }
        refreshCycle()
    }

    func refreshCycle() {
        let settings = data.settings.cycle
        guard settings.isOn else { cycle.forget(); return }
        if userData.isDemo { cycle.isLoaded = true; cycle.needsAccess = false }
        cycle.report = CycleModel.report(cycle.values.applying(data.cycle), records: records, today: .today, estimates: settings.estimates)
    }

    func handOverCycle(reports: Bool) async {
        guard !cycle.isWriting, data.settings.cycle.isOn, !userData.isDemo, !userData.own.cycle.isEmpty else { return }
        cycle.isWriting = true                               // die laufende Schleife nimmt Neues mit
        defer { cycle.isWriting = false }
        // Ohne die Werte aus Apple Health wäre jeder nachgereichte Tag ein neuer Periodenbeginn.
        if !cycle.isLoaded { takeCycle(await loadCycle()) }
        var failed: Set<CycleEntry> = []
        while !userData.isDemo, data.settings.cycle.isOn, let entry = userData.own.cycle.first(where: { !failed.contains($0) }) {
            let ticket = cache.beginWrite()
            do { try await health.saveCycle(CycleModel.writes(entry, in: cycle.values)) }
            catch {
                cache.endWrite(ticket, nil); failed.insert(entry)
                // Löschen misslungen: Der Eintrag erscheint wieder.
                if entry.mark == nil { changeUserData { $0.handedOver(entry) } }
                refreshCycle()
                if reports { reportCycle(error, isDeletion: entry.mark == nil) }
                continue
            }
            cache.endWrite(ticket) { _ in }                  // macht laufende Ladevorgänge ungültig
            if cache.isCurrent(ticket) { cycle.values.apply(entry) }
            changeUserData { $0.handedOver(entry) }
            refreshCycle()
        }
    }

    private func reportCycle(_ error: Error, isDeletion: Bool) {
        if case HealthProblem.notAsked = error { return }
        if isDeletion { notice = "Der Eintrag ließ sich nicht löschen: \(error.localizedDescription)" }
        else { reportUnsynced("Der Eintrag", error) }
    }
}
