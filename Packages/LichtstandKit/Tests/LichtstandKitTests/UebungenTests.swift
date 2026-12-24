import Foundation
import Testing
@testable import LichtstandKit

/// Stand der ersten Version. Gespeicherte Trainings verweisen auf diese IDs, sie und ihre Namen bleiben.
private let firstLibrary: [(String, String, UInt64)] = [
    ("barbell-bench-press", "Bankdrücken", 0x49492640443d551c),
    ("incline-barbell-bench-press", "Schrägbankdrücken", 0x56505a30d68e4e2f),
    ("close-grip-bench-press", "Enges Bankdrücken", 0x04eaf02896130e8b),
    ("dumbbell-bench-press", "Bankdrücken mit Kurzhanteln", 0xc5925f62c2e45c16),
    ("incline-dumbbell-press", "Schrägbankdrücken mit Kurzhanteln", 0xbfec64f73a41722b),
    ("dumbbell-fly", "Fliegende", 0x0c1f108d9bc54f6d),
    ("cable-fly", "Kabelzug-Fliegende", 0x76566a6cd7a4c76b),
    ("chest-press-machine", "Brustpresse", 0xaffca6b699511c75),
    ("pec-deck", "Butterfly", 0xb19c6905855ce95d),
    ("push-up", "Liegestütz", 0x2e83731813fd8f18),
    ("incline-push-up", "Erhöhter Liegestütz", 0xb03314c9f15a2dc3),
    ("dips", "Dips", 0x9025b8440c66f38c),
    ("deadlift", "Kreuzheben", 0x7a906278a52f4ede),
    ("sumo-deadlift", "Sumo-Kreuzheben", 0x282d3232c5a737ab),
    ("rack-pull", "Kreuzheben aus dem Rack", 0x770d3a548af5c5ee),
    ("barbell-row", "Vorgebeugtes Rudern", 0xf9e1a81bf1872bc6),
    ("pendlay-row", "Rudern vom Boden", 0xe835ab75765fefac),
    ("t-bar-row", "T-Bar-Rudern", 0x9a286d0bdb1144fb),
    ("dumbbell-row", "Einarmiges Rudern", 0xcbe5c0c15ef06792),
    ("chest-supported-row", "Rudern auf der Schrägbank", 0x95dfa59fb2af31d5),
    ("seated-cable-row", "Rudern am Kabel", 0xddc68894a39a32e2),
    ("lat-pulldown", "Latzug", 0xc40141a171139b6a),
    ("neutral-grip-pulldown", "Latzug mit engem Griff", 0x303b0073777bc7b4),
    ("straight-arm-pulldown", "Überzug am Kabel", 0xc3cde948b9996b38),
    ("pull-up", "Klimmzug", 0xf228590e8cdbceb1),
    ("chin-up", "Klimmzug im Untergriff", 0x3278b1c85156b7fd),
    ("assisted-pull-up", "Klimmzug mit Unterstützung", 0x82148062a52fe7fe),
    ("inverted-row", "Rudern im Hang", 0x4cf4b18876d1f197),
    ("face-pull", "Face Pull", 0xeba0d1a3dfd61998),
    ("shrug", "Schulterheben", 0x596417eeef9d5003),
    ("back-extension", "Rückenstrecker", 0x9557f2970d4e5816),
    ("good-morning", "Good Morning", 0x8b700ec3e393c013),
    ("overhead-press", "Schulterdrücken im Stand", 0x4678e5dde03f0977),
    ("push-press", "Schwungdrücken", 0x707fc02cdc208aaf),
    ("dumbbell-shoulder-press", "Schulterdrücken mit Kurzhanteln", 0x4002d0e1bdb3a26d),
    ("arnold-press", "Arnold Press", 0x8dad094159e58aac),
    ("shoulder-press-machine", "Schulterpresse", 0x9bc1f43f8e55d4c1),
    ("lateral-raise", "Seitheben", 0x1b7ca906cbbea20a),
    ("cable-lateral-raise", "Seitheben am Kabel", 0xa8e286785ac2a2ba),
    ("front-raise", "Frontheben", 0x992fed86e2bd1caf),
    ("rear-delt-fly", "Reverse Fly", 0xdfe5e4d544f73dde),
    ("reverse-pec-deck", "Reverse Butterfly", 0x3fa9584251e8857b),
    ("cable-external-rotation", "Außenrotation am Kabel", 0x886877a6e95f590e),
    ("band-pull-apart", "Band auseinanderziehen", 0x2916cf4e85f57870),
    ("landmine-press", "Landmine-Drücken", 0x608f6541d08b85bf),
    ("pike-push-up", "Pike-Liegestütz", 0xb0af9856bdc3fd53),
    ("barbell-curl", "Bizepscurl mit Langhantel", 0x068e0a212035ad16),
    ("ez-bar-curl", "Bizepscurl mit SZ-Stange", 0x10d3bedcbaa4e421),
    ("dumbbell-curl", "Bizepscurl mit Kurzhanteln", 0xc46875f6fb65e107),
    ("hammer-curl", "Hammercurl", 0x08125b3d28037433),
    ("incline-dumbbell-curl", "Curl auf der Schrägbank", 0xcb97406592d94588),
    ("preacher-curl", "Scottcurl", 0x0900f9f52c1ac0d4),
    ("cable-curl", "Curl am Kabel", 0x2e62e68b844b9923),
    ("triceps-pushdown", "Trizepsdrücken am Kabel", 0xb4e68c80387af457),
    ("rope-pushdown", "Trizepsdrücken mit Seil", 0x7e3bb92ff454f41d),
    ("overhead-triceps-extension", "Trizepsstrecken über Kopf", 0x07aa8c1af4fca119),
    ("skull-crusher", "Stirndrücken", 0x53d182e547dc8a67),
    ("bench-dip", "Bankdips", 0x2c6c70d1572eb3f0),
    ("wrist-curl", "Unterarmcurl", 0x4cef93937dc7286d),
    ("reverse-curl", "Curl im Obergriff", 0xbfcf1600151e8ee1),
    ("farmers-carry", "Farmer's Walk", 0x22b154b57302656e),
    ("dead-hang", "Aushängen an der Stange", 0x15596aba58e9949e),
    ("barbell-back-squat", "Kniebeuge", 0x829cdc088c75e9c2),
    ("front-squat", "Frontkniebeuge", 0x32c161a2054880bc),
    ("box-squat", "Kniebeuge auf die Box", 0xd3e28d07af0a1f0e),
    ("goblet-squat", "Goblet-Kniebeuge", 0x1c39e3bbbcbfda3e),
    ("hack-squat", "Hackenschmidt-Kniebeuge", 0x8069b2a1a4ba9d8f),
    ("leg-press", "Beinpresse", 0xc7e2865ca2a4a9b3),
    ("leg-extension", "Beinstrecker", 0x5441990d0020641b),
    ("bulgarian-split-squat", "Bulgarische Kniebeuge", 0xcee04e444a25ea60),
    ("split-squat", "Kniebeuge im Ausfallschritt", 0x45a0fe513ff42d33),
    ("walking-lunge", "Ausfallschritte im Gehen", 0x596bfb4584fc2c18),
    ("reverse-lunge", "Ausfallschritt rückwärts", 0x72eddfa6c8df15a3),
    ("lateral-lunge", "Seitlicher Ausfallschritt", 0x9cb6d4fd7ffdb69b),
    ("step-up", "Step-up", 0x105dcec35213ec38),
    ("single-leg-squat-to-box", "Einbeinige Kniebeuge auf die Box", 0x06c56300d31350c5),
    ("romanian-deadlift", "Rumänisches Kreuzheben", 0x7bd6012809e7722a),
    ("dumbbell-romanian-deadlift", "Rumänisches Kreuzheben mit Kurzhanteln", 0xaa3c339733232158),
    ("single-leg-romanian-deadlift", "Einbeiniges Kreuzheben", 0xb2ee39ec8acb57a6),
    ("lying-leg-curl", "Beinbeuger liegend", 0x11853e815c254652),
    ("seated-leg-curl", "Beinbeuger sitzend", 0x93b6c1b16ba9b23d),
    ("nordic-hamstring-curl", "Nordic Curl", 0xbebcb30393aa6aa3),
    ("copenhagen-plank", "Copenhagen Plank", 0x6c7dd93dd082a187),
    ("adductor-machine", "Adduktorenmaschine", 0x57cd230b805a122a),
    ("wall-sit", "Wandsitz", 0x11505a430ab5d479),
    ("hip-thrust", "Hip Thrust", 0xe712fff1632b7e8d),
    ("glute-bridge", "Brücke", 0x685ffa113203cc9a),
    ("single-leg-glute-bridge", "Einbeinige Brücke", 0x2ca22bd322c4d168),
    ("cable-pull-through", "Hüftstrecken am Kabel", 0xb328a3cc25181810),
    ("cable-kickback", "Kickback am Kabel", 0x632293dfc1db9af0),
    ("hip-abduction-machine", "Abduktorenmaschine", 0xb6eaa82cfe4b5772),
    ("band-lateral-walk", "Seitgang mit Band", 0xad068358d5248da1),
    ("standing-calf-raise", "Wadenheben stehend", 0x4bdf536690012345),
    ("seated-calf-raise", "Wadenheben sitzend", 0x4f35fd6f32063baf),
    ("single-leg-calf-raise", "Einbeiniges Wadenheben", 0xca900c64a369ae21),
    ("plank", "Unterarmstütz", 0xf13ef55c078ebb2a),
    ("side-plank", "Seitstütz", 0x2c7a8f78a3b60e0e),
    ("hollow-hold", "Hollow Hold", 0xfb2e8a2b2907be77),
    ("dead-bug", "Dead Bug", 0x9f6ebf544ce05e7f),
    ("bird-dog", "Vierfüßler diagonal", 0x3cfca4deb33c300f),
    ("crunch", "Crunch", 0xa32850467890914c),
    ("cable-crunch", "Crunch am Kabel", 0x264381fdea651862),
    ("hanging-knee-raise", "Knieheben im Hang", 0xd2ecd056af3df810),
    ("hanging-leg-raise", "Beinheben im Hang", 0x012961759e113a4d),
    ("ab-wheel", "Bauchroller", 0x51e2ade60328885e),
    ("russian-twist", "Russian Twist", 0xd2ac1b894b23c3e8),
    ("pallof-press", "Pallof Press", 0x94ce4ca9b2443e83),
    ("cable-woodchop", "Holzhacker am Kabel", 0xb344de2a616f8713),
    ("side-bend", "Seitbeuge", 0xa9ac52f55273b9fd),
    ("mountain-climber", "Bergsteiger", 0x13c4ad757259b81e),
    ("kettlebell-swing", "Kettlebell Swing", 0x74bace9ce5cfa6db),
    ("power-clean", "Power Clean", 0x6782180ba1b9417d),
    ("hang-clean", "Hang Clean", 0x325938392922455c),
    ("kettlebell-clean-and-press", "Umsetzen und Drücken mit Kettlebell", 0x48209c4fbe24081c),
    ("turkish-get-up", "Türkisches Aufstehen", 0x323b41b04fb8b0de),
    ("thruster", "Thruster", 0xd11d588c6e81678c),
    ("box-jump", "Kastensprung", 0xc3d17e3d6bfe8a22),
    ("broad-jump", "Standweitsprung", 0x33b4f02c60669190),
    ("skater-jump", "Skatersprung", 0xe86e5fa07ef3ab4f),
    ("medicine-ball-slam", "Medizinball-Slam", 0x226448947460c7ce),
    ("rotational-medicine-ball-throw", "Medizinball-Rotationswurf", 0x02cbe8d3c1ab88c8),
    ("sled-push", "Schlitten schieben", 0xb1db97b8705afcc8),
    ("battle-rope", "Battle Rope", 0xc0d2404dae8c715e),
    ("burpee", "Burpee", 0x7e03c456cb36c868),
    ("jump-rope", "Seilspringen", 0x5706f89094cbc61c),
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
        // Auch Muskeln, Gerät, Zeitmessung und Hinweis dürfen sich nicht unbemerkt ändern.
        #expect(firstLibrary.filter { ExerciseLibrary.find($0.0).map(fingerprint) != $0.2 }.map(\.0) == [])
    }

    /// FNV-1a über alle Angaben, weil `hashValue` bei jedem Lauf anders ausfällt.
    private func fingerprint(_ exercise: Exercise) -> UInt64 {
        let muscles = [exercise.primary, exercise.secondary].map { $0.map { "\($0)" }.joined(separator: ",") }
        let text = [exercise.name, muscles[0], muscles[1], "\(exercise.equipment)", "\(exercise.isTimed)", exercise.hint].joined(separator: "|")
        return text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    // MARK: Suche

    private func names(_ query: String, muscle: Muscle? = nil, equipment: Equipment? = nil, custom: [Exercise] = []) -> [String] {
        ExerciseSearch(custom: custom).matches(query, muscle: muscle, equipment: equipment).map(\.name)
    }

    @Test func sucheDeutschUndEnglisch() {
        #expect(names("Bankdrücken").first == "Bankdrücken")
        #expect(names("bench press").contains("Bankdrücken"))
        #expect(names("Bench-Press").first == names("bench press").first)
        #expect(names("Bench-Press").contains("Bankdrücken"))
        #expect(names("deadlift").contains("Kreuzheben"))
    }

    @Test func sucheMitUndOhneUmlaut() {
        let umlaut = names("rücken")
        #expect(!umlaut.isEmpty)
        #expect(names("rucken") == umlaut)
        #expect(names("Ruecken") == umlaut)
        #expect(names("Butterfly").first == "Butterfly")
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

    @Test(arguments: ["Sit-up", "T-Bar", "L-Sitz"]) func nameMitBindestrichZuerst(_ query: String) {
        #expect(names(query).first?.hasPrefix(query) == true)
    }

    @Test func rueckenVorBankdruecken() throws {
        let found = ExerciseSearch().matches("Rücken")
        let bench = try #require(found.firstIndex { $0.id == "barbell-bench-press" })
        let back: Set<Muscle> = [.upperBack, .lats, .lowerBack]
        let muscle = found.indices.filter { !back.isDisjoint(with: found[$0].primary) }
        #expect(muscle.count > 100)
        #expect(muscle.allSatisfy { $0 < bench })
        #expect(!found.prefix(20).contains { $0.name.contains("Bankdrücken") })
    }

    @Test(arguments: [
        ("Klimmzüge", "pull-up"), ("Liegestütze", "push-up"), ("Crunches", "crunch"), ("Curls", "barbell-curl"), ("pullup", "pull-up"),
        ("situp", "sit-up"), ("Trapbar", "trap-bar-deadlift"), ("hex bar", "trap-bar-deadlift"), ("Hyperextension", "back-extension"),
        ("Military Press", "overhead-press"), ("kniebeugen langhantel", "barbell-back-squat"),
        ("Sit-ups", "sit-up"), ("sit ups", "sit-up"), ("Pull-ups", "pull-up"), ("Push-ups", "push-up"), ("Step-ups", "step-up"), ("Latziehen", "lat-pulldown"),
    ]) func mehrzahlUndZweitnamen(_ query: String, _ id: String) {
        #expect(ExerciseSearch().matches(query).contains { $0.id == id })
    }

    @Test func muskelVorGeraetVorKennung() throws {
        // Hauptmuskel vor Nebenmuskel: „Trizeps“ mischt kein Bankdrücken unter die Trizepsübungen.
        let triceps = ExerciseSearch().matches("trizeps").filter { !$0.name.lowercased().contains("trizeps") }
        let firstSecondary = try #require(triceps.firstIndex { !$0.primary.contains(.triceps) })
        #expect(firstSecondary > 5)
        #expect(triceps[firstSecondary...].allSatisfy { !$0.primary.contains(.triceps) })
        // Gerät vor Kennung: „band“ ist Gerät und steht auch in englischen Kennungen.
        // „Bänder“ im Namen zählt als Namenstreffer.
        let band = ExerciseSearch().matches("band").filter { !$0.name.lowercased().replacingOccurrences(of: "ä", with: "a").contains("band") }
        let lastDevice = try #require(band.lastIndex { $0.equipment == .band })
        #expect(band[..<lastDevice].filter { $0.equipment != .band }.map(\.id) == [])
    }

    @Test(arguments: [("Kniebeugen", "barbell-back-squat"), ("Klimmzüge", "pull-up"), ("Situps", "sit-up"), ("Sit-ups", "sit-up")])
    func mehrzahlZeigtDieGrunduebungZuerst(_ query: String, _ id: String) {
        #expect(ExerciseSearch().matches(query).first?.id == id)
    }

    @Test func abschnitteNachBuchstaben() {
        let list = ExerciseSearch().matches()
        let sections = ExerciseSearch().sections(list)
        #expect(sections.flatMap(\.exercises) == list)
        #expect(sections.map(\.id) == sections.map(\.id).sorted())
        #expect(sections.first?.id == "A")
        #expect(sections.contains { $0.id == "U" && $0.exercises.contains { $0.name.hasPrefix("Ü") } })
    }

    /// Gängige Suchwörter und was ganz oben stehen muss: eine Übung oder mit „@“ deren Hauptmuskel.
    @Test(arguments: [
        ("Bankdrücken", "barbell-bench-press"), ("bench press", "barbell-bench-press"), ("bench", "barbell-bench-press"),
        ("Kniebeuge", "barbell-back-squat"), ("Kniebeugen", "barbell-back-squat"), ("squat", "barbell-back-squat"), ("squats", "barbell-back-squat"),
        ("front squat", "front-squat"), ("Frontkniebeugen", "front-squat"), ("Kreuzheben", "deadlift"), ("deadlift", "deadlift"),
        ("rdl", "romanian-deadlift"), ("Rumänisches Kreuzheben", "romanian-deadlift"), ("Klimmzug", "pull-up"), ("Klimmzüge", "pull-up"),
        ("pull up", "pull-up"), ("Pull-ups", "pull-up"), ("pullups", "pull-up"), ("Klimmzug weit", "pull-up"), ("chin up", "chin-up"),
        ("chin ups", "chin-up"), ("Liegestütz", "push-up"), ("Liegestütze", "push-up"), ("push up", "push-up"), ("Push-ups", "push-up"),
        ("pushups", "push-up"), ("Sit-up", "sit-up"), ("Sit-ups", "sit-up"), ("situps", "sit-up"), ("Crunches", "crunch"),
        ("Dips", "dips"), ("leg press", "leg-press"), ("leg press machine", "leg-press"), ("Beinpresse", "leg-press"),
        ("leg extension", "leg-extension"), ("Beinstrecker", "leg-extension"), ("leg curl", "@hamstrings"), ("Rudern", "@upperBack"),
        ("row", "@upperBack"), ("Langhantelrudern", "barbell-row"), ("barbell row", "barbell-row"), ("Kurzhantelrudern", "dumbbell-row"),
        ("Kabelrudern", "seated-cable-row"), ("Rudern eng", "seated-cable-row"), ("Latzug", "lat-pulldown"), ("Latziehen", "lat-pulldown"),
        ("lat pulldown", "lat-pulldown"), ("Latzug breit", "wide-grip-lat-pulldown"), ("Schulterdrücken", "overhead-press"),
        ("overhead press", "overhead-press"), ("military press", "overhead-press"), ("OHP", "overhead-press"), ("shoulder press", "@shoulders"),
        ("Seitheben", "lateral-raise"), ("lateral raise", "lateral-raise"), ("Frontheben", "front-raise"), ("Wadenheben", "@calves"),
        ("calf raise", "@calves"), ("Ausfallschritt", "@quads"), ("lunges", "@quads"), ("Unterarmstütz", "plank"), ("plank", "plank"),
        ("Butterfly", "pec-deck"), ("chest fly", "dumbbell-fly"), ("Fliegende", "dumbbell-fly"), ("hip thrust", "hip-thrust"),
        ("face pull", "face-pull"), ("Hyperextension", "back-extension"), ("trap bar", "trap-bar-deadlift"), ("hex bar", "trap-bar-deadlift"),
        ("hexbar", "trap-bar-deadlift"), ("bicep curl", "@biceps"), ("biceps curls", "@biceps"), ("bicep", "@biceps"), ("biceps", "@biceps"),
        ("Bizeps", "@biceps"), ("Bizepscurl", "@biceps"), ("Bizepscurl Kabel", "cable-curl"), ("Bizepscurls am Kabel", "cable-curl"),
        ("Bizepscurl Maschine", "@biceps"), ("Kurzhantelcurls", "dumbbell-curl"), ("Kurzhantelbankdrücken", "dumbbell-bench-press"),
        ("triceps", "@triceps"), ("Trizeps", "@triceps"), ("Bauchmuskeln", "@abs"), ("Bauch", "@abs"), ("abs", "@abs"), ("core", "@abs"),
        ("quads", "@quads"), ("calves", "@calves"), ("Waden", "@calves"), ("Brust", "@chest"), ("chest", "@chest"), ("Rücken", "@upperBack"),
        ("Gesäß", "@glutes"), ("glutes", "@glutes"), ("hamstrings", "@hamstrings"), ("Schultern", "@shoulders"),
        ("Bankdrüken", "barbell-bench-press"), ("Trizepsdrüken", "@triceps"), ("Kreutzheben", "deadlift"), ("Kniebeugge", "barbell-back-squat"),
        ("Curls mit Langhantel", "barbell-curl"), ("Curls im Sitzen", "seated-dumbbell-curl"),
    ]) func gaengigesSuchwort(_ query: String, _ expected: String) throws {
        let first = try #require(ExerciseSearch().matches(query).first, "Nichts zu „\(query)“")
        if expected.hasPrefix("@") {
            let back: Set<Muscle> = [.upperBack, .lats, .lowerBack]
            #expect(first.primary.contains { "@\($0)" == expected || expected == "@upperBack" && back.contains($0) }, "\(first.name)")
        } else {
            #expect(first.id == expected, "\(first.name)")
        }
    }

    /// Lieber nichts als Zufälliges.
    @Test(arguments: ["Nacken", "hinge", "Hocke", "Käfer", "xyzq", "Zirkel"]) func bleibtLeer(_ query: String) {
        #expect(ExerciseSearch().matches(query).map(\.name) == [])
    }

    @Test func smithMachineMeintDieMultipresse() {
        #expect(ExerciseSearch().matches("smith machine").first?.name.contains("Multipresse") == true)
    }

    @Test(arguments: [
        ("Widerstandsbänder", Equipment.band), ("Eigengewicht", .bodyweight), ("smith machine", .machine),
    ]) func geraetUnterAnderemNamen(_ query: String, _ equipment: Equipment) {
        #expect(ExerciseSearch().matches(query).first?.equipment == equipment)
    }

    @Test func jederVolleNameStehtOben() {
        let search = ExerciseSearch()
        #expect(all.filter { search.matches($0.name).first?.id != $0.id }.map(\.name) == [])
    }

    @Test func nurZeichenOhneTreffer() {
        #expect(names("-").isEmpty)
        #expect(names("🍕").isEmpty)
        #expect(names("  ").count == all.count)
        #expect(!names("sz").contains { $0.contains("Reißzug") })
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
