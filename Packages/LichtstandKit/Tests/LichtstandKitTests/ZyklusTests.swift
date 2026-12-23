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
        #expect(CycleModel.writes(CycleEntry(day: day(9, 6), mark: .light), in: data)
            == [CycleWrite(day: day(9, 6), mark: .light, startsPeriod: true), CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: false)])
        data.own[day(9, 6)] = .light
        #expect(CycleModel.writes(CycleEntry(day: day(9, 6), mark: nil), in: data)
            == [CycleWrite(day: day(9, 6), mark: nil, startsPeriod: false), CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: true)])
        let foreign = CycleData(other: [day(9, 6): .medium])
        #expect(CycleModel.writes(CycleEntry(day: day(10, 6), mark: .medium), in: foreign)
            == [CycleWrite(day: day(10, 6), mark: .medium, startsPeriod: false)])
        let own = CycleData(own: [day(10, 6): .medium])
        #expect(CycleModel.writes(CycleEntry(day: day(1, 6), mark: .medium), in: own)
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
