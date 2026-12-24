// Mitgelieferte Übungen: Athletik. Listen klein halten, damit der Compiler schnell bleibt.

extension ExerciseLibrary {
    static let athleticsCatalog: [Exercise] = [
        e("kettlebell-sumo-high-pull", "Kettlebell Sumo High Pull", [.upperBack, .glutes], [.hamstrings, .shoulders, .biceps], .kettlebell, "Breiter Stand, aus der Hüfte strecken und die Kugel mit hohen Ellbogen zur Brust ziehen."),
        e("medicine-ball-chop", "Medizinball-Holzhacker", [.obliques, .abs], [.shoulders, .glutes], .other, "Ball von oben neben dem Ohr schräg zum gegenüberliegenden Knie führen."),
        e("wall-ball", "Wall Balls", [.quads, .glutes], [.shoulders, .triceps, .abs], .other, "Aus der Kniebeuge den Ball an die Wand zum Ziel werfen und in der Beuge fangen."),
        e("jumping-jack-squat", "Grätschsprung-Kniebeuge", [.quads, .glutes], [.calves, .adductors], .bodyweight, "Aus dem engen Stand in eine breite Beuge springen und zurück. Erst flach beugen, die Knie zeigen zu den Zehen."),
        e("pogo-jump", "Pogo-Sprünge", [.calves], [.quads], .bodyweight, timed: true, "Mit fast gestreckten Knien kurz und federnd auf dem Fußballen hüpfen. Mit 10 bis 15 Sekunden beginnen."),
        e("step-down", "Step-down", [.quads, .glutes], [], .bodyweight, "Auf der Kiste stehen und das freie Bein langsam zum Boden tippen, dann hochdrücken."),
        e("seated-box-jump", "Sitzsprung auf die Box", [.quads, .glutes], [.calves], .bodyweight, "Aus dem Sitzen auf die Box springen und mit dem ganzen Fuß landen. Mit niedriger Box beginnen und heruntersteigen."),
        e("burpee-broad-jump", "Burpee mit Weitsprung", [.quads, .chest], [.shoulders, .triceps, .glutes], .bodyweight, "Nach dem Burpee nach vorn springen und weich in die Knie federn. Erst Burpee und Weitsprung einzeln üben."),
        e("half-burpee", "Halber Burpee", [.quads, .abs], [.shoulders], .bodyweight, "Aus dem Stand in den Stütz springen und zurück, ohne Liegestütz."),
        e("kettlebell-goblet-carry", "Goblet-Tragen", [.abs, .forearms], [.upperBack, .glutes], .kettlebell, timed: true, "Kugel vor der Brust halten und mit aufrechtem Oberkörper gehen."),
        e("rack-carry", "Tragen in der Ablage", [.abs], [.shoulders, .upperBack, .quads], .kettlebell, timed: true, "Zwei Kugeln in der Ablage halten und gehen, Ellbogen eng, Bauch fest."),
        e("overhead-carry-two", "Tragen mit zwei Hanteln über Kopf", [.shoulders, .abs], [.triceps, .upperBack], .dumbbell, timed: true, "Arme gestreckt über den Schultern, langsame Schritte, Rippen unten."),
        e("sled-rope-pull", "Schlitten am Seil heranziehen", [.upperBack, .biceps], [.lats, .abs, .forearms], .other, timed: true, "Breiter, tiefer Stand, Hand über Hand ziehen. Rücken flach."),
        e("air-squat-hold", "Kniebeugenhalten", [.quads, .glutes], [.abs], .bodyweight, timed: true, "In der tiefsten sauberen Position verharren und ruhig atmen."),
        e("split-squat-jump-dumbbell", "Wechselsprünge mit Kurzhanteln", [.quads, .glutes], [.calves], .dumbbell, "Sehr leichte Hanteln, die Beine in der Luft wechseln und weich landen."),
    ]
}
