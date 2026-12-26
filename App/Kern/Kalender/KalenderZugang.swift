import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// Der Kalender des iPhones: was der Assistent lesen darf, und der Kalender „Lichtstand“ für geplante Trainings.
@MainActor @Observable
final class KalenderZugang {
    static let shared = KalenderZugang()
    /// So heißt der eigene Kalender. Erkannt wird er nie daran, sondern nur an der gespeicherten Kennung.
    static let name = "Lichtstand"
    /// Ändert sich, was gelesen wird, bekommt der Schlüssel eine neue Nummer, und die App fragt erneut.
    private static let consentKey = "ki.kalender.zustimmung.1", chosenKey = "ki.kalender.auswahl.1"

    @ObservationIgnored private let dienst: any KalenderDienst
    @ObservationIgnored private let plan: PlanCalendar
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// Seit dem letzten Abgleich gab es einen eigenen Anlass, nicht nur eine Meldung von iOS.
    @ObservationIgnored private var hasOwnReason = false

    private(set) var access = CalendarAccess.notAsked
    /// Alle Kalender, die sich wählen lassen. Der eigene fehlt: Den Plan kennt der Assistent schon.
    private(set) var calendars: [DeviceCalendar] = []
    private(set) var consent = CalendarConsent()
    private(set) var state = PlanCalendar.State.unknown
    private(set) var problem: String?
    /// Die Trainings im Kalender stammen aus einem Plan, der der App fehlt, und bleiben deshalb stehen.
    private(set) var isWaiting = false
    /// Was im eigenen Kalender steht, nur solange `countsContents` gilt. `nil`, wenn es ihn nicht gibt.
    private(set) var contents: CalendarContents?
    /// Nur bei offener Kalenderseite: Das Zählen durchsucht viele Jahre und liefe sonst bei jedem Speichern mit.
    @ObservationIgnored var countsContents = false { didSet { if countsContents != oldValue { show() } } }
    /// Damit gleicht der Kalender schon.
    @ObservationIgnored private var synced: OwnPlans?

    private init() {
        #if DEBUG
        // Auf dem Simulator nie der echte.
        if let sample = NachgestellterKalender.current {
            dienst = sample; defaults = sample.defaults; plan = PlanCalendar(store: sample, memory: sample)
        } else { (dienst, defaults, plan) = Self.device() }
        #else
        (dienst, defaults, plan) = Self.device()
        #endif
        consent = CalendarConsent(isGiven: defaults.bool(forKey: Self.consentKey), chosen: Set(defaults.stringArray(forKey: Self.chosenKey) ?? []))
    }

    private static func device() -> (any KalenderDienst, UserDefaults, PlanCalendar) {
        let dienst = EventKitDienst()
        return (dienst, .standard, PlanCalendar(store: dienst, memory: KalenderMerker()))
    }

    /// Beim Start der App, sobald die eigenen Daten da sind.
    func connect(_ model: AppModel) {
        let isFirst = self.model == nil
        self.model = model
        if isFirst {
            plan.onChange = { [weak self] in self?.show() }
            dienst.observe { [weak self] in self?.changed(isReport: true) }
        }
        changed()
    }

    /// Nach jeder Änderung an den eigenen Daten. Durchsucht den Kalender nur, wenn sich an den Plänen etwas geändert hat.
    func dataChanged() { if let model, model.calendarPlans != synced { changed() } }

    /// Beim Öffnen der App oder der Kalenderseite und wenn sich im Kalender etwas getan hat. Fasst schnelle Änderungen zusammen.
    /// `isReport`: iOS meldet eine Änderung, vielleicht nur die eigene (`PlanCalendar.sync`).
    func changed(isReport: Bool = false) {
        guard model != nil else { return }
        if !isReport { hasOwnReason = true }
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            sync { self.plan.sync($0, isReport: !self.hasOwnReason) }
        }
    }

    /// Vor dem Weglegen der App, damit nichts bis zum nächsten Öffnen liegen bleibt.
    func syncNow() { sync { plan.sync($0) } }
    /// „Erneut versuchen“ auf der Kalenderseite.
    func retry() { sync { plan.retry($0) } }

    private func sync(_ step: (OwnPlans?) -> Void) {
        guard let model else { return }
        waiting?.cancel(); waiting = nil
        let plans = model.calendarPlans
        step(plans)
        hasOwnReason = false
        synced = plan.problem == nil ? plans : nil
    }

    /// Einzige Stelle, die den Stand für die Oberfläche übernimmt.
    private func show() {
        if access != dienst.access { access = dienst.access }
        let own = plan.ownCalendar, found = dienst.calendars.filter { $0.id != own }
        if calendars != found { calendars = found }
        if state != plan.state { state = plan.state }
        if problem != plan.problem { problem = plan.problem }
        if isWaiting != plan.isWaiting { isWaiting = plan.isWaiting }
        let new = countsContents && (state == .on || state == .left) ? plan.contents : nil
        if contents != new { contents = new }
    }

    func requestAccess() async {
        await dienst.requestAccess()
        syncNow()
    }

    // MARK: Lesen für den Assistenten

    /// Beispieldaten und der echte Kalender kommen nie zusammen.
    private var isBlocked: Bool { model?.isServerBlocked ?? true }

    /// Fragt immer den Kalender selbst. Die beobachteten Werte liest es nur mit, damit ein offenes Gespräch einen Entzug sofort zeigt.
    private var scope: CalendarConsent.Scope {
        _ = (access, calendars)
        return isBlocked ? .closed(.off) : consent.scope(dienst.access, existing: dienst.calendars, own: plan.ownCalendar)
    }

    var sharedCalendars: Set<String> { if case .open(let found) = scope { found } else { [] } }

    func appointments(in period: CalendarPeriod) -> CalendarAnswer {
        switch scope {
        case .closed(let answer): answer
        case .open(let found): .read(dienst.appointments(in: found, during: period.interval), calendars: found)
        }
    }

    func giveConsent() { save(CalendarConsent(isGiven: true, chosen: consent.chosen)) }
    /// Auch, wenn die Zustimmung zu Claude endet.
    func withdraw() { save(CalendarConsent()) }
    func choose(_ id: String, _ isOn: Bool) {
        var new = consent
        if isOn { new.chosen.insert(id) } else { new.chosen.remove(id) }
        save(new)
    }
    /// Kalender, die es nicht mehr gibt, aus der Auswahl nehmen.
    func forgetMissing() { save(CalendarConsent(isGiven: consent.isGiven, chosen: consent.chosen.intersection(dienst.calendars.map(\.id)))) }

    private func save(_ new: CalendarConsent) {
        consent = new
        if new.isGiven { defaults.set(true, forKey: Self.consentKey) } else { defaults.removeObject(forKey: Self.consentKey) }
        if new.chosen.isEmpty { defaults.removeObject(forKey: Self.chosenKey) } else { defaults.set(new.chosen.sorted(), forKey: Self.chosenKey) }
    }

    // MARK: Geplante Trainings

    /// Ein anderer Kalender heißt schon so, etwa von einem zweiten iPhone. Nur für den Hinweis vor dem Anlegen.
    var hasNamesake: Bool { (state == .off || state == .missing) && calendars.contains { $0.title == Self.name } }

    /// Der eigene Kalender von früher fehlt auf dem iPhone. Vielleicht kommt er wieder, ein neuer stünde dann daneben.
    var hasLostCalendar: Bool { plan.ownCalendar.map { !dienst.hasCalendar($0) } == true }

    func turnOn() { plan.turnOn(model?.calendarPlans) }
    func turnOff(deletes: Bool) { plan.turnOff(deletes: deletes) }

    /// Bevor alles auf diesem iPhone gelöscht wird: Die App liest und trägt nichts mehr ein. Der Kalender bleibt und lässt sich in den Einstellungen löschen.
    func forget() { withdraw(); plan.forget() }
}
