import Foundation

/// Mitgelieferte Übungen. IDs sind stabil und dürfen nie geändert werden, gespeicherte Trainings verweisen darauf.
public enum ExerciseLibrary {
    public static let all: [Exercise] = groups.flatMap { $0 }
    /// Die Grundübungen stehen hier, der große Rest nach Körperbereich in `Uebungskatalog/`.
    private static let groups: [[Exercise]] = [
        chest, back, shoulders, arms, legs, glutesAndCalves, core, athletic,
        chestCatalog1, chestCatalog2, backCatalog1, backCatalog2, shoulderCatalog1, shoulderCatalog2, armCatalog1, armCatalog2, forearmCatalog,
        legCatalog1, legCatalog2, legCatalog3, gluteCatalog, trunkCatalog1, trunkCatalog2, athleticsCatalog,
    ]
    private static let index = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    public static func find(_ id: String) -> Exercise? { index[id] }

    static func e(_ id: String, _ name: String, _ primary: [Muscle], _ secondary: [Muscle], _ equipment: Equipment, timed: Bool = false, _ hint: String) -> Exercise {
        Exercise(id: id, name: name, primary: primary, secondary: secondary, equipment: equipment, isTimed: timed, hint: hint)
    }

    private static let chest: [Exercise] = [
        e("barbell-bench-press", "Bankdrücken", [.chest], [.triceps, .shoulders], .barbell, "Schulterblätter nach hinten unten ziehen, Füße fest am Boden. Stange zur unteren Brust führen und gerade hochdrücken."),
        e("incline-barbell-bench-press", "Schrägbankdrücken", [.chest], [.shoulders, .triceps], .barbell, "Bank auf etwa 30 Grad stellen. Stange zur oberen Brust absenken, Ellbogen leicht nach innen."),
        e("close-grip-bench-press", "Enges Bankdrücken", [.triceps], [.chest, .shoulders], .barbell, "Schulterbreit greifen und die Ellbogen nah am Körper lassen."),
        e("dumbbell-bench-press", "Bankdrücken mit Kurzhanteln", [.chest], [.triceps, .shoulders], .dumbbell, "Hanteln neben der Brust tief absenken, oben nicht zusammenschlagen."),
        e("incline-dumbbell-press", "Schrägbankdrücken mit Kurzhanteln", [.chest], [.shoulders, .triceps], .dumbbell, "Bank flach schräg stellen und die Hanteln kontrolliert neben die obere Brust führen."),
        e("dumbbell-fly", "Fliegende", [.chest], [.shoulders], .dumbbell, "Arme leicht gebeugt lassen und weit öffnen, bis du eine Dehnung in der Brust spürst."),
        e("cable-fly", "Kabelzug-Fliegende", [.chest], [.shoulders], .cable, "Einen Schritt vor die Rollen treten und die Hände im Bogen vor der Brust zusammenführen."),
        e("chest-press-machine", "Brustpresse", [.chest], [.triceps, .shoulders], .machine, "Griffe auf Brusthöhe einstellen, Rücken bleibt an der Lehne."),
        e("pec-deck", "Butterfly", [.chest], [], .machine, "Mit den Oberarmen drücken, nicht mit den Händen. Langsam öffnen."),
        e("push-up", "Liegestütz", [.chest], [.triceps, .shoulders, .abs], .bodyweight, "Körper bleibt eine gerade Linie, Bauch und Gesäß sind angespannt."),
        e("incline-push-up", "Erhöhter Liegestütz", [.chest], [.triceps, .shoulders], .bodyweight, "Hände auf eine stabile Bank setzen. Je höher die Bank, desto leichter."),
        e("dips", "Dips", [.chest, .triceps], [.shoulders], .bodyweight, "Leicht nach vorn lehnen und nur so tief gehen, wie die Schultern ruhig bleiben."),
    ]

    private static let back: [Exercise] = [
        e("deadlift", "Kreuzheben", [.hamstrings, .glutes, .lowerBack], [.upperBack, .lats, .quads, .forearms], .barbell, "Stange nah am Schienbein, Rücken gerade. Den Boden wegdrücken, statt die Stange hochzureißen."),
        e("sumo-deadlift", "Sumo-Kreuzheben", [.glutes, .adductors, .quads], [.hamstrings, .lowerBack, .upperBack], .barbell, "Breiter Stand, Zehen nach außen, Knie folgen den Zehen."),
        e("rack-pull", "Kreuzheben aus dem Rack", [.lowerBack, .upperBack], [.glutes, .hamstrings, .forearms], .barbell, "Stange startet kurz unter dem Knie. Oben aufrecht stehen, nicht zurücklehnen."),
        e("barbell-row", "Vorgebeugtes Rudern", [.upperBack, .lats], [.biceps, .lowerBack], .barbell, "Oberkörper fast waagerecht halten und die Stange zum Bauchnabel ziehen."),
        e("pendlay-row", "Rudern vom Boden", [.upperBack, .lats], [.biceps, .lowerBack], .barbell, "Jede Wiederholung startet ruhig vom Boden, der Rücken bleibt waagerecht."),
        e("t-bar-row", "T-Bar-Rudern", [.upperBack, .lats], [.biceps, .lowerBack], .barbell, "Brust raus und die Ellbogen eng nach hinten ziehen."),
        e("dumbbell-row", "Einarmiges Rudern", [.lats, .upperBack], [.biceps], .dumbbell, "Auf der Bank abstützen und den Ellbogen Richtung Hüfte ziehen, ohne den Rumpf zu drehen."),
        e("chest-supported-row", "Rudern auf der Schrägbank", [.upperBack], [.lats, .biceps], .dumbbell, "Mit der Brust auf die Bank legen, so bleibt der untere Rücken entlastet."),
        e("seated-cable-row", "Rudern am Kabel", [.upperBack, .lats], [.biceps], .cable, "Aufrecht sitzen, erst die Schulterblätter und dann die Arme nach hinten ziehen."),
        e("lat-pulldown", "Latzug", [.lats], [.biceps, .upperBack], .cable, "Stange zur oberen Brust ziehen, Ellbogen zeigen nach unten."),
        e("neutral-grip-pulldown", "Latzug mit engem Griff", [.lats], [.biceps, .upperBack], .cable, "Handflächen zeigen zueinander. Oben die Arme ganz lang werden lassen."),
        e("straight-arm-pulldown", "Überzug am Kabel", [.lats], [.triceps, .abs], .cable, "Arme fast gestreckt lassen und die Stange im Bogen zu den Oberschenkeln führen."),
        e("pull-up", "Klimmzug", [.lats], [.biceps, .upperBack, .forearms], .bodyweight, "Aus dem langen Hang starten und die Brust zur Stange bringen, ohne Schwung."),
        e("chin-up", "Klimmzug im Untergriff", [.lats, .biceps], [.upperBack, .forearms], .bodyweight, "Handflächen zeigen zu dir, Ellbogen bleiben vor dem Körper."),
        e("assisted-pull-up", "Klimmzug mit Unterstützung", [.lats], [.biceps, .upperBack], .machine, "So viel Hilfe wählen, dass acht saubere Wiederholungen gehen."),
        e("inverted-row", "Rudern im Hang", [.upperBack], [.lats, .biceps, .abs], .bodyweight, "Unter einer festen Stange hängen, Körper gerade halten und die Brust hochziehen."),
        e("face-pull", "Face Pull", [.upperBack, .shoulders], [], .cable, "Seil auf Augenhöhe zur Stirn ziehen und die Hände nach außen drehen."),
        e("shrug", "Schulterheben", [.upperBack], [.forearms], .dumbbell, "Schultern gerade nach oben ziehen, kurz halten, nicht kreisen."),
        e("back-extension", "Rückenstrecker", [.lowerBack], [.glutes, .hamstrings], .bodyweight, "Aus der Hüfte beugen und nur bis zur geraden Linie aufrichten."),
        e("good-morning", "Good Morning", [.hamstrings, .lowerBack], [.glutes], .barbell, "Leicht beginnen. Hüfte nach hinten schieben, Knie bleiben weich, Rücken gerade."),
    ]

    private static let shoulders: [Exercise] = [
        e("overhead-press", "Schulterdrücken im Stand", [.shoulders], [.triceps, .upperBack, .abs], .barbell, "Gesäß und Bauch anspannen, die Stange nah am Gesicht vorbei nach oben drücken."),
        e("push-press", "Schwungdrücken", [.shoulders], [.triceps, .quads, .glutes], .barbell, "Kurz in die Knie gehen und den Schwung aus den Beinen in die Stange geben."),
        e("dumbbell-shoulder-press", "Schulterdrücken mit Kurzhanteln", [.shoulders], [.triceps], .dumbbell, "Im Sitzen den Rücken anlehnen und die Hanteln leicht vor dem Körper drücken."),
        e("arnold-press", "Arnold Press", [.shoulders], [.triceps], .dumbbell, "Mit den Handflächen zu dir starten und beim Drücken nach vorn drehen."),
        e("shoulder-press-machine", "Schulterpresse", [.shoulders], [.triceps], .machine, "Sitz so einstellen, dass die Griffe auf Ohrhöhe starten."),
        e("lateral-raise", "Seitheben", [.shoulders], [], .dumbbell, "Arme leicht gebeugt bis auf Schulterhöhe heben, langsam absenken."),
        e("cable-lateral-raise", "Seitheben am Kabel", [.shoulders], [], .cable, "Kabel hinter dem Körper führen und den Arm ohne Schwung zur Seite heben."),
        e("front-raise", "Frontheben", [.shoulders], [.chest], .dumbbell, "Abwechselnd bis auf Augenhöhe heben, der Rumpf bleibt still."),
        e("rear-delt-fly", "Reverse Fly", [.shoulders, .upperBack], [], .dumbbell, "Weit vorbeugen und die Arme zur Seite öffnen, als würdest du etwas umarmen, nur rückwärts."),
        e("reverse-pec-deck", "Reverse Butterfly", [.shoulders, .upperBack], [], .machine, "Brust am Polster lassen und mit den Ellbogen nach hinten führen."),
        e("cable-external-rotation", "Außenrotation am Kabel", [.shoulders], [], .cable, "Ellbogen am Körper fixieren und den Unterarm langsam nach außen drehen. Leichtes Gewicht reicht."),
        e("band-pull-apart", "Band auseinanderziehen", [.upperBack], [.shoulders], .band, "Arme gestreckt vor der Brust halten und das Band bis zur Brust öffnen."),
        e("landmine-press", "Landmine-Drücken", [.shoulders, .chest], [.triceps, .abs], .barbell, "Stange in der Ecke fixieren und einarmig schräg nach vorn oben drücken."),
        e("pike-push-up", "Pike-Liegestütz", [.shoulders], [.triceps, .chest], .bodyweight, "Hüfte hoch, Kopf Richtung Boden zwischen die Hände führen."),
    ]

    private static let arms: [Exercise] = [
        e("barbell-curl", "Bizepscurl mit Langhantel", [.biceps], [.forearms], .barbell, "Ellbogen bleiben an der Seite, der Oberkörper schwingt nicht mit."),
        e("ez-bar-curl", "Bizepscurl mit SZ-Stange", [.biceps], [.forearms], .barbell, "Die schräge Griffstelle nutzen, das schont die Handgelenke."),
        e("dumbbell-curl", "Bizepscurl mit Kurzhanteln", [.biceps], [.forearms], .dumbbell, "Beim Heben die Handfläche nach oben drehen und langsam absenken."),
        e("hammer-curl", "Hammercurl", [.biceps, .forearms], [], .dumbbell, "Daumen zeigen durchgehend nach oben."),
        e("incline-dumbbell-curl", "Curl auf der Schrägbank", [.biceps], [.forearms], .dumbbell, "Arme hinter dem Körper hängen lassen, so wird der Bizeps vorgedehnt."),
        e("preacher-curl", "Scottcurl", [.biceps], [.forearms], .machine, "Oberarme liegen ganz auf dem Polster, unten nicht durchschlagen."),
        e("cable-curl", "Curl am Kabel", [.biceps], [.forearms], .cable, "Einen Schritt zurück treten, damit die Spannung auch unten bleibt."),
        e("triceps-pushdown", "Trizepsdrücken am Kabel", [.triceps], [], .cable, "Oberarme bleiben am Körper, unten kurz strecken."),
        e("rope-pushdown", "Trizepsdrücken mit Seil", [.triceps], [], .cable, "Unten das Seil leicht auseinanderziehen."),
        e("overhead-triceps-extension", "Trizepsstrecken über Kopf", [.triceps], [], .cable, "Ellbogen zeigen nach vorn und bleiben ruhig, tief hinter den Kopf absenken."),
        e("skull-crusher", "Stirndrücken", [.triceps], [], .barbell, "Stange knapp hinter den Kopf absenken, Oberarme leicht nach hinten geneigt."),
        e("bench-dip", "Bankdips", [.triceps], [.chest, .shoulders], .bodyweight, "Gesäß nah an der Bank führen und nur bis etwa 90 Grad im Ellbogen absenken."),
        e("wrist-curl", "Unterarmcurl", [.forearms], [], .dumbbell, "Unterarme auf der Bank ablegen und nur die Handgelenke bewegen."),
        e("reverse-curl", "Curl im Obergriff", [.forearms], [.biceps], .barbell, "Handrücken zeigen nach oben, Handgelenke bleiben gerade."),
        e("farmers-carry", "Farmer's Walk", [.forearms, .upperBack], [.abs, .obliques, .calves], .dumbbell, timed: true, "Schwere Gewichte neben dem Körper tragen, aufrecht und mit kurzen Schritten gehen."),
        e("dead-hang", "Aushängen an der Stange", [.forearms], [.lats, .shoulders], .bodyweight, timed: true, "Schultern leicht aktiv halten und ruhig weiteratmen."),
    ]

    private static let legs: [Exercise] = [
        e("barbell-back-squat", "Kniebeuge", [.quads, .glutes], [.adductors, .hamstrings, .lowerBack, .abs], .barbell, "Füße etwa schulterbreit, Knie folgen den Zehen. So tief gehen, wie der Rücken neutral bleibt."),
        e("front-squat", "Frontkniebeuge", [.quads], [.glutes, .upperBack, .abs], .barbell, "Ellbogen hoch halten, damit die Stange auf den Schultern liegt."),
        e("box-squat", "Kniebeuge auf die Box", [.quads, .glutes], [.hamstrings, .lowerBack], .barbell, "Hüfte zurückschieben, kurz auf der Box absetzen, ohne die Spannung zu verlieren."),
        e("goblet-squat", "Goblet-Kniebeuge", [.quads, .glutes], [.abs, .adductors], .kettlebell, "Gewicht vor der Brust halten, Ellbogen gehen unten zwischen die Knie."),
        e("hack-squat", "Hackenschmidt-Kniebeuge", [.quads], [.glutes], .machine, "Rücken fest am Polster, die Füße schulterbreit auf der Platte."),
        e("leg-press", "Beinpresse", [.quads, .glutes], [.hamstrings, .adductors], .machine, "Nur so tief gehen, dass das Becken auf dem Polster bleibt. Knie oben nicht durchdrücken."),
        e("leg-extension", "Beinstrecker", [.quads], [], .machine, "Drehachse auf Kniehöhe einstellen, oben kurz halten."),
        e("bulgarian-split-squat", "Bulgarische Kniebeuge", [.quads, .glutes], [.adductors, .hamstrings], .dumbbell, "Hinteren Fuß auf die Bank legen und gerade nach unten sinken."),
        e("split-squat", "Kniebeuge im Ausfallschritt", [.quads, .glutes], [.adductors], .bodyweight, "Schrittstellung halten und das hintere Knie Richtung Boden führen."),
        e("walking-lunge", "Ausfallschritte im Gehen", [.quads, .glutes], [.hamstrings, .adductors], .dumbbell, "Lange Schritte, der Oberkörper bleibt aufrecht."),
        e("reverse-lunge", "Ausfallschritt rückwärts", [.quads, .glutes], [.hamstrings, .adductors], .dumbbell, "Nach hinten steigen, das schont die Knie. Vorn über die ganze Sohle hochdrücken."),
        e("lateral-lunge", "Seitlicher Ausfallschritt", [.adductors, .glutes], [.quads], .dumbbell, "Weit zur Seite steigen, Hüfte zurück, das andere Bein bleibt gestreckt."),
        e("step-up", "Step-up", [.quads, .glutes], [.hamstrings, .calves], .dumbbell, "Ganzen Fuß auf die Kiste setzen und ohne Abstoßen vom Boden hochsteigen."),
        e("single-leg-squat-to-box", "Einbeinige Kniebeuge auf die Box", [.quads, .glutes], [.abs, .adductors], .bodyweight, "Langsam hinsetzen, das Knie bleibt über dem Fuß."),
        e("romanian-deadlift", "Rumänisches Kreuzheben", [.hamstrings, .glutes], [.lowerBack, .forearms], .barbell, "Hüfte weit nach hinten schieben, Stange nah am Bein, bis du die Dehnung hinten spürst."),
        e("dumbbell-romanian-deadlift", "Rumänisches Kreuzheben mit Kurzhanteln", [.hamstrings, .glutes], [.lowerBack], .dumbbell, "Hanteln gleiten am Oberschenkel entlang, Knie bleiben leicht gebeugt."),
        e("single-leg-romanian-deadlift", "Einbeiniges Kreuzheben", [.hamstrings, .glutes], [.lowerBack, .abs], .dumbbell, "Hüfte gerade halten, Oberkörper und hinteres Bein bewegen sich zusammen."),
        e("lying-leg-curl", "Beinbeuger liegend", [.hamstrings], [.calves], .machine, "Hüfte bleibt auf dem Polster, langsam absenken."),
        e("seated-leg-curl", "Beinbeuger sitzend", [.hamstrings], [.calves], .machine, "Oberschenkel fest fixieren und die Fersen unter den Sitz ziehen."),
        e("nordic-hamstring-curl", "Nordic Curl", [.hamstrings], [.glutes], .bodyweight, "Füße fixieren und den Oberkörper so langsam wie möglich nach vorn sinken lassen. Mit wenigen Wiederholungen beginnen."),
        e("copenhagen-plank", "Copenhagen Plank", [.adductors], [.obliques, .abs], .bodyweight, timed: true, "Oberes Bein auf der Bank ablegen und die Hüfte anheben. Mit gebeugtem Knie ist es leichter."),
        e("adductor-machine", "Adduktorenmaschine", [.adductors], [], .machine, "Beine langsam öffnen und kontrolliert schließen."),
        e("wall-sit", "Wandsitz", [.quads], [.glutes], .bodyweight, timed: true, "Rücken flach an die Wand, Knie etwa im rechten Winkel."),
    ]

    private static let glutesAndCalves: [Exercise] = [
        e("hip-thrust", "Hip Thrust", [.glutes], [.hamstrings, .quads], .barbell, "Schulterblätter auf der Bank, Kinn zur Brust, oben das Gesäß fest anspannen."),
        e("glute-bridge", "Brücke", [.glutes], [.hamstrings], .bodyweight, "Fersen nah am Gesäß, Hüfte heben, bis Knie, Hüfte und Schultern eine Linie bilden."),
        e("single-leg-glute-bridge", "Einbeinige Brücke", [.glutes], [.hamstrings, .abs], .bodyweight, "Becken gerade halten, das freie Bein bleibt gestreckt."),
        e("cable-pull-through", "Hüftstrecken am Kabel", [.glutes, .hamstrings], [.lowerBack], .cable, "Mit dem Rücken zum Kabel stehen und die Bewegung nur aus der Hüfte holen."),
        e("cable-kickback", "Kickback am Kabel", [.glutes], [.hamstrings], .cable, "Bein gerade nach hinten führen, ohne ins Hohlkreuz zu fallen."),
        e("hip-abduction-machine", "Abduktorenmaschine", [.glutes], [], .machine, "Leicht vorlehnen und die Knie kontrolliert nach außen drücken."),
        e("band-lateral-walk", "Seitgang mit Band", [.glutes], [.quads], .band, "Band über den Knien, tief bleiben und kleine Schritte zur Seite gehen."),
        e("standing-calf-raise", "Wadenheben stehend", [.calves], [], .machine, "Ganz tief in die Dehnung und bis auf die Zehenspitzen."),
        e("seated-calf-raise", "Wadenheben sitzend", [.calves], [], .machine, "Langsam absenken, oben eine Sekunde halten."),
        e("single-leg-calf-raise", "Einbeiniges Wadenheben", [.calves], [], .bodyweight, "Auf einer Stufe stehen und die Ferse unter die Kante sinken lassen."),
    ]

    private static let core: [Exercise] = [
        e("plank", "Unterarmstütz", [.abs], [.obliques, .shoulders, .glutes], .bodyweight, timed: true, "Ellbogen unter den Schultern, Gesäß anspannen, der Rücken hängt nicht durch."),
        e("side-plank", "Seitstütz", [.obliques], [.abs, .glutes, .shoulders], .bodyweight, timed: true, "Hüfte hoch, Kopf in Verlängerung der Wirbelsäule."),
        e("hollow-hold", "Hollow Hold", [.abs], [.obliques], .bodyweight, timed: true, "Unteren Rücken in den Boden drücken. Beine höher nehmen macht es leichter."),
        e("dead-bug", "Dead Bug", [.abs], [.obliques], .bodyweight, "Gegenüberliegenden Arm und Bein absenken, der untere Rücken bleibt am Boden."),
        e("bird-dog", "Vierfüßler diagonal", [.lowerBack, .abs], [.glutes, .shoulders], .bodyweight, "Arm und Gegenbein strecken, das Becken bleibt ruhig."),
        e("crunch", "Crunch", [.abs], [], .bodyweight, "Nur die Schulterblätter anheben, nicht am Kopf ziehen."),
        e("cable-crunch", "Crunch am Kabel", [.abs], [.obliques], .cable, "Im Knien den Oberkörper einrollen, die Hüfte bleibt still."),
        e("hanging-knee-raise", "Knieheben im Hang", [.abs], [.forearms, .obliques], .bodyweight, "Becken nach oben kippen, ohne zu schwingen."),
        e("hanging-leg-raise", "Beinheben im Hang", [.abs], [.forearms, .obliques], .bodyweight, "Beine möglichst gestreckt heben und langsam ablassen."),
        e("ab-wheel", "Bauchroller", [.abs], [.lats, .shoulders, .lowerBack], .other, "Aus den Knien starten und nur so weit rollen, wie der Rücken rund bleibt."),
        e("russian-twist", "Russian Twist", [.obliques], [.abs], .bodyweight, "Aus dem Brustkorb drehen, nicht nur mit den Armen."),
        e("pallof-press", "Pallof Press", [.obliques, .abs], [.shoulders], .cable, "Seitlich zum Kabel stehen, die Hände vorstrecken und der Drehung widerstehen."),
        e("cable-woodchop", "Holzhacker am Kabel", [.obliques], [.abs, .shoulders], .cable, "Von oben diagonal nach unten ziehen, die Hüfte dreht leicht mit."),
        e("side-bend", "Seitbeuge", [.obliques], [], .dumbbell, "Gewicht nur auf einer Seite halten und gerade zur Seite neigen."),
        e("mountain-climber", "Bergsteiger", [.abs], [.quads, .shoulders], .bodyweight, timed: true, "In der Stützposition die Knie im Wechsel nach vorn ziehen, die Hüfte bleibt tief."),
    ]

    private static let athletic: [Exercise] = [
        e("kettlebell-swing", "Kettlebell Swing", [.glutes, .hamstrings], [.lowerBack, .abs, .shoulders], .kettlebell, "Der Schwung kommt aus der Hüfte, die Arme führen nur."),
        e("power-clean", "Power Clean", [.glutes, .quads, .upperBack], [.hamstrings, .shoulders, .calves], .barbell, "Stange nah am Körper beschleunigen und schnell unter die Stange kommen. Technik zuerst leicht üben."),
        e("hang-clean", "Hang Clean", [.glutes, .upperBack], [.hamstrings, .quads, .shoulders], .barbell, "Start über dem Knie, dann Hüfte und Knie explosiv strecken."),
        e("kettlebell-clean-and-press", "Umsetzen und Drücken mit Kettlebell", [.shoulders, .glutes], [.triceps, .abs, .hamstrings], .kettlebell, "Kugel eng am Körper hochführen, kurz sammeln, dann drücken."),
        e("turkish-get-up", "Türkisches Aufstehen", [.shoulders, .abs], [.glutes, .obliques, .quads], .kettlebell, "Den Blick zur Kugel richten und jeden Schritt einzeln machen."),
        e("thruster", "Thruster", [.quads, .shoulders], [.glutes, .triceps], .barbell, "Aus der Frontkniebeuge ohne Pause über Kopf drücken."),
        e("box-jump", "Kastensprung", [.quads, .glutes], [.calves, .hamstrings], .bodyweight, "Weich mit dem ganzen Fuß landen und heruntersteigen statt springen."),
        e("broad-jump", "Standweitsprung", [.glutes, .quads], [.hamstrings, .calves], .bodyweight, "Mit den Armen Schwung holen und stabil auf beiden Füßen landen."),
        e("skater-jump", "Skatersprung", [.glutes, .quads], [.adductors, .calves], .bodyweight, "Seitlich von Bein zu Bein springen und jede Landung kurz halten."),
        e("medicine-ball-slam", "Medizinball-Slam", [.abs, .lats], [.shoulders, .glutes], .other, "Ball über Kopf führen und mit dem ganzen Körper auf den Boden werfen."),
        e("rotational-medicine-ball-throw", "Medizinball-Rotationswurf", [.obliques], [.shoulders, .glutes, .chest], .other, "Seitlich zur Wand stehen, die Drehung beginnt in der Hüfte."),
        e("sled-push", "Schlitten schieben", [.quads, .glutes], [.calves, .hamstrings], .other, timed: true, "Arme gestreckt, Rücken gerade, mit kräftigen kurzen Schritten schieben."),
        e("battle-rope", "Battle Rope", [.shoulders], [.abs, .forearms, .upperBack], .other, timed: true, "Leicht in die Knie gehen und gleichmäßige Wellen schlagen."),
        e("burpee", "Burpee", [.quads, .chest], [.shoulders, .triceps, .abs], .bodyweight, "In einem ruhigen Rhythmus bleiben, die Stützposition sauber halten."),
        e("jump-rope", "Seilspringen", [.calves], [.quads, .shoulders], .other, timed: true, "Klein und locker auf dem Vorfuß springen, das Seil kommt aus dem Handgelenk."),
    ]
}
