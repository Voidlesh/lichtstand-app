import Foundation
import Testing
@testable import LichtstandKit

@Suite struct BioAlterTests {
    @Test func gompertzReferenzwerte() {
        #expect(abs(BioAge.years(hazardRatio: 2) - 8) < 1e-9)
        #expect(abs(BioAge.years(hazardRatio: 1.09) - 0.995) < 0.001)       // +10 Schläge Ruhepuls
        #expect(abs(BioAge.years(hazardRatio: 0.87) + 1.607) < 0.001)       // +1 MET
        #expect(BioAge.years(hazardRatio: 1) == 0)
        #expect(BioAge.medianVO2(age: 25, sex: .male) == 48 && BioAge.medianVO2(age: 45, sex: .female) == 26.7)
    }

    func bio(_ change: @escaping (inout DayRecord) -> Void = { _ in }, profile: UserProfile = adult, days: Int = 60, journal: [JournalEntry] = []) -> BioAgeReport? {
        run(history(days) { change(&$1) }, profile: profile, journal: journal).bioAge
    }

    @Test func woechentlichAmMontag() {
        let b = bio()!
        #expect(b.asOf == DayKey(year: 2026, month: 6, day: 15) && b.asOf.weekday == 1); #expect(b.nextUpdate == DayKey(year: 2026, month: 6, day: 22))
        #expect(b.history.count == 6); #expect(b.weekChange != nil); #expect(abs(b.history.last!.value - b.biological) < 1e-9)
        // Unter der Woche ändert sich nichts.
        #expect(run(history(60), now: at(lastDay, 8)).bioAge!.biological == b.biological)
    }

    @Test func summeDerMarkerIstDerUnterschied() {
        let b = bio()!
        #expect(abs(b.markers.reduce(0) { $0 + $1.years } - b.delta) < 1e-9)
        #expect(b.markers.filter { !$0.isMeasured }.allSatisfy { $0.years == 0 })
    }

    @Test func bessereWerteVerjuengen() {
        let base = bio()!.biological
        #expect(bio({ $0.steps = 12_000 })!.biological < base); #expect(bio({ $0.steps = 2500 })!.biological > base)
        #expect(bio({ $0.vo2Max = 58 })!.biological < base); #expect(bio({ $0.vo2Max = 30 })!.biological > base)
        #expect(bio({ $0.restingHeartRate = 85 })!.biological > base)
        #expect(bio({ $0.sleep = sleep(until: at($0.day, 7), hours: 5) })!.biological > base)
        #expect(bio({ $0.bodyFat = 0.35 })!.biological > base)
        #expect(bio({ if $0.day.number % 2 == 0 { $0.sleep = sleep(until: at($0.day, 12), hours: 8) } })!.biological > base)
    }

    @Test func rauchenUndAlkoholAusDemTagebuch() {
        let days = (1...40).map { DayKey(number: lastDay.number - $0) }
        func with(_ tag: String, _ value: Double) -> BioAgeReport { bio(journal: days.map { JournalEntry(day: $0, tagID: tag, value: value) })! }
        #expect(with("smoking", 10).biological > with("smoking", 0).biological + 1)
        #expect(with("alcohol", 4).biological > with("alcohol", 0).biological)
        #expect(with("alcohol", 0).markers.first { $0.id == "alcohol" }!.years == 0)
        #expect(bio()!.markers.first { $0.id == "smoking" }!.isMeasured == false)
    }

    @Test func grenzenUndVoraussetzungen() {
        var young = adult; young.birthDate = at(DayKey(year: 2009, month: 1, day: 1), 0)
        var unknown = adult; unknown.birthDate = nil
        #expect(bio(profile: young) == nil); #expect(bio(profile: unknown) == nil); #expect(bio(days: 15) == nil)
        let worst = bio({ $0.steps = 100; $0.vo2Max = 15; $0.restingHeartRate = 110; $0.bodyFat = 0.5; $0.sleep = sleep(until: at($0.day, 7), hours: 4) })!
        #expect(worst.delta > 3 && worst.delta <= BioAge.limits(age: worst.chronological).older)
        #expect(worst.confidence > 0 && worst.confidence <= 1)
    }

    @Test func wenigKoerperfettGibtKeinenBonus() {
        for sex in Sex.allCases {
            let range = BioAge.bodyFatRange(sex)
            func years(_ fat: Double) -> Double { BioAge.bodyFatYears(fat, range: range) }
            #expect(abs(years(range.high)) < 1e-9 && years(range.high + 0.1) > 0.9)
            #expect(years(range.low) < 0 && years(range.low - 0.02) > years(range.low))
            #expect(abs(years(range.low - 0.05)) < 1e-9 && abs(years(0.03)) < 1e-9)
        }
        #expect(bio({ $0.bodyFat = 0.15 })!.markers.first { $0.id == "bodyFat" }!.targetText == "10 bis 20 %")
    }

    /// Das Ziel heißt „7 bis 9 Std.“, also darf nichts darin schlechter sein als 7 Stunden.
    @Test func schlafzielPasstZurKurve() {
        for hours in stride(from: 7.0, through: 9, by: 0.25) { #expect(BioAge.relative(hours, BioAge.sleepHours, neutral: 7) <= 1e-9) }
        #expect(BioAge.relative(9.5, BioAge.sleepHours, neutral: 7) > 0 && BioAge.relative(6.5, BioAge.sleepHours, neutral: 7) > 0)
    }

    @Test func mehrDatenMehrSicherheit() {
        #expect(bio({ $0.vo2Max = 48; $0.bodyFat = 0.18 })!.confidence > bio()!.confidence)
        #expect(bio()!.confidenceNote.contains("VO₂max"))
    }
}
