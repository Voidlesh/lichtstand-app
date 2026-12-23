import Foundation
import Testing
@testable import LichtstandKit

@Suite struct TrainingshinweisTests {
    private func unit(_ title: String = "Oberkörper", weekday: Int = 3, minutes: Int = 60) -> PlannedWorkout {
        PlannedWorkout(weekday: weekday, title: title, kind: .strength, targetMinutes: minutes)
    }
    private func report(recovery: Double?, score: Double = 20, low: Double = 45, high: Double = 65, briefings: [Briefing] = []) -> DayReport {
        let load = LoadReport(score: score, targetLow: low, targetHigh: high, standing: .okay, headline: "", cardio: 0, muscular: 0, everyday: 0, zoneMinutes: [], curve: [])
        let rested = recovery.map { RecoveryReport(score: $0, standing: $0 >= 70 ? .good : $0 >= 45 ? .okay : .attention, headline: "", parts: [], baselineCoverage: 1) }
        return DayReport(day: lastDay, sleep: nil, recovery: rested, load: load, stress: nil, energy: nil, vitals: [], nutrition: nil, briefings: briefings)
    }
    private func hint(_ report: DayReport?, units: [PlannedWorkout] = [], completed: Set<UUID> = [], workouts: [Workout] = [],
                      next: (unit: PlannedWorkout, day: DayKey)? = nil, phase: TrainingStatusReport.Phase? = nil) -> Briefing? {
        TrainingHint.make(on: lastDay, report: report, units: units, completed: completed, workouts: workouts, next: next, phase: phase, now: at(lastDay, 19), calendar: berlin)
    }

    @Test func geplanteEinheitMitGuterErholung() {
        let result = hint(report(recovery: 74), units: [unit()])!
        #expect(result.title == "Dein Training für heute")
        #expect(result.text == "In deinem Plan steht „Oberkörper“, etwa 1 Std. Deine Erholung liegt bei 74 %, das passt gut. Deine Belastung liegt mit 20 % noch unter deinem Zielbereich von 45 bis 65 %.")
        #expect(result.id.hasPrefix("\(lastDay)-") && result.date == at(lastDay, 19))
    }

    @Test func mehrereEinheitenZusammen() {
        let result = hint(report(recovery: 60), units: [unit(), unit("Laufen", minutes: 45)])!
        #expect(result.text.hasPrefix("In deinem Plan stehen „Oberkörper“ und „Laufen“, zusammen etwa 1 Std. 45 Min. Deine Erholung liegt bei 60 %. Steigere"))
    }

    /// Kein Zuspruch, wenn eine andere Karte zum Kürzertreten rät.
    @Test func vorsichtGehtVor() {
        for (day, phase, reason) in [(report(recovery: 38, low: 0, high: 35), nil, "Obergrenze liegt bei 35 %"), (report(recovery: 80, score: 78), nil, "schon über deinem Zielbereich von 45 bis 65 %"),
                                     (report(recovery: 80), TrainingStatusReport.Phase.overreaching, "deutlich härter als gewohnt")] {
            let result = hint(day, units: [unit()], phase: phase)!
            #expect(result.title == "Heute lieber leichter" && result.text.contains(reason) && result.text.hasSuffix("verschieb die Einheit."), "\(result.text)")
            #expect(hint(day, phase: phase)!.title == "Heute lieber ruhiger")
        }
    }

    @Test func erledigtUndTrainingsfrei() {
        let plan = unit(), next = (unit: unit("Beine", weekday: 5), day: lastDay.adding(2, calendar: berlin)), run = workout(.running, from: 17, minutes: 30)
        let done = hint(report(recovery: 74, score: 55), units: [plan], completed: [plan.id], workouts: [run], next: next)!
        #expect(done.title == "Für heute geschafft" && done.date == at(lastDay, 19))
        #expect(done.text == "„Oberkörper“ ist erledigt. Deine Belastung liegt mit 55 % in deinem Zielbereich von 45 bis 65 %. Am Freitag steht „Beine“ an.")
        #expect(hint(report(recovery: 74), workouts: [run])!.text.hasPrefix("Dazu gehört heute „Laufen“."))
        let free = hint(nil, next: (unit: next.unit, day: lastDay.adding(1, calendar: berlin)))!
        #expect(free.title == "Heute ist trainingsfrei" && free.text == "Für heute ist nichts geplant. Morgen steht „Beine“ an.")
    }

    /// Mit dem Stand der Belastung gilt der Hinweis für jetzt, ohne ihn seit dem Training oder dem Aufstehen.
    @Test func uhrzeitPasstZumInhalt() {
        let plan = unit(), run = workout(.running, from: 17, minutes: 30)
        let known = Briefing(id: "x", topic: .load, title: "Belastung", text: "", date: at(lastDay, 18))
        #expect(hint(nil, units: [plan])!.date == at(lastDay, 8) && hint(nil, workouts: [run])!.date == run.end)
        #expect(hint(report(recovery: 74, briefings: [known]), units: [plan])!.date == at(lastDay, 8))
        #expect(hint(report(recovery: 74, score: 55, briefings: [known]), units: [plan])!.date == at(lastDay, 19))
        // Erledigt oder ein Grund ohne Belastung: Die Uhr läuft nicht mit.
        #expect(hint(report(recovery: 74, score: 55, briefings: [known]), units: [plan], completed: [plan.id], workouts: [run])!.date == run.end)
        #expect(hint(report(recovery: 80), units: [plan], phase: .overreaching)!.date == at(lastDay, 8))
        #expect(hint(report(recovery: 80, score: 78), units: [plan])!.date == at(lastDay, 19))
    }

    @Test func ohnePlanUndErholungKeinHinweis() {
        #expect(hint(nil) == nil && hint(report(recovery: nil)) == nil)
        #expect(hint(report(recovery: 74))!.title == "Guter Tag für ein Training")
    }

    /// Den Stand der Belastung nennt nur einer der Hinweise.
    @Test func belastungNurEinmal() {
        let known = Briefing(id: "x", topic: .load, title: "Belastung im Ziel", text: "", date: at(lastDay, 18))
        #expect(!hint(report(recovery: 74, score: 55, briefings: [known]), units: [unit()])!.text.contains("Belastung"))
        #expect(hint(report(recovery: 74, score: 78, briefings: [known]), units: [unit()])!.text.contains("Deine Belastung liegt schon über deinem Zielbereich. Trainier locker"))
    }

    /// Ist der Bereich schon erreicht, rät auch der Assistent nur noch zu etwas Lockerem.
    @Test func zielbereichErreicht() {
        let open = hint(report(recovery: 74, score: 55), units: [unit()])!
        #expect(open.title == "Dein Training für heute" && !open.text.contains("passt gut") && open.text.hasSuffix("Halte es deshalb eher locker."))
        // Steht der Stand schon in einem eigenen Hinweis, nennt der Satz den Grund selbst und bezieht sich nicht auf die Erholung.
        let known = Briefing(id: "x", topic: .load, title: "Belastung im Ziel", text: "", date: at(lastDay, 18))
        #expect(hint(report(recovery: 74, score: 55, briefings: [known]), units: [unit()])!.text.hasSuffix("Deine Erholung liegt bei 74 %. Dein Zielbereich ist schon erreicht, halte es deshalb eher locker."))
        let free = hint(report(recovery: 74, score: 55))!
        #expect(free.title == "Dein Zielbereich ist erreicht" && free.text.hasSuffix("Mehr als etwas Lockeres braucht es nicht."))
    }
}
