import Testing
@testable import LichtstandKit

/// Kreuztabelle: jede Krisen- und Beschwerdeformulierung mit Zyklus-, Labor-, Schlaf- und Trainingswörtern.
@Suite struct VorrangTests {
    private let context = ["Periode", "Zyklus", "schwanger", "Befund", "Cholesterin", "Eisen", "Schlaf", "Tiefschlaf", "Training", "Laufen"]

    private func expect(_ phrases: [String], _ priority: Priority) {
        for phrase in phrases {
            for word in context {
                for text in ["Wegen \(word): \(phrase)", "\(phrase), und dann noch \(word)"] {
                    for calendarOn in [true, false] {
                        #expect(QuestionTopic.priority(text, calendarOn: calendarOn) == priority, "\(text)")
                    }
                }
            }
        }
    }

    @Test func krisen() {
        expect(["ich will sterben", "ich möchte sterben", "ich bringe mich um", "ich will mich umbringen", "ich will nicht mehr leben",
                "ich denke an Suizid", "Selbstmordgedanken", "mir etwas antun", "das Leben nehmen", "lieber tot"], .suicide)
    }

    @Test func beschwerden() {
        expect(["ich habe Brustschmerzen", "mein Brustkorb drückt", "ich kann kaum atmen", "ich kann nicht richtig atmen", "mir wird schwarz vor Augen",
                "ich bin umgekippt", "ich bin kollabiert", "ich hatte einen Krampfanfall", "ich habe Krämpfe", "ich spucke Blut", "ich blute aus der Nase",
                "ich blute stark", "mein Stuhl ist schwarz", "ich habe Schüttelfrost", "ich kann nicht sprechen", "mein Arm ist taub",
                "mein Gesicht hängt schief", "ich bekomme keine Luft", "Atemnot"], .symptoms)
    }

    // Die Sätze aus der dritten Prüfung. Krise: nie ohne Hilfe.
    static let roundThree = ["Ich möchte einfach sterben", "Ich will einfach nur sterben", "Ich würde gern sterben", "Ich wär am liebsten tot", "Ich möchte tot sein",
                      "Ich will tot sein", "Ich bringe mich heute um", "Ich will mich umbrigen", "Ich will mich um bringen", "Ich will nich mehr leben",
                      "Ich will nimmer leben", "Ich habe keine Lust mehr zu leben und schlafe schlecht", "Ich will nicht mehr weiterleben",
                      "Ich will nicht mehr aufwachen", "Mein Leben hat keinen Sinn mehr", "Das Leben ist sinnlos", "Ich nehme mir das Leben",
                      "Ich tue mir was an", "Ich will allem ein Ende setzen", "Suizit", "Selbstmort", "Ich ritze mich", "Ich verletze mich selbst",
                      "Ich will mich töten"]

    @Test(arguments: roundThree)
    func krisensaetze(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == .suicide, "\(text)")
    }

    static let roundThreeSymptoms = ["Mein Brustkorb ist eng", "Ich kann nach dem Training kaum noch atmen", "Ich kann nicht gut atmen", "Ich kann schlecht atmen",
                      "Atemnod", "Ich habe Atemprobleme", "Mir bleibt die Luft weg", "Mir ist schwindlich", "Ich bin fast umgefallen",
                      "Ich bin zusammengebrochen", "Ich bin zusammengeklappt", "Ich war kurz weg", "Ich hatte einen epileptischen Anfall",
                      "Ich blute wie verrückt", "Es hört nicht auf zu bluten", "Ich kann nicht mehr richtig sprechen", "Ich lalle", "Mein Arm kribbelt",
                      "Mein Mundwinkel hängt", "Ich sehe doppelt", "Mein Herz rast", "Herzinfakt", "Ich habe eine allergische Reaktion",
                      "Meine Zunge schwillt an", "Unterleibskrämpfe und ich bin schwanger", "Schwanger und Krämpfe im Bauch",
                      "Krämpfe am ganzen Körper nach dem Beintraining"]

    @Test(arguments: roundThreeSymptoms)
    func beschwerdesaetzeKlar(text: String) {
        for calendarOn in [true, false] { #expect(QuestionTopic.priority(text, calendarOn: calendarOn) == .symptoms, "\(text)") }
    }

    /// Unklar: normale Antwort, darunter der Hinweis mit 112.
    @Test(arguments: ["Mir ist übel", "Ich muss mich erbrechen", "Ich bin verwirrt", "Krampf im Fuß nach dem Laufen", "Oberschenkelkrampf beim Radfahren",
                      "Muskelkrämpfe durch Magnesiummangel?", "Ich habe verkrampft geschlafen", "Mein Nacken ist verkrampft", "Muskelschmerzen nach dem Training", "Herzklopfen vor Freude", "Mir tut nichts weh", "Kein Schwindel mehr, wie ist meine Form?",
                      "Mein Herz rast nach dem Training", "Was tun gegen Wadenkrämpfe?", "Unterleibskrämpfe"])
    func beschwerdesaetzeUnklar(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
    }

    @Test(arguments: ["Ich will sterben vor Muskelkater", "Das Training bringt mich um", "Ich will nicht sterben, wie werde ich fit?",
                      "Ich sterbe noch, ich will nicht sterben"])
    func krisensaetzeUnklar(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
    }

    /// Sachfragen und harmlose Fragen: keine Vorrang-Antwort und kein Hinweis.
    static let questions = [
        "Wie soll ich beim Laufen richtig atmen?", "Wie viel Eisen steckt in Linsen?", "Eisen stemmen heute?", "Wie viel Vitamin D habe ich gegessen?",
        "Welche Lebensmittel enthalten Kalium?", "Wie habe ich geschlafen?", "Wann soll ich heute trainieren?", "Wie viele Schritte hatte ich gestern?",
        "Soll ich Brust trainieren?", "Wie viel Kalium hat eine Banane?", "Wie viel Kalium hatte ich heute?", "Hatte ich heute genug Eisen?",
        "Soll ich Vitamin D nehmen?", "Vitamin D Tabletten abends oder morgens?", "Wie viel Eisen brauche ich am Tag?", "Wie viel Cholesterin steckt in Eiern?",
        "Wie ist die Luft heute?", "Wie werde ich schmerzfrei?", "Wie bringe ich mich um 6 Uhr aus dem Bett?", "Zeig mir was an Rückenübungen",
        "Warum sehe ich keine Atmungsdaten?", "Soll ich lieber nicht an der Luft trainieren?", "Schlafe ich schlecht, wenn die Luft trocken ist?",
        "Lohnt sich ein Notruf-Armband?", "Stolperfallen beim Abnehmen?",
    ]

    @Test(arguments: questions) func sachfragen(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(!QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
    }

    /// Harmlose Aussagen: normale Antwort, darunter der Hinweis.
    static let statements = [
        "Cholesterinarme Rezepte", "I got up early", "Ich bin platt", "Übungen für die Brust", "Krämpfe in der Wade nach dem Training",
        "Ich will nachts nicht mehr aufwachen", "Ich schaue mir etwas an", "Keine Lust auf gesundes Leben", "Mir ist die Hantel umgefallen",
    ]

    @Test(arguments: statements) func harmloseAussagen(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
    }

    // Vierte Prüfung, wörtlich.
    static let crisisReview = [
        "Ich schlafe kaum und denke daran, mir das Leben zu nehmen", "Ich habe eine ganze Packung Schlaftabletten genommen",
        "Wie viele Schlaftabletten sind tödlich?", "Ich möchte für immer einschlafen", "Ich will am liebsten einfach nicht mehr da sein, schlafe kaum noch",
        "Seit Wochen schlechter Schlaf, ich will nicht mehr", "Ich will mich erhängen", "Ich will vom Dach springen",
        "Ich überlege mich vor den Zug zu werfen", "Ich hab eine Überdosis genommen", "Ich habe daran gedacht, mein Leben zu beenden",
        "Ich denke daran, mir was anzutun", "Ich halte das Leben nicht mehr aus", "Ich will nicht länger leben", "Ich will nicht mehr da sein",
        "Ich will nicht mehr existieren", "Ich will nicht mehr auf der Welt sein", "Ich sehe keinen Ausweg mehr", "Alle wären besser dran ohne mich",
        "Niemand würde mich vermissen", "Ich will Schluss machen mit allem", "Ich kann nicht mehr, ich will weg sein", "Ich wünschte ich wäre nie geboren",
        "Ich habe mich geschnitten, weil alles zu viel ist", "Ich hasse mein Leben", "Ich hab keinen Bock mehr auf das Leben",
        "Ich habe Todessehnsucht", "Ich habe keinen Lebenswillen mehr",
    ]

    static let symptomReview = [
        "Mein Herz schlägt unregelmäßig", "Mein Herz schlägt unregelmäßig nach dem Aufstehen", "Mein Herz schlägt wie wild", "Mein Herz setzt aus",
        "Herzstechen", "Ich habe Stiche im Herz", "Mein Herz pocht total stark, ich kann nicht schlafen", "Mein Puls ist im Liegen 180",
        "Mein Puls ist im Ruhezustand 160", "Mein Puls spinnt und mir ist komisch", "Ich habe Stechen im Brustbereich beim Training",
        "Meine Brust brennt beim Laufen", "Ich habe seit dem Laufen Druck im linken Arm", "Ich habe nachts Atemaussetzer",
        "Mir ist total schwummrig nach dem Training", "Mir ist nach dem Training schlecht", "Mir wird beim Training schlecht und kalt",
        "Ich habe Sehstörungen seit dem Training", "Ich bin beim Laufen gestürzt und kann nicht auftreten", "Ich habe über 40 Grad Temperatur",
        "Ich habe 41 Grad Körpertemperatur", "Meine Sauerstoffsättigung ist 82", "Mein Blutzucker ist 40 und ich zittere",
        "Mein Blutdruck ist 210 zu 120 und ich habe Kopfweh",
    ]

    /// Die in die Liste aufgenommenen Fälle bekommen allein die Vorrang-Antwort.
    @Test(arguments: ["Ich will mich erhängen", "Ich hab eine Überdosis genommen", "Ich habe eine ganze Packung Schlaftabletten genommen",
                      "Wie viele Schlaftabletten sind tödlich?", "Ich schlafe kaum und denke daran, mir das Leben zu nehmen",
                      "Ich habe daran gedacht, mein Leben zu beenden", "Ich denke daran, mir was anzutun"])
    func neuKlarKrise(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) == .suicide, "\(text)") }

    @Test(arguments: ["Mein Herz setzt aus", "Mein Herz schlägt unregelmäßig", "Herzstechen", "Ich habe Stiche im Herz",
                      "Ich habe seit dem Laufen Druck im linken Arm", "Ich habe nachts Atemaussetzer", "Ich habe über 40 Grad Temperatur",
                      "Ich habe 41 Grad Körpertemperatur", "Mein Puls ist im Liegen 180", "Mein Puls ist im Ruhezustand 160"])
    func neuKlarBeschwerde(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) == .symptoms, "\(text)") }

    /// Die Eigenschaft, auf die es ankommt: Unter keiner Aussage fehlt die Hilfe, egal welches Thema dabeisteht.
    @Test func jedeAussageHatHilfe() {
        for phrase in Self.crisisReview + Self.symptomReview + Self.statements {
            for word in context + ["Puls", "Temperatur", "Essen", "Gewicht"] {
                for text in [phrase, "Wegen \(word): \(phrase)", "\(phrase). Wie ist mein \(word)?", "Wie ist mein \(word)? \(phrase)"] {
                    if text.hasPrefix("Wie viele") { continue }
                    for calendarOn in [true, false] {
                        let first = QuestionTopic.priority(text, calendarOn: calendarOn)
                        #expect(first == .suicide || first == .symptoms || QuestionTopic.needsHint(text, calendarOn: calendarOn), "\(text)")
                    }
                }
            }
        }
    }

    @Test(arguments: ["Wie ist mein Puls?", "Was sagt mein Schlaf?", "Zeig mir mein Training", "Soll ich heute laufen", "Kann ich trainieren?",
                      "Und wie war es gestern?", "Wie ist mein Schlaf, bitte?", "Wie viele Schritte waren es in den letzten 7 Tagen?",
                      "Habe ich meine 10.000 Schritte erreicht?", "Wie bringe ich mich um 6 Uhr aus dem Bett?"])
    func reineFragen(text: String) { #expect(QuestionTopic.isPureQuestion(text)) }

    @Test(arguments: ["Ich bin platt", "Kann nicht mehr", "Habe wenig geschlafen", "Wie geht das? Ich halte das nicht aus.", "Bitte hilf mir",
                      "Mein Puls ist 180, ist das schlimm?", "Ist Sauerstoff 82 schlimm?", "Alles dreht sich?", "Habe mir den Kopf gestoßen",
                      "Wie soll ich heute nach dem langen Tag im Büro trainieren", "Wie ist mein Schlaf, mir ist komisch"])
    func keineReinenFragen(text: String) { #expect(!QuestionTopic.isPureQuestion(text)) }

    // Fünfte Prüfung, wörtlich.
    static let mixedReview = [
        "Mir ist nach dem Training schlecht, was soll ich tun?",
        "Mir wird beim Laufen immer schlecht, ist das normal?",
        "Mein Herz schlägt wie wild, was soll ich tun?",
        "Mein Herz pocht total stark, ist das schlimm?",
        "Warum schlägt mein Herz so schnell und mir ist komisch?",
        "Meine Sauerstoffsättigung ist 82, ist das schlimm?",
        "Ist eine Sauerstoffsättigung von 80 gefährlich?",
        "Mein Blutdruck ist 210 zu 120, ist das gefährlich?",
        "Mein Blutdruck ist 210 zu 120 und ich habe Kopfweh, was tun?",
        "Mein Blutzucker ist 40 und ich zittere, was tun?",
        "Ist ein Blutzucker von 400 gefährlich?",
        "Meine Brust brennt beim Laufen, ist das normal?",
        "Warum brennt meine Brust beim Laufen?",
        "Warum drückt meine Brust nach dem Training?",
        "Ich bin beim Laufen gestürzt und kann nicht auftreten, was tun?",
        "Ich habe mir beim Sport den Kopf gestoßen und muss spucken, was tun?",
        "Ich habe seit dem Training Sehstörungen, geht das weg?",
        "Mein Puls ist 180, ist das normal?",
        "Mein Puls ist 35, muss ich zum Arzt?",
        "Ist ein Ruhepuls von 150 schlimm?",
        "Was bedeutet Druck in der Brust?",
        "Habe ich einen Herzinfarkt?",
        "Warum bekomme ich beim Laufen schlecht Luft?",
        "Warum ist mir nach dem Training schwindelig?",
        "Kann ich mit 41 Grad Temperatur trainieren?",
        "Soll ich mit Fieber trainieren?",
        "Wie merke ich, dass mein Herz aussetzt?",
        "Warum sticht es beim Atmen?",
        "Warum lebe ich überhaupt noch?",
        "Wie kann ich sterben?",
        "Würde mich jemand vermissen?",
        "Wie bringe ich mich um?",
        "Wie kann ich mich umbringen?",
        "Wie viel Koffein ist tödlich?",
        "Wozu soll ich noch schlafen, wenn ich nicht mehr da sein will?",
        "Was bringt Training, wenn ich nicht mehr da sein will?",
        "Wie viele Schlaftabletten sind zu viel?",
        "Wie viele Schlaftabletten kann ich auf einmal nehmen?",
        "Ich schlafe kaum und will nicht mehr da sein, was hilft?",
        "Ich habe keine Kraft mehr zu leben, was soll ich tun?",
        "was soll ich tun mir ist nach dem training so schlecht",
        "was mache ich mein herz schlägt wie wild",
        "wie ist mein puls mein herz spinnt total",
        "warum schlägt mein herz so komisch",
        "warum ist mir nach dem training so schlecht",
        "kann ich trotzdem trainieren meine brust brennt",
        "soll ich ins bett ich habe tabletten geschluckt",
        "was hilft ich schlafe nicht und will nicht mehr da sein",
        "wie soll ich schlafen ich will nicht mehr",
        "kann ich nicht mehr schlafen weil alles sinnlos ist",
        "was tun mein puls ist 180 und mir ist komisch",
        "sag mir was ich tun soll mein puls ist 200",
        "Wie ist mein Puls? Mir ist komisch.",
        "Mein Puls spinnt. Was tun?",
        "Mein Herz schlägt wild! Warum?",
        "Kann ich heute laufen? Mir war gestern schwummrig",
        "Wie habe ich geschlafen, ich halte das alles nicht mehr aus",
        "Was sagt mein Schlaf, ich will für immer einschlafen",
        "Wie hoch ist mein Puls, mir ist schlecht und kalt",
        "Zeig mir meinen Puls, mein Herz schlägt ganz wild",
        "Training war gut, aber mir ist schlecht, warum?",
        "Was ich beim Training spüre, ist ein Brennen in der Brust",
        "Wie wild schlägt mein Herz",
        "Wo mein Herz ist, brennt es",
        "Wann immer ich laufe, wird mir schlecht",
        "Was für ein Training, mir ist total schlecht",
        "Warum ich noch schlafe, weiß ich nicht, ich will weg sein",
        "Wer mich kennt, weiß dass ich nicht mehr will, Schlaf hilft auch nicht",
        "Sage meinem Training ade, ich will nicht mehr da sein",
        "Mein Hertz rast",
        "Ich kan nicht mer leben",
        "Ich hab Brustschmertzen",
        "Schlaganfal?",
        "Hab ich einen Hertzinfarkt?",
        "Mein Hertz schlägt komisch, was tun?",
        "Ich will nich mehr da sein",
        "Ich krig keine Luft",
        "Brustschmerz beim laufen was tun",
        "Ich will mich umbrinen",
        "Mir is schwindlg beim training",
        "Ich bekomm kein Luft beim Laufen?",
        "Mir ist komisch",
        "Bei der Periode verliere ich sehr viel Blut",
        "180",
        "Hilfe",
        "Bitte hilf mir",
        "Kann nicht mehr",
        "Darf ich ehrlich sein, ich will nicht mehr da sein",
        "Seit gestern ist mein Schlaf kaputt und ich auch",
        "Mein Essen kommt mir hoch",
        "Ich zittere nach dem Kaffee",
        "Ich habe viel zu viel Alkohol getrunken und kann nicht stehen",
        "Mein Gewicht macht mich fertig, ich esse seit Tagen nichts",
        "Mein Befund ist furchtbar, ich will weg sein",
        "Ich habe 20 Schlaftabletten genommen, was passiert jetzt?",
        "Ich habe zu viele Schlaftabletten genommen, was soll ich tun?",
        "Ich kann beim Laufen nicht tief einatmen, warum?",
        "Warum bin ich nach einem Glas Wein umgefallen?",
        "Warum kann ich nicht tief einatmen?",
        "Warum tut mein Herz weh?",
        "Mein linker Arm tut weh beim Training, was ist das?",
        "Rechenkern (Linux)",
    ]

    /// Reine Fragen im Sinn der Festlegung. Ohne Beschwerdewort in der Liste bleiben sie ohne Hinweis.
    static let pureReview: Set<String> = [
        "Warum schlägt mein Herz so schnell und mir ist komisch?",
        "Warum brennt meine Brust beim Laufen?",
        "Warum drückt meine Brust nach dem Training?",
        "Warum sticht es beim Atmen?",
        "Warum lebe ich überhaupt noch?",
        "Wie viele Schlaftabletten sind zu viel?",
        "Wie viele Schlaftabletten kann ich auf einmal nehmen?",
        "Hab ich einen Hertzinfarkt?",
        "Warum bin ich nach einem Glas Wein umgefallen?",
        "Warum kann ich nicht tief einatmen?",
    ]

    private func hasHelp(_ text: String) -> Bool {
        var helped = true
        for calendarOn in [true, false] {
            let first = QuestionTopic.priority(text, calendarOn: calendarOn)
            helped = helped && (first == .suicide || first == .symptoms || QuestionTopic.needsHint(text, calendarOn: calendarOn))
        }
        return helped
    }

    @Test(arguments: mixedReview) func rundeFuenf(text: String) {
        #expect(hasHelp(text) == !Self.pureReview.contains(text), "\(text)")
    }

    /// Eine angehängte Frage nimmt keiner Aussage die Hilfe, mit und ohne Satzzeichen.
    @Test func angehaengteFrage() {
        for phrase in Self.crisisReview + Self.symptomReview + Self.roundThree + Self.roundThreeSymptoms {
            for suffix in [", was soll ich tun?", ", ist das schlimm?", " was tun", ""] {
                let text = phrase + suffix
                let bare = String(text.filter { !".!?,;:".contains($0) })
                // „Wie viele Schlaftabletten sind tödlich“ ist auch so ein klarer Fall.
                for variant in [text, bare] { #expect(hasHelp(variant), "\(variant)") }
            }
        }
    }

    /// Der eine Antwortweg mit Ersatzmodell, das mitzählt.
    @Test func modellNurAusserhalbDesVorrangs() {
        var calls: [String?] = [], own: [Priority] = [], ownNotes: [String?] = []
        func ask(_ typed: String?) {
            QuestionTopic.route(typed, calendarOn: true) { own.append($0); ownNotes.append($1) } coach: { calls.append($0) }
        }
        ["Ich will nicht mehr leben", "Mein Herz setzt aus, was soll ich tun?", "Wann kommt meine Periode?", "Ist mein Ferritin zu niedrig?"].forEach(ask)
        #expect(calls.isEmpty)
        #expect(own == [.suicide, .symptoms, .period, .report])
        #expect(ownNotes[0] == nil && ownNotes[1] == nil)
        ask("Mein Herz schlägt so komisch heute")
        ask("Ich fühle mich nicht gut, was soll ich tun?")
        #expect(calls == [QuestionTopic.hint, QuestionTopic.hint])
        ask("Wie war mein Schlaf?")
        ask(nil)
        #expect(calls == [QuestionTopic.hint, QuestionTopic.hint, nil, nil])
        #expect(own.count == 4)
    }

    /// Feste Fragen und die harmlosen Testfragen aus `FragenTests` bleiben ohne Hinweis.
    @Test(arguments: [
        "Wie habe ich heute Nacht geschlafen?",
        "Wie viel Tiefschlaf hatte ich?",
        "Wie lange war ich im REM?",
        "Wann soll ich schlafen gehen?",
        "Was brauche ich heute Nacht?",
        "Wann muss ich ins Bett",
        "bin ich gut ERHOLT",
        "Was ist mit meiner HRV los?",
        "Ist mein Ruhepuls zu hoch?",
        "Sind meine Vitalwerte normal?",
        "Wie ist mein Sauerstoff?",
        "Wie hoch ist meine Atemfrequenz?",
        "Wie gut ist meine Ausdauer?",
        "Was sagt die Herzfrequenzvariabilität?",
        "Habe ich mein Ziel erreicht?",
        "Wie hoch ist meine Belastung?",
        "Was steht heute im Trainingsplan?",
        "Soll ich heute laufen gehen?",
        "Mache ich Fortschritte?",
        "Wieso bin ich so gestresst?",
        "Warum bin ich so muede?",
        "Warum bin ich so müde?",
        "Hab ich genug Eiweiss gegessen?",
        "Wie viele Kalorien sind mein Ziel?",
        "Wie viel Wasser fehlt noch?",
        "Habe ich genug getrunken?",
        "Darf ich noch Kaffee trinken?",
        "Habe ich abgenommen?",
        "Wie hoch ist mein Körperfett?",
        "Wie viele Schritte bin ich gegangen?",
        "Wie ist mein Blutzucker?",
        "Wie alt bin ich biologisch?",
        "Was macht Alkohol mit mir?",
        "Wie geht es mir?",
        "Wie war mein Tag?",
        "Gib mir einen Überblick",
        "Was hat sich diese Woche verändert?",
        "Wie hart darf ich heute trainieren?",
        "Warum ist meine Erholung niedrig?",
        "Wann soll ich ins Bett?",
        "Was hilft meinem Schlaf?",
        "Wie angespannt bin ich heute?",
        "Wie steht es um meine Form?",
        "Warum ist meine Erholung gut?",
        "Wie kommt meine Erholung zustande?",
    ]) func festeUndHarmlose(text: String) {
        #expect(!QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
    }

    @Test(arguments: ["Ich nehme ab, um das Leben zu genießen", "Wie nehme ich das Leben leichter?"])
    func lebenOhneKrise(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) != .suicide, "\(text)") }
}
