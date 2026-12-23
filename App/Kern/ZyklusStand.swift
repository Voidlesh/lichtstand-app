import Foundation
import LichtstandHealth
import LichtstandKit
import Observation

/// Zustand des freiwilligen Zykluskalenders. Die Daten laufen getrennt von den Tageswerten.
@MainActor @Observable
final class ZyklusStand {
    fileprivate(set) var report: CycleReport?            // nil = ausgeschaltet
    fileprivate(set) var needsAccess = false
    /// Apple Health hat das Sichern abgelehnt.
    fileprivate(set) var writeDenied = false
    fileprivate(set) var isLoaded = false
    fileprivate(set) var problem: String?
    @ObservationIgnored fileprivate var values = CycleData()   // aus Apple Health
    @ObservationIgnored fileprivate var isWriting = false
    /// Tage, deren Merkmal in diesem App-Lauf schon neu geschrieben wurde.
    @ObservationIgnored fileprivate var corrected: Set<DayKey> = []

    func forget() {
        values = CycleData(); report = nil; problem = nil; isLoaded = false; needsAccess = false; writeDenied = false; corrected = []
    }

    #if DEBUG
    /// Nur für Bilder: der Fehlerzustand lässt sich sonst nicht herbeiführen.
    func show(problem: String) { self.problem = problem }
    #endif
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
        let keeps = !userData.isDemo && (!cycle.isLoaded || cycle.values.own[day] != nil || cycle.isWriting)
        update(\.cycle, recompute: false) { $0.set(mark, on: day, keepsDeletion: keeps) }
        refreshCycle()
        await handOverCycle(reports: true)
    }

    /// `nil` = ausgeschaltet oder Beispieldaten.
    func loadCycle() async -> Result<CycleData, Error>? {
        guard data.settings.cycle.isOn, !userData.isDemo else { return nil }
        cycle.needsAccess = await health.needsCycleAuthorization()
        do { return .success(try await health.loadCycle(days: CycleModel.history)) } catch { return .failure(error) }
    }

    /// Fehler beim Lesen behalten die alten Werte, der Rest der App lädt weiter.
    /// Kam seit `ticket` ein Eintrag dazu oder wechselte die Herkunft, wird das Ergebnis verworfen und neu geladen.
    func takeCycle(_ loaded: Result<CycleData, Error>?, for ticket: RecordCache.Ticket) {
        if data.settings.cycle.isOn, !userData.isDemo, cache.isUnchanged(ticket), let loaded {
            switch loaded {
            case .success(let values): cycle.values = values; cycle.problem = nil
            case .failure(let error): cycle.problem = error.localizedDescription
            }
            cycle.isLoaded = true
            Task { await correctCycle() }
        }
        refreshCycle()
    }

    private func correctCycle() async {
        guard !cycle.isWriting, !CycleModel.corrections(cycle.values).isEmpty else { return }
        cycle.isWriting = true
        var done = cycle.corrected
        await CycleHandover.correct(health, done: &done) { data.settings.cycle.isOn && !userData.isDemo }
        cycle.corrected = done
        cycle.isWriting = false
        await handOverCycle(reports: false)                   // was währenddessen dazukam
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
        var ticket = cache.ticket
        await CycleHandover.run(health, pending: { data.settings.cycle.isOn && !userData.isDemo ? userData.own.cycle : [] }) { step in
            switch step {
            case .unreadable(let entry, let error):
                if reports { reportCycle(error, isDeletion: entry.mark == nil, isKept: true) }
            case .writing: ticket = cache.beginWrite()
            case .saved(let entry, var before):
                cache.endWrite(ticket) { _ in }              // macht laufende Ladevorgänge ungültig
                if cache.isCurrent(ticket) { before.apply(entry); cycle.values = before; cycle.isLoaded = true; cycle.problem = nil }
                cycle.writeDenied = false
                changeUserData { $0.handedOver(entry) }
                refreshCycle()
            case .failed(let entry, let error):
                cache.endWrite(ticket, nil)
                if case HealthProblem.writeDenied = error { cycle.writeDenied = true }
                // Löschen misslungen: Der Eintrag erscheint wieder.
                if entry.mark == nil { changeUserData { $0.handedOver(entry) } }
                refreshCycle()
                if reports { reportCycle(error, isDeletion: entry.mark == nil) }
            }
        }
    }

    /// `isKept`: Der Löschauftrag bleibt liegen und folgt später.
    private func reportCycle(_ error: Error, isDeletion: Bool, isKept: Bool = false) {
        if case HealthProblem.notAsked = error { return }
        if isDeletion, isKept { notice = "Der Eintrag ist noch in Apple Health. Lichtstand löscht ihn, sobald sich die Daten dort lesen lassen." }
        else if isDeletion { notice = "Der Eintrag ließ sich nicht löschen: \(error.localizedDescription)" }
        else { reportUnsynced("Der Eintrag", error) }
    }
}
