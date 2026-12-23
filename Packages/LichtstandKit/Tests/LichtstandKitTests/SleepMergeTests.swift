import Foundation
import Testing
@testable import LichtstandKit

@Suite struct SleepMergeTests {
    static let before = DayKey(number: lastDay.number - 1)

    /// Stunden zählen ab Mitternacht von `lastDay`, negative liegen am Vorabend.
    func raw(_ from: Double, _ to: Double, _ stage: SleepStage = .core, source: String = "uhr", watch: Bool = true, zone: String? = nil) -> RawSleep {
        RawSleep(start: at(lastDay, from), end: at(lastDay, to), stage: stage, source: source, isWatch: watch, timeZoneID: zone)
    }
    func sessions(_ items: [RawSleep]) -> [SleepSession] { SleepMerge.sessions(from: items, calendar: berlin) }
    func day(_ items: [RawSleep]) -> (main: SleepSession?, others: [SleepSession]) { SleepMerge.byDay(sessions(items), calendar: berlin)[lastDay] ?? (nil, []) }

    @Test func geteilteNachtIstEineNacht() {
        // 22:30 bis 1:00, zwei Stunden wach, 3:00 bis 7:00.
        let d = day([raw(-1.5, 1), raw(3, 7)])
        #expect(d.others.isEmpty && d.main?.asleepMinutes == 390); #expect(d.main?.start == at(lastDay, -1.5) && d.main?.end == at(lastDay, 7))
        #expect(d.main?.gaps.map(\.start) == [at(lastDay, 1)])
        // Auch drei Blöcke und ein erster Block, der noch am Vortag endet.
        #expect(day([raw(-2, -0.5), raw(1, 3), raw(4.5, 7)]).main?.asleepMinutes == 360)
        #expect(SleepMerge.byDay(sessions([raw(-2, -0.5), raw(1, 7)]), calendar: berlin)[Self.before] == nil)
    }

    @Test func geteilteNachtImBericht() {
        let night = day([raw(-1.5, 1), raw(3, 7)]).main
        func report(pause: Double) -> DayReport {
            today { r in
                r.sleep = night; r.overnightHeartRate = nil
                r.heartRate = r.heartRate.map { $0.date >= at(lastDay, 1) && $0.date < at(lastDay, 3) ? Sample($0.date, pause) : $0 }
            }
        }
        let r = report(pause: 75)
        #expect(r.sleep!.asleepMinutes == 390 && r.sleep!.napMinutes == 0 && r.sleep!.awakenings == 1)
        // Der Puls der Wachpause gehört nicht zum Schlafpuls.
        #expect(r.recovery!.parts.first { $0.id == "heartRate" }!.valueText == report(pause: 95).recovery!.parts.first { $0.id == "heartRate" }!.valueText)
    }

    @Test func nickerchenBleiben() {
        // Mittags, am frühen Abend vor der Nacht und am Vormittag danach.
        let d = day([raw(-5, -4), raw(-1.5, 6.5), raw(9, 9.75), raw(14, 14.5)])
        #expect(d.main?.asleepMinutes == 480); #expect(d.others.map(\.asleepMinutes) == [45, 30] && d.others.allSatisfy(\.isNap))
        #expect(SleepMerge.byDay(sessions([raw(-5, -4), raw(-1.5, 6.5)]), calendar: berlin)[Self.before]?.others.map(\.asleepMinutes) == [60])
        // Zu lange wach: zwei getrennte Zeiten.
        #expect(sessions([raw(-1, 1), raw(4.5, 7)]).count == 2)
        // Schichtarbeit: lange am Tag ist Hauptschlaf, kurz am Tag nicht.
        #expect(day([raw(9, 15)]).main != nil); #expect(day([raw(13, 15)]).main == nil)
    }

    @Test func quellenUndUeberlappung() {
        let phone = raw(-1, 7.5, .asleep, source: "telefon", watch: false), bed = raw(-1.2, 8, .inBed)
        let s = sessions([phone, bed, raw(-0.5, 2), raw(2, 3, .deep), raw(3, 3.25, .awake), raw(3.25, 7, .rem)])
        #expect(s.count == 1 && s[0].minutes(.deep) == 60 && s[0].minutes(.awake) == 15 && s[0].asleepMinutes == 435)
        // Nur im Bett nach dem Aufwachen zählt nicht mehr dazu.
        #expect(s[0].end == at(lastDay, 7)); #expect(zip(s[0].segments, s[0].segments.dropFirst()).allSatisfy { $0.end <= $1.start })
        // Ein Nickerchen, das nur das Telefon kennt, bleibt erhalten. Zu kurze Einträge fallen weg.
        #expect(sessions([raw(-1, 7), raw(14, 14.5, .asleep, source: "telefon", watch: false)]).count == 2)
        #expect(sessions([raw(14, 14.1)]).isEmpty); #expect(sessions([]).isEmpty); #expect(sessions([raw(0, 7, .inBed)]).isEmpty)
        #expect(sessions([raw(-1, 7)])[0].id == sessions([raw(-1, 7.5)])[0].id)
    }

    @Test func zeitzoneDerNacht() {
        let tokyo = "Asia/Tokyo"
        #expect(sessions([raw(-1, 6, zone: "Europe/Berlin"), raw(6, 7, zone: tokyo)])[0].timeZoneID == tokyo); #expect(sessions([raw(-1, 7)])[0].timeZoneID == nil)
        // 16 bis 18 Uhr in Berlin ist in Tokio Mitternacht bis 2 Uhr, also Nacht und kein Nickerchen.
        #expect(day([raw(16, 18, zone: tokyo)]).main != nil); #expect(day([raw(16, 18)]).main == nil)
        #expect(sessions([raw(15, 17, zone: tokyo), raw(19, 22, zone: tokyo)]).count == 1); #expect(sessions([raw(15, 17), raw(19, 22)]).count == 2)
    }

    /// Zwei Wochen in New York jeden Tag um 7 Uhr auf, seit gestern wieder in Berlin.
    @Test func aufwachzeitNachEinerReise() {
        func wake(zone: String?) -> Date {
            run(history(15) { offset, r in
                guard offset > 0 else { return }
                r.sleep = sleep(until: at(r.day, 13), hours: 8); r.sleep?.timeZoneID = zone
            }).days[lastDay]!.sleep!.tonight.wakeTime
        }
        let next = DayKey(number: lastDay.number + 1)
        #expect(wake(zone: "America/New_York") == at(next, 7)); #expect(wake(zone: nil) > at(next, 11)); #expect(wake(zone: "Kein/Ort") > at(next, 11))
    }
}
