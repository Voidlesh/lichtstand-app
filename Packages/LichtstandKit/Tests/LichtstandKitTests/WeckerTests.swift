import Foundation
import Testing
@testable import LichtstandKit

/// Wecker: Termine, Abgleich mit dem System, Bewegung und Ablauf auf der Uhr. `lastDay` ist Mittwoch, der 17.6.2026.
@Suite struct WeckerTests {
    private let monday = lastDay.adding(-2, calendar: berlin), tuesday = lastDay.adding(-1, calendar: berlin), friday = lastDay.adding(2, calendar: berlin)

    private func alarm(_ hour: Int = 7, _ minute: Int = 0, days: [Int] = [1, 2, 3, 4, 5, 6, 7], at changed: Date? = nil) -> WakeAlarm {
        var alarm = WakeAlarm(); alarm.hour = hour; alarm.minute = minute; alarm.weekdays = days
        return alarm.armed(at: changed ?? at(monday, 12), calendar: berlin)
    }
    private func weekly(_ day: Int, _ hour: Int = 7, _ minute: Int = 0) -> PhoneAlarm { PhoneAlarm(hour: hour, minute: minute, snoozes: true, rule: .weekly(day)) }
    private func wanted(_ alarm: WakeAlarm, _ confirmed: AcceptedWake? = nil, now: Date) -> [PhoneAlarm] {
        PhoneAlarm.wanted(alarm, confirmed: confirmed, now: now, calendar: berlin)
    }

    // MARK: Termine

    @Test func naechsterTermin() {
        let daily = alarm()
        #expect(daily.next(after: at(tuesday, 23), calendar: berlin) == at(lastDay, 7))
        #expect(daily.next(after: at(lastDay, 7), calendar: berlin) == at(lastDay.adding(1, calendar: berlin), 7))
        #expect(alarm(days: [1, 2, 3, 4, 5]).next(after: at(friday, 8), calendar: berlin) == at(DayKey(year: 2026, month: 6, day: 22), 7))
        #expect(alarm(0, 30, days: [3]).next(after: at(tuesday, 23.0 + 50.0 / 60), calendar: berlin) == at(lastDay, 0.5))
        #expect(daily.turnedOff(at: at(tuesday, 23)).next(after: at(tuesday, 23), calendar: berlin) == nil)
        #expect(WakeAlarm().next(after: at(tuesday, 23), calendar: berlin) == nil)
        // Nur ein Wochentag: genau zum Termin gefragt, kommt der in einer Woche.
        #expect(alarm(days: [3]).next(after: at(lastDay, 7), calendar: berlin) == at(lastDay.adding(7, calendar: berlin), 7))
    }

    @Test func einmalig() {
        let once = alarm(days: [], at: at(tuesday, 23))
        #expect(once.onceDay == lastDay)
        #expect(once.next(after: at(tuesday, 23), calendar: berlin) == at(lastDay, 7))
        #expect(once.next(after: at(lastDay, 7), calendar: berlin) == nil)
        #expect(alarm(days: [], at: at(tuesday, 6)).onceDay == tuesday)
        // Wochentage werden sortiert, Unsinn fällt weg, und ein alter Tag bleibt nicht hängen.
        var mixed = once; mixed.weekdays = [5, 1, 9, 5]
        let armed = mixed.armed(at: at(lastDay, 8), calendar: berlin)
        #expect(armed.weekdays == [1, 5] && armed.onceDay == nil)
    }

    @Test func zeitumstellung() throws {
        let night = alarm(2, 30), utc = ISO8601DateFormatter()
        let spring = DayKey(year: 2026, month: 3, day: 29), autumn = DayKey(year: 2026, month: 10, day: 25)
        #expect(night.occurrence(on: spring, calendar: berlin) == utc.date(from: "2026-03-29T01:00:00Z"))
        #expect(night.occurrence(on: autumn, calendar: berlin) == utc.date(from: "2026-10-25T00:30:00Z"))
        var newYork = berlin; newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(alarm().occurrence(on: lastDay, calendar: newYork) == utc.date(from: "2026-06-17T11:00:00Z"))
    }

    // MARK: Wecker beim System

    @Test func kennungen() {
        #expect(weekly(3).id == weekly(3).id)
        #expect(weekly(3).id.uuidString == "3B3FD351-C753-8182-A3EA-59C480D64E63")      // Ändert er sich, verliert die App ihre gestellten Wecker.
        let date = at(lastDay, 7)
        let all = [weekly(3), weekly(3, 7, 1), weekly(4), PhoneAlarm(hour: 7, minute: 0, snoozes: false, rule: .weekly(3)),
                   PhoneAlarm(hour: 7, minute: 0, snoozes: true, rule: .once(lastDay)), PhoneAlarm(hour: 7, minute: 0, snoozes: true, rule: .fixed(date))]
        #expect(Set(all.map(\.id)).count == all.count)
    }

    @Test func gewuenschteWecker() {
        let work = alarm(days: [1, 2, 3, 4, 5])
        let usual = [1, 2, 3, 4, 5].map { weekly($0) }
        #expect(wanted(work, now: at(tuesday, 22)) == usual)
        #expect(wanted(work.turnedOff(at: at(tuesday, 22)), now: at(tuesday, 22)).isEmpty)

        let done = AcceptedWake(occurrence: at(lastDay, 7), accepted: at(lastDay, 6.75))
        #expect(wanted(work, done, now: at(lastDay, 6.75)) == [weekly(1), weekly(2), weekly(3, 6, 43), weekly(4), weekly(5)])
        #expect(wanted(work, done, now: at(lastDay, 7)) == usual)
        // Bestätigung einer Zeit, die es nicht mehr gibt.
        #expect(wanted(work, AcceptedWake(occurrence: at(lastDay, 7.5), accepted: at(lastDay, 6.75)), now: at(lastDay, 6.75)) == usual)

        // Über Mitternacht liegt der Ersatz am Vortag.
        let late = AcceptedWake(occurrence: at(lastDay, 1.0 / 6), accepted: at(tuesday, 23.0 + 50.0 / 60))
        #expect(wanted(alarm(0, 10, days: [3]), late, now: late.accepted) == [weekly(2, 23, 48)])
    }

    @Test func einmaligUndSehrNah() {
        let once = alarm(days: [], at: at(tuesday, 23))
        #expect(wanted(once, now: at(tuesday, 23)).map(\.rule) == [.once(lastDay)])
        #expect(wanted(once, now: at(lastDay, 7)).isEmpty)
        #expect(wanted(once, AcceptedWake(occurrence: at(lastDay, 7), accepted: at(lastDay, 6.75)), now: at(lastDay, 6.75)).isEmpty)

        let justBefore = at(lastDay, 6.95), ring = at(lastDay, 7)      // drei Minuten vorher
        #expect(wanted(once, now: justBefore).map(\.rule) == [.fixed(ring)])
        #expect(wanted(alarm(days: [3]), now: justBefore).map(\.rule) == [.weekly(3), .fixed(ring)])
        #expect(wanted(alarm(days: [3]), now: ring).map(\.rule) == [.weekly(3)])
        // Schon länger gestellt: kein zweiter Wecker. Ein zusätzlicher bleibt bis zum Klingeln.
        func again(_ alarm: WakeAlarm, _ existing: [PhoneAlarm]) -> [PhoneAlarm.Rule] {
            PhoneAlarm.wanted(alarm, confirmed: nil, now: justBefore, existing: Dictionary(uniqueKeysWithValues: existing.map { ($0.id, .scheduled) }), calendar: berlin).map(\.rule)
        }
        let fixed = PhoneAlarm(hour: 7, minute: 0, snoozes: true, rule: .fixed(ring))
        #expect(again(alarm(days: [3]), [weekly(3)]) == [.weekly(3)] && again(alarm(days: [3]), [weekly(3), fixed]) == [.weekly(3), .fixed(ring)])
        #expect(again(once, [PhoneAlarm(hour: 7, minute: 0, snoozes: true, rule: .once(lastDay))]) == [.once(lastDay)] && again(once, [fixed]) == [.fixed(ring)])
        // Bestätigt: Auch der zusätzliche Wecker geht.
        let done = AcceptedWake(occurrence: ring, accepted: at(lastDay, 6.97))
        #expect(!wanted(alarm(days: [3], at: justBefore), done, now: at(lastDay, 6.97)).contains { $0.rule == .fixed(ring) })
    }

    @Test func abgleich() {
        let list = [weekly(1), weekly(2)], old = weekly(3)
        let none = PhoneAlarm.changes(wanted: list, existing: [list[0].id: .scheduled, list[1].id: .ringing], includingBusy: false)
        #expect(none.add.isEmpty && none.remove.isEmpty)
        let swap = PhoneAlarm.changes(wanted: list, existing: [list[0].id: .scheduled, old.id: .scheduled], includingBusy: false)
        #expect(swap.add == [list[1]] && swap.remove == [old.id])
        #expect(PhoneAlarm.changes(wanted: [], existing: [old.id: .snoozing], includingBusy: false).remove.isEmpty)
        #expect(PhoneAlarm.changes(wanted: [], existing: [old.id: .snoozing], includingBusy: true).remove == [old.id])
    }

    @Test func bestaetigungPruefen() {
        let daily = alarm(), ring = at(lastDay, 7)
        func verdict(_ minutes: Double, occurrence: Date? = nil, sent: Date? = nil, _ alarm: WakeAlarm? = nil) -> WakeVerdict {
            let now = ring.addingTimeInterval(minutes * 60)
            return WakeRules.verdict(WakeConfirmation(occurrence: occurrence ?? ring, at: sent ?? now), alarm: alarm ?? daily, now: now, calendar: berlin)
        }
        #expect(verdict(-31) == .ignore)
        #expect(verdict(-30) == .cancelNext(ring))
        #expect(verdict(-0.1) == .cancelNext(ring))
        #expect(verdict(0) == .stopRinging(ring))
        #expect(verdict(10) == .stopRinging(ring))
        #expect(verdict(11) == .ignore)
        // Nach 15 Sekunden ist die Bestätigung zu alt, vor und nach der Weckzeit.
        for minutes in [-10.0, 3] {
            let now = ring.addingTimeInterval(minutes * 60)
            #expect(verdict(minutes, sent: now.addingTimeInterval(-5)) != .ignore)
            #expect(verdict(minutes, sent: now.addingTimeInterval(-60)) == .ignore)
        }
        #expect(verdict(-10, sent: daily.changed.addingTimeInterval(-1)) == .ignore)
        #expect(verdict(-10, occurrence: at(lastDay, 7.25)) == .ignore)
        #expect(verdict(-10, daily.turnedOff(at: daily.changed)) == .ignore)
    }

    @Test func statusDerUhr() {
        let ring = at(lastDay, 7), ready = WatchReadiness(occurrence: ring, windowMinutes: 20, at: at(tuesday, 22))
        func status(_ r: WatchReadiness?, _ next: Date?, _ window: Int = 20, changed: Date? = nil) -> WatchStatus {
            var alarm = alarm(at: changed); alarm.windowMinutes = window
            return WakeRules.watchStatus(readiness: r, alarm: alarm, next: next)
        }
        #expect(status(ready, ring, changed: at(tuesday, 22.5)) == .notOpened)      // Meldung von vor der Änderung
        #expect(status(ready, ring) == .ready)
        #expect(status(nil, ring) == .notOpened && status(ready, nil) == .notOpened)
        #expect(status(ready, at(lastDay, 7.5)) == .notOpened && status(ready, ring, 10) == .notOpened)
        var broken = ready; broken.problem = .backgroundOff
        #expect(status(broken, ring) == .problem(.backgroundOff) && status(broken, at(lastDay, 7.5)) == .notOpened)
    }

    // MARK: Bewegung

    /// 15 Sekunden bei 50 Hz, Ruhelage −1 g.
    private func count(_ g: Double, hertz: Double = 6, seconds: Range<Int> = 5..<6) -> Double? {
        var counter = MotionCounter(), result: Double?
        for i in 0..<750 {
            let start = seconds.lowerBound * 50
            let wave = i >= start && i < seconds.upperBound * 50 ? g * sin(2 * Double.pi * hertz * Double(i - start) / 50) : 0
            result = counter.add(-1 + wave) ?? result
        }
        return result
    }

    @Test func bewegungZaehlen() throws {
        #expect(count(0) == 0)
        let strong = try #require(count(0.5)), weak = try #require(count(0.2))
        #expect(abs(strong - 55.26) < 0.1)
        #expect(abs(weak - 15.35) < 0.1)
        #expect(count(0.1) == 0)
        #expect(count(0.5, hertz: 0.3, seconds: 0..<15) == 0)      // langsames Drehen ist kein Ruck
    }

    @Test func wachErkennen() throws {
        func detect(_ counts: [Double]) -> [Bool] { var detector = WakeDetector(); return counts.map { detector.add($0) } }
        #expect(detect([10]) == [false] && detect([10.1]) == [true])
        #expect(detect([9.9, 9.9]) == [false, true])
        let strong = try #require(count(0.5)), weak = try #require(count(0.2))
        #expect(detect([strong]) == [true] && detect([weak]) == [true])
        #expect(!detect(Array(repeating: 0, count: 40)).contains(true))
        #expect(detect(Array(repeating: 0, count: 30) + [15]).last == true)
    }

    // MARK: Ablauf auf der Uhr

    /// Uhr am Dienstagabend, bereit für Mittwoch 07:00.
    private func ready(_ alarm: WakeAlarm) -> WakeMachine {
        var machine = WakeMachine()
        _ = machine.handle(.appActive, alarm: alarm, isActive: true, now: at(tuesday, 22), calendar: berlin)
        _ = machine.handle(.scheduled, alarm: alarm, isActive: true, now: at(tuesday, 22), calendar: berlin)
        return machine
    }
    private func step(_ machine: inout WakeMachine, _ event: WakeMachine.Event, _ alarm: WakeAlarm?, _ hour: Double, active: Bool = false) -> [WakeMachine.Command] {
        machine.handle(event, alarm: alarm, isActive: active, now: at(lastDay, hour), calendar: berlin)
    }
    private var ticket: WakeTicket { WakeTicket(occurrence: at(lastDay, 7), windowMinutes: 20) }
    private let open = 6.0 + 40.0 / 60

    @Test func stellen() {
        let daily = alarm(), evening = at(tuesday, 22)
        var machine = WakeMachine()
        #expect(machine.handle(.alarmChanged, alarm: daily, isActive: false, now: evening, calendar: berlin).isEmpty && machine.phase == .idle)
        #expect(machine.handle(.appActive, alarm: daily, isActive: true, now: evening, calendar: berlin) == [.schedule(at: at(lastDay, open))])
        #expect(machine.phase == .planned(ticket))
        #expect(machine.handle(.scheduled, alarm: daily, isActive: true, now: evening, calendar: berlin)
            == [.report(WatchReadiness(occurrence: at(lastDay, 7), windowMinutes: 20, at: evening))])
        #expect(machine.handle(.appActive, alarm: daily, isActive: true, now: evening, calendar: berlin).isEmpty)
        // Aus und wieder an, die Sitzung passt noch: neu melden, auch im Hintergrund.
        let again = daily.armed(at: at(tuesday, 22.5), calendar: berlin)
        #expect(machine.handle(.alarmChanged, alarm: again, isActive: false, now: at(tuesday, 22.5), calendar: berlin)
            == [.report(WatchReadiness(occurrence: at(lastDay, 7), windowMinutes: 20, at: at(tuesday, 22.5)))])
        // Geändert, aber die App ist nicht offen: nichts möglich. Offen: neu stellen.
        let later = alarm(8, at: evening), old = machine
        #expect(machine.handle(.alarmChanged, alarm: later, isActive: false, now: evening, calendar: berlin).isEmpty && machine == old)
        #expect(machine.handle(.alarmChanged, alarm: later, isActive: true, now: evening, calendar: berlin) == [.cancelSession, .schedule(at: at(lastDay, 7.0 + 40.0 / 60))])
        #expect(machine.handle(.alarmChanged, alarm: later.turnedOff(at: evening), isActive: true, now: evening, calendar: berlin) == [.cancelSession])
        #expect(machine.phase == .idle)
        // Mitten im Fenster gestellt: gleich beginnen. Unter zwei Minuten: erst der nächste Tag.
        var soon = WakeMachine()
        #expect(step(&soon, .appActive, daily, 6.9, active: true) == [.schedule(at: at(lastDay, 6.9).addingTimeInterval(10))])
        soon = WakeMachine()
        _ = step(&soon, .appActive, daily, 6.98, active: true)
        #expect(soon.phase == .planned(WakeTicket(occurrence: at(lastDay.adding(1, calendar: berlin), 7), windowMinutes: 20)))
    }

    @Test func zuWeitOderAbgelehnt() {
        let work = alarm(days: [1]), now = at(lastDay, 12)
        var machine = WakeMachine()
        let commands = machine.handle(.appActive, alarm: work, isActive: true, now: now, calendar: berlin)
        #expect(commands == [.report(WatchReadiness(occurrence: at(lastDay.adding(5, calendar: berlin), 7), windowMinutes: 20, problem: .tooFar, at: now))])
        #expect(machine.phase == .idle && machine.problem == .tooFar)

        let daily = alarm()
        machine = ready(daily)
        #expect(machine.handle(.refused(.backgroundOff), alarm: daily, isActive: true, now: at(tuesday, 22), calendar: berlin)
            == [.report(WatchReadiness(occurrence: at(lastDay, 7), windowMinutes: 20, problem: .backgroundOff, at: at(tuesday, 22)))])
        #expect(machine.phase == .idle && machine.problem == .backgroundOff)
        // Beim nächsten Öffnen ein neuer Versuch, danach ist das Problem vergessen.
        #expect(!step(&machine, .appActive, daily, 5, active: true).isEmpty)
        _ = step(&machine, .scheduled, daily, 5, active: true)
        #expect(machine.problem == nil)
    }

    @Test func bewegungWeckt() {
        let daily = alarm()
        var machine = ready(daily)
        #expect(step(&machine, .sessionStarted, daily, open) == [.startSensor] && machine.phase == .listening(ticket))
        #expect(step(&machine, .tick, daily, 6.8).isEmpty)
        #expect(step(&machine, .movement, daily, 6.8) == [.stopSensor, .ring] && machine.phase == .ringing(ticket))
        #expect(step(&machine, .movement, daily, 6.81).isEmpty)
        let done = WakeConfirmation(occurrence: at(lastDay, 7), at: at(lastDay, 6.82)), tomorrow = lastDay.adding(1, calendar: berlin)
        #expect(step(&machine, .confirm, daily, 6.82, active: true) == [.cancelSession, .confirm(done), .schedule(at: at(tomorrow, open))])
        #expect(machine.confirmed == done && machine.phase == .planned(WakeTicket(occurrence: at(tomorrow, 7), windowMinutes: 20)))
    }

    @Test func ohneBewegungKurzVorher() {
        let daily = alarm()
        var machine = ready(daily)
        _ = step(&machine, .sessionStarted, daily, open)
        #expect(step(&machine, .tick, daily, 6.98).isEmpty)
        #expect(step(&machine, .tick, daily, 6.0 + 59.0 / 60) == [.stopSensor, .ring])
        // Niemand reagiert: Die Sitzung endet, es gibt keine Bestätigung.
        #expect(step(&machine, .sessionEnded, daily, 7.08) == [.stopSensor])
        #expect(machine.phase == .idle && machine.confirmed == nil)
    }

    @Test func wachVorDemKlingeln() {
        let daily = alarm()
        var machine = ready(daily)
        _ = step(&machine, .sessionStarted, daily, open)
        let done = WakeConfirmation(occurrence: at(lastDay, 7), at: at(lastDay, 6.7))
        #expect(step(&machine, .confirm, daily, 6.7) == [.stopSensor, .chirp, .cancelSession, .confirm(done)] && machine.phase == .idle)
        // Derselbe Termin wird nicht noch einmal gestellt, außer der Wecker wird danach neu gestellt.
        #expect(machine.target(daily, now: at(lastDay, 6.71), calendar: berlin)?.occurrence == at(lastDay.adding(1, calendar: berlin), 7))
        let again = daily.armed(at: at(lastDay, 6.75), calendar: berlin)
        #expect(machine.target(again, now: at(lastDay, 6.75), calendar: berlin)?.occurrence == at(lastDay, 7))
    }

    @Test func weiterschlafen() {
        let daily = alarm()
        var machine = ready(daily)
        _ = step(&machine, .sessionStarted, daily, open); _ = step(&machine, .movement, daily, 6.7)
        #expect(step(&machine, .sleepOn, daily, 6.7, active: true) == [.cancelSession, .schedule(at: at(lastDay, 7))])
        let last = WakeTicket(occurrence: at(lastDay, 7), windowMinutes: 0)
        #expect(machine.phase == .planned(last) && machine.confirmed == nil)
        #expect(step(&machine, .scheduled, daily, 6.7, active: true).isEmpty)
        #expect(step(&machine, .appActive, daily, 6.75, active: true).isEmpty && machine.phase == .planned(last))
        #expect(step(&machine, .sessionStarted, daily, 7) == [.ring] && machine.phase == .ringing(last))
        #expect(step(&machine, .sleepOn, daily, 7.01, active: true) == [.cancelSession] && machine.phase == .idle && machine.confirmed == nil)
    }

    @Test func geaenderterWeckerBeiAlterSitzung() {
        let daily = alarm(), changed = at(tuesday, 23)
        var machine = ready(daily)
        let soon = alarm(6, 50, at: changed)
        #expect(step(&machine, .sessionStarted, soon, open) == [.startSensor])
        #expect(machine.phase == .listening(WakeTicket(occurrence: at(lastDay, 6.0 + 50.0 / 60), windowMinutes: 20)))
        machine = ready(daily)
        let later = alarm(9, 40, at: changed)
        #expect(step(&machine, .sessionStarted, later, open).isEmpty && machine.phase == .idle)
        #expect(step(&machine, .tick, later, 7).isEmpty)
        // Während die Uhr schon auf Bewegung achtet.
        machine = ready(daily)
        _ = step(&machine, .sessionStarted, daily, open)
        #expect(step(&machine, .alarmChanged, daily, 6.7).isEmpty)
        #expect(step(&machine, .alarmChanged, soon, 6.7) == [.startSensor])
        #expect(step(&machine, .alarmChanged, later, 6.7) == [.stopSensor] && machine.phase == .idle)
    }

    @Test func neustartMittenInDerSitzung() throws {
        let daily = alarm()
        var machine = ready(daily)
        // Datei mit dem Wecker unlesbar: Der gemerkte Termin gilt.
        #expect(step(&machine, .sessionStarted, nil, open) == [.startSensor] && machine.phase == .listening(ticket))
        machine = try JSONDecoder().decode(WakeMachine.self, from: JSONEncoder().encode(machine))
        #expect(step(&machine, .sessionStarted, daily, 6.7) == [.startSensor] && machine.phase == .listening(ticket))
        _ = step(&machine, .movement, daily, 6.75)
        machine = try JSONDecoder().decode(WakeMachine.self, from: JSONEncoder().encode(machine))
        #expect(step(&machine, .sessionStarted, daily, 6.8) == [.ring])
        #expect(step(&machine, .sessionEnded, daily, 7.08, active: true).first == .stopSensor)
        #expect(machine.phase != .idle)
        var idle = WakeMachine()
        #expect(step(&idle, .sessionStarted, nil, open).isEmpty && idle.phase == .idle)
        #expect(step(&idle, .sessionStarted, daily, open) == [.startSensor])
    }

    /// Das Wichtigste: Ohne „Ich bin wach“ behält das iPhone den Termin, egal was auf der Uhr passiert.
    @Test func ohneBestaetigungKlingeltDasIPhone() {
        let events: [WakeMachine.Event] = [.alarmChanged, .appActive, .scheduled, .refused(.stuck), .sessionStarted, .movement, .tick, .confirm, .sleepOn, .sessionEnded]
        let daily = alarm(), ring = at(lastDay, 7)
        let usual = Dictionary(uniqueKeysWithValues: (1...7).map { (weekly($0).id, PhoneAlarm.State.scheduled) })      // längst gestellt
        var checked = 0
        func follow(_ machine: WakeMachine, _ accepted: AcceptedWake?, depth: Int, didConfirm: Bool) {
            let now = at(lastDay, 6.7).addingTimeInterval(Double(4 - depth) * 240)
            let list = PhoneAlarm.wanted(daily, confirmed: accepted, now: now, existing: usual, calendar: berlin)
            if !didConfirm {
                checked += 1
                #expect(list.contains(weekly(3)) && machine.confirmed == nil)
            }
            #expect(list.count == 7)      // Jeder Wochentag bleibt besetzt, auch nach der Bestätigung.
            guard depth > 0 else { return }
            for (index, event) in events.enumerated() {
                var next = machine, taken = accepted
                for command in next.handle(event, alarm: daily, isActive: true, now: now, calendar: berlin) {
                    if case .confirm(let c) = command, WakeRules.verdict(c, alarm: daily, now: now, calendar: berlin) == .cancelNext(ring) {
                        taken = AcceptedWake(occurrence: ring, accepted: now)
                    }
                }
                #expect(index == 7 || taken == accepted)
                follow(next, taken, depth: depth - 1, didConfirm: didConfirm || index == 7)
            }
        }
        follow(WakeMachine(), nil, depth: 4, didConfirm: false)
        follow(ready(daily), nil, depth: 4, didConfirm: false)
        #expect(checked == 2 * (1 + 9 + 81 + 729 + 6561))
    }

    // MARK: Rechnung, Ablage, Texte

    @Test func bettzeitFolgtDemWecker() throws {
        let records = history(40), now = at(lastDay, 22)
        func output(_ alarm: WakeAlarm?) -> EngineOutput {
            Engine.run(EngineInput(records: records, profile: adult, wakeAlarm: alarm), now: now, calendar: berlin)
        }
        let plain = output(nil), usual = try #require(plain.days[lastDay]?.sleep?.tonight), next = lastDay.adding(1, calendar: berlin)
        let early = output(alarm(6, 30)), plan = try #require(early.days[lastDay]?.sleep?.tonight)
        #expect(plan.wakeTime == at(next, 6.5) && plan.followsAlarm && plan.reasons == usual.reasons)
        #expect(plan.bedtime == usual.bedtime.addingTimeInterval(plan.wakeTime.timeIntervalSince(usual.wakeTime)) && plan.needMinutes == usual.needMinutes)
        for other in [alarm(15), alarm(6, 30, days: [1]), alarm(6, 30).turnedOff(at: now)] {
            let same = try #require(output(other).days[lastDay]?.sleep?.tonight)
            #expect(same.wakeTime == usual.wakeTime && same.reasons == usual.reasons && !same.followsAlarm)
        }
        #expect(early.days[tuesday]?.sleep?.tonight.wakeTime == plain.days[tuesday]?.sleep?.tonight.wakeTime)
    }

    /// Zu Hinweisen kann man den Assistenten fragen: Nach einer kurzen Nacht verraten sie die Weckzeit nicht, auch nicht über die Schlafenszeit.
    @Test func hinweiseOhneWeckzeit() {
        let records = history(40) { if $0 == 0 { $1.sleep = sleep(until: at($1.day, 7), hours: 5) } }
        func hint(_ alarm: WakeAlarm?) -> String? {
            Engine.run(EngineInput(records: records, profile: adult, wakeAlarm: alarm), now: at(lastDay, 18), calendar: berlin).days[lastDay]?.briefings.first { $0.topic == .sleep }?.text
        }
        #expect(hint(nil)?.contains("Mit Licht aus um") == true)
        #expect(hint(alarm(6, 30))?.contains("Heute Nacht brauchst du") == true && hint(alarm(6, 30)) == hint(alarm(6, 7)))
    }

    @Test func ablage() throws {
        let empty = try JSONDecoder().decode(WakeAlarm.self, from: Data("{}".utf8))
        #expect(empty == WakeAlarm() && empty.isUntouched)
        let saved = alarm(days: [], at: at(tuesday, 23))
        #expect(try JSONDecoder().decode(WakeAlarm.self, from: JSONEncoder().encode(saved)) == saved)

        // Ein Stand von Version 1.0 kennt den Wecker nicht.
        let state = PhoneState(snapshot: Snapshot(day: lastDay), routines: [], exercises: [], maxHeartRate: 190)
        let data = try JSONEncoder().encode(state)
        #expect(!String(decoding: data, as: UTF8.self).contains("wake\""))
        #expect(try JSONDecoder().decode(PhoneState.self, from: data).wake == nil)

        #expect(WakeAlarm.newer(saved, saved.turnedOff(at: at(lastDay, 0))).isOn == false)
        #expect(WakeAlarm.newer(saved, WakeAlarm()) == saved)
    }

    @Test func demoModusLaesstDenEchtenWeckerInRuhe() {
        var data = UserData()
        data.change(\.settings) { $0.demoMode = true }
        data.show(sample: UserCollections(demo: DemoData.make(days: 20, now: at(lastDay, 19), calendar: berlin)), for: lastDay)
        let sample = data.shown.wakeAlarm, own = alarm(6, 30)
        #expect(sample.isOn && sample.weekdays.count == 7)
        data.adopt(own)
        #expect(data.own.wakeAlarm == own && data.shown.wakeAlarm == sample)
        data.change(\.wakeAlarm) { $0.hour = 9 }
        #expect(data.own.wakeAlarm == own && data.shown.wakeAlarm.hour == 9)
    }

    @Test func ablaufDesProfils() {
        func date(_ text: String) -> Date? { ProfileExpiry.date(in: Data([0x30, 0x82, 0xFF]) + Data(text.utf8)) }
        let good = "<key>CreationDate</key><date>2026-12-23T13:00:00Z</date>\n<key>ExpirationDate</key>\n\t<date>2026-12-30T13:00:00Z</date>"
        #expect(date(good) == ISO8601DateFormatter().date(from: "2026-12-30T13:00:00Z"))
        #expect(date("<key>Name</key><string>x</string>") == nil)
        #expect(date("<key>ExpirationDate</key><date>bald</date>") == nil && date("<key>ExpirationDate</key><date>2026") == nil)
        #expect(date("<key>ExpirationDate</key><string>x</string><key>A</key><date>2026-12-30T13:00:00Z</date>") == nil)
    }

    @Test func texte() {
        #expect([[], [1, 2, 3, 4, 5, 6, 7], [1, 2, 3, 4, 5], [1, 2, 3, 4, 5, 6], [6, 7], [1, 2], [5, 1, 3]].map(WakeText.days) == ["Einmalig", "Jeden Tag", "Mo bis Fr", "Mo bis Sa", "Sa und So", "Mo, Di", "Mo, Mi, Fr"])
        #expect([[], [1, 2, 3, 4, 5, 6, 7], [1, 2, 3, 4, 5]].map(WakeText.daysInSentence) == ["einmalig", "jeden Tag", "Mo bis Fr"])
        let now = at(lastDay, 6)
        func moment(_ days: Int) -> String { WakeText.moment(at(lastDay.adding(days, calendar: berlin), 7), now: now, calendar: berlin) }
        #expect(moment(0) == "Heute um 07:00" && moment(1) == "Morgen um 07:00")
        #expect(moment(5) == "Montag um 07:00" && moment(6) == "Dienstag um 07:00" && moment(7) == "Mi., 24. Juni um 07:00")
        func evening(_ days: Int) -> String { WakeText.evening(before: at(lastDay.adding(days, calendar: berlin), 7), now: now, calendar: berlin) }
        #expect(evening(1) == "Heute Abend" && evening(2) == "Morgen Abend" && evening(5) == "Sonntagabend" && evening(9) == "Am Abend des 25. Juni")
        #expect(WakeText.distance(to: at(lastDay, 14.0 + 1.0 / 3), now: now) == "in 8 Std. 20 Min.")
        #expect(WakeText.distance(to: now.addingTimeInterval(61), now: now) == "in 2 Min.")
        #expect(WakeText.distance(to: now.addingTimeInterval(86_400), now: now) == "in 1 Tag")
        #expect(WakeText.distance(to: now.addingTimeInterval(2 * 86_400 + 3 * 3600), now: now) == "in 2 Tagen 3 Std.")
        #expect(WakeText.bareTime(alarm(6, 5)) == "06:05")
        #expect([(7, 0), (0, 20), (0, 5)].map { WakeText.window(alarm($0.0, $0.1)) } == ["Die Uhr darf dich ab 06:40 wecken.", "Die Uhr darf dich ab 00:00 wecken.", "Die Uhr darf dich ab 23:45 am Vorabend wecken."])
    }
}
