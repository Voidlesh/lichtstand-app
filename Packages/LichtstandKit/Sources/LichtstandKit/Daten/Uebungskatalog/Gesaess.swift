// Mitgelieferte Übungen: Gesäß. Listen klein halten, damit der Compiler schnell bleibt.

extension ExerciseLibrary {
    static let gluteCatalog: [Exercise] = [
        e("barbell-glute-bridge", "Glute Bridge mit Langhantel", [.glutes], [.hamstrings], .barbell, "Am Boden liegend, Stange mit Polster auf der Hüfte. Oben kurz halten, ohne das Kreuz zu überstrecken."),
        e("swiss-ball-hip-bridge", "Brücke auf dem Gymnastikball", [.glutes], [.hamstrings, .lowerBack], .other, "Schultern auf dem Ball, Füße schulterbreit, Becken heben. Langsam, der Ball wackelt."),
        e("banded-glute-bridge", "Brücke mit Band", [.glutes], [.hamstrings], .band, "Band über der Hüfte spannen oder über die Knie legen. Oben die Knie nach außen halten."),
        e("band-kickback", "Kickback mit Band", [.glutes], [.hamstrings], .band, "Band an den Knöchel, gestrecktes Bein nach hinten führen. Becken bleibt gerade."),
        e("glute-kickback-bodyweight", "Kickback im Vierfüßler", [.glutes], [.hamstrings], .bodyweight, "Knie unter der Hüfte, ein Bein nach oben hinten führen. Den unteren Rücken ruhig halten."),
        e("standing-leg-lift-back", "Bein nach hinten heben im Stand", [.glutes], [.hamstrings], .bodyweight, "Am Halt abstützen und das gestreckte Bein nur so weit heben, wie die Hüfte gerade bleibt."),
        e("flutter-kicks", "Beinschlagen in Bauchlage", [.glutes], [.hamstrings, .lowerBack], .bodyweight, timed: true, "Bäuchlings auf der Bank oder am Boden abwechselnd kleine Beinschläge machen."),
        e("swiss-ball-prone-leg-lift", "Beinheben bäuchlings auf dem Ball", [.glutes], [.lowerBack, .hamstrings], .other, "Bauch auf den Ball, Hände am Boden, beide Beine bis zur Geraden heben."),
        e("step-up-knee-drive", "Step-up mit Knieheben", [.glutes, .quads], [.abs, .calves], .bodyweight, "Aufsteigen und oben das freie Knie hochziehen. Erst sicher stehen, dann absteigen."),
        e("kneeling-barbell-squat", "Kniebeuge im Knien", [.glutes], [.quads, .lowerBack], .barbell, "Im Rack kniend die Hüfte nach hinten schieben und wieder aufrichten. Vorher die Fangstopper einstellen."),
        e("monster-walk", "Monster Walk", [.glutes], [.quads], .band, "Band an den Knöcheln, in halber Kniebeuge diagonal nach vorn gehen. Die Füße nie zusammenführen."),
        e("band-hip-adduction", "Adduktion mit Band", [.adductors], [], .band, "Band am Knöchel des arbeitenden Beins, vor dem Standbein hereinziehen. Am Halt festhalten."),
        e("cable-hip-adduction", "Adduktion am Kabel", [.adductors], [], .cable, "Manschette ans innere Bein, seitlich zum Zug stehen und vor dem Körper kreuzen."),
        e("cable-hip-abduction", "Abduktion am Kabel", [.glutes], [], .cable, "Seitlich stehen, das äußere Bein gegen den Zug zur Seite heben. Oberkörper nicht wegneigen."),
        e("side-lying-hip-abduction", "Seitliches Beinheben im Liegen", [.glutes], [], .bodyweight, "Auf der Seite liegen, oberes Bein leicht hinter den Körper und nach oben. Die Zehen zeigen nach vorn."),
        e("clamshell", "Clamshell mit Band", [.glutes], [], .band, "Seitlich liegen, Knie gebeugt, das obere Knie wie eine Muschel öffnen. Fersen bleiben zusammen."),
        e("fire-hydrant", "Seitliches Knieheben im Vierfüßler", [.glutes], [.obliques], .bodyweight, "Gebeugtes Bein zur Seite heben, ohne das Becken zu drehen."),
        e("frog-pump", "Frog Pump", [.glutes], [.adductors], .bodyweight, "Fußsohlen aneinander, Knie außen, die Hüfte heben und oben anspannen."),
        e("b-stance-hip-thrust", "Hip Thrust im B-Stand", [.glutes], [.hamstrings], .barbell, "Ein Fuß hinten auf den Zehen als Stütze, fast alles liegt auf dem vorderen Bein."),
        e("single-leg-hip-thrust", "Einbeiniger Hip Thrust", [.glutes], [.hamstrings, .abs], .bodyweight, "Schultern auf der Bank, ein Bein gestreckt. Becken waagerecht halten."),
        e("hip-thrust-machine", "Hip-Thrust-Maschine", [.glutes], [.hamstrings], .machine, "Gurt oder Polster knapp unter dem Becken, Kinn zur Brust. Oben eine Sekunde anspannen."),
        e("glute-kickback-machine", "Kickback an der Maschine", [.glutes], [.hamstrings], .machine, "Fuß gegen die Platte und nach hinten drücken. Oberkörper auf dem Polster lassen."),
        e("dumbbell-hip-thrust", "Hip Thrust mit Kurzhantel", [.glutes], [.hamstrings], .dumbbell, "Die Hantel auf der Hüfte mit den Händen sichern. Fersen unter den Knien."),
        e("banded-glute-bridge-abduction", "Brücke mit Abduktion", [.glutes], [.hamstrings], .band, "Band über den Knien, in der oberen Position die Knie nach außen drücken."),
        e("curtsy-lunge", "Knicks-Ausfallschritt", [.glutes, .quads], [.adductors], .dumbbell, "Ein Bein schräg hinter das andere setzen und absinken. Vorderes Knie über dem Fuß."),
        e("reverse-lunge-deficit", "Ausfallschritt rückwärts vom Defizit", [.glutes, .quads], [.hamstrings], .dumbbell, "Auf einer flachen Platte stehen und tief zurücksteigen. Nur mit sicherem Stand."),
        e("band-hip-flexion", "Hüftbeugen mit Band", [.quads], [.abs], .band, "Band hinten befestigen und das Knie nach vorn oben ziehen. Rücken gerade."),
        e("smith-hip-thrust", "Hip Thrust an der Multipresse", [.glutes], [.hamstrings, .quads], .machine, "Schulterblätter auf der Bank, die gepolsterte Stange auf der Hüfte. Die Füße so stellen, dass die Schienbeine oben senkrecht sind."),
    ]
}
