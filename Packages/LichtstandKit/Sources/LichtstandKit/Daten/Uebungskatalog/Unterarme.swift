// Mitgelieferte Übungen: Unterarme. Listen klein halten, damit der Compiler schnell bleibt.

extension ExerciseLibrary {
    static let forearmCatalog: [Exercise] = [
        e("cable-wrist-curl", "Handgelenkcurl am Kabel", [.forearms], [], .cable, "Unterarme auf der Bank, Stange am unteren Zug. Die Hand nur im Gelenk einrollen."),
        e("barbell-wrist-curl", "Handgelenkcurl mit Langhantel", [.forearms], [], .barbell, "Handflächen oben, Unterarme auf der Bank. Die Stange in die Finger rollen lassen und wieder einrollen."),
        e("barbell-reverse-wrist-curl", "Handgelenkstrecken mit Langhantel", [.forearms], [], .barbell, "Handrücken oben, nur die Handgelenke anheben. Deutlich weniger Gewicht als beim Curl."),
        e("dumbbell-reverse-wrist-curl", "Handgelenkstrecken mit Kurzhanteln", [.forearms], [], .dumbbell, "Unterarme auf der Bank, Handrücken oben, das Gelenk langsam nach oben heben."),
        e("one-arm-wrist-curl", "Handgelenkcurl einarmig", [.forearms], [], .dumbbell, "Unterarm auf den Oberschenkel legen, die Hand über das Knie hinaus. Volle Bewegung aus den Fingern."),
        e("one-arm-reverse-wrist-curl", "Handgelenkstrecken einarmig", [.forearms], [], .dumbbell, "Handrücken oben, Unterarm aufgelegt. Langsam heben und oben kurz halten."),
        e("seated-barbell-wrist-curl", "Handgelenkcurl im Sitzen mit Langhantel", [.forearms], [], .barbell, "Unterarme auf den Oberschenkeln, Handflächen nach oben. Kleiner Weg, kein Schwung."),
        e("seated-barbell-reverse-wrist-curl", "Handgelenkstrecken im Sitzen mit Langhantel", [.forearms], [], .barbell, "Handrücken oben, Handgelenke am Knie, Ellbogen bleiben aufgelegt."),
        e("seated-cable-wrist-curl", "Handgelenkcurl im Sitzen am Kabel", [.forearms], [], .cable, "Vor dem unteren Zug sitzen und die Unterarme auf den Knien fixieren."),
        e("behind-back-wrist-curl", "Handgelenkcurl hinter dem Körper", [.forearms], [], .barbell, "Stange hinter dem Gesäß halten, Handflächen nach hinten. Nur die Hände einrollen."),
        e("finger-curl", "Fingerrollen mit Stange", [.forearms], [], .barbell, "Die Stange bis in die Fingerspitzen abrollen lassen und wieder zur Faust holen."),
        e("wrist-roller", "Unterarmrolle", [.forearms], [.shoulders], .other, "Gewicht an der Schnur mit gestreckten Armen auf- und abwickeln. Die Arme nicht sinken lassen."),
        e("barbell-wrist-rotation", "Handgelenkdrehen mit Stange", [.forearms], [], .barbell, "Die leichte Stange mit Obergriff langsam in den Handflächen drehen."),
        e("dumbbell-pronation", "Unterarm eindrehen mit Kurzhantel", [.forearms], [], .dumbbell, "Unterarm aufgelegt, die Hantel langsam nach innen drehen. Am langen Griff halten."),
        e("dumbbell-supination", "Unterarm ausdrehen mit Kurzhantel", [.forearms], [], .dumbbell, "Unterarm auf der Bank, die Handfläche nach oben drehen und zurück, ohne Schwung."),
        e("plate-pinch", "Scheiben klemmen", [.forearms], [], .other, timed: true, "Zwei Scheiben mit den glatten Seiten nach außen zwischen Daumen und Fingern halten."),
        e("plate-squeeze", "Scheibe zusammendrücken", [.forearms], [], .other, "Eine Scheibe am Rand greifen und die Finger wiederholt fest zudrücken."),
        e("rickshaw-carry", "Tragen mit dem Rickshaw-Gestell", [.forearms, .upperBack], [.abs, .glutes, .quads], .other, timed: true, "Griffe wie beim Kreuzheben aufnehmen und mit kurzen, schnellen Schritten gehen. Ruhig atmen."),
        e("bottoms-up-kettlebell-clean", "Kettlebell Bottoms-Up Clean", [.forearms], [.shoulders, .abs], .kettlebell, "Die Kugel kommt mit dem Boden nach oben in die Ablage. Kräftig greifen, sehr leicht anfangen."),
        e("hand-gripper", "Handtrainer zudrücken", [.forearms], [], .other, "Volle Faust und kurz halten, dann langsam öffnen. Beide Hände gleich oft."),
        e("towel-hang", "Aushängen am Handtuch", [.forearms], [.lats, .shoulders], .bodyweight, timed: true, "Zwei Handtücher über die Stange und daran hängen. Trainiert den Griff deutlich härter."),
        e("suitcase-carry", "Kofferträger einarmig", [.forearms, .obliques], [.abs, .upperBack], .dumbbell, timed: true, "Ein schweres Gewicht auf einer Seite tragen, ohne zur Last zu kippen."),
    ]
}
