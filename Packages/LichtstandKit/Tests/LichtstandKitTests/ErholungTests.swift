import Foundation
import Testing
@testable import LichtstandKit

@Suite struct ErholungTests {
    @Test func hoehereHRVUndNiedrigererPulsSindBesser() {
        let hrv = [54.0, 57, 60, 63, 66].map { v in today { $0.overnightHRV = v }.recovery!.score }
        for (a, b) in zip(hrv, hrv.dropFirst()) { #expect(b > a) }
        let pulse = [50.5, 51.3, 52, 52.8, 53.6].map { v in today { $0.overnightHeartRate = v }.recovery!.score }
        for (a, b) in zip(pulse, pulse.dropFirst()) { #expect(b < a) }
    }

    @Test func fieberUndSchnelleAtmungSenken() {
        let normal = today().recovery!.score
        #expect(today { $0.wristTemperature = 36.5 }.recovery!.score < normal)
        #expect(today { $0.respiratoryRate = 17 }.recovery!.score < normal)
        #expect(today { $0.oxygenSaturation = 0.91 }.recovery!.score < normal)
    }

    @Test func brauchtZweiNaechteBasis() {
        let out = run(history(4))
        let days = (0..<4).map { out.days[DayKey(number: lastDay.number - 3 + $0)]! }
        #expect(days[0].recovery == nil); #expect(days[1].recovery == nil)
        #expect(days[2].recovery != nil)
        #expect(abs(days[3].recovery!.baselineCoverage - 0.1) < 1e-9)
        #expect(today(70).recovery!.baselineCoverage == 1)
    }

    @Test func bleibtAmTagGleich() {
        let records = history(30), scores = [8.0, 12, 18, 23.9].map { h in run(records, now: at(lastDay, h)).days[lastDay]!.recovery!.score }
        #expect(Set(scores).count == 1)
        // Der Ruhepuls aus Health ändert sich tagsüber und darf den Morgenwert nicht verschieben.
        var changed = records; changed[lastDay]!.restingHeartRate = 63
        #expect(run(changed).days[lastDay]!.recovery!.score == scores[0])
    }

    @Test func ohneUhrInDerNachtKeinWert() {
        let r = today { $0.overnightHRV = nil; $0.overnightHeartRate = nil; $0.restingHeartRate = nil; $0.heartRate = []; $0.hrv = [] }
        #expect(r.recovery == nil); #expect(r.sleep != nil)
    }

    @Test func fehlendeHRVWirdUmverteilt() {
        let parts = today { $0.overnightHRV = nil; $0.hrv = [] }.recovery!.parts
        #expect(!parts.contains { $0.id == "hrv" })
        #expect(abs(totalWeight(parts) - 1) < 1e-9)
    }

    @Test func gleicheWerteErgebenNormalwert() {
        // Streuung 0: z = 0, also 58 Punkte statt Division durch 0.
        #expect(abs(today().recovery!.parts.first { $0.id == "hrv" }!.points - 58) < 1e-6)
    }

    @Test func vitalwerteMitNormalbereich() {
        let v = today { $0.respiratoryRate = 18 }.vitals
        #expect(v.count == VitalReport.Kind.allCases.count)
        let rr = v.first { $0.kind == .respiratoryRate }!
        #expect(rr.standing == .attention); #expect(rr.low! < 14 && rr.high! > 14); #expect(rr.history.count == 30)
        #expect(v.first { $0.kind == .oxygenSaturation }!.value == 97)
        #expect(today(4).vitals.first { $0.kind == .hrv }!.standing == .unknown)
        #expect(today { $0.wristTemperature = nil }.vitals.first { $0.kind == .wristTemperature }!.value == nil)
    }

    @Test func auffaelligeWerteVerweisenAufFachleute() {
        let b = today { $0.respiratoryRate = 18; $0.wristTemperature = 37 }.briefings
        #expect(b.first?.topic == .vitals)
        #expect(b.first!.text.contains("kein Medizinprodukt") && b.first!.text.contains("Arztpraxis"))
    }
}
