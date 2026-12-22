import Foundation
import Testing
@testable import LichtstandKit

@Test func dump() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    for (h, m) in [(18, 40), (7, 5), (23, 55), (0, 30)] {
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: h, minute: m))!
        let demo = DemoData.make(now: now, calendar: cal)
        let t0 = Date()
        let o = Engine.run(demo.input, now: now, calendar: cal)
        let dt = Date().timeIntervalSince(t0)
        let r = o.days[DayKey(now, calendar: cal)]!
        print("=== \(h):\(m) Zeit \(dt)")
        if let s = r.sleep { print("SCHLAF", Int(s.score), s.headline, "asleep", s.asleepMinutes, "need", s.needMinutes, "debt", Int(s.debtMinutes), s.awakenings, s.latencyMinutes ?? -1); for p in s.parts { print("   ", p.name, Int(p.points), String(format: "%.2f", p.weight), p.valueText, p.comparison ?? "") }
            print("   ", s.tonight.reasons, Text.time(s.tonight.bedtime, cal), Text.time(s.tonight.wakeTime, cal)) }
        if let s = r.recovery { print("ERHOLUNG", Int(s.score), s.headline, s.baselineCoverage); for p in s.parts { print("   ", p.name, Int(p.points), String(format: "%.2f", p.weight), p.valueText, p.comparison ?? "") } }
        if let s = r.load { print("LAST", Int(s.score), s.headline, Int(s.targetLow), Int(s.targetHigh), "c", Int(s.cardio), "m", Int(s.muscular), "a", Int(s.everyday), s.zoneMinutes.map { Int($0) }, s.curve.map { Int($0.value) }) }
        if let s = r.stress { print("STRESS", Int(s.current ?? -1), Int(s.average), Int(s.lowest), Int(s.highest), s.headline, s.minutesLow, s.minutesMedium, s.minutesHigh, s.curve.map { Int($0.value) }) } else { print("STRESS nil") }
        if let s = r.energy { print("ENERGIE", Int(s.current), "wake", Int(s.atWake), Int(s.charged), Int(s.drained), s.headline, s.curve.map { Int($0.value) }, "->", s.forecast.map { Int($0.value) }) }
        for v in r.vitals { print("VITAL", v.name, v.value ?? -1, v.low ?? -1, v.high ?? -1, v.standing, v.history.count) }
        if let n = r.nutrition { print("ESSEN", n.totals, n.goal, n.burnedKcal ?? -1, n.qualityScore ?? -1, n.waterMl, n.caffeineMg, n.caffeineCurve.map { Int($0.value) }); for p in n.parts { print("   ", p.name, Int(p.points), p.valueText, p.comparison ?? "") } }
        for b in r.briefings { print("HINWEIS", b.topic, "|", b.title, "|", b.text) }
        guard h == 18 else { continue }
        if let t = o.training { print("TRAINING fit", t.fitness, "fat", t.fatigue, "ratio", t.ratio ?? -1, t.phase, t.focusLow, t.focusHigh, t.focusAnaerobic) }
        if let b = o.bioAge { print("BIO", b.chronological, b.biological, b.confidence, b.confidenceNote, b.weekChange ?? 0, b.asOf, b.history.map { Text.number($0.value, 1) }); for m in b.markers { print("   ", m.name, m.valueText, m.targetText, String(format: "%.2f", m.years)) } }
        for i in o.insights { print("EINSICHT", i.differenceText, i.daysWith, i.daysWithout, i.certainty, i.isHelpful) }
        if let s = o.strength { print("KRAFT", s.weeklySets.map { "\($0.key.name) \($0.value)" }, s.muscleFreshness.map { "\($0.key.name) \(Text.number($0.value, 2))" }, s.weeklyVolume.map { Int($0.value) }) }
        func dist(_ n: String, _ v: [Double]) { guard !v.isEmpty else { return }; print("VERTEILUNG", n, v.count, [0, 0.1, 0.25, 0.5, 0.75, 0.9, 1].map { Int(Maths.quantile(v, $0)!) }) }
        let all = o.days.values
        dist("Schlaf", all.compactMap { $0.sleep?.score }); dist("Erholung", all.compactMap { $0.recovery?.score }); dist("Last", all.compactMap { $0.load?.score }); dist("Stress", all.compactMap { $0.stress?.average })
        dist("Energie Wach", all.compactMap { $0.energy?.atWake }); dist("Energie Ende", all.compactMap { $0.energy?.current }); dist("Ziel tief", all.compactMap { $0.load?.targetLow }); dist("Bedarf", all.compactMap { $0.sleep?.needMinutes }); dist("Defizit", all.compactMap { $0.sleep?.debtMinutes })
        for wd in 1...7 { dist("Last Wochentag \(wd)", all.filter { $0.day.weekday == wd }.compactMap { $0.load?.score }) }
        print("Hinweise auffällig", all.filter { $0.briefings.contains { $0.topic == .vitals } }.count)
    }
}
