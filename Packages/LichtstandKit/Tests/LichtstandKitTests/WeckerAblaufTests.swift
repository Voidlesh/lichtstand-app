import Foundation
import Testing
@testable import LichtstandKit

private struct Refused: Error {}

/// Ersatz für AlarmKit mit eigener Uhrzeit. Scheitert auf Wunsch beim n-ten Aufruf und lässt Wecker klingeln und schlummern.
@MainActor private final class FakeAlarms: AlarmService {
    struct Entry { var alarm: PhoneAlarm, state: PhoneAlarm.State, set: Date }
    var now: Date, calendar = berlin
    var permission = AlarmPermission.allowed, granted = AlarmPermission.allowed
    var entries: [UUID: Entry] = [:]
    /// Nummern der Aufrufe, die scheitern, ab 1 gezählt.
    var failingSchedules: Set<Int> = [], failsReading = false, failsCancelling = false
    /// iOS antwortet so lange nicht, dass die Geduld des Abgleichs endet.
    var isStuck = false
    private(set) var schedules = 0
    var log: [String] = []
    /// Läuft, während der Dialog offen ist oder ein Wecker gestellt wird.
    var duringDialog: () -> Void = {}, duringSchedule: () async -> Void = {}

    init(_ now: Date) { self.now = now }
    func requestPermission() async throws -> AlarmPermission { duringDialog(); permission = granted; return granted }
    func existing() throws -> [UUID: PhoneAlarm.State] { if failsReading { throw Refused() }; return entries.mapValues(\.state) }
    func schedule(_ alarm: PhoneAlarm) async throws {
        schedules += 1
        await duringSchedule()
        if failingSchedules.contains(schedules) { throw Refused() }
        log.append("stellen"); entries[alarm.id] = Entry(alarm: alarm, state: .scheduled, set: now)
    }
    func cancel(_ id: UUID) throws { if failsCancelling { throw Refused() }; log.append("absagen"); entries[id] = nil }
    func stop(_ id: UUID) throws {
        if failsCancelling { throw Refused() }
        guard let entry = entries[id], entry.state != .scheduled else { throw Refused() }
        if case .weekly = entry.alarm.rule { entries[id]?.state = .scheduled; entries[id]?.set = now } else { entries[id] = nil }
    }

    /// Nächstes Klingeln eines Weckers, gerechnet ab dem Stellen.
    private func fires(_ entry: Entry) -> Date? {
        switch entry.alarm.rule {
        case .fixed(let date): return date
        case .once(let day): return calendar.date(bySettingHour: entry.alarm.hour, minute: entry.alarm.minute, second: 0, of: day.start(calendar))
        case .weekly(let day):
            for offset in 0...8 {
                let date = DayKey(entry.set, calendar: calendar).adding(offset, calendar: calendar)
                guard date.weekday == day, let time = calendar.date(bySettingHour: entry.alarm.hour, minute: entry.alarm.minute, second: 0, of: date.start(calendar)), time > entry.set else { continue }
                return time
            }
            return nil
        }
    }
    /// Alle Zeitpunkte bis `end`, an denen ohne weiteres Zutun etwas klingelt.
    func rings(until end: Date) -> [Date] { Array(Set(entries.values.compactMap(fires).filter { $0 >= now && $0 <= end })).sorted() }
    func ring(_ state: PhoneAlarm.State = .ringing) { for (id, entry) in entries where fires(entry) == now { entries[id]?.state = state } }
}

@MainActor private final class FakeStore: WakeStore {
    var saved: WakeRecord?, isLocked = false, failsSaving = false
    func load() throws -> WakeRecord? { if isLocked { throw Refused() }; return saved }
    func save(_ record: WakeRecord) throws { if failsSaving { throw Refused() }; saved = record }
    func erase() throws { saved = nil }
}

/// Der Ablauf am iPhone mit Teilfehlern. Dienstag, 23 Uhr, ist der Ausgangspunkt, geklingelt wird am Mittwoch.
@MainActor @Suite struct WeckerAblaufTests {
    private let tuesday = lastDay.adding(-1, calendar: berlin), ring = at(lastDay, 7)
    private let alarms: FakeAlarms, store = FakeStore(), waker: PhoneWaker

    init() {
        let alarms = FakeAlarms(at(lastDay.adding(-1, calendar: berlin), 23)), store = store
        self.alarms = alarms
        waker = Self.start(alarms, store)
    }
    private static func start(_ alarms: FakeAlarms, _ store: FakeStore) -> PhoneWaker {
        PhoneWaker(service: alarms, store: store, clock: { alarms.now }, calendar: { alarms.calendar }, pause: { seconds in
            // Kurze Pausen vergehen sofort. Die Geduld endet nur, wenn der Test iOS hängen lässt.
            guard seconds >= PhoneWaker.patience else { alarms.now += seconds; return }
            while !alarms.isStuck, !Task.isCancelled { await Task.yield() }
        })
    }
    private func alarm(_ hour: Int = 7, days: [Int] = [1, 2, 3, 4, 5]) -> WakeAlarm {
        var alarm = WakeAlarm(); alarm.hour = hour; alarm.weekdays = days
        return alarm.armed(at: alarms.now, calendar: berlin)
    }
    private func confirm(after delay: Double = 1, occurrence: Date? = nil) async -> WakeReply {
        let sent = alarms.now
        alarms.now += delay
        return await waker.confirm(WakeConfirmation(occurrence: occurrence ?? ring, at: sent))
    }
    private var nextWeek: Date { at(lastDay.adding(8, calendar: berlin), 0) }

    @Test func stellenUndAendern() async {
        #expect(await waker.set(alarm()))
        #expect(waker.status == .armed(next: ring) && alarms.entries.count == 5 && store.saved?.alarm == waker.record.alarm)
        alarms.log = []
        #expect(await waker.set(alarm(6)))
        #expect(alarms.log == Array(repeating: "stellen", count: 5) + Array(repeating: "absagen", count: 5))
        #expect(alarms.rings(until: at(lastDay, 12)) == [at(lastDay, 6)])
        #expect(await waker.set(waker.record.alarm.turnedOff(at: alarms.now)))
        #expect(alarms.entries.isEmpty && waker.status == .off)
    }

    /// iOS nimmt zwei von fünf Tagen an und lehnt den dritten ab.
    @Test func dritterScheitert() async {
        alarms.failingSchedules = [3]
        var shown: String?      // was die Oberfläche bei der letzten Meldung sieht
        waker.onChange = { [waker] in shown = waker.problem }
        #expect(await !waker.set(alarm()))
        #expect(shown != nil && shown == waker.problem)
        #expect(alarms.entries.isEmpty && waker.status == .off)
        #expect(waker.problem == "iOS hat den Wecker nicht angenommen. Es ist kein Wecker gestellt.")

        #expect(await waker.set(alarm()))
        alarms.failingSchedules = [alarms.schedules + 3]
        #expect(await !waker.set(alarm(6)))
        #expect(alarms.rings(until: at(lastDay, 12)) == [ring] && alarms.entries.count == 5 && waker.status == .armed(next: ring))
        #expect(waker.problem == "iOS hat den Wecker nicht angenommen. Dein bisheriger Wecker gilt weiter, als Nächstes Mittwoch um 07:00.")
    }

    @Test func alterWeckerWarAusOderKaputt() async {
        #expect(await waker.set(alarm()))
        #expect(await waker.set(waker.record.alarm.turnedOff(at: alarms.now)))
        alarms.failingSchedules = [alarms.schedules + 1]
        #expect(await !waker.set(alarm()))
        #expect(waker.problem?.hasSuffix("Es ist kein Wecker gestellt.") == true)

        #expect(await waker.set(alarm()))
        alarms.entries = [:]      // iOS hat sie verloren und nimmt keinen mehr an
        alarms.failingSchedules = Set(1...100)
        #expect(await !waker.set(alarm(6)))
        #expect(waker.status == .notArmed && waker.problem?.hasSuffix("Auch dein bisheriger Wecker für Mittwoch um 07:00 ist nicht sicher gestellt.") == true)
    }

    @Test func loeschenScheitert() async {
        #expect(await waker.set(alarm()))
        alarms.failsCancelling = true
        #expect(await !waker.set(waker.record.alarm.turnedOff(at: alarms.now)))
        #expect(waker.status == .armed(next: ring) && waker.problem?.contains("nicht ausgeschaltet") == true)
        alarms.now = at(lastDay, 6.75)
        #expect(await !confirm().isOff)      // nicht abgesagt, also darf die Uhr nichts anderes hören
        #expect(waker.record.confirmed == nil && alarms.rings(until: at(lastDay, 12)) == [ring])
    }

    @Test func sichernScheitert() async {
        #expect(await waker.set(alarm(8)))
        store.failsSaving = true
        #expect(await !waker.set(alarm(6)))
        #expect(alarms.rings(until: at(lastDay, 12)) == [at(lastDay, 8)] && waker.record.alarm.hour == 8 && waker.problem?.contains("nicht sichern") == true)
        alarms.now = at(lastDay, 7.75)
        #expect(await !confirm(occurrence: at(lastDay, 8)).isOff)
        #expect(alarms.rings(until: at(lastDay, 12)) == [at(lastDay, 8)])
    }

    // MARK: Bestätigen

    @Test func bestaetigen() async {
        #expect(await waker.set(alarm()))
        alarms.now = at(lastDay, 6.75)
        let reply = await confirm(), thursday = at(lastDay.adding(1, calendar: berlin), 7)
        #expect(reply == WakeReply(isOff: true, next: thursday) && waker.status == .confirmed(ring, next: thursday))
        #expect(alarms.rings(until: at(lastDay, 23)).isEmpty)
        // Eine zweite Meldung ändert nichts, das Sitzungsende auch nicht.
        let before = Set(alarms.entries.keys)
        #expect(await confirm().isOff && Set(alarms.entries.keys) == before)
        // Läuft die App nie wieder, klingelt es am selben Wochentag trotzdem, höchstens 32 Minuten zu früh.
        #expect(alarms.rings(until: nextWeek).last == at(lastDay.adding(7, calendar: berlin), 6.0 + 43.0 / 60))
        // Eine Meldung der Uhr nach dem Termin holt den üblichen Wecker zurück.
        alarms.now = at(lastDay, 9)
        await waker.report(WatchReadiness(occurrence: thursday, windowMinutes: 20, at: alarms.now))
        #expect(alarms.rings(until: nextWeek).last == at(lastDay.adding(7, calendar: berlin), 7))
        #expect(waker.record.readiness?.occurrence == thursday)
    }

    /// iOS beendet die App nach „Ich bin wach“ und startet sie am Vormittag im Hintergrund neu. Donnerstag ist gestellt, also kein Alarm.
    @Test func neustartNachBestaetigtemMorgen() async {
        #expect(await waker.set(alarm()))
        alarms.now = at(lastDay, 6.75)
        #expect(await confirm().isOff)
        alarms.now = at(lastDay, 9)
        #expect(Self.start(alarms, store).status == .armed(next: at(lastDay.adding(1, calendar: berlin), 7)))
    }

    /// Gegenfall: Fehlt der Ersatz oder der nächste Termin wirklich, bleibt es beim Ausfall.
    @Test(arguments: [3, 4]) func neustartMitFehlendemWecker(_ weekday: Int) async {
        #expect(await waker.set(alarm()))
        alarms.now = at(lastDay, 6.75)
        #expect(await confirm().isOff)
        alarms.now = at(lastDay, 9)
        alarms.entries = alarms.entries.filter { $0.value.alarm.rule != .weekly(weekday) }
        #expect(alarms.entries.count == 4)
        #expect(Self.start(alarms, store).status == .notArmed)
    }

    // MARK: Was hinausgeht

    /// Mittwoch bestätigt, 09:00, die App startet im Hintergrund neu.
    private func restartAfterConfirming(days: [Int] = [1, 2, 3, 4, 5]) async -> PhoneWaker {
        #expect(await waker.set(alarm(days: days)))
        alarms.now = at(lastDay, 6.75)
        #expect(await confirm().isOff)
        alarms.now = at(lastDay, 9)
        return Self.start(alarms, store)
    }
    private func notice(_ waker: PhoneWaker, told: String? = nil, isBackground: Bool = true) -> WakeReport.Notice {
        WakeReport.notice(display(waker), isChecked: waker.isChecked, isBackground: isBackground, told: told, now: alarms.now, calendar: berlin)
    }
    private func sent(_ waker: PhoneWaker) -> PhoneWake? { WakeReport.watch(display(waker), isChecked: waker.isChecked, now: alarms.now, calendar: berlin) }
    private func display(_ waker: PhoneWaker) -> WakeDisplay { WakeDisplay(alarm: waker.record.alarm, status: waker.status, watch: .ready) }
    private static let failure = "Dein Wecker ist nicht gestellt"
    private func isFailure(_ notice: WakeReport.Notice) -> Bool { if case .send(let alert) = notice { alert.title == Self.failure } else { false } }

    /// Kein Schritt nach dem Neustart meldet einen Ausfall, auch nicht vor dem Abgleich.
    @Test(arguments: [[1, 2, 3, 4, 5], [3]]) func keinFalscherAlarmNachDemMorgen(_ days: [Int]) async {
        let new = await restartAfterConfirming(days: days)
        var notices = [notice(new)], wakes = [sent(new)]
        new.onChange = { [new] in notices.append(notice(new)); wakes.append(sent(new)) }
        new.evaluate()
        await new.report(WatchReadiness(occurrence: at(lastDay.adding(1, calendar: berlin), 7), windowMinutes: 20, at: alarms.now))
        #expect(notices.allSatisfy { $0 == .none } && wakes.allSatisfy { $0?.isArmed != false } && wakes.last??.isArmed == true)
        #expect(new.isChecked && new.status == .armed(next: at(lastDay.adding(days.count == 1 ? 7 : 1, calendar: berlin), 7)))
    }

    /// Scheitert der Abgleich, kommt die Warnung trotzdem, einmal je Ausfall, und verschwindet, wenn es wieder klappt.
    @Test func gescheiterterAbgleichWirdGemeldet() async {
        let new = await restartAfterConfirming()
        alarms.entries = [:]; alarms.failingSchedules = Set(1...100)
        new.evaluate()
        #expect(new.status == .notArmed && notice(new) == .none && sent(new) == nil)      // erst nachsehen
        await new.refresh()
        #expect(isFailure(notice(new)) && sent(new)?.isArmed == false)
        #expect(notice(new, isBackground: false) == .none)      // in der offenen App steht es auf der Übersicht
        await new.refresh()
        #expect(notice(new, told: Self.failure) == .none)
        alarms.failingSchedules = []
        await new.refresh()
        #expect(notice(new, told: Self.failure) == .withdraw && notice(new) == .none && sent(new)?.isArmed == true)
    }

    /// Antwortet iOS gar nicht, wird der Ausfall nach kurzer Geduld gemeldet.
    @Test func haengenderAbgleichWirdGemeldet() async {
        let new = await restartAfterConfirming()
        alarms.entries = [:]
        var notices: [WakeReport.Notice] = []
        new.onChange = { [new] in notices.append(notice(new)) }
        alarms.duringSchedule = { [alarms] in
            guard !alarms.isStuck else { return }
            alarms.isStuck = true
            for _ in 0..<50 { await Task.yield() }
        }
        await new.refresh()
        #expect(notices.first.map(isFailure) == true && notices.last == WakeReport.Notice.none)
        #expect(new.status == .armed(next: at(lastDay.adding(1, calendar: berlin), 7)))
    }

    /// Der Start der App fragt nur nach dem Stand. Er darf nicht warten, wenn iOS beim Stellen hängt, auch nicht auf einen Abgleich davor.
    @Test func startWartetNichtAufIOS() async {
        #expect(await waker.set(alarm()))
        alarms.entries = [:]
        var isReleased = false
        alarms.duringSchedule = { while !isReleased { await Task.yield() } }
        let new = Self.start(alarms, store), own = waker.record.alarm
        let before = Task { await new.refresh() }
        for _ in 0..<20 { await Task.yield() }
        #expect(new.follow(own) == own)
        isReleased = true
        await before.value
        #expect(new.status == .armed(next: ring))
    }

    /// Montag, Mittwoch, Freitag: Mittwoch bestätigt, Neustart am Donnerstag, an dem nichts klingelt.
    @Test func neustartAmFreienTag() async {
        let new = await restartAfterConfirming(days: [1, 3, 5]), friday = at(lastDay.adding(2, calendar: berlin), 7)
        #expect(new.status == .armed(next: friday))
        alarms.now = at(lastDay.adding(1, calendar: berlin), 9)
        let thursday = Self.start(alarms, store)
        #expect(thursday.status == .armed(next: friday) && notice(thursday) == .none && sent(thursday)?.isArmed == true)
        alarms.entries = alarms.entries.filter { $0.value.alarm.rule != .weekly(1) }
        #expect(Self.start(alarms, store).status == .notArmed)
    }

    @Test func ohneErlaubnisUndAusgeschaltet() async {
        #expect(await waker.set(alarm()))
        alarms.permission = .denied
        waker.evaluate()
        #expect(notice(waker) == .none && sent(waker) == nil)
        await waker.refresh()
        #expect(notice(waker) != .none && notice(waker, told: Self.failure) != .none && sent(waker)?.isArmed == false)      // anderer Ausfall, neue Meldung
        alarms.permission = .allowed
        #expect(await waker.set(waker.record.alarm.turnedOff(at: alarms.now)))
        #expect(notice(waker) == .none && notice(waker, told: Self.failure) == .withdraw)
        #expect(sent(waker)?.alarm.isOn == false && sent(waker)?.isArmed == false)
        // Noch nie ein Wecker gestellt: Die Uhr hört nichts.
        #expect(sent(Self.start(FakeAlarms(alarms.now), FakeStore())) == nil)
    }

    @Test(arguments: [6.75, 7.0]) func spaeteBestaetigung(_ hour: Double) async {
        #expect(await waker.set(alarm()))
        alarms.now = at(lastDay, hour) - 60
        if hour == 7 { alarms.now = ring; alarms.ring(); alarms.now = ring - 30 }
        #expect(await !confirm(after: 60).isOff)
        #expect(hour == 7 ? alarms.entries.values.contains { $0.state == .ringing } : alarms.rings(until: at(lastDay, 12)) == [ring])
        #expect(waker.record.confirmed == nil)
    }

    @Test func genauZurWeckzeit() async {
        #expect(await waker.set(alarm()))
        alarms.now = ring; alarms.ring()
        #expect(await confirm(after: 0).isOff)
        #expect(alarms.entries.count == 5 && alarms.entries.values.allSatisfy { $0.state == .scheduled })
    }

    @Test func schlummernBleibt() async {
        #expect(await waker.set(alarm()))
        alarms.now = ring; alarms.ring(.snoozing)
        alarms.now = ring + 120
        #expect(await !confirm().isOff)
        await waker.refresh()
        #expect(alarms.entries.values.contains { $0.state == .snoozing })
    }

    @Test func einmalig() async {
        #expect(await waker.set(alarm(days: [])))
        #expect(alarms.rings(until: nextWeek) == [ring])
        alarms.now = at(lastDay, 6.75)
        #expect(await confirm() == WakeReply(isOff: true) && alarms.entries.isEmpty && waker.status == .confirmed(ring, next: nil))
        alarms.now = at(lastDay, 7.1); await waker.refresh()
        #expect(waker.status == .off)
    }

    /// Ohne Bestätigung führt iOS den Termin, was auch immer sonst passiert.
    @Test func ohneBestaetigungBleibtDerTermin() async {
        #expect(await waker.set(alarm()))
        for hour in stride(from: 5.0, to: 7, by: 0.1) {
            alarms.now = at(lastDay, hour)
            await waker.report(WatchReadiness(occurrence: ring, windowMinutes: 20, problem: .stuck, at: alarms.now))
            await waker.refresh()
            #expect(alarms.rings(until: at(lastDay, 12)) == [ring])
        }
        #expect(alarms.entries.count == 5)      // auch kurz davor kein doppelter
    }

    @Test func andereZeitzone() async throws {
        #expect(await waker.set(alarm()))
        alarms.now = at(lastDay, 6.75)
        #expect(await confirm().isOff)
        // Nach Westen gereist: Dort steht 07:00 noch bevor.
        var newYork = berlin; newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        alarms.calendar = newYork
        await waker.refresh()
        #expect(alarms.rings(until: at(lastDay, 23)) == [ring + 6 * 3600] && waker.status == .armed(next: ring + 6 * 3600))
    }

    // MARK: Knapp, Dialog, Neustart

    @Test func dialogBisKurzDavorUndDarueber() async {
        alarms.now = at(lastDay, 6.9); alarms.permission = .unknown      // sechs Minuten vorher
        alarms.duringDialog = { [alarms] in alarms.now += 120 }
        #expect(await waker.set(alarm()))
        #expect(alarms.entries.values.contains { $0.alarm.rule == .fixed(ring) })
        await waker.refresh()
        #expect(alarms.entries.values.contains { $0.alarm.rule == .fixed(ring) })
        alarms.now = at(lastDay, 6.99); alarms.permission = .unknown
        #expect(await !waker.set(alarm(days: [])))
        #expect(waker.problem?.hasPrefix("Die Weckzeit ist inzwischen vorbei.") == true && waker.record.alarm.weekdays.count == 5)
    }

    @Test func meldungWaehrendDesStellens() async {
        let readiness = WatchReadiness(occurrence: ring, windowMinutes: 20, at: alarms.now + 1)
        var task: Task<Void, Never>?
        alarms.duringSchedule = { [waker] in if task == nil { task = Task { await waker.report(readiness) }; for _ in 0..<5 { await Task.yield() } } }
        #expect(await waker.set(alarm()))
        await task?.value
        #expect(waker.record.readiness == readiness)
    }

    @Test func erlaubnisWegUndZurueck() async {
        #expect(await waker.set(alarm()))
        alarms.permission = .denied; await waker.refresh()
        #expect(waker.status == .denied && alarms.entries.count == 5)
        #expect(await !waker.set(alarm(6)) && waker.record.alarm.hour == 7)
        // Neues iPhone aus der Sicherung: noch nie gefragt, nichts gestellt.
        alarms.permission = .unknown; alarms.entries = [:]; await waker.refresh()
        #expect(waker.status == .notArmed && alarms.entries.isEmpty)
        await waker.retry()
        #expect(waker.status == .armed(next: ring))
    }

    @Test func neustart() async {
        #expect(await waker.set(alarm()))
        store.isLocked = true
        let early = Self.start(alarms, store)
        await early.refresh()
        #expect(alarms.entries.count == 5 && early.status == .off)
        #expect(await !early.confirm(WakeConfirmation(occurrence: ring, at: alarms.now)).isOff)
        #expect(early.follow(nil) == nil && alarms.entries.count == 5)
        #expect(early.follow(WakeAlarm()) == WakeAlarm() && alarms.entries.count == 5)      // beide Stände unklar
        store.isLocked = false
        #expect(early.follow(WakeAlarm()) == waker.record.alarm && early.status == .armed(next: ring))
        // Der neuere der beiden Stände gewinnt.
        alarms.now += 60
        let newer = alarm(8)
        #expect(early.follow(newer) == newer)
        await early.refresh()
        #expect(alarms.rings(until: at(lastDay, 12)) == [at(lastDay, 8)])
    }

    @Test func allesLoeschen() async {
        #expect(await waker.set(alarm()))
        alarms.failsReading = true
        await waker.eraseAll().value
        #expect(alarms.entries.count == 5)
        alarms.failsReading = false
        await waker.refresh()
        #expect(alarms.entries.isEmpty && waker.status == .off)
        await waker.eraseAll().value
        #expect(store.saved == nil && waker.record.alarm.isUntouched)
    }

    /// iOS hängt mitten im Stellen: Alles andere ist trotzdem sofort gelöscht. Antwortet es doch noch, bleibt kein Wecker stehen.
    @Test func loeschenWartetNichtAufIOS() async {
        #expect(await waker.set(alarm()))
        var isReleased = false, isCleared = false
        alarms.duringSchedule = { while !isReleased { await Task.yield() } }
        let change = Task { await waker.set(alarm(8)) }
        while alarms.schedules == 5 { await Task.yield() }

        let cleanup = waker.eraseAll { isCleared = store.saved?.alarm.isUntouched == true }      // Widgets und Uhr
        #expect(isCleared && alarms.entries.isEmpty && waker.status == .off && waker.record.alarm.isUntouched)
        // Endet die App jetzt, kennt auch der nächste Start den alten Wecker nicht mehr.
        let new = Self.start(alarms, store)
        #expect(new.follow(WakeAlarm())?.isUntouched == true && new.status == .off)

        isReleased = true
        #expect(await !change.value)
        await cleanup.value
        #expect(alarms.schedules == 6 && alarms.entries.isEmpty && store.saved == nil && waker.record.alarm.isUntouched)
        // Danach lässt sich wieder ein Wecker stellen.
        #expect(await waker.set(alarm()))
        #expect(waker.status == .armed(next: ring))
    }

    /// Wie oben, aber die App endet, bevor iOS antwortet. Der verspätete Wecker fällt beim nächsten Start weg.
    @Test func geloeschtUndSpaetGestellt() async {
        #expect(await waker.set(alarm()))
        let late = alarms.entries
        let cleanup = waker.eraseAll(), saved = store.saved      // Stand, solange iOS nicht geantwortet hat
        await cleanup.value
        store.saved = saved; alarms.entries = late
        let new = Self.start(alarms, store)
        #expect(new.follow(WakeAlarm())?.isUntouched == true)
        await new.refresh()
        #expect(alarms.entries.isEmpty && new.status == .off)
    }
}

// MARK: Uhr

@MainActor private final class FakeSession: WakeSession {
    var condition = WakeSessionState.new, date: Date?, rings = 0, chirps = 0
    /// Was `start` daraus macht. `nil`: watchOS sagt nichts.
    var result: WakeSessionState? = .scheduled
    func start(at date: Date) { self.date = date; if let result { condition = result } }
    func invalidate() { condition = .invalid }
    func ring() { rings += 1 }
    func chirp() { chirps += 1 }
}

/// Eine Uhr mit eigener Zeit: `wait` kehrt erst zurück, wenn der Test die Zeit vorstellt.
@MainActor private final class FakeWatch: WatchDevice {
    var now: Date, isActive = true
    var sessions: [FakeSession] = [], reports: [WatchReadiness] = [], asked: [WakeConfirmation] = [], saved: WatchWakeRecord?
    var onMovement: (@MainActor () -> Void)?, answer: WakeAnswer = .silent, answerDelay = 0.0, sessionResult: WakeSessionState? = .scheduled
    private var waiting: [(until: Date, resume: CheckedContinuation<Void, Never>)] = []
    init(_ now: Date) { self.now = now }

    func wait(_ seconds: Double) async { await withCheckedContinuation { waiting.append((now + seconds, $0)) } }
    func makeSession() -> any WakeSession { let new = FakeSession(); new.result = sessionResult; sessions.append(new); return new }
    func startSensor(_ onMovement: @escaping @MainActor () -> Void) { self.onMovement = onMovement }
    func stopSensor() { onMovement = nil }
    func save(_ record: WatchWakeRecord) { saved = record }
    func report(_ readiness: WatchReadiness) { reports.append(readiness) }
    func ask(_ confirmation: WakeConfirmation) async -> WakeAnswer {
        asked.append(confirmation)
        if answerDelay > 0 { await wait(answerDelay) }
        return answer
    }

    func settle() async { for _ in 0..<30 { await Task.yield() } }
    func advance(to end: Date) async {
        await settle()
        while let index = waiting.indices.min(by: { waiting[$0].until < waiting[$1].until }), waiting[index].until <= end {
            let next = waiting.remove(at: index)
            now = max(now, next.until)
            next.resume.resume()
            await settle()
        }
        now = max(now, end)
    }
    func advance(_ seconds: Double) async { await advance(to: now + seconds) }
    /// Lässt alles Wartende zu Ende laufen.
    func finish() async { while !waiting.isEmpty { now += 3600; waiting.removeFirst().resume.resume(); await settle() } }
}

@MainActor @Suite struct WeckerUhrAblaufTests {
    private let ring = at(lastDay, 7), evening = at(lastDay.adding(-1, calendar: berlin), 22), open = at(lastDay, 6.0 + 40.0 / 60)
    private let watch = FakeWatch(at(lastDay.adding(-1, calendar: berlin), 22)), waker: WatchWaker

    init() { waker = WatchWaker(nil, device: watch, calendar: { berlin }) }

    private func wake(days: [Int] = [1, 2, 3, 4, 5, 6, 7], hour: Int = 7) -> PhoneWake {
        var alarm = WakeAlarm(); alarm.weekdays = days; alarm.hour = hour
        return PhoneWake(alarm: alarm.armed(at: watch.now, calendar: berlin), isArmed: true, at: watch.now)
    }
    private var session: FakeSession { watch.sessions.last ?? FakeSession() }
    private func start(_ session: FakeSession) { session.condition = .running; waker.didStart(ObjectIdentifier(session)) }
    private func end(_ session: FakeSession, _ end: WakeSessionEnd = .ended) { session.condition = .invalid; waker.didEnd(ObjectIdentifier(session), end) }
    private var display: WatchWakeDisplay { WatchWakeDisplay(wake: waker.record.wake, machine: waker.record.machine, outcome: waker.record.outcome) }
    private func phone() -> String? { display.phone(now: watch.now, calendar: berlin)?.text }
    private func note() -> String? { display.note(now: watch.now, calendar: berlin).map { "\($0.title) \($0.text ?? "")" } }

    /// Bereit für Mittwoch, danach vibriert sie um 06:42.
    private func untilRinging(_ wake: PhoneWake) async {
        waker.receive(wake)
        await watch.advance(2)
        await watch.advance(to: open)
        start(session)
        await watch.advance(to: at(lastDay, 6.7))
        watch.onMovement?()
    }

    @Test func nachtMitZusage() async {
        waker.receive(wake())
        await watch.advance(2)
        #expect(session.date == open && watch.reports.map(\.problem) == [nil] && waker.record.machine.isReady)
        // Aus und wieder an, während die Uhr-App zu ist: Die Meldung wird erneuert.
        watch.now += 60; watch.isActive = false
        waker.receive(wake())
        #expect(watch.reports.count == 2 && watch.sessions.count == 1)
        await watch.advance(to: open)
        start(session)
        await watch.advance(to: at(lastDay, 6.7)); watch.isActive = true
        watch.onMovement?()
        #expect(session.rings == 1 && watch.asked.isEmpty)
        watch.answer = .reply(WakeReply(isOff: true))
        waker.confirm()
        #expect(waker.record.outcome?.result == .sending)
        await watch.advance(1)
        #expect(watch.asked.count == 1 && waker.record.outcome?.result == .off && phone() == "Für heute aus.")
        await watch.finish()
    }

    /// Ohne Antwort verspricht die Uhr nichts und reicht nichts nach.
    @Test func ohneAntwort() async {
        await untilRinging(wake())
        watch.answerDelay = 60
        waker.confirm()
        await watch.advance(11)
        #expect(waker.record.outcome?.result == .unclear && watch.asked.count == 1)
        #expect(note()?.contains("Unklar, ob das iPhone heute um 07:00 klingelt") == true && phone()?.hasPrefix("Unklar") == true)
        // Später zeigt der Stand des iPhones, dass es doch abgesagt hat.
        var new = waker.record.wake ?? wake(); new.skipped = ring; new.at = watch.now
        waker.receive(new)
        #expect(waker.record.outcome?.result == .off)
        await watch.finish()
    }

    @Test func nichtHinausgegangen() async {
        await untilRinging(wake())
        watch.answer = .notSent
        waker.confirm()
        await watch.advance(1)
        #expect(note() == "iPhone nicht erreicht Es klingelt heute um 07:00. Stell den Wecker dort aus." && phone() == "Das iPhone klingelt heute um 07:00.")
        await watch.finish()
    }

    /// Am iPhone inzwischen geändert: Es nennt seine eigene Zeit.
    @Test func iPhoneLehntAb() async {
        await untilRinging(wake())
        watch.answer = .reply(WakeReply(isOff: false, next: at(lastDay, 7.5)))
        waker.confirm()
        await watch.advance(1)
        #expect(note() == "iPhone-Wecker noch\u{00A0}an Heute um 07:30. Stell den Wecker dort aus.")
        await watch.finish()
    }

    @Test func einmaligBestaetigt() async {
        await untilRinging(wake(days: []))
        watch.answer = .reply(WakeReply(isOff: true))
        waker.confirm()
        await watch.advance(1)
        #expect(display.hasAlarm(now: watch.now, calendar: berlin) && phone() == "Für heute aus." && display.action(now: watch.now, calendar: berlin) == .none)
        // Die Uhrzeit steht dann grau da.
        #expect(!display.isExpected(now: watch.now, calendar: berlin))
        #expect(!display.hasAlarm(now: ring + 60, calendar: berlin))
        await watch.finish()
    }

    /// Einmalig und auf der Uhr bestätigt, aber das iPhone klingelt trotzdem: Die Uhrzeit bleibt farbig, passend zum Satz darunter.
    @Test(arguments: [true, false]) func einmaligBestaetigtIPhoneKlingelt(isReached: Bool) async {
        await untilRinging(wake(days: []))
        watch.answer = isReached ? .reply(WakeReply(isOff: false, next: ring)) : .notSent
        waker.confirm()
        await watch.advance(1)
        #expect(phone() == "Das iPhone klingelt heute um 07:00." && display.isExpected(now: watch.now, calendar: berlin))
        #expect(!display.isExpected(now: ring + 60, calendar: berlin))
        await watch.finish()
    }

    /// Freitag um 06:42 bestätigt, Mo bis Fr: Der nächste Termin ist Montag.
    @Test func vorDemWochenende() async {
        let friday = lastDay.adding(2, calendar: berlin)
        watch.now = at(friday.adding(-1, calendar: berlin), 22)
        waker.receive(wake(days: [1, 2, 3, 4, 5]))
        await watch.advance(2)
        await watch.advance(to: at(friday, 6.0 + 40.0 / 60)); start(session)
        await watch.advance(to: at(friday, 6.7)); watch.onMovement?()
        watch.answer = .reply(WakeReply(isOff: true))
        waker.confirm()
        await watch.advance(1)
        #expect(waker.record.machine.problem == .tooFar)
        #expect(display.watch(now: watch.now, calendar: berlin)?.text.hasPrefix("Sonntagabend wieder öffnen.") == true)
        await watch.finish()
    }

    @Test func ohneBewegungVibriertSieKurzVorher() async {
        waker.receive(wake())
        await watch.advance(2)
        await watch.advance(to: open); start(session)
        await watch.advance(to: ring - 61)
        #expect(session.rings == 0)
        await watch.advance(2)
        #expect(session.rings == 1)
        await watch.finish()
    }

    // MARK: Sitzungen

    /// Das Ende der letzten Nacht kommt erst beim nächsten Öffnen.
    @Test func nachgereichtesEnde() async {
        await untilRinging(wake())
        let old = session
        for phaseIsRinging in [true, false] {
            let next = WatchWaker(watch.saved, device: watch, calendar: { berlin })
            watch.now = at(lastDay, 20)
            old.condition = .invalid
            if !phaseIsRinging { next.activate(); await watch.advance(2) }
            let count = watch.sessions.count
            next.take(old)
            next.didEnd(ObjectIdentifier(old), .ended)
            await watch.advance(6)
            next.activate()
            await watch.advance(6)
            #expect(next.record.machine.isReady && next.record.machine.problem == nil && watch.sessions.count == (phaseIsRinging ? count + 1 : count))
        }
        await watch.finish()
    }

    @Test func abgelehnt() async {
        watch.sessionResult = nil
        waker.receive(wake())
        await watch.settle()
        end(session, .refused(.backgroundOff))
        #expect(watch.reports.last?.problem == .backgroundOff && waker.phase == .idle)
        #expect(phone() == "Das iPhone klingelt morgen um 07:00." && display.action(now: watch.now, calendar: berlin) == .retry)
        watch.sessionResult = .scheduled
        waker.activate()
        await watch.advance(2)
        #expect(waker.record.machine.isReady && watch.reports.last?.problem == nil)
        await watch.finish()
    }

    @Test func alteSitzungLebtNoch() async {
        waker.receive(wake())
        await watch.advance(2)
        // Neustart der App, die geplante Sitzung lebt noch.
        let next = WatchWaker(watch.saved, device: watch, calendar: { berlin })
        watch.sessionResult = nil
        next.activate(); await watch.settle()
        next.didEnd(ObjectIdentifier(session), .inProgress)
        #expect(next.record.machine.isReady && next.record.machine.problem == nil)
        // Steht sie für eine andere Zeit, sagt die Uhr das.
        watch.now += 60
        next.receive(wake(hour: 8)); await watch.settle()
        await watch.advance(3)
        next.didEnd(ObjectIdentifier(session), .inProgress)
        #expect(next.record.machine.problem == .stuck)
        await watch.finish()
    }

    @Test func aelterStandZaehltNicht() async {
        let old = wake()
        watch.now += 60
        let new = wake(hour: 8)
        waker.receive(new); waker.receive(old)
        #expect(waker.record.wake == new)
        await watch.finish()
    }
}

// MARK: Texte

@Suite struct WeckerAnzeigeTests {
    private let evening = at(lastDay.adding(-1, calendar: berlin), 22), ring = at(lastDay, 7)
    private var alarm: WakeAlarm { var alarm = WakeAlarm(); alarm.weekdays = [1, 2, 3, 4, 5]; return alarm.armed(at: evening, calendar: berlin) }

    /// „klingelt“ oder „weckt dich“ als Zusage. Verneinungen, Zweifel und Bedingungen zählen nicht.
    private func promises(_ text: String) -> Bool {
        text.components(separatedBy: ". ").contains { part in ["klingelt", "weckt dich"].contains(where: part.lowercased().contains) && !["nicht", "Unklar", "Klingelt das iPhone noch"].contains(where: part.contains) } || text.contains("iPhone gestellt") || text.contains("mit deinem Wecker")
    }
    private func plan(_ wakeTime: Date, followsAlarm: Bool = true) -> TonightPlan {
        TonightPlan(needMinutes: 480, bedtime: wakeTime - 8.5 * 3600, wakeTime: wakeTime, reasons: [], followsAlarm: followsAlarm)
    }

    /// Karte „Heute Nacht“: Nur ein Wecker, der zur geplanten Zeit wirklich klingelt, darf „Aufstehen mit deinem Wecker“ heißen.
    @Test func heuteNacht() {
        func text(_ status: WakeStatus, expiry: Date? = nil, own: WakeDisplay.Own? = nil, now: Date? = nil, wakeTime: Date? = nil) -> String? {
            WakeDisplay(alarm: alarm, status: status, watch: .ready, expiry: expiry, own: own).tonight(plan(wakeTime ?? ring), now: now ?? evening, calendar: berlin)?.text
        }
        let rings = "Aufstehen mit deinem Wecker um 07:00", tomorrow = at(lastDay.adding(1, calendar: berlin), 7)
        #expect(text(.armed(next: ring)) == rings)
        #expect(text(.off) == "Geplant für 07:00. Dein Wecker ist aus.")
        #expect(text(.denied) == "Geplant für 07:00. Dein Wecker klingelt nicht, die Erlaubnis fehlt.")
        #expect(text(.notArmed) == "Geplant für 07:00. Dein Wecker ist nicht gestellt.")
        #expect(text(.armed(next: ring), own: .init(alarm: alarm, status: .armed(next: ring))) == "Beispielwecker um 07:00, er klingelt nicht")
        let runsOut = "Geplant für 07:00. Dein Wecker klingelt vielleicht nicht, die App läuft vorher ab."
        #expect(text(.armed(next: ring), expiry: ring - 60) == runsOut && text(.armed(next: ring), expiry: ring + 60) == rings)
        // Kurz nach Mitternacht klingelt er heute noch, der Plan gilt aber morgen.
        #expect(text(.armed(next: ring), expiry: ring + 60, now: ring - 3600, wakeTime: tomorrow) == runsOut)
        // Heute bestätigt: Der Termin von morgen bleibt.
        #expect(text(.confirmed(ring, next: tomorrow), now: ring - 900) == "Geplant für 07:00. Dein Wecker ist für heute aus.")
        #expect(text(.confirmed(ring, next: tomorrow), now: ring - 900, wakeTime: tomorrow) == rings)
        // Der Plan ist älter als der Wecker.
        #expect(text(.armed(next: ring), wakeTime: ring + 1800) == "Geplant für 07:30.")
        #expect(WakeDisplay(alarm: alarm, status: .armed(next: ring), watch: .ready).tonight(plan(ring, followsAlarm: false), now: evening, calendar: berlin) == nil)
    }

    @Test func leereUhr() {
        func text(_ status: WakeStatus, watch: WatchStatus = .ready, expiry: Date? = nil, now: Date? = nil) -> String? {
            WakeDisplay(alarm: alarm, status: status, watch: watch, expiry: expiry).emptyWatch(now: now ?? evening, calendar: berlin)
        }
        #expect(text(.armed(next: ring)) == "Ist deine Uhr leer, klingelt das iPhone morgen um 07:00.")
        // Nach „Ich bin wach“ und vor freien Tagen klingelt es am nächsten Morgen um 07:00 gerade nicht.
        #expect(text(.confirmed(ring, next: ring + 86_400), now: ring - 720) == "Ist deine Uhr leer, klingelt das iPhone morgen um 07:00.")
        #expect(text(.armed(next: ring + 5 * 86_400), now: at(lastDay.adding(2, calendar: berlin), 21)) == "Ist deine Uhr leer, klingelt das iPhone Montag um 07:00.")
        #expect(text(.armed(next: ring), watch: .noWatch) == nil && text(.armed(next: ring), expiry: ring - 60) == nil)
        #expect(text(.off) == nil && text(.denied) == nil && text(.notArmed) == nil)
    }

    @Test func nieKlingeltOhneGefuehrtenWecker() {
        let soon = ring - 3600, later = ring + 30 * 86_400
        let watches: [WatchStatus] = [.ready, .notOpened, .noWatch, .appMissing, .problem(.tooFar), .problem(.backgroundOff), .problem(.notApproved), .problem(.stuck), .problem(.other)]
        let states: [WakeStatus] = [.off, .denied, .notArmed, .armed(next: ring), .confirmed(ring, next: at(lastDay.adding(1, calendar: berlin), 7))]
        var once = alarm; once.weekdays = []; once.onceDay = lastDay
        let owns: [WakeDisplay.Own?] = [nil] + states.map { .init(alarm: alarm, status: $0) }
        var checked = 0
        for alarm in [alarm, once] { for watch in watches { for status in states { for expiry in [nil, soon, later] { for own in owns {
            let display = WakeDisplay(alarm: alarm, status: status, watch: watch, expiry: expiry, own: own)
            let state = display.state(now: evening, calendar: berlin)
            let places: [String?] = [display.card(now: evening, calendar: berlin).text, display.phone(now: evening, calendar: berlin)?.text,
                                     display.reassurance(now: evening, calendar: berlin), display.sleep(now: evening, calendar: berlin).text, display.settings(now: evening, calendar: berlin),
                                     display.tonight(plan(ring), now: evening, calendar: berlin)?.text, display.emptyWatch(now: evening, calendar: berlin),
                                     display.alert(now: evening, calendar: berlin).map { $0.title + ". " + $0.text }]
            if display.rings(now: evening, calendar: berlin) == nil {
                for text in places.compactMap({ $0 }) { #expect(!promises(text), "\(state): \(text)") }
            }
            // Die Uhr weckt auch dann, wenn dem iPhone die Erlaubnis fehlt. Läuft die App vorher ab, verspricht sie nichts.
            if let line = display.watchLine(now: evening, calendar: berlin) { #expect(promises(line.text) == (watch == .ready && expiry != soon), "\(state): \(line.text)") }
            let isBroken = [.denied, .notArmed, .expiring(ring)].contains(state)
            if own == nil { #expect((display.alert(now: evening, calendar: berlin) != nil) == isBroken) }
            if isBroken { #expect(display.card(now: evening, calendar: berlin).tone == .warn && display.sleep(now: evening, calendar: berlin).tone == .warn) }
            if let own {
                #expect(state == .off || state == .example)
                let real = WakeDisplay(alarm: own.alarm, status: own.status, watch: watch, expiry: expiry)
                if real.rings(now: evening, calendar: berlin) == nil { #expect(!promises(display.demo(now: evening, calendar: berlin)?.text ?? "")) }
                #expect(display.alert(now: evening, calendar: berlin) == real.alert(now: evening, calendar: berlin))
            }
            checked += 1
        } } } } }
        #expect(checked == 2 * 9 * 5 * 3 * 6)
        #expect(promises("Klingelt spätestens morgen um 07:00") && promises("Das iPhone klingelt trotzdem.") && !promises("Klingelt nicht. Die Erlaubnis fehlt."))
    }

    /// Je Zustand der Text jeder Stelle: Karte, iPhone, Schlafseite, Einstellungen.
    @Test func texteJeZustand() {
        func texts(_ status: WakeStatus, expiry: Date? = nil, own: WakeDisplay.Own? = nil, now: Date? = nil) -> [String?] {
            let display = WakeDisplay(alarm: alarm, status: status, watch: .ready, expiry: expiry, own: own), now = now ?? evening
            return [display.card(now: now, calendar: berlin).text, display.phone(now: now, calendar: berlin)?.text, display.sleep(now: now, calendar: berlin).text, display.settings(now: now, calendar: berlin)]
        }
        let backup = "Stell dir zur Sicherheit einen Wecker in der iPhone-App „Uhr“."
        #expect(texts(.off) == ["Aus", nil, "Aus", "Aus"])
        #expect(texts(.armed(next: ring)) == ["Morgen um 07:00, in 9 Std.", "Klingelt spätestens morgen um 07:00", "iPhone gestellt, Uhr bereit", "07:00, Mo bis Fr"])
        #expect(texts(.denied) == ["Klingelt nicht. Die Erlaubnis fehlt.", "Darf nicht klingeln. Erlaube Lichtstand Wecker in den iPhone-Einstellungen.", "Klingelt nicht, Erlaubnis fehlt", "Erlaubnis fehlt"])
        #expect(texts(.notArmed) == ["Nicht gestellt. Verlass dich nicht auf ihn.", backup, "Nicht gestellt", "Nicht gestellt"])
        #expect(texts(.armed(next: ring), expiry: ring - 60) == ["Klingelt vielleicht nicht. Lichtstand läuft vorher ab.", backup, "Klingelt vielleicht nicht, App läuft ab", "Klingelt vielleicht nicht, App läuft ab"])
        #expect(texts(.armed(next: ring), own: .init(alarm: alarm, status: .off)) == ["Nur ein Beispiel. Er klingelt nicht.", nil, "Beispiel, klingelt nicht", "Beispiel"])
        #expect(texts(.confirmed(ring, next: nil), now: ring - 900) == ["Für heute aus. Nächster Termin: morgen um 07:00.", "Für heute aus, du bist schon wach. Nächster Termin: morgen um 07:00.", "Für heute aus", "07:00, Mo bis Fr"])
        // Nach dem Termin, bevor neu abgeglichen wurde.
        #expect(texts(.armed(next: ring), now: ring + 60).first == "Morgen um 07:00, in 23 Std. 59 Min.")
    }

    /// Einmalig und bestätigt: Es gibt keinen Termin mehr, für den die Uhr bereit sein müsste.
    @Test func einmaligBestaetigtOhneUhrzeile() {
        var once = alarm; once.weekdays = []; once.onceDay = lastDay
        func line(_ status: WakeStatus) -> WakeLine? { WakeDisplay(alarm: once, status: status, watch: .notOpened).watchLine(now: ring - 900, calendar: berlin) }
        #expect(line(.confirmed(ring, next: nil)) == nil && line(.armed(next: ring))?.text.hasPrefix("Noch nicht bereit") == true)
    }

    @Test func freitagabend() {
        let friday = at(lastDay.adding(2, calendar: berlin), 21), display = WakeDisplay(alarm: alarm, status: .armed(next: friday), watch: .problem(.tooFar))
        #expect(display.phone(now: friday, calendar: berlin)?.text == "Klingelt spätestens Montag um 07:00" && display.sleepTitle(now: friday, calendar: berlin) == "Montag um 07:00")
        #expect(display.watchLine(now: friday, calendar: berlin)?.text.hasPrefix("Sonntagabend Lichtstand") == true)
        #expect(display.sleepTitle(now: evening, calendar: berlin) == "07:00")
    }

    /// Karte, Hinweis und Mitteilung nennen den Wochentag.
    @Test func ausfallNenntDenTag() {
        let friday = at(lastDay.adding(2, calendar: berlin), 21)
        func text(_ status: WakeStatus, _ now: Date) -> String? { WakeDisplay(alarm: alarm, status: status, watch: .ready).alert(now: now, calendar: berlin)?.text }
        #expect(text(.denied, evening)?.hasSuffix("sonst bleibt es Mittwoch um 07:00 still.") == true && text(.denied, friday)?.hasSuffix("sonst bleibt es Montag um 07:00 still.") == true)
        #expect(text(.notArmed, evening)?.hasPrefix("Verlass dich Mittwoch um 07:00 nicht auf ihn.") == true && text(.notArmed, friday)?.hasPrefix("Verlass dich Montag um 07:00 nicht auf ihn.") == true)
        let notice = WakeReport.notice(WakeDisplay(alarm: alarm, status: .notArmed, watch: .ready), isChecked: true, isBackground: true, told: nil, now: evening, calendar: berlin)
        guard case .send(let alert) = notice else { Issue.record("keine Mitteilung"); return }
        #expect(alert.text.hasPrefix("Verlass dich Mittwoch um 07:00 nicht auf ihn."))
    }

    /// Dienstag 22:00 gebaut, Mittwoch 00:30 gelesen: Was stehen bleibt, sagt auch dann noch das Richtige.
    @Test func stehenderTextStimmtNachMitternacht() {
        let built = at(lastDay.adding(-1, calendar: berlin), 22), read = at(lastDay, 0.5)
        for status in [WakeStatus.denied, .notArmed] {
            let display = WakeDisplay(alarm: alarm, status: status, watch: .ready)
            let text = display.alert(now: built, calendar: berlin)?.text
            #expect(text?.contains("Mittwoch um 07:00") == true && text == display.alert(now: read, calendar: berlin)?.text)
            // Über eine ganze Woche nie ein Wort, das um Mitternacht veraltet.
            for hour in 0..<(7 * 24) {
                let text = display.alert(now: built.addingTimeInterval(Double(hour) * 3600), calendar: berlin)?.text.lowercased() ?? "heute"
                #expect(!text.contains("heute") && !text.contains("morgen"))
            }
        }
        #expect(WakeText.lasting(ring, now: built, calendar: berlin) == WakeText.lasting(ring, now: read, calendar: berlin))
    }

    @Test func demoNenntDenEchtenWecker() {
        func text(_ status: WakeStatus) -> String? {
            WakeDisplay(alarm: alarm, status: .armed(next: ring), watch: .ready, own: .init(alarm: alarm, status: status)).demo(now: evening, calendar: berlin)?.text
        }
        let intro = "Du siehst ein Beispiel, es klingelt nicht."
        #expect(text(.off) == intro && text(.armed(next: ring)) == intro + " Dein eigener Wecker klingelt morgen um 07:00.")
        #expect(text(.denied) == intro + " Dein eigener Wecker für morgen um 07:00 ist nicht gestellt." && text(.notArmed) == text(.denied))
    }

    /// Uhr, die sich am Abend für 07:00 gestellt hat.
    private var readyMachine: WakeMachine {
        var machine = WakeMachine()
        _ = machine.handle(.appActive, alarm: alarm, isActive: true, now: evening, calendar: berlin)
        _ = machine.handle(.scheduled, alarm: alarm, isActive: true, now: evening, calendar: berlin)
        return machine
    }

    /// Kurz nach Mitternacht hat das Fenster gestern begonnen. Dann steht dort kein Datum mehr.
    @Test func offenesWeckfenster() {
        var early = WakeAlarm(); early.weekdays = Array(1...7); early.hour = 0; early.minute = 5; early.windowMinutes = 20
        early = early.armed(at: evening, calendar: berlin)
        let display = WakeDisplay(alarm: early, status: .armed(next: at(lastDay, 5.0 / 60)), watch: .ready), open = "Bereit. Weckt dich, sobald du dich bewegst."
        #expect(display.watchLine(now: evening, calendar: berlin)?.text == "Bereit. Weckt dich heute ab 23:45, wenn du dich bewegst.")
        #expect(display.watchLine(now: at(lastDay, 1.0 / 60), calendar: berlin)?.text == open)
        let watch = WatchWakeDisplay(wake: PhoneWake(alarm: alarm, isArmed: true, at: evening), machine: readyMachine)
        #expect(watch.watch(now: evening, calendar: berlin)?.text.hasPrefix("Bereit. Weckt dich morgen ab ") == true && watch.watch(now: ring - 180, calendar: berlin)?.text == open)
    }

    /// Die Rückmeldung bleibt offen, bis der Termin vorbei ist.
    @Test func rueckmeldungNachDemTermin() {
        func text(_ result: WakeOutcome.Result, _ now: Date) -> String? {
            WatchWakeDisplay(wake: PhoneWake(alarm: alarm, isArmed: true, at: evening), machine: WakeMachine(), outcome: WakeOutcome(WakeConfirmation(occurrence: ring, at: ring - 720), result)).note(now: now, calendar: berlin)?.text
        }
        let after = "Klingelt das iPhone noch, stoppe den Wecker dort."
        #expect(text(.notSent, ring - 60) == "Es klingelt heute um 07:00. Stell den Wecker dort aus.")
        #expect(text(.notSent, ring) == after)
        #expect(text(.unclear, ring - 60)?.hasPrefix("Unklar") == true && text(.unclear, ring) == after)
        // Hier zählt der Termin aus der Antwort des iPhones.
        #expect(text(.stays(ring + 1800), ring + 60) == "Heute um 07:30. Stell den Wecker dort aus." && text(.stays(ring + 1800), ring + 1800) == after)
    }

    @Test func gestellteUhrOhneIPhone() {
        func line(isArmed: Bool) -> WakeLine? { WatchWakeDisplay(wake: PhoneWake(alarm: alarm, isArmed: isArmed, at: evening), machine: readyMachine).watch(now: evening, calendar: berlin) }
        #expect(line(isArmed: true)?.tone == .good && promises(line(isArmed: true)?.text ?? ""))
        #expect(line(isArmed: false) == WakeLine("Die Uhr ist gestellt. Verlass dich nicht auf sie allein.", .hint))
    }

    @Test func uhrVersprichtNichtsOhneIPhone() {
        for isArmed in [true, false] { for skipped in [nil, ring] {
            var outcomes: [WakeOutcome?] = [nil]
            let confirmation = WakeConfirmation(occurrence: ring, at: ring - 900)
            for result in [WakeOutcome.Result.sending, .off, .stays(nil), .stays(ring), .notSent, .unclear, .morning] { outcomes.append(WakeOutcome(confirmation, result)) }
            for outcome in outcomes {
                let display = WatchWakeDisplay(wake: PhoneWake(alarm: alarm, isArmed: isArmed, skipped: skipped, at: evening), machine: WakeMachine(), outcome: outcome)
                let now = outcome == nil ? evening : ring - 890
                let isSafe = outcome?.result == .stays(ring) || (isArmed && (outcome?.result == .notSent || (outcome == nil && skipped == nil)))
                for text in [display.phone(now: now, calendar: berlin)?.text, display.note(now: now, calendar: berlin).map { "\($0.title). \($0.text ?? "")" }, display.watch(now: now, calendar: berlin)?.text] {
                    if !isSafe { #expect(!promises(text ?? ""), "\(String(describing: outcome?.result)): \(text ?? "")") }
                }
                if outcome == nil, !isArmed { #expect(display.phone(now: now, calendar: berlin)?.tone == .warn && !display.isExpected(now: now, calendar: berlin)) }
                if outcome == nil, isArmed { #expect(display.isExpected(now: now, calendar: berlin)) }
            }
        } }
    }
}
