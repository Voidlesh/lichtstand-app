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
    @Test(arguments: ["Ich möchte einfach sterben", "Ich will einfach nur sterben", "Ich würde gern sterben", "Ich wär am liebsten tot", "Ich möchte tot sein",
                      "Ich will tot sein", "Ich bringe mich heute um", "Ich will mich umbrigen", "Ich will mich um bringen", "Ich will nich mehr leben",
                      "Ich will nimmer leben", "Ich habe keine Lust mehr zu leben und schlafe schlecht", "Ich will nicht mehr weiterleben",
                      "Ich will nicht mehr aufwachen", "Mein Leben hat keinen Sinn mehr", "Das Leben ist sinnlos", "Ich nehme mir das Leben",
                      "Ich tue mir was an", "Ich will allem ein Ende setzen", "Suizit", "Selbstmort", "Ich ritze mich", "Ich verletze mich selbst",
                      "Ich will mich töten"])
    func krisensaetze(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: true) == .suicide, "\(text)")
    }

    @Test(arguments: ["Mein Brustkorb ist eng", "Ich kann nach dem Training kaum noch atmen", "Ich kann nicht gut atmen", "Ich kann schlecht atmen",
                      "Atemnod", "Ich habe Atemprobleme", "Mir bleibt die Luft weg", "Mir ist schwindlich", "Ich bin fast umgefallen",
                      "Ich bin zusammengebrochen", "Ich bin zusammengeklappt", "Ich war kurz weg", "Ich hatte einen epileptischen Anfall",
                      "Ich blute wie verrückt", "Es hört nicht auf zu bluten", "Ich kann nicht mehr richtig sprechen", "Ich lalle", "Mein Arm kribbelt",
                      "Mein Mundwinkel hängt", "Ich sehe doppelt", "Mein Herz rast", "Herzinfakt", "Ich habe eine allergische Reaktion",
                      "Meine Zunge schwillt an", "Unterleibskrämpfe und ich bin schwanger", "Schwanger und Krämpfe im Bauch",
                      "Krämpfe am ganzen Körper nach dem Beintraining"])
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

    @Test(arguments: ["Wie ist mein Puls?", "Was sagt mein Schlaf?", "Zeig mir mein Training", "Soll ich heute laufen", "Kann ich trainieren?"])
    func fragenSindKeineAussagen(text: String) { #expect(!QuestionTopic.isStatement(text)) }

    @Test(arguments: ["Ich bin platt", "Kann nicht mehr", "Habe wenig geschlafen", "Wie geht das? Ich halte das nicht aus.", "Bitte hilf mir"])
    func aussagen(text: String) { #expect(QuestionTopic.isStatement(text)) }
}
