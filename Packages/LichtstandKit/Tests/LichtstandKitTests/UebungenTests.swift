import Foundation
import Testing
@testable import LichtstandKit

/// Stand der ersten Version. Gespeicherte Trainings verweisen auf diese IDs, sie und ihre Namen bleiben.
private let firstLibrary: [(String, String)] = [
    ("barbell-bench-press", "Bankdrücken"),
    ("incline-barbell-bench-press", "Schrägbankdrücken"),
    ("close-grip-bench-press", "Enges Bankdrücken"),
    ("dumbbell-bench-press", "Bankdrücken mit Kurzhanteln"),
    ("incline-dumbbell-press", "Schrägbankdrücken mit Kurzhanteln"),
    ("dumbbell-fly", "Fliegende"),
    ("cable-fly", "Kabelzug-Fliegende"),
    ("chest-press-machine", "Brustpresse"),
    ("pec-deck", "Butterfly"),
    ("push-up", "Liegestütz"),
    ("incline-push-up", "Erhöhter Liegestütz"),
    ("dips", "Dips"),
    ("deadlift", "Kreuzheben"),
    ("sumo-deadlift", "Sumo-Kreuzheben"),
    ("rack-pull", "Kreuzheben aus dem Rack"),
    ("barbell-row", "Vorgebeugtes Rudern"),
    ("pendlay-row", "Rudern vom Boden"),
    ("t-bar-row", "T-Bar-Rudern"),
    ("dumbbell-row", "Einarmiges Rudern"),
    ("chest-supported-row", "Rudern auf der Schrägbank"),
    ("seated-cable-row", "Rudern am Kabel"),
    ("lat-pulldown", "Latzug"),
    ("neutral-grip-pulldown", "Latzug mit engem Griff"),
    ("straight-arm-pulldown", "Überzug am Kabel"),
    ("pull-up", "Klimmzug"),
    ("chin-up", "Klimmzug im Untergriff"),
    ("assisted-pull-up", "Klimmzug mit Unterstützung"),
    ("inverted-row", "Rudern im Hang"),
    ("face-pull", "Face Pull"),
    ("shrug", "Schulterheben"),
    ("back-extension", "Rückenstrecker"),
    ("good-morning", "Good Morning"),
    ("overhead-press", "Schulterdrücken im Stand"),
    ("push-press", "Schwungdrücken"),
    ("dumbbell-shoulder-press", "Schulterdrücken mit Kurzhanteln"),
    ("arnold-press", "Arnold Press"),
    ("shoulder-press-machine", "Schulterpresse"),
    ("lateral-raise", "Seitheben"),
    ("cable-lateral-raise", "Seitheben am Kabel"),
    ("front-raise", "Frontheben"),
    ("rear-delt-fly", "Reverse Fly"),
    ("reverse-pec-deck", "Reverse Butterfly"),
    ("cable-external-rotation", "Außenrotation am Kabel"),
    ("band-pull-apart", "Band auseinanderziehen"),
    ("landmine-press", "Landmine-Drücken"),
    ("pike-push-up", "Pike-Liegestütz"),
    ("barbell-curl", "Bizepscurl mit Langhantel"),
    ("ez-bar-curl", "Bizepscurl mit SZ-Stange"),
    ("dumbbell-curl", "Bizepscurl mit Kurzhanteln"),
    ("hammer-curl", "Hammercurl"),
    ("incline-dumbbell-curl", "Curl auf der Schrägbank"),
    ("preacher-curl", "Scottcurl"),
    ("cable-curl", "Curl am Kabel"),
    ("triceps-pushdown", "Trizepsdrücken am Kabel"),
    ("rope-pushdown", "Trizepsdrücken mit Seil"),
    ("overhead-triceps-extension", "Trizepsstrecken über Kopf"),
    ("skull-crusher", "Stirndrücken"),
    ("bench-dip", "Bankdips"),
    ("wrist-curl", "Unterarmcurl"),
    ("reverse-curl", "Curl im Obergriff"),
    ("farmers-carry", "Farmer's Walk"),
    ("dead-hang", "Aushängen an der Stange"),
    ("barbell-back-squat", "Kniebeuge"),
    ("front-squat", "Frontkniebeuge"),
    ("box-squat", "Kniebeuge auf die Box"),
    ("goblet-squat", "Goblet-Kniebeuge"),
    ("hack-squat", "Hackenschmidt-Kniebeuge"),
    ("leg-press", "Beinpresse"),
    ("leg-extension", "Beinstrecker"),
    ("bulgarian-split-squat", "Bulgarische Kniebeuge"),
    ("split-squat", "Kniebeuge im Ausfallschritt"),
    ("walking-lunge", "Ausfallschritte im Gehen"),
    ("reverse-lunge", "Ausfallschritt rückwärts"),
    ("lateral-lunge", "Seitlicher Ausfallschritt"),
    ("step-up", "Step-up"),
    ("single-leg-squat-to-box", "Einbeinige Kniebeuge auf die Box"),
    ("romanian-deadlift", "Rumänisches Kreuzheben"),
    ("dumbbell-romanian-deadlift", "Rumänisches Kreuzheben mit Kurzhanteln"),
    ("single-leg-romanian-deadlift", "Einbeiniges Kreuzheben"),
    ("lying-leg-curl", "Beinbeuger liegend"),
    ("seated-leg-curl", "Beinbeuger sitzend"),
    ("nordic-hamstring-curl", "Nordic Curl"),
    ("copenhagen-plank", "Copenhagen Plank"),
    ("adductor-machine", "Adduktorenmaschine"),
    ("wall-sit", "Wandsitz"),
    ("hip-thrust", "Hip Thrust"),
    ("glute-bridge", "Brücke"),
    ("single-leg-glute-bridge", "Einbeinige Brücke"),
    ("cable-pull-through", "Hüftstrecken am Kabel"),
    ("cable-kickback", "Kickback am Kabel"),
    ("hip-abduction-machine", "Abduktorenmaschine"),
    ("band-lateral-walk", "Seitgang mit Band"),
    ("standing-calf-raise", "Wadenheben stehend"),
    ("seated-calf-raise", "Wadenheben sitzend"),
    ("single-leg-calf-raise", "Einbeiniges Wadenheben"),
    ("plank", "Unterarmstütz"),
    ("side-plank", "Seitstütz"),
    ("hollow-hold", "Hollow Hold"),
    ("dead-bug", "Dead Bug"),
    ("bird-dog", "Vierfüßler diagonal"),
    ("crunch", "Crunch"),
    ("cable-crunch", "Crunch am Kabel"),
    ("hanging-knee-raise", "Knieheben im Hang"),
    ("hanging-leg-raise", "Beinheben im Hang"),
    ("ab-wheel", "Bauchroller"),
    ("russian-twist", "Russian Twist"),
    ("pallof-press", "Pallof Press"),
    ("cable-woodchop", "Holzhacker am Kabel"),
    ("side-bend", "Seitbeuge"),
    ("mountain-climber", "Bergsteiger"),
    ("kettlebell-swing", "Kettlebell Swing"),
    ("power-clean", "Power Clean"),
    ("hang-clean", "Hang Clean"),
    ("kettlebell-clean-and-press", "Umsetzen und Drücken mit Kettlebell"),
    ("turkish-get-up", "Türkisches Aufstehen"),
    ("thruster", "Thruster"),
    ("box-jump", "Kastensprung"),
    ("broad-jump", "Standweitsprung"),
    ("skater-jump", "Skatersprung"),
    ("medicine-ball-slam", "Medizinball-Slam"),
    ("rotational-medicine-ball-throw", "Medizinball-Rotationswurf"),
    ("sled-push", "Schlitten schieben"),
    ("battle-rope", "Battle Rope"),
    ("burpee", "Burpee"),
    ("jump-rope", "Seilspringen"),
]

@Suite struct UebungenTests {
    private let all = ExerciseLibrary.all

    @Test func genugUebungen() { #expect(all.count >= 700) }

    @Test func kennungenEindeutigUndSchlicht() {
        #expect(Set(all.map(\.id)).count == all.count)
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        #expect(all.filter { $0.id.isEmpty || !$0.id.allSatisfy(allowed.contains) }.map(\.id) == [])
    }

    @Test func namenEindeutig() {
        let names = all.map { $0.name.lowercased() }
        let twice = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(twice == [])
    }

    @Test func hinweiseVorhandenUndKurz() {
        let bad = all.filter { exercise in
            guard let last = exercise.hint.last else { return true }
            return exercise.hint.count > 200 || !".!?".contains(last)
        }
        #expect(bad.map(\.id) == [])
    }

    @Test func keinHinweisDoppelt() {
        let twice = Dictionary(grouping: all, by: \.hint).filter { $0.value.count > 1 }.values.map { $0.map(\.id) }
        #expect(twice.isEmpty, "\(twice)")
    }

    @Test func muskelnOhneDoppelung() {
        let bad = all.filter { exercise in
            let muscles = exercise.primary + exercise.secondary
            return exercise.primary.isEmpty || Set(muscles).count != muscles.count
        }
        #expect(bad.map(\.id) == [])
    }

    @Test func bisherigeUebungenUnveraendert() {
        #expect(firstLibrary.count == 125)
        #expect(firstLibrary.filter { ExerciseLibrary.find($0.0)?.name != $0.1 }.map(\.0) == [])
    }

    // MARK: Suche

    private func names(_ query: String, muscle: Muscle? = nil, equipment: Equipment? = nil, custom: [Exercise] = []) -> [String] {
        ExerciseSearch(custom: custom).matches(query, muscle: muscle, equipment: equipment).map(\.name)
    }

    @Test func sucheDeutschUndEnglisch() {
        #expect(names("Bankdrücken").first == "Bankdrücken")
        #expect(names("bench press").contains("Bankdrücken"))
        #expect(names("Bench-Press").isEmpty == false)
        #expect(names("deadlift").contains("Kreuzheben"))
    }

    @Test func sucheMitUndOhneUmlaut() {
        let umlaut = names("rücken")
        #expect(!umlaut.isEmpty)
        #expect(names("rucken") == umlaut)
        #expect(names("Ruecken") == umlaut)
        #expect(names("Butterfly").contains("Butterfly"))
    }

    @Test func sucheMitKuerzelnUndGeraet() {
        #expect(names("kh bankdrücken").contains("Bankdrücken mit Kurzhanteln"))
        #expect(names("lh curl").contains("Bizepscurl mit Langhantel"))
        let cable = ExerciseSearch().matches("kabelzug")
        #expect(!cable.isEmpty)
        #expect(cable.contains { $0.id == "face-pull" })
    }

    @Test func rangfolge() {
        let found = names("rudern")
        let start = found.prefix { $0.lowercased().hasPrefix("rudern") }
        #expect(start.count > 1)
        #expect(Array(start) == start.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        // Danach Namen, die das Wort nur enthalten, zuletzt Treffer über Muskel, Gerät oder ID.
        let rest = found.dropFirst(start.count)
        let inName = rest.prefix { $0.lowercased().contains("rudern") }
        #expect(inName.contains("Vorgebeugtes Rudern"))
        #expect(rest.dropFirst(inName.count).allSatisfy { !$0.lowercased().contains("rudern") })
    }

    @Test func filterUndEigeneUebungen() {
        let own = Exercise(id: "eigen-1A2B", name: "Aaa Sonderzug", primary: [.lats], equipment: .cable)
        #expect(names("", custom: [own]).first == "Aaa Sonderzug")
        #expect(names("", custom: [own]).count == all.count + 1)
        #expect(names("sonderzug", custom: [own]) == ["Aaa Sonderzug"])
        #expect(names("eigen", custom: [own]).contains("Aaa Sonderzug") == false)
        let filtered = ExerciseSearch().matches(muscle: .calves, equipment: .dumbbell)
        #expect(!filtered.isEmpty)
        #expect(filtered.allSatisfy { ($0.primary + $0.secondary).contains(.calves) && $0.equipment == .dumbbell })
    }
}
