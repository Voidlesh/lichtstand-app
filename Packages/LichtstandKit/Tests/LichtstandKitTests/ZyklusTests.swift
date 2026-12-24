import Foundation
import Testing
@testable import LichtstandKit

/// Zyklus: Perioden, Spanne, Zustand, Hälften und Schreibaufträge. Heute ist überall `lastDay` (17.6.2026).
@Suite struct ZyklusRechnungTests {
    private func day(_ d: Int, _ m: Int, _ y: Int = 2026) -> DayKey { DayKey(year: y, month: m, day: d) }
    private func shifted(_ day: DayKey, _ by: Int) -> DayKey { DayKey(number: day.number + by) }

    /// Perioden mit `days` Tagen ab jedem Beginn.
    private func marks(_ starts: [DayKey], days: Int = 5) -> [DayKey: CycleMark] {
        var marks: [DayKey: CycleMark] = [:]
        for start in starts { for offset in 0..<days where shifted(start, offset) <= lastDay { marks[shifted(start, offset)] = .medium } }
        return marks
    }

    /// Beginne rückwärts aus den Längen (alt → neu) und dem Zyklustag heute.
    private func starts(_ lengths: [Int], day: Int) -> [DayKey] {
        var result = [shifted(lastDay, 1 - day)]
        for length in lengths.reversed() { result.insert(shifted(result[0], -length), at: 0) }
        return result
    }

    private func report(_ lengths: [Int], day: Int = 10, pauses: [CyclePause] = [], estimates: Bool = true) -> CycleReport {
        CycleModel.report(CycleData(own: marks(starts(lengths, day: day)), pauses: pauses), records: [:], today: lastDay, estimates: estimates)
    }

    private func report(starting starts: [DayKey], pauses: [CyclePause] = []) -> CycleReport {
        CycleModel.report(CycleData(own: marks(starts), pauses: pauses), records: [:], today: lastDay, estimates: true)
    }

    private func estimated(_ length: Int, _ earliest: DayKey, _ likely: DayKey, _ latest: DayKey) -> CycleReport.State {
        .estimated(CycleEstimate(length: length, earliest: earliest, likely: likely, latest: latest))
    }

    @Test func spannen() {
        #expect(report([28, 28, 28]).state == estimated(28, day(2, 7), day(6, 7), day(10, 7)))
        #expect(report([28, 30, 29, 31]).state == estimated(30, day(5, 7), day(8, 7), day(11, 7)))
        // Unterschied genau 9 Tage
        #expect(report([24, 33, 28]).state == estimated(28, day(2, 7), day(6, 7), day(11, 7)))
        #expect(report([24, 28, 38, 30]).state == .irregular(shortest: 24, longest: 38))
    }

    @Test func beispiel() {
        let data = CycleData().applying(DemoCycle.entries(today: lastDay))
        let report = CycleModel.report(data, records: [:], today: lastDay, estimates: true)
        #expect(report.state == estimated(29, day(24, 6), day(26, 6), day(28, 6)))
        #expect(report.cycleDay(lastDay) == 21 && report.phase(lastDay) == .second)
        #expect(report.cycles.compactMap(\.length) == [29, 27, 30, 28, 31, 28])
        #expect(data.own.values.filter { $0 == .spotting }.count == 1)
    }

    @Test func wasNichtZaehlt() {
        let forgotten = report([28, 29, 56, 28])
        #expect(forgotten.cycles.first { $0.length == 56 }?.use == .gap)
        #expect(forgotten.state == estimated(28, day(2, 7), day(6, 7), day(10, 7)))
        // Zu wenige übrig, um eine Lücke anzunehmen
        #expect(report([28, 56, 28]).state == .irregular(shortest: 28, longest: 56))
        let long = report([28, 28, 70, 28])
        #expect(long.cycles.first { $0.length == 70 }?.use == .tooLong && long.estimate?.length == 28)
        let old = report([40, 40, 28, 29, 28, 29, 28, 29])
        #expect(old.cycles.filter { $0.length == 40 }.allSatisfy { $0.use == .older })
        #expect(old.state == estimated(29, day(5, 7), day(7, 7), day(9, 7)))
        // Älter als ein Jahr
        let yearOld = report([28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28])
        #expect(yearOld.cycles.first?.use == .older)
    }

    @Test func zustaende() {
        #expect(report([28, 29]).state == .collecting(missing: 1))
        #expect(report([], day: 3).state == .collecting(missing: 3))
        #expect(CycleModel.report(CycleData(), records: [:], today: lastDay, estimates: true).state == .empty)
        #expect(report([28, 28, 28], day: 33).estimate != nil)
        if case .estimated = report([28, 28, 28], day: 33).state {} else { Issue.record("Tag 33 ist noch in der Spanne") }
        for number in [34, 60] {
            if case .late = report([28, 28, 28], day: number).state {} else { Issue.record("Tag \(number) ist zu spät") }
        }
        #expect(report([28, 28, 28], day: 61).state == .stale(day: 61))
    }

    @Test func phasen() {
        let report = report([28, 28, 28])
        #expect(report.phase(day(17, 6)) == .first && report.phase(day(18, 6)) == .first)
        #expect(report.phase(day(19, 6)) == .middle && report.phase(day(25, 6)) == .middle)
        #expect(report.phase(day(26, 6)) == .second && report.phase(day(6, 7)) == nil)
        #expect(report.phase(day(21, 5)) == .first && report.cycleDay(day(21, 5)) == 11)
        #expect(report.phase(day(1, 6)) == .second && report.phase(day(8, 6)) == .period)
        #expect(report.cycleDay(shifted(lastDay, 1)) == nil && report.cycleDay(shifted(lastDay, -200)) == nil)
    }

    @Test func eintraegeInnerhalbEinesZyklus() {
        var data = CycleData(own: marks(starts([28, 28, 28], day: 10)))
        let base = CycleModel.report(data, records: [:], today: lastDay, estimates: true)
        // 8 Tage nach dem Beginn: kein neuer Zyklus
        data.own[day(16, 6)] = .light
        let later = CycleModel.report(data, records: [:], today: lastDay, estimates: true)
        #expect(later.cycles == base.cycles && later.state == base.state)
        data.own[day(16, 6)] = .spotting
        let spotting = CycleModel.report(data, records: [:], today: lastDay, estimates: true)
        #expect(spotting.cycles == base.cycles && spotting.state == base.state && spotting.marks != base.marks)
        #expect(spotting.phase(day(16, 6)) == base.phase(day(16, 6)))
        // Zwei oder drei leere Tage gehören zur selben Periode
        for gap in [2, 3] {
            let group: [DayKey: CycleMark] = [day(1, 6): .medium, shifted(day(1, 6), gap + 1): .light]
            let cycles = CycleModel.report(CycleData(own: group), records: [:], today: lastDay, estimates: true).cycles
            #expect(cycles.count == 1 && cycles[0].periodDays == (gap == 2 ? 4 : 1), "\(gap)")
        }
        // Einträge in der Zukunft zählen nicht
        #expect(CycleModel.report(CycleData(own: [shifted(lastDay, 3): .medium]), records: [:], today: lastDay, estimates: true).state == .empty)
    }

    @Test func pausen() {
        let before = [day(25, 3, 2025), day(22, 4, 2025), day(20, 5, 2025), day(17, 6, 2025)]
        let after = [day(13, 4), day(11, 5), day(8, 6)]
        let pause = CyclePause(start: day(7, 7, 2025), end: day(24, 3))
        #expect(report(starting: before + after, pauses: [pause]).state == .collecting(missing: 1))
        let earlier = CyclePause(start: day(7, 7, 2025), end: day(24, 2))
        #expect(report(starting: before + [day(16, 3)] + after, pauses: [earlier]).estimate?.length == 28)
        #expect(report(starting: before, pauses: [pause]).state == .collecting(missing: 3))
        let open = report([28, 28, 28], pauses: [CyclePause(start: day(1, 6), end: nil)])
        #expect(open.state == .paused && open.cycleDay(lastDay) == nil && open.phase(lastDay) == nil)
    }

    @Test func ausgeschaltet() {
        let report = report([28, 28, 28], estimates: false)
        #expect(report.state == .off && report.cycleDay(lastDay) == 10)
        #expect(report.phase(lastDay) == nil && report.phase(day(1, 6)) == nil && report.phase(day(8, 6)) == .period)
    }

    @Test func schreiben() {
        var data = CycleData(own: [day(10, 6): .medium, day(11, 6): .medium])
        #expect(CycleModel.writes(CycleEntry(day: day(9, 6), mark: .light), in: data, today: day(30, 6))
            == [CycleWrite(day: day(9, 6), mark: .light, startsPeriod: true), CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: false)])
        data.own[day(9, 6)] = .light
        #expect(CycleModel.writes(CycleEntry(day: day(9, 6), mark: nil), in: data, today: day(30, 6))
            == [CycleWrite(day: day(9, 6), mark: nil, startsPeriod: false), CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: true)])
        let foreign = CycleData(other: [day(9, 6): .medium])
        #expect(CycleModel.writes(CycleEntry(day: day(10, 6), mark: .medium), in: foreign, today: day(30, 6))
            == [CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: false)])
        let own = CycleData(own: [day(10, 6): .medium])
        #expect(CycleModel.writes(CycleEntry(day: day(1, 6), mark: .medium), in: own, today: day(30, 6))
            == [CycleWrite(day: day(1, 6), mark: .medium, startsPeriod: true), CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: false)])
    }

    @Test func kalendertage() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        var losAngeles = berlin; losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        var japan = berlin; japan.timeZone = tokyo
        // Zeitumstellung: 23 Stunden
        #expect(CycleModel.days(from: day(29, 3).start(berlin), to: day(30, 3).start(berlin), timeZone: nil, calendar: berlin) == [day(29, 3)])
        #expect(CycleModel.days(from: at(day(28, 3), 12), to: at(day(31, 3), 12), timeZone: nil, calendar: berlin).count == 4)
        let noon = day(17, 6).start(japan).addingTimeInterval(43_200)
        #expect(CycleModel.days(from: noon, to: noon, timeZone: tokyo, calendar: losAngeles) == [day(17, 6)])
        #expect(CycleModel.days(from: noon, to: noon, timeZone: nil, calendar: losAngeles) == [day(16, 6)])
        #expect(CycleModel.days(from: noon, to: noon.addingTimeInterval(90 * 86_400), timeZone: nil, calendar: berlin).count == 30)
    }

    @Test func vergleichDerHaelften() {
        let starts = starts([28, 28, 28], day: 10)
        var records: [DayKey: DayRecord] = [:]
        for start in starts.dropLast() {
            for offset in 0..<28 {
                let key = shifted(start, offset)
                var record = DayRecord(day: key)
                let late = 28 - offset <= 10
                record.wristTemperature = late ? 35.8 : 35.5; record.restingHeartRate = late ? 56 : 54; record.overnightHRV = late ? 55 : 60
                records[key] = record
            }
        }
        let data = CycleData(own: marks(starts))
        let found = CycleModel.report(data, records: records, today: lastDay, estimates: true).comparison
        #expect(found.map(\.kind) == [.wristTemperature, .restingHeartRate, .hrv] && found.allSatisfy { $0.cycles == 3 })
        for (value, expected) in zip(found.map(\.difference), [0.3, 2, -5]) { #expect(abs(value - expected) < 0.001) }
        #expect(CycleModel.report(data, records: records, today: lastDay, estimates: false).comparison.isEmpty)
        let one = records.filter { $0.key >= starts[2] }
        #expect(CycleModel.report(data, records: one, today: lastDay, estimates: true).comparison.isEmpty)
    }

    @Test func erklaerung() {
        func vital(_ kind: VitalReport.Kind, _ value: Double) -> VitalReport {
            VitalReport(kind: kind, name: "", unit: "", value: value, low: 10, high: 20, standing: .okay, history: [])
        }
        let vitals = [vital(.hrv, 8), vital(.restingHeartRate, 22), vital(.wristTemperature, 21), vital(.respiratoryRate, 30)]
        #expect(CycleModel.explained(vitals, phase: .second) == [.wristTemperature, .restingHeartRate, .hrv])
        #expect(CycleModel.explained(vitals, phase: .first).isEmpty && CycleModel.explained(vitals, phase: nil).isEmpty)
        #expect(CycleModel.explained([vital(.wristTemperature, 9), vital(.restingHeartRate, 15), vital(.hrv, 25)], phase: .second).isEmpty)
    }
}

/// Was gespeichert und exportiert wird. Zykluswerte bleiben in ihrer eigenen Sammlung.
@Suite struct ZyklusDatenTests {
    private func file(_ data: UserData) throws -> Data {
        try #require(UserCollections.files.first { $0.file == "zyklus.json" }).encode(data.own)
    }

    @Test func demoAendertEigenesNicht() throws {
        var data = UserData()
        data.change(\.cycle) { $0.set(.light, on: lastDay, keepsDeletion: false) }
        let before = try file(data)
        data.change(\.settings) { $0.demoMode = true }
        data.show(sample: UserCollections(demo: DemoData.make(days: 20, now: at(lastDay, 19), calendar: berlin)), for: lastDay)
        #expect(data.shown.cycle.count > 30)
        data.change(\.cycle) { $0.set(.heavy, on: lastDay, keepsDeletion: false) }
        #expect(try file(data) == before)
        data.change(\.settings) { $0.demoMode = false }
        #expect(data.shown.cycle == [CycleEntry(day: lastDay, mark: .light)])
    }

    @Test func geaenderterEintragBleibtBeimUmzug() {
        var data = UserData()
        data.change(\.cycle) { $0.set(.light, on: lastDay, keepsDeletion: false) }
        data.change(\.cycle) { $0.set(nil, on: lastDay, keepsDeletion: true) }
        data.handedOver(CycleEntry(day: lastDay, mark: .light))
        #expect(data.own.cycle == [CycleEntry(day: lastDay, mark: nil)])
        data.handedOver(CycleEntry(day: lastDay, mark: nil))
        #expect(data.own.cycle.isEmpty)
        data.change(\.cycle) { $0.set(nil, on: lastDay, keepsDeletion: false) }
        #expect(data.own.cycle.isEmpty)
    }

    @Test func alteEinstellungenBleibenAus() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"onboardingDone":true}"#.utf8))
        #expect(!old.cycle.isOn && old.cycle.estimates && old.cycle.onToday)
        let partial = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"cycle":{"isOn":true}}"#.utf8))
        #expect(partial.cycle.isOn && partial.cycle.estimates)
    }

    @Test func nichtsLandetInTageswertenOderUhrstand() throws {
        var data = UserData()
        data.change(\.cycle) { $0.set(.spotting, on: lastDay, keepsDeletion: false) }
        let records = history(10)
        let export = try #require(String(data: try UserExport(data, records: records).json(), encoding: .utf8))
        #expect(export.components(separatedBy: "spotting").count == 2)        // nur die eigene Sammlung
        #expect(export.contains("\"cycle\""))
        let output = run(records)
        let snapshot = Snapshot(output: output, day: lastDay, record: records[lastDay], profile: adult, now: at(lastDay, 22), isDemo: false)
        let text = try #require(String(data: try JSONEncoder().encode(snapshot), encoding: .utf8))
        for word in ["cycle", "spotting", "period"] { #expect(!text.contains(word), "\(word)") }
    }
}

/// Ersatz für Apple Health: eigene Tage mit Merkmal, fremde Tage, auf Wunsch Fehler.
private actor FakeHealth: CycleStore {
    struct Broken: Error {}
    var own: [DayKey: CycleMark] = [:], starts: [DayKey: Bool] = [:], other: [DayKey: CycleMark] = [:]
    var failsToRead = false, failsToDelete = false, failsToWrite = false
    var batches: [[CycleWrite]] = []
    var onSave: (@Sendable () async -> Void)?

    func set(own: [DayKey: CycleMark] = [:], starts: [DayKey: Bool] = [:], other: [DayKey: CycleMark] = [:]) { self.own = own; self.starts = starts; self.other = other }
    func fail(read: Bool = false, delete: Bool = false, write: Bool = false) { failsToRead = read; failsToDelete = delete; failsToWrite = write }
    func whenSaving(_ action: @escaping @Sendable () async -> Void) { onSave = action }

    func loadCycle(days: Int) async throws -> CycleData {
        if failsToRead { throw Broken() }
        return CycleData(own: own, other: other, ownStarts: starts)
    }

    func saveCycle(_ writes: [CycleWrite]) async throws {
        if let onSave { self.onSave = nil; await onSave() }
        if failsToWrite { throw Broken() }
        if failsToDelete, writes.contains(where: { $0.mark == nil }) { throw Broken() }
        batches.append(writes)
        for write in writes { own[write.day] = write.mark; starts[write.day] = write.mark?.isPeriod == true ? write.startsPeriod : nil }
    }
}

/// Die offenen Einträge wie in der App: Gespeichertes und misslungene Löschungen fallen heraus.
@MainActor private final class Queue {
    var entries: [CycleEntry]
    var unreadable = 0, failed: [CycleEntry] = [], isAllowed = true
    init(_ entries: [CycleEntry]) { self.entries = entries }
    static let today = DayKey(year: 2026, month: 6, day: 30)

    func run(_ health: FakeHealth) async {
        await CycleHandover.run(health, today: Queue.today, pending: { isAllowed ? entries : [] }) { step in
            switch step {
            case .unreadable: unreadable += 1
            case .writing: break
            case .saved(let entry, _): entries.removeAll { $0 == entry }
            case .failed(let entry, _):
                failed.append(entry)
                if entry.mark == nil { entries.removeAll { $0 == entry } }
            }
        }
    }
}

@Suite struct ZyklusHealthTests {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func day(_ d: Int, _ m: Int = 6, _ y: Int = 2026) -> DayKey { DayKey(year: y, month: m, day: d) }
    private func time(_ day: DayKey, _ hour: Int, _ minute: Int = 0) -> Date { day.start(utc).addingTimeInterval(Double(hour * 3_600 + minute * 60)) }

    @Test(arguments: [(8, 0), (12, 0), (23, 59)]) func schreibzeit(hour: Int, minute: Int) {
        let now = time(day(17), hour, minute)
        let today = CycleModel.writeDate(for: day(17), now: now, calendar: utc)
        #expect(today == min(time(day(17), 12), now) && today <= now)
        #expect(CycleModel.writeDate(for: day(16), now: now, calendar: utc) == time(day(16), 12))
        // Das Lesefenster endet nach morgen, auch kurz vor Mitternacht.
        #expect(CycleModel.readEnd(now: now, calendar: utc) == time(day(19), 0))
    }

    @Test func tageswechsel() {
        let now = time(day(18), 0, 1)
        #expect(CycleModel.writeDate(for: day(18), now: now, calendar: utc) == now)
        #expect(CycleModel.writeDate(for: day(17), now: now, calendar: utc) == time(day(17), 12))
    }

    @Test func zusammenfuehren() {
        let samples = [
            CycleSample(day: day(10), mark: .light, isOwn: false), CycleSample(day: day(10), mark: .heavy, isOwn: false),
            CycleSample(day: day(11), mark: .spotting, isOwn: true), CycleSample(day: day(11), mark: .unspecified, isOwn: true, startsPeriod: false),
            CycleSample(day: day(18), mark: .medium, isOwn: false),           // morgen
        ]
        let data = CycleModel.data(samples, pauses: [CyclePause(start: day(20), end: nil)], today: day(17))
        #expect(data.other == [day(10): .heavy] && data.own == [day(11): .unspecified] && data.ownStarts == [day(11): false])
        #expect(data.pauses.isEmpty)
    }

    @Test @MainActor func fremdeVortageBekommenKeinenZweitenBeginn() async {
        let health = FakeHealth()
        await health.set(other: [day(10): .medium, day(11): .medium, day(12): .light])
        let queue = Queue([CycleEntry(day: day(13), mark: .light)])
        await queue.run(health)
        #expect(await health.batches == [[CycleWrite(day: day(13), mark: .light, startsPeriod: false)]])
        #expect(queue.entries.isEmpty)
    }

    @Test @MainActor func ladefehlerSchreibtNichts() async {
        let health = FakeHealth()
        await health.fail(read: true)
        let queue = Queue([CycleEntry(day: day(13), mark: .light)])
        await queue.run(health)
        #expect(await health.batches.isEmpty)
        #expect(queue.entries.count == 1 && queue.unreadable == 1)
    }

    @Test @MainActor func loeschfehlerHaeltDieAnderenNichtAuf() async {
        let health = FakeHealth()
        await health.set(own: [day(3): .medium], starts: [day(3): true])
        await health.fail(delete: true)
        let queue = Queue([CycleEntry(day: day(3), mark: nil), CycleEntry(day: day(10), mark: .spotting)])
        await queue.run(health)
        #expect(queue.failed == [CycleEntry(day: day(3), mark: nil)] && queue.entries.isEmpty)
        #expect(await health.batches.count == 1)
    }

    @Test @MainActor func zweiterEintragWaehrendDesSchreibens() async {
        let health = FakeHealth()
        let queue = Queue([CycleEntry(day: day(12), mark: .medium)])
        let earlier = CycleEntry(day: day(11), mark: .medium)
        await health.whenSaving { await MainActor.run { queue.entries.append(earlier) } }
        await queue.run(health)
        // Der später eingetragene frühere Tag wird Beginn, der erste verliert sein Merkmal.
        #expect(await health.starts == [day(11): true, day(12): false])
        #expect(queue.entries.isEmpty)
    }

    @Test @MainActor func nachgereichtInFalscherReihenfolge() async {
        let health = FakeHealth()
        let queue = Queue([14, 12, 13].map { CycleEntry(day: day($0), mark: .medium) })
        await queue.run(health)
        #expect(await health.starts == [day(12): true, day(13): false, day(14): false])
    }

    @Test @MainActor func ausgeschaltetSchreibtNichts() async {
        let health = FakeHealth()
        let queue = Queue([CycleEntry(day: day(12), mark: .medium)])
        queue.isAllowed = false
        await queue.run(health)
        #expect(await health.batches.isEmpty)
    }

    @Test @MainActor func merkmalWirdEinmalBerichtigt() async {
        let health = FakeHealth()
        await health.set(own: [day(12): .medium], starts: [day(12): true], other: [day(11): .medium])
        var done: Set<DayKey> = []
        await CycleHandover.correct(health, today: Queue.today, done: &done, allowed: { true })
        #expect(await health.starts == [day(12): false])
        await health.set(own: [day(12): .medium], starts: [day(12): true], other: [day(11): .medium])
        await CycleHandover.correct(health, today: Queue.today, done: &done, allowed: { true })
        #expect(await health.batches.count == 1)
    }
}

extension ZyklusHealthTests {
    /// Scheitert das Neuschreiben, gilt der Tag nicht als erledigt.
    @MainActor @Test func abgleichVersuchtEsErneut() async {
        let health = FakeHealth(), today = Queue.today, start = today.adding(-10)
        await health.set(own: [start: .light], starts: [start: false])
        await health.fail(write: true)
        var done: Set<DayKey> = []
        await CycleHandover.correct(health, today: today, done: &done, allowed: { true })
        #expect(done.isEmpty)
        await health.fail()
        await CycleHandover.correct(health, today: today, done: &done, allowed: { true })
        #expect(done == [start])
    }
}

@Suite struct ZyklusGrenzenTests {
    private func day(_ d: Int, _ m: Int, _ y: Int = 2026) -> DayKey { DayKey(year: y, month: m, day: d) }
    private func shifted(_ day: DayKey, _ by: Int) -> DayKey { DayKey(number: day.number + by) }
    private func report(_ starts: [DayKey], today: DayKey, extra: [DayKey] = []) -> CycleReport {
        var own: [DayKey: CycleMark] = [:]
        for start in starts { for offset in 0..<3 where shifted(start, offset) <= today { own[shifted(start, offset)] = .medium } }
        for day in extra { own[day] = .heavy }
        return CycleModel.report(CycleData(own: own), records: [:], today: today, estimates: true)
    }

    @Test func schalttag() {
        let first = day(3, 1, 2028)
        let found = report([first, shifted(first, 28), shifted(first, 57), shifted(first, 85)], today: day(3, 4, 2028))
        #expect(found.estimate?.length == 28)
        #expect(found.cycles.compactMap(\.length) == [28, 29, 28])
    }

    @Test func sechzigUndEinundsechzig() {
        let first = day(1, 1)
        for (length, use) in [(60, CycleReport.Use.counted), (61, .tooLong)] {
            #expect(report([first, shifted(first, length)], today: shifted(first, length + 3)).cycles.first?.use == use)
        }
    }

    @Test func vierzehnUndFuenfzehn() {
        let first = day(1, 6)
        #expect(report([first, shifted(first, 14)], today: day(30, 6)).cycles.count == 1)
        #expect(report([first, shifted(first, 15)], today: day(30, 6)).cycles.count == 2)
    }

    @Test func blutungOhneHaelfte() {
        let first = day(1, 6)
        let early = shifted(first, 10)
        #expect(report([first], today: day(30, 6), extra: [early]).phase(early) == nil)
    }
}

@Suite struct ZyklusFragenTests {
    @Test(arguments: [
        "Ich bin schwanger und habe Brustschmerzen", "Bei der Periode werde ich ohnmächtig", "Atemnot seit meinem Zyklusbeginn",
        "Ist mein Schwindel wegen der Verhütung?", "Ich habe Schmerzen während der Periode und habe schlecht geschlafen",
    ]) func beschwerdenZuerst(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == .symptoms)
    }

    @Test(arguments: ["Wann kommt meine Periode?", "Wie ist das mit der Verhuetung?", "Habe ich gerade den Eisprung?"]) func zyklusfrage(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == .period)
    }

    @Test(arguments: ["Wie war mein Schlafzyklus?", "Wie erholt bin ich?"]) func normaleFrage(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == nil)
    }
}

@Suite struct ZyklusRundeZweiTests {
    private let cycleWords = ["Periode", "Zyklus", "schwanger", "Menstruation", "Eisprung"]

    /// Jedes Beschwerdewort, gemischt mit mehreren Zykluswörtern, führt zum Notruf.
    @Test func jedesBeschwerdewortGewinnt() {
        let symptoms = QuestionTopic.stems.filter { $0.topic == .symptoms }.map(\.text)
            + QuestionTopic.symptomPhrases + QuestionTopic.emergencyParts + QuestionTopic.emergencyPhrases + ["taub"]
        #expect(symptoms.count > 40)
        for symptom in symptoms {
            for word in cycleWords {
                for text in ["\(word) und \(symptom)", "\(symptom) bei \(word)"] {
                    #expect(QuestionTopic.priority(text, calendarOn: true) == .symptoms, "\(text)")
                }
            }
        }
    }

    @Test(arguments: [
        "Ich habe meine Periode und kann kaum atmen", "Bei der Periode wird mir schwarz vor Augen",
        "Periode und ich kriege schwer Luft", "Ich kann nicht atmen, Zyklustag 2", "Während der Periode umgekippt",
        "In der Periode kollabiert", "Ich bin schwanger und blute stark", "Schwanger und mein Arm ist taub",
        "Schwanger und ich kann nicht sprechen", "Krämpfe bei der Periode",
    ]) func saetzeAusDerPruefung(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == .symptoms)
    }

    /// Was keine Liste kennt, fängt der Schlusssatz.
    @Test func zyklusAntwortNenntDenNotruf() {
        #expect(PeriodQuestion.answer.hasSuffix("Bei starken Beschwerden ruf die 112."))
        #expect(QuestionTopic.priority("Wann kommt meine Periode?", calendarOn: true) == .period)
    }

    /// Vier Jahre regelmäßige Einträge, das Ladefenster wandert über mehr als zwei Jahre: nie wird ein Merkmal geändert.
    @Test func wanderndesFensterAendertNichts() {
        let first = DayKey(year: 2024, month: 1, day: 1)
        var own: [DayKey: CycleMark] = [:], starts: [DayKey: Bool] = [:]
        for cycle in 0..<52 {
            for offset in 0..<5 {
                let day = first.adding(cycle * 28 + offset)
                own[day] = .medium; starts[day] = offset == 0
            }
        }
        for step in 0...800 {
            let today = first.adding(CycleModel.history + step), oldest = today.adding(-CycleModel.history)
            let seen = own.filter { $0.key >= oldest && $0.key <= today }
            let data = CycleData(own: seen, ownStarts: starts.filter { seen[$0.key] != nil })
            #expect(CycleModel.corrections(data, today: today).isEmpty, "Schritt \(step)")
            let entry = CycleEntry(day: today, mark: .spotting)
            #expect(CycleModel.writes(entry, in: data, today: today).map(\.day) == [today], "Schritt \(step)")
        }
    }

    @Test func nachtragAmFensterrandBehaeltDasMerkmal() {
        let today = DayKey(year: 2026, month: 6, day: 30), edge = today.adding(20 - CycleModel.history)
        let data = CycleData(own: [edge: .light], ownStarts: [edge: false])
        #expect(CycleModel.writes(CycleEntry(day: edge, mark: .heavy), in: data, today: today) == [CycleWrite(day: edge, mark: .heavy, startsPeriod: false)])
        #expect(CycleModel.corrections(data, today: today).isEmpty)
        // Dahinter wird berichtigt.
        let later = today.adding(-100), wrong = CycleData(own: [later: .light], ownStarts: [later: false])
        #expect(CycleModel.corrections(wrong, today: today).map(\.startsPeriod) == [true])
    }
}
