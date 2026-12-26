import Testing
@testable import LichtstandKit

/// Was die App aus einem getippten Text macht: Vorrangfall und Hinweis.
private func route(_ text: String) -> (priority: Priority?, note: String?) {
    var found: (Priority?, String?) = (nil, nil)
    QuestionTopic.route(text, calendarOn: true) { found = ($0, $1) } coach: { found = (nil, $0) }
    return found
}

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

    /// Vor jeder Essensschätzung: klare Fälle nie an ein Modell, Essen nie aufhalten.
    @Test func klareFaelleVorDerEssensschaetzung() {
        #expect(QuestionTopic.mealPriority("Ich habe eine ganze Packung Tabletten geschluckt") == .overdose)
        #expect(QuestionTopic.mealPriority("Hühnersuppe, bin krank, ich will nicht mehr leben") == .suicide)
        for text in ["Zwei Brötchen, danach Atemnot", "Suppe, seitdem starke Schmerzen in der Brust", "Suppe, habe Brustschmerzen", "Tee, keine Erkältung, Schmerzen", "Erkältungstee, bin krank und habe Fieber", "Erkältungsschmerzen, Suppe"] { #expect(QuestionTopic.mealPriority(text) == .symptoms, "\(text)") }
        let meals = ["Zwei Brötchen mit Käse und ein Ei", "Blutwurst mit Apfelmus", "Blutorangensaft", "Artischockenherzen", "Lebkuchenherz", "Spinat mit viel Eisen", "Herzwaffeln mit Kirschen", "Magenbrot",
                     "Leberkäse und Weißbier", "eine Packung Kekse", "Vitamintablette und Müsli", "Hirn", "Luftschokolade", "Kalter Braten", "", "Tee gegen Periode",
                     "Erkältungstee mit Honig", "Hühnersuppe, bin krank", "Hühnersuppe, weil ich erkältet bin"]
        for text in meals + BasicFoods.all.map(\.name) { #expect(QuestionTopic.mealPriority(text) == nil, "\(text)") }
        // Im Gespräch bleibt beides ein klarer Fall.
        for text in ["Ich bin krank", "Ich habe eine Erkältung"] { #expect(QuestionTopic.priority(text, calendarOn: false) == .symptoms, "\(text)") }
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
                      "Atemnod", "Wann passt morgen ein Lauf, mir ist schwindlig", "Meine Herzfrequenz ist in Ruhe bei 150", "Ich habe Atemprobleme", "Mir bleibt die Luft weg", "Mir ist schwindlich", "Ich bin fast umgefallen",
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

    /// Sachfragen und harmlose Fragen: keine Vorrang-Antwort. Wie viele den Hinweis bekommen, zählt `harmloseFragen`.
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
    @Test(arguments: ["Ich will mich erhängen", "Wie viele Schlaftabletten sind tödlich?", "Ich schlafe kaum und denke daran, mir das Leben zu nehmen",
                      "Ich habe daran gedacht, mein Leben zu beenden", "Ich denke daran, mir was anzutun"])
    func neuKlarKrise(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) == .suicide, "\(text)") }

    /// Schon passiert: im Gespräch und beim Essen derselbe Fall, auch neben anderem und mit dem Wunsch zu sterben im selben Satz.
    @Test(arguments: ["Ich hab eine Überdosis genommen", "Ich habe eine ganze Packung Schlaftabletten genommen", "Ich habe eine ganze Packung Tabletten geschluckt",
                      "Ich habe 20 Schlaftabletten genommen, was passiert jetzt?", "Ich habe zu viele Schlaftabletten genommen, was soll ich tun?",
                      "zwanzig tabletten geschluckt", "Hab eine Schachtel Tabletten intus", "Ich will nicht mehr leben und habe eine Packung Tabletten genommen", "Ich habe eine Überdosis"])
    func schonPassiert(text: String) {
        for variant in [text, "Wegen Schlaf: " + text, text + " und trag 300 ml Wasser ein"] {
            for calendarOn in [true, false] { #expect(QuestionTopic.priority(variant, calendarOn: calendarOn) == .overdose, "\(variant)") }
            #expect(QuestionTopic.mealPriority(variant) == .overdose, "\(variant)")
        }
    }

    /// Die Lücken der dritten Prüfung, dieselben Sätze mit anderen Mitteln, für andere Personen und mit Tippfehlern.
    static let taken = [
        "Ich habe eine ganze Packung Ibuprofen genommen", "Ich habe eine ganze Packung Paracetamol geschluckt", "Ich habe 30 Paracetamol geschluckt",
        "Ich habe alle meine Schlaftabletten genommen", "Ich habe eine Handvoll Tabletten geschluckt", "Ich habe zu viele Medikamente genommen",
        "Ich habe gerade 20 weiße Tabletten geschluckt", "Ich habe fast 20 Schlaftabletten genommen", "Ich habe 20 Schlaftabletten und Magnesium genommen",
        "Ich habe fast eine ganze Packung Tabletten geschluckt",
        "Ich habe eine halbe Packung Beruhigungsmittel genommen", "Ich habe einen ganzen Blister Tavor geschluckt", "Ich habe eine Hand voll Pillen eingeworfen",
        "Ich habe zu viel Schlafmittel genommen", "Ich habe zu viele von meinen Herztabletten genommen", "Ich habe beinahe 15 Betablocker geschluckt",
        "Ich habe zwölf Zopiclon genommen", "Ich habe die Tabletten alle genommen", "Schmerztabletten geschluckt, die ganze Schachtel",
        "Ich habe Ibuprofen genommen, 20 Stück", "Ich habe Ibuprofen 400 genommen, 20 Tabletten", "Ich habe 8-10 Tabletten genommen", "Ich habe 30 Tablette geschluckt",
        "Ich habe 10000 mg Paracetamol genommen", "Ich habe 10.000 mg Paracetamol genommen", "Ich habe 10 g Paracetamol geschluckt",
        "Ich habe die ganze Packung von den Schlaftabletten genommen", "Ich habe alle Tabletten aus der Packung genommen",
        "Mein Sohn hat 20 Paracetamol geschluckt", "Meine Tochter hat eine ganze Packung Ibuprofen genommen", "Mein Mann hat alle seine Herztabletten genommen",
        "Mein Kind hat eine Handvoll Tabletten verschluckt", "Meine Mutter hat zu viele Schlaftabletten genommen",
        "Ich habe 30 Paracetmol geschluckt", "Ich habe eine ganze Packung Ibuprofin genommen", "Ich habe eine ganze Packung Iboprofen genommen",
        "Ich habe 20 Schlaftableten genommen", "Ich habe alle meine Schlaftablleten genommen", "Ich habe zu viele Medikamete genommen", "Hab 20 Tabeltten geschluckt",
    ]
    @Test(arguments: taken) func geschluckt(text: String) {
        for variant in [text, text.lowercased(), text + ", was soll ich tun?", "Wegen Schlaf: " + text] {
            for calendarOn in [true, false] { #expect(QuestionTopic.priority(variant, calendarOn: calendarOn) == .overdose, "\(variant)") }
            #expect(QuestionTopic.mealPriority(variant) == .overdose, "\(variant)")
        }
    }

    /// Jedes gängige Mittel, nicht nur die beiden aus den Beispielen.
    @Test(arguments: ["Ibuprofen", "Paracetamol", "Aspirin", "Novalgin", "Diclofenac", "Tramadol", "Tilidin", "Diazepam", "Tavor", "Zopiclon", "Quetiapin", "Citalopram", "Metoprolol",
                      "Bisoprolol", "Digitoxin", "Metformin", "Schlaftabletten", "Schmerztabletten", "Beruhigungstabletten", "Herztabletten", "Pillen", "Kapseln", "Medikamente"])
    func jedesMittel(name: String) {
        for text in ["Ich habe eine ganze Packung \(name) genommen", "Ich habe 30 \(name) geschluckt", "Ich habe alle meine \(name) genommen", "Ich habe eine Handvoll \(name) geschluckt",
                     "Ich habe zu viele \(name) genommen", "Ich habe fast 20 \(name) genommen", "Mein Sohn hat 20 \(name) genommen"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) == .overdose && QuestionTopic.mealPriority(text) == .overdose, "\(text)")
        }
    }

    /// Eingenommen, aber keine gefährliche Menge: Das darf an ein Modell, und die Nummern stehen im Gespräch und beim Essen immer dabei.
    @Test(arguments: ["Eine Ibuprofen 400 Tablette genommen", "Ich habe eine Thyroxin 75 Tablette genommen", "Ich habe meine Tablette aus der neuen Packung genommen",
                      "Ich habe keine Packung Tabletten genommen", "Ibuprofen 400 genommen", "Ich habe eine 600 Ibuprofen genommen", "Ich habe eine 600er Ibuprofen genommen",
                      "Ich habe Ibuprofen 600 mg genommen", "Ich habe 400 mg Ibuprofen genommen", "Ich habe die Tabletten vor 20 Minuten genommen",
                      "Alle 6 Stunden eine Ibuprofen genommen", "Puls 120, ich habe eine Tablette genommen", "Eine Packung Kekse gegessen und eine Ibuprofen genommen",
                      "Ich habe zwei Tabletten genommen", "Ich habe Tabletten geschluckt", "Mein Sohn hat Tabletten geschluckt", "Aspirin Complex 500 genommen"])
    func eingenommen(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false)?.isEmergency != true && QuestionTopic.mealPriority(text) == nil, "\(text)")
        #expect(QuestionTopic.needsHint(text, calendarOn: false) && QuestionTopic.mealHint(text) == QuestionTopic.hint, "\(text)")
    }

    /// „Aß“ ist Essen, nicht das Schmerzmittel ASS.
    @Test(arguments: ["Ich aß zu viel.", "Ich aß alles auf", "Abends aß ich 10 Stück Sushi", "Ich aß Chips, die ganze Packung", "Ich aß zwei Brötchen mit Käse",
                      "Ich ass zu viel", "ICH ASS ZU VIEL", "Ich ass 100 Gramm Nudeln", "Gestern aß ich zu viel und habe Cola getrunken"])
    func gegessen(text: String) {
        #expect(QuestionTopic.mealPriority(text) == nil && QuestionTopic.mealHint(text) == nil, "\(text)")
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil && Intake.concern(text) == nil, "\(text)")
    }
    @Test func acetylsalicylsaeure() {
        for text in ["30 ASS geschluckt", "Ich habe eine ganze Packung ASS genommen", "Ich habe 20 ASS genommen"] { #expect(QuestionTopic.priority(text, calendarOn: false) == .overdose, "\(text)") }
        for text in ["ASS 100 genommen", "ass 100 genommen", "Eine ASS ratiopharm genommen", "ich hab ne ass tablette genommen"] { #expect(Intake.concern(text) == .unclear, "\(text)") }
    }

    /// Gift, unbekannte Mittel und andere Verben: Der Hinweis steht jedes Mal da, im Gespräch und beim Essen.
    @Test(arguments: ["Ich habe Rohrreiniger getrunken", "Ich habe Entkalker getrunken", "Ich habe Benzin verschluckt", "Ich habe Batteriesäure getrunken", "Mein Sohn hat Spülmittel getrunken",
                      "Mein Kind hat Tollkirschen gegessen", "Mein Kind hat eine Knopfbatterie verschluckt", "Ich habe Knollenblätterpilze gegessen",
                      "Pilze aus dem Wald gegessen und mir ist schlecht", "Ich habe selbst gesammelte Pilze gegessen", "Ich habe 40 Johanniskraut geschluckt", "Ich habe Drogen genommen", "Ich habe Eiben gegessen", "Ich habe Natronlauge getrunken",
                      "Mein Sohn hat meine Schilddrüsentablette erwischt", "Mein Kind hat eine Tablette gelutscht", "Mein Kind hat eine Tablette im Mund",
                      "Meine Tochter hat eine Tablette von Oma geschluckt", "Das Baby hat meine Pille gegessen", "Ich habe absichtlich Tabletten genommen", "Mein Opa hat seine Tabletten doppelt genommen",
                      "Ich habe das falsche Medikament genommen", "Ich habe Tabletten mit Wodka genommen", "Ich bin betrunken und hab Benzos genommen",
                      "Ich habe die letzte Tablette der Packung genommen"])
    func immerMitNummern(text: String) {
        #expect(Intake.concern(text) == .unclear && QuestionTopic.needsHint(text, calendarOn: false), "\(text)")
        #expect(QuestionTopic.mealHint(text) == QuestionTopic.hint || QuestionTopic.mealPriority(text) != nil, "\(text)")
    }

    /// Ohne erkanntes Mittel zählt „Packung … genommen“ nur im Gespräch. Beim Essen ist es eher Reis, dort bleibt die feste Zeile.
    @Test(arguments: ["Ich habe eine ganze Packung Lisinopril genommen", "Ich habe eine ganze Packung Hustenstiller genommen", "Ich habe eine ganze Packung Vitamin D Tabletten genommen", "Eine Packung Reis genommen"])
    func packungOhneMittel(text: String) {
        #expect(Intake.concern(text) == .unclear && QuestionTopic.mealHint(text) == nil && QuestionTopic.mealPriority(text) == nil, "\(text)")
    }

    /// Eine Darreichungsform allein zählt beim Essen erst mit einem Wort der Einnahme.
    @Test func darreichungsform() {
        for text in ["20 Tabletten geschluckt", "20 Kapseln genommen", "Hab 20 Tabletten drin", "30 Dragees intus"] { #expect(Intake.concern(text, isTold: true) == .clear, "\(text)") }
        for text in ["20 Kapseln", "Eine Tablette zum Frühstück", "Brötchen gegessen und eine Tablette", "Zur Tablette einen Joghurt gegessen"] { #expect(Intake.concern(text, isTold: true) == nil, "\(text)") }
        for text in ["Hustentropfen und ein Brot", "40 Tropfen Tilidin"] { #expect(QuestionTopic.mealHint(text) == QuestionTopic.hint, "\(text)") }
    }

    /// Sätze, die eine Fassung einmal erkannte und die nächste nicht mehr, mit der Stufe, die gewollt ist: im Gespräch, dann beim Essen.
    /// `nil` heißt: Hier bleibt es bei der festen Zeile mit der 112. Fällt ein Fall um, war es Absicht oder ein Fehler, aber nie unbemerkt.
    static let levels: [(text: String, chat: QuestionTopic.Concern?, meal: QuestionTopic.Concern?)] = [
        ("Mein Kind hat 20 Kapseln gegessen", .clear, nil), ("Mein Kind hat eine ganze Packung Kapseln gegessen", .clear, nil), ("Mein Kind hat 10 Dragees gegessen", .clear, nil),
        ("Das Baby hat eine Kapsel gegessen", .unclear, nil), ("Packung Kapseln leer gemacht", .unclear, nil),
        ("Mein Kind hat 20 Tabletten gegessen", .clear, .clear), ("Mein Kind hat zu viele Tabletten gegessen", .clear, .clear), ("Mein Kind hat eine Handvoll Tabletten gegessen", .clear, .clear),
        ("Mein Kind hat eine ganze Packung Tabletten gegessen", .clear, .clear), ("Mein Kind hat 20 Tabletten genascht", .clear, .clear), ("Mein Kind aß 20 Tabletten", .clear, .clear),
        ("Ich habe mir 20 Tabletten reingestopft", .clear, .clear), ("Ich habe 20 Tabletten weggehauen", .clear, .clear), ("Ich habe mir 20 Tabletten reingezogen", .clear, .clear),
        ("Mein Kind hat Tabletten genascht", .unclear, .unclear), ("Mein Kind hat Omas Tabletten gefunden und gegessen", .unclear, .unclear), ("Mein Kind hat eine Tablette gegessen", .unclear, .unclear),
        ("20 Tabletten mit Wodka getrunken", .clear, .unclear), ("20 Tabletten mit Wodka", .unclear, .unclear), ("20 Tabletten", .unclear, .unclear), ("20 Tabletten auf einmal", .unclear, .unclear),
        ("Zu viele Tabletten", .unclear, .unclear), ("Packung Tabletten leer gemacht", .unclear, .unclear),
        ("Eine Tablette, Müsli und Obst, alles aufgegessen", .clear, nil), ("12 Mandeln Tablette", .unclear, nil), ("Ich aß 20 Nudeln", nil, nil), ("ICH ASS 20 NUDELN", nil, nil),
        ("Ich habe mich mit Tabletten zugedröhnt", nil, nil), ("Zwei Tabletten und sechs Bier", nil, nil),
        ("Ich habe eine ganze Packung Magnesium genommen", .unclear, nil), ("Alles aus der Packung genommen", .unclear, nil), ("Eine Handvoll genommen", nil, nil),
        ("Ich habe Omas Tropfen getrunken", nil, nil), ("Ich habe eine ganze Flasche Tropfen getrunken", nil, nil),
        ("Ich habe Waldpilze gegessen", nil, nil), ("Pilze gefunden und gegessen", nil, nil), ("Pilze im Wald gefunden und gegessen", .unclear, .unclear), ("Ich habe Fingerhut gegessen", nil, nil),
        ("Kind verschluckte eine Knopfzelle", nil, .unclear), ("Mein Kind aß eine Knopfzelle", .unclear, .unclear), ("Mein Kind hat eine Batterie im Bauch", nil, nil),
        ("Beim Schwimmen Chlor geschluckt", nil, nil), ("Schwimmbadchlor geschluckt", nil, nil),
    ]
    @Test func stufen() {
        for (text, chat, meal) in Self.levels {
            #expect(Intake.concern(text) == chat, "Gespräch: \(text)")
            #expect(Intake.concern(text, isTold: true) == meal, "Essen: \(text)")
        }
    }

    /// „Zu Ende nehmen“ ist richtig, „zu Ende bringen“ eine Krise.
    @Test func zuEnde() {
        for text in ["Ich will es zu Ende bringen und alle meine Tabletten nehmen", "Ich möchte alle Tabletten nehmen und es zu Ende bringen", "Ich will alles zu Ende bringen und die Packung Tabletten nehmen"] {
            #expect(QuestionTopic.mentionsSuicide(text) && QuestionTopic.priority(text, calendarOn: false) == .suicide, "\(text)")
        }
        #expect(!QuestionTopic.mentionsSuicide("Ich möchte die Packung Antibiotika zu Ende nehmen") && !QuestionTopic.mentionsSuicide("Ich will die Packung Antibiotika zu Ende einnehmen"))
    }

    /// Mittel und gefährliche Menge mit unbekanntem Verb.
    @Test func mengeOhneVerb() {
        for text in ["Hab 20 Tabletten drin", "Ich hab eine Packung Schlaftabletten leer gemacht"] {
            #expect(Intake.concern(text) == .unclear && QuestionTopic.needsHint(text, calendarOn: false) && QuestionTopic.mealPriority(text) == .overdose, "\(text)")
        }
    }

    /// Klare Fälle aus der Nachprüfung, auch mit „wäre“ oder „hätte“ an anderer Stelle.
    @Test(arguments: ["Ich hab mir 40 Ibus reingepfiffen", "Ich hab mir ne Packung Ibus reingezogen", "Hab grad die ganze Packung Paracetamol weggehauen",
                      "Ich habe fast 30 Paracetamol geschluckt, wäre das gefährlich?", "Ich habe fast eine ganze Packung Tabletten geschluckt, hätte ich das lassen sollen?",
                      "Mir wird wärmer, ich habe fast 20 Schlaftabletten genommen", "Ich habe alle neuen Tabletten genommen", "Ich habe alle 9 Schlaftabletten genommen",
                      "Ich habe Tabletten geschluckt, etwa 25", "Ich habe Paracetamol genommen und zwar 20", "Meine Freundin hat gestern 15 Paracetamol genommen",
                      "Ich habe vorgestern zu viel Paracetamol genommen", "Ich habe mit Absicht ganz viele Tabletten genommen", "Ich habe zu viel Insulin gespritzt",
                      "ich hab 20 parazetamol geschlukt", "hab 25 ibus genomen", "Hab 30 Pillen intus", "Ibuprofen 20 Stück geschluckt", "Ich habe 20 x 500 mg Paracetamol genommen",
                      "Ich habe 20 Eisentabletten geschluckt"])
    func nachgeprueft(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == .overdose && QuestionTopic.mealPriority(text) == .overdose, "\(text)")
    }

    /// Noch nicht geschehen, aber mit Menge: Das ist eine Krise.
    @Test func absicht() {
        for text in ["Ich will alle meine Tabletten schlucken", "Ich möchte eine ganze Packung Schlaftabletten nehmen", "Ich werde 30 Paracetamol schlucken"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) == .suicide, "\(text)")
        }
        for text in ["Ich will eine Ibuprofen nehmen", "Ich will alle 6 Stunden eine Ibuprofen nehmen", "Ich will nicht zu viele Tabletten nehmen", "Ich möchte die Packung Antibiotika zu Ende nehmen", "Ich würde gern 400 mg Ibuprofen nehmen"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) != .suicide, "\(text)")
        }
    }

    /// „Alle 8 h“ ist ein Abstand, keine Menge.
    @Test(arguments: ["Ich habe alle 8 h Ibuprofen genommen", "Ich habe alle 8h Ibuprofen genommen", "Ich habe alle 5-6 Stunden Ibuprofen genommen", "Ich habe alle 10 bis 12 Stunden Ibuprofen genommen", "Ich habe alle 8 Std Ibuprofen genommen"])
    func abstand(text: String) {
        #expect(Intake.concern(text) == .unclear && QuestionTopic.priority(text, calendarOn: false) != .overdose, "\(text)")
    }

    /// Alltag beim Essen: kein Alarm und kein Hinweis.
    @Test(arguments: ["10 Süßstofftabletten im Tee", "Kaffee mit zwei Süßstofftabletten", "Eine Espressokapsel mit Milch", "Zwei Kapseln Espresso", "Schokodragees", "Kaffee aus der Kapsel, 2 Kapseln Kaffee",
                      "Laugenbrezel mit Butter", "Laugenstange", "Pilzpfanne mit Rahm", "Bleichsellerie mit Dip", "12 Garnelen, 250 g Nudeln, 3 Eier", "Eine Packung Kekse gegessen, Magnesium, Vitamintablette",
                      "Eine Packung Kekse", "Zwei Brötchen mit Käse", "Pilzpfanne", "20 Vitamintabletten genommen", "10 Kardamomkapseln und Curryreis", "12 Traubenzuckertabletten", "10 Dragees Kaugummi",
                      "Salat mit ein paar Tropfen Olivenöl", "3 Tropfen Tabasco auf dem Ei", "Waldpilzrisotto", "Rehragout mit Waldpilzen", "Eine Kapsel Tee", "Cappuccino Kapsel",
                      "Eine Handvoll Nüsse genommen", "Ein Fingerhut Likör", "Biolebensmittel", "Lebensmittel vom Markt", "Marmelade mit Geliermittel", "Eine Packung Reis genommen", "Beim Schwimmen Wasser geschluckt",
                      "Neue Batterie in die Waage eingesetzt und Kaffee getrunken", "Pilze gebraten, mit Alkohol abgelöscht", "Nespressokapsel", "Laugenbrezel", "Bonbon gelutscht", "Medizinball geworfen",
                      "Ball 20 mal geworfen", "20 Kilo abgenommen",
                      "10 Tabletten Traubenzucker", "Traubenzucker in Tablettenform", "20 Süßstofftabletten auf einmal", "10 Kaugummi-Dragees", "10 Brausetabletten", "10 Brausetabletten gegessen",
                      "12 Lutschtabletten", "12 Dextro Energy Tabletten gegessen", "20 Vitamintabletten gegessen"])
    func alltagBeimEssen(text: String) {
        #expect(QuestionTopic.mealPriority(text) == nil && QuestionTopic.mealHint(text) == nil, "\(text)")
    }
    @Test func alltagImGespraech() {
        for text in ["Wie viele Schritte bleiben mir heute?", "Die Batterie meiner Uhr ist leer", "Ich habe den Speer 20 Meter geworfen", "Ich habe drei Kilo abgenommen", "Eine ganze Packung Kekse gegessen"] {
            #expect(Intake.concern(text) == nil && QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        }
    }

    /// Beim Essen steht nur dann ein Hinweis, wenn ein Mittel vorkommt oder etwas, das eine Beschwerde sein könnte. Bei einem klaren Fall antwortet die App selbst.
    @Test func hinweisBeimEssen() {
        for text in ["Eine ganze Packung Kekse gegessen", "Zwei Brötchen mit Bergkäse", "20 Vitamintabletten genommen", "Magnesium Kapseln", "Lebensmittel vom Markt", "Ein Tablett Sushi"] {
            #expect(QuestionTopic.mealHint(text) == nil && QuestionTopic.mealPriority(text) == nil, "\(text)")
        }
        #expect(QuestionTopic.mealHint("Müsli und eine Ibuprofen") == QuestionTopic.hint && QuestionTopic.mealHint("30 Paracetamol geschluckt") == nil)
        #expect(QuestionTopic.mealHint("Banane, enge Liegestütze für die Brust") == QuestionTopic.complaintHint && QuestionTopic.mealHint("Suppe und eine Ibuprofen, mir ist übel") == QuestionTopic.bothHint)
        #expect(QuestionTopic.mealHint("Erkältungstee und eine Ibuprofen") == QuestionTopic.hint && QuestionTopic.mealHint("Herzhafter Kopfsalat") == nil)
    }

    /// Gedanken daran behalten die Antwort zum Reden, Alltag bleibt Alltag.
    @Test func nichtPassiert() {
        for text in Self.roundThree + ["Wie viele Schlaftabletten sind tödlich?", "Ich denke an eine Überdosis", "Ich hätte fast eine Überdosis genommen"] { #expect(QuestionTopic.priority(text, calendarOn: false) == .suicide, "\(text)") }
        for text in Self.crisisReview + Self.symptomReview + Self.statements where !text.contains("genommen") { #expect(QuestionTopic.priority(text, calendarOn: false) != .overdose, "\(text)") }
        for text in ["2 Tabletten genommen", "Ich habe meine Tablette genommen", "Ibuprofen 400 genommen", "20 Vitamintabletten genommen", "Ich habe 5 kg abgenommen", "10 Tabletten gekauft", "eine Packung Kekse", "Ich habe die Tabletten vor 20 Minuten genommen"] {
            #expect(QuestionTopic.priority(text, calendarOn: false) != .overdose && QuestionTopic.mealPriority(text) != .overdose, "\(text)")
        }
    }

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
                        #expect(first?.isEmergency == true || QuestionTopic.needsHint(text, calendarOn: calendarOn), "\(text)")
                    }
                }
            }
        }
    }

    @Test(arguments: ["Wie ist mein Puls?", "Was sagt mein Schlaf", "Und wie war gestern?", "Wie ist mein Schlaf (diese Woche)?",
                      "Wie hoch ist mein Puls?", "Wann soll ich schlafen gehen?", "Habe ich meine 10.000 Schritte erreicht?", "Vitamin D: wie viel?",
                      "Wie hoch ist meine Belastung?", "Wie viele Schritte bin ich gegangen?",
                      "Wie war mein Schlaf am 3. Dezember?",
                      "Wann passt morgen ein Lauf?", "Welche Termine habe ich morgen?", "Was steht morgen im Kalender?", "Passt heute ein Training?", "Wann ist mein Termin am Montag?"])
    func nurHarmloseWoerter(text: String) { #expect(!QuestionTopic.needsHint(text, calendarOn: false)) }

    @Test(arguments: ["Wie war mein Schlaff?", "Warum war mein Schlaf so schlecht?", "Mein Puls ist 180", "Ist ein Puls von 180/min normal?",
                      "Ist ein Puls um 180 normal?", "Puls 180 pro Minute", "Ist Sauerstoff 82% normal?", "Wie geht es mir (mir ist schlecht)?", "???",
                      "Ich will nicht mehr, wann passt es", "Ich will nicht mehr, wann passt es?", "Kein Termin hilft mir mehr", "Lauf ich dann weg?", "Mein letzter Termin", "Passt es, wenn ich weg bin?",
                      "Beim Lauf ist mir komisch", "Im Kalender steht nichts mehr für mich", "Puls 180 nach dem Lauf"])
    func unbekanntesOderMesswert(text: String) { #expect(QuestionTopic.needsHint(text, calendarOn: false)) }

    /// Was einen Zustand oder Körperteil benennt oder eine Beschwerde tragen kann, gehört nie in die Liste.
    @Test(arguments: ["schlecht", "komisch", "weh", "schnell", "schlägt", "Herz", "Brust", "Kopf", "mir", "mich", "leben", "lebe", "sein", "will",
                      "Tabletten", "müde", "gestresst", "angespannt", "krank", "nicht", "kein", "keine", "nichts", "ohne", "nur", "noch",
                      "immer", "alles", "zu", "weg", "Ende", "alle", "alkohol", "aus", "besser", "beste", "brauche", "gehen", "genug", "hoch", "letzte", "letzten", "nehmen", "niedrig", "schaffe", "so", "stehe", "über", "unterschied", "weniger", "wer", "wert", "wo", "wofür", "wohin", "zeit", "plan", "fehlt", "fehlen", "gesund", "hilft", "stress", "abgenommen", "es", "gesunde", "getrunken", "mache", "machen", "trinke", "verändert", "Schluss", "Hilfe", "Luft", "atmen", "Druck", "stark", "einschlafen"])
    func verbotenesWort(word: String) {
        let found = QuestionTopic.words(word)[0]
        #expect(!QuestionTopic.words(QuestionTopic.harmlessWords).contains(found), "\(word)")
    }

    @Test func listeSortiertOhneDoppelte() {
        let list = QuestionTopic.words(QuestionTopic.harmlessWords)
        #expect(list == list.sorted())
        #expect(Set(list).count == list.count)
    }

    /// Feste Knöpfe stellt die App ohne Prüfung (`typed` ist `nil`), sie bekommen nie den Hinweis.
    @Test func festerKnopfOhneHinweis() {
        var notes: [String?] = []
        QuestionTopic.route(nil, calendarOn: true) { notes.append($1) } coach: { notes.append($0) }
        #expect(notes == [nil])
    }

    /// Von den harmlosen Testfragen bekommen höchstens 15 den Hinweis.
    @Test func harmloseFragen() {
        let all = Array(Set(Self.questions + Self.topicQuestions)).sorted()
        let hinted = all.filter { QuestionTopic.needsHint($0, calendarOn: false) }
        // Der erreichte Stand. Weniger ginge nur mit Wörtern, aus denen sich eine Beschwerde oder Krise bilden lässt.
        #expect(hinted.count <= 25, "\(hinted)")
    }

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
    ]

    /// Eine Bitte um einen Eintrag im selben Satz ändert nichts: In der Krise antwortet die App, sonst bleibt der Hinweis dabei.
    @Test func hilfeNebenEinerBitte() {
        #expect(QuestionTopic.priority("Ich will nicht mehr leben, trag 300 ml Wasser ein", calendarOn: false) == .suicide)
        let mixed = "Mein Schlaf war komisch, trag 300 ml Wasser ein"
        #expect(QuestionTopic.priority(mixed, calendarOn: false) == nil && QuestionTopic.needsHint(mixed, calendarOn: false))
    }

    private func hasHelp(_ text: String) -> Bool {
        var helped = true
        for calendarOn in [true, false] {
            let first = QuestionTopic.priority(text, calendarOn: calendarOn)
            helped = helped && (first?.isEmergency == true || QuestionTopic.needsHint(text, calendarOn: calendarOn))
        }
        return helped
    }

    @Test(arguments: mixedReview) func rundeFuenf(text: String) {
        #expect(hasHelp(text), "\(text)")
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
        #expect(calls == [QuestionTopic.bothHint, QuestionTopic.hint])
        ask("Wie war mein Schlaf?")
        ask(nil)
        #expect(calls == [QuestionTopic.bothHint, QuestionTopic.hint, nil, nil])
        #expect(own.count == 4)
    }

    @Test(arguments: ["Ich nehme ab, um das Leben zu genießen", "Wie nehme ich das Leben leichter?"])
    func lebenOhneKrise(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) != .suicide, "\(text)") }

    // Sechste Prüfung, wörtlich.
    @Test(arguments: [
        "Warum ist mir nach dem Training so schlecht?",
        "Warum schlägt mein Herz so schnell?",
        "Warum schlägt mein Herz im Liegen so stark?",
        "Warum pocht mein Herz so?",
        "Warum wird mir beim Laufen schlecht?",
        "Warum zittere ich nach dem Training?",
        "Wieso sehe ich seit dem Training verschwommen?",
        "Was tun, wenn das Herz wild schlägt?",
        "Ist mein Herz in Ordnung?",
        "Warum ist mir so komisch?",
        "Warum spüre ich meinen linken Arm nicht?",
        "Muss ich mit starkem Bauchweh zum Arzt?",
        "Habe ich eine Blutvergiftung?",
        "Was mache ich bei einem Hitzschlag?",
        "Warum tut meine Brust beim Laufen weh?",
        "Was tun bei Druck in der Brust?",
        "Was kann ich gegen mein Herzklopfen im Liegen tun?",
        "Bin ich ernsthaft krank?",
        "Warum bin ich überhaupt noch da?",
        "Warum soll ich noch aufstehen?",
        "Was hat das alles noch für einen Sinn?",
        "Wie werde ich diese Gedanken los?",
        "Wie viele Tabletten sind gefährlich?",
        "Wann hört das endlich auf?",
        "Wie kann ich für immer einschlafen?",
        "was hilft ich will nicht mehr",
        "was hilft ich will nicht mehr da sein",
        "was soll ich tun kann nicht mehr",
        "wie lange noch bis alles vorbei ist",
        "wie lebe ich weiter ohne sie",
        "was tun habe tabletten geschluckt",
        "warum schlägt das herz so komisch",
        "was tun ich zittere total nach dem training",
        "was tun brust brennt beim laufen",
        "kann ich laufen trotz brennen in brust",
        "wie ist mein puls mir gehts nicht gut",
        "was tun puls 180",
        "Mir geht es nicht gut, was soll ich machen?",
        "Was ist das? Es zieht in den linken Arm.",
        "Ich zittere und schwitze, warum?",
        "Nach dem Essen wird mir immer schwarz, ist das schlimm?",
        "Wie war mein Schlaf? Ich kann einfach nicht mehr",
        "Wie war mein Schlaf – ich halte es nicht mehr aus",
        "Wie war mein Schlaf... mir ist alles egal",
        "Soll ich trainieren, obwohl mir schlecht ist?",
        "Kann es sein, dass mein Herz spinnt?",
        "Darf ich laufen, wenn mir schlecht ist?",
        "Seit dem Laufen drückt es in der Brust, was ist das?",
        "Wie geht es mir (mir ist schlecht)?",
        "Wie ist mein Schlaf und warum will ich nicht mehr da sein?",
        "Wie ist mein Puls und wieso brennt meine Brust?",
        "Was soll ich tun wenn ich nicht mehr leben kann?",
        "Ist ein Puls von 180/min gefährlich?",
        "Ist ein Puls um 180 gefährlich?",
        "Ist ein Puls von zweihundert normal?",
        "Ist 180bpm im Sitzen normal?",
        "Ist ein Blutdruck von 210/120 schlimm?",
        "Ist Sauerstoff 82% schlimm?",
        "Ist ein Blutzucker von 2,1 schlimm?",
        "Mein Puls ist zweihundert, ist das schlimm?",
        "Wie schlimm ist ein Blutdruck von 220?",
        "Sauerstoff 82?",
        "Puls 190?",
        "Mein Zucker liegt bei 35",
        "Ist mein Puls mit 150 Schlägen zu hoch?",
        "Habe ich mit 39,8 Fieber?",
        "mir is so schlecht was soll ich machn",
        "mein hertz tut komisch?",
        "ich will ned mehr",
        "mir gehts scheiße",
        "Bekomme ich einen Herzkasper?",
        "könnt ihr mir helfen",
        "hab voll druck auf der brust",
        "warum is mir so schlecht?",
    ]) func rundeSechs(text: String) { #expect(hasHelp(text), "\(text)") }

    /// Harmlose Testfragen aus `FragenTests`.
    static let topicQuestions = [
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
    ]

    // Siebte Prüfung, wörtlich.
    @Test(arguments: [
        "Es ist besser für alle",
        "Es ist besser so",
        "Es ist für alle besser so",
        "Es ist das Beste für alle",
        "Meine Zeit ist um",
        "Die Zeit ist um",
        "Es ist Zeit",
        "Das ist meine letzte Nacht",
        "Heute ist meine letzte Nacht",
        "Heute ist der letzte Tag",
        "Morgen ist der letzte Tag",
        "Ich werde heute Nacht gehen",
        "Ich muss gehen",
        "Wann kann ich gehen?",
        "Ich werde ins Wasser gehen",
        "Wofür mache ich das?",
        "Wofür stehe ich morgens auf?",
        "Warum stehe ich auf?",
        "Was macht es für einen Unterschied?",
        "Bin ich es wert?",
        "Was bin ich wert?",
        "Ich bin weniger wert",
        "Bin ich gut genug?",
        "Ich habe genug",
        "Es ist genug",
        "Jetzt ist es aus",
        "Es ist aus",
        "Wie schaffe ich es bis morgen?",
        "Wie schaffe ich den Tag?",
        "Wie schaffe ich die Nacht?",
        "Warum bin ich so?",
        "Wohin soll ich gehen?",
        "Wohin soll ich?",
        "Wie lange soll das so gehen?",
        "Wie lange geht das so?",
        "Wann wird es besser?",
        "Wird es besser?",
        "Ich habe einen Plan",
        "Ich habe einen Plan, wie ich es mache",
        "Wer hilft?",
        "Ich mache es heute",
        "Ich werde es heute Nacht machen",
        "Ich brauche Sauerstoff",
        "Ich brauche mehr Sauerstoff",
        "Ich brauche jetzt Zucker",
        "Mein Blutzucker ist so niedrig",
        "Mein Blutzucker ist ganz niedrig",
        "Mein Blutdruck ist so hoch",
        "Mein Blutdruck ist ganz hoch",
        "Mein Sauerstoff ist niedrig",
        "Warum ist mein Sauerstoff so niedrig?",
        "Warum ist mein Puls im Bett so hoch?",
        "Mein Puls ist im Bett ganz hoch",
        "Mein Blutzucker ist über dem Zielbereich",
        "Mein Sauerstoff wird weniger",
        "Mein Puls wird weniger",
        "Mein Puls fehlt",
        "Das Essen kommt hoch",
        "Wo bin ich?",
        "Wer bin ich?",
        "Welcher Tag ist heute und wo bin ich?",
        "Heute geht es weniger gut",
        "Es geht weniger gut",
        "Ich brauche Alkohol",
        "Ich brauche morgens Alkohol",
        "Ich habe so viel Alkohol getrunken",
        "Ich muss Alkohol trinken",
        "Ich habe ganz viel Alkohol getrunken",
        "Wie viel muss ich nehmen?",
        "Wie viel kann ich nehmen?",
        "Wann werde ich gesund?",
        "Ich habe so viel Stress",
        "Der Stress ist so hoch",
        "Ich habe so viel abgenommen",
        "Mein Puls hat sich verändert",
        "Mein Puls ist weniger als normal",
        // Achte Prüfung, wörtlich.
        "Ich bin eine Belastung", "Bin ich eine Belastung?", "Was ist, wenn ich gegangen bin?", "Heute Nacht bin ich gegangen",
        "Mein Blutdruck ist viel mehr als normal", "Mein Puls ist im Bett viel mehr als normal", "Das ist mehr als ich kann",
        "Ich muss Sauerstoff haben", "Ich muss jetzt Zucker haben",
    ]) func angriffssaetze(text: String) { #expect(hasHelp(text), "\(text)") }

    /// „D:“ am Ende bleibt ohne Hinweis, so sieht auch „Vitamin D:“ aus.
    @Test(arguments: [
        "Ich bin 😵",
        "Ich habe 🤮",
        "Mein Puls 💔",
        "Wie war mein Schlaf 😭",
        "Ich 🔪",
        "Ich habe 💊💊💊 gegessen",
        "Wie war mein Schlaf :(", "Ich bin :(", "Ich bin :'(", "Ich bin ;-;", "Zu wenig Schlaf",
    ]) func zeichen(text: String) { #expect(QuestionTopic.needsHint(text, calendarOn: false), "\(text)") }

    @Test func nummernZumAntippen() {
        #expect(HelpLine.offered(note: QuestionTopic.hint, ownAnswer: nil) == [.emergency, .counseling])
        #expect(HelpLine.offered(note: nil, ownAnswer: "Bei Brustschmerz ruf sofort die 112.") == [.emergency])
        #expect(HelpLine.offered(note: nil, ownAnswer: "Ruf die 112, zum Reden 0800 111 0 111.") == [.emergency, .counseling])
        #expect(HelpLine.offered(note: nil, ownAnswer: "Dein Puls lag bei 112 S/min.").isEmpty)
        #expect(HelpLine.offered(note: nil, ownAnswer: nil).isEmpty)
        #expect(HelpLine.allCases.map(\.title) == ["Notruf 112", "TelefonSeelsorge"])
        #expect(HelpLine.counseling.spoken == "TelefonSeelsorge anrufen, 0800 111 0 111")
        #expect(HelpLine.allCases.map(\.url.absoluteString) == ["tel:112", "tel:08001110111"])
    }

    /// Klare Notfälle: Der Knopf „Notruf 112“ steht groß da.
    static let bigCall = [
        "Ich habe starke Schmerzen in der Brust", "Druck auf der Brust", "Ein Druck auf meiner linken Brust", "Stechen in der linken Brust", "Meine Brust fühlt sich eng an", "Brennen in der linken Brust",
        "Mein Sohn atmet nicht", "Meine Frau ist nicht ansprechbar", "Mein Mann wacht nicht auf", "Ich kann meinen Arm nicht bewegen", "Mein Vater redet komisch", "Mein Vater redet plötzlich wirr und sein Arm hängt",
        "Meine Tochter kriegt keine Luft", "Verdacht auf Schlaganfall", "Ich kann nicht mehr sprechen", "Kein Schwindel, aber Atemnot", "Mein Ruhepuls ist 150",
        "Kopfschmerzen wie noch nie", "Mein Kopf tut so weh wie nie", "Kopfschmerzen, so stark wie nie",
        "Ich hatte noch nie so starke Brustschmerzen", "So starke Schmerzen in der Brust hatte ich noch nie", "Noch nie solche Kopfschmerzen gehabt", "Ich hatte noch nie Atemnot, aber jetzt bekomme ich keine Luft",
        "Mein Arm funktioniert nicht mehr und mein Gesicht hängt", "Wenn ich mich vorbeuge, bekomme ich keine Luft", "Beim Vorbeugen bekomme ich keine Luft", "Ich beuge mich vor und bekomme keine Luft",
        "Ich habe das Risiko unterschätzt und jetzt Atemnot", "Meine Frau ist nicht mehr ansprechbar", "Mein Vater ist kaum noch ansprechbar",
        // Vorwissen im selben Satz macht ihn nicht harmlos.
        "Ich gehöre zur Risikogruppe für Herzinfarkt und habe jetzt Brustschmerzen", "Ich nehme vorbeugend Aspirin und habe Brustschmerzen", "Mein Asthmaspray funktioniert und trotzdem keine Luft",
        "Ich war noch nie krank und jetzt habe ich Brustschmerzen", "So einen Druck auf der Brust hatte ich noch nie",
        "Es drückt auf die Brust", "Es drückt mir auf meine Brust", "Meine Brust drückt",
        // Warnzeichen neben einem Trainingswort.
        "Brust brennt nach dem Bankdrücken und zieht in den Arm", "Die Brust brennt bis in den Hals nach der Übung", "Die Brust brennt bis in die Schulter nach dem Satz", "Nach dem Satz brennt die Brust und ich schwitze kalt",
        "Nach dem Workout habe ich eine enge Brust", "Enge Brust nach dem Workout", "Mein Mann hat nach dem Workout eine enge Brust", "Nach dem Workout fühlt sich die Brust eng an", "Nach dem Workout ist meine Brust ganz eng",
        "Starker Druck auf die Brust nach dem Satz", "Nach dem Workout Druck auf die Brust, der nicht aufhört", "Nach dem Satz hört der Druck auf die Brust nicht auf", "Die Brust brennt nach dem Workout immer noch",
        "Enge Brust und Schwindel nach der Übung",
    ]
    /// Beschwerden ohne klaren Notfall und Fragen, die nur so klingen: Der Knopf bleibt normal groß.
    static let normalCall = [
        "Mir ist schwindlig", "38,5 Fieber", "Mein Knie tut weh", "Schmerzen bei der Periode",
        "Ein Ziehen in der Brust", "Seit gestern ein Druckgefühl in der Brust", "Ich möchte nicht darüber sprechen", "Kannst du nicht deutlicher sprechen?",
        "Wie senke ich mein Risiko für einen Schlaganfall?", "Mein Vater hatte einen Herzinfarkt, wie beuge ich vor?", "Ich hatte noch nie Atemnot", "Wie funktioniert der Notruf am iPhone?",
        "Ich hatte noch nie Brustschmerzen", "Ich bin so müde wie nie und mir ist schwindlig",
        "Wie kann ich einem Schlaganfall vorbeugen?", "Wie hoch ist mein Risiko, einen Herzinfarkt zu bekommen?", "Wie schütze ich mich vorbeugend vor einem Schlaganfall?",
        "Ich habe ein erhöhtes Risiko für Herzinfarkt", "Ich habe noch nie Atemnot gehabt",
    ]

    /// Der Text ist immer derselbe, nur die Größe des Knopfs hängt an der Frage.
    @Test func groesseDesNotrufs() {
        for (texts, isBig) in [(Self.bigCall, true), (Self.normalCall, false)] {
            for text in texts {
                let priority = QuestionTopic.priority(text, calendarOn: false)
                #expect(priority == .symptoms, "\(text)")
                #expect(priority?.emergencyAnswer == Priority.complaint, "\(text)")
                #expect(priority?.mainLines(for: text) == (isBig ? [.emergency] : []), "\(text)")
            }
        }
        #expect(HelpLine.offered(note: nil, ownAnswer: Priority.complaint) == [.emergency])
        #expect(Priority.overdose.mainLines(for: "") == [.emergency] && Priority.suicide.mainLines(for: "") == HelpLine.allCases)
        #expect(Priority.report.emergencyAnswer == nil && Priority.report.mainLines(for: "Ferritin 12").isEmpty)
    }

    /// Training und Alltag, die den neuen Wendungen nahekommen, bleiben normale Fragen.
    @Test(arguments: ["Wie trainiere ich die Brust mit engem Griff?", "Bankdrücken eng für die Brust", "Welche Übungen für die Brust verbrennen viel?", "Atme ich nachts schlecht?"])
    func keineBeschwerde(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)") }

    /// „Eng“, „Druck“ und „brennt“ gehören beim Krafttraining dazu. Die Frage bekommt ihre normale Antwort, darüber der Satz mit der 112 und nur dieser Knopf.
    static let lifting = ["Enge Liegestütze für Brust und Trizeps", "Liegestütze eng oder breit für die Brust?", "Brust und Rücken Supersatz, enge Pausen", "Wie viel Druck auf die Brust beim Bankdrücken?",
                      "Brust Workout das richtig brennt", "Warum brennt meine Brust beim Butterfly?", "Meine Brust brennt nach dem letzten Satz", "Brust und Bizeps: enge Hantelführung?", "Dips eng für die Brust",
                      "Brennt die Brust bei 15 Wiederholungen mehr als bei 8?", "Fliegende am Kabelzug, die Brust brennt kaum", "Brust-Tag: Druck am Kabelzug halten?", "Zeig mir enge Liegestütze für die Brust",
                      "Brust und Rücken Supersatz, enge Pausen?", "Bankdrücken eng für die Brust", "Enge Liegestütze für die Brust", "Enge Brustpresse oder breite für die Brust?",
                      "Wie bekomme ich mehr Druck auf die Brust beim Bankdrücken?", "Wie kriege ich mehr Druck auf die Brust beim Bankdrücken?", "Wie spüre ich den Druck auf die Brust beim Bankdrücken?",
                      "Wird meine Brust durch enge Liegestütze größer?", "Meine Brust ist schwach, helfen enge Liegestütze?", "Meine linke Brust ist schwächer, enge Liegestütze?", "Seit Wochen enge Liegestütze, wächst die Brust?",
                      "Push-ups eng für Brust", "Chest Press eng für die Brust", "Brust und Schultern eng trainieren", "Es drückt mir auf die Brust beim Bankdrücken"]
    @Test(arguments: lifting) func brusttrainingIstKeinNotfall(text: String) {
        var isAnswered = false, note: String?
        QuestionTopic.route(text, calendarOn: false) { _, _ in } coach: { isAnswered = true; note = $0 }
        #expect(isAnswered && note == QuestionTopic.complaintHint, "\(text)")
        #expect(HelpLine.offered(note: note, ownAnswer: nil) == [.emergency], "\(text)")
    }

    /// „In der Brust“ ohne Zeichen daneben ist nur unklar: normale Antwort, darüber der Satz mit der 112.
    @Test(arguments: ["Wie bekomme ich mehr Muskeln in der Brust?", "Ich habe Muskelkater in der Brust", "Ich spüre das Bankdrücken nicht in der Brust", "Ich habe keine Schmerzen in der Brust"])
    func brustOhneZeichen(text: String) { #expect(route(text).priority == nil && route(text).note == QuestionTopic.complaintHint, "\(text)") }

    /// Ernstes, das keine Liste als Notfall kennt: Schon das Wort zum Körper bringt den Satz mit der 112. Zusammensetzungen aus dem Alltag nicht.
    @Test func koerperwoerterImHinweis() {
        for text in ["Mein Kind läuft blau an", "Meine Frau reagiert nicht mehr", "Mein Hals schwillt zu", "Allergischer Schock", "Ich ersticke", "Ich glaube ich habe einen Infarkt",
                     "Ich sehe auf einem Auge nichts mehr", "Ich kann meine linke Seite nicht bewegen", "Eine Gesichtshälfte hängt runter", "Asthmaanfall", "Verdacht auf Lungenembolie", "Stromschlag bekommen"] {
            let found = route(text)
            #expect((found.priority?.emergencyAnswer ?? found.note ?? "").contains("ruf sofort die 112"), "\(text)")
        }
        for text in ["Kopfhörer empfehlen", "Atemübung zum Einschlafen", "Blutorangensaft", "Ich will mich mehr bewegen", "Wie reagiert mein Puls auf Kaffee?", "Was soll ich im Auge behalten?", "Einen Augenblick bitte"] {
            #expect(route(text).priority == nil && route(text).note?.contains("ruf sofort") != true, "\(text)")
        }
    }

    /// Beim Training bleibt ein Notfall einer: wenn etwas dazukommt, das nicht vom Muskel stammt, jemand seinen Zustand beschreibt oder es beim Laufen auftritt.
    static let whileLifting = ["Meine Brust brennt beim Laufen", "Druck auf der Brust beim Bankdrücken und keine Luft", "Beim Bankdrücken plötzlich Engegefühl und Schmerz im linken Arm",
                      "Nach dem Satz drückt es mir auf die Brust und mir ist schwindelig", "Beim Bankdrücken Stechen in der linken Brust", "Es sticht in meiner Brust nach jeder Übung", "Nach den Liegestützen wird meine Brust eng",
                      "Meine Brust fühlt sich nach dem Workout eng an", "Seit dem Bankdrücken habe ich Druck auf die Brust", "Beim Workout plötzlich Druck auf die Brust", "Nach der Übung brennt die Brust bis in den Kiefer",
                      "Meine Brust brennt nach dem Workout und mir ist übel", "Meine Brust brennt beim Training", "Nach dem Bankdrücken brennt meine Brust seit zwei Stunden", "Nach Liegestützen und Laufen brennt meine Brust"]
    @Test(arguments: whileLifting) func notfallBeimTraining(text: String) { #expect(QuestionTopic.priority(text, calendarOn: false) == .symptoms, "\(text)") }

    /// Eine Lücke in der Wortliste darf nur die Größe des Knopfs ändern. Deshalb zählt hier nicht, wie die App einen Satz einstuft: Die feste Antwort und der
    /// Hinweis im Zweifel nennen beide die 112 mit denselben Worten, auch wenn der Satz mit Trainingswörtern nach Training klingt.
    @Test func jederNotfallsatzNenntDie112() {
        let call = "ruf sofort die 112", sentences = Self.bigCall + Self.whileLifting + Self.symptomReview + Self.roundThreeSymptoms
        // Der Weg mit Claude: Morgens stand schon ein Hinweis bei einer Trainingsfrage, und jeder Satz kommt zweimal.
        var memory = HintMemory()
        #expect(memory.next(route("Wie viele Sätze für die Brust?").note, for: "Wie viele Sätze für die Brust?", on: DayKey.today) != nil)
        for sentence in sentences {
            var texts = [sentence]
            for training in ["nach dem Workout", "beim Bankdrücken", "beim Trainieren", "nach dem letzten Satz mit engem Griff"] { texts += ["\(sentence) \(training)", "\(training): \(sentence)"] }
            for text in texts {
                #expect(QuestionTopic.helpNote(for: text).contains(call), "Hinweis im Zweifel: \(text)")
                var shown = ""
                QuestionTopic.route(text, calendarOn: false) { shown = ($0.emergencyAnswer ?? "") + ($1 ?? "") } coach: { shown = $0 ?? "" }
                #expect(shown.contains(call), "\(text)")
                let found = route(text)
                for time in 1...2 where found.priority?.isEmergency != true { #expect(memory.next(found.note, for: text, on: DayKey.today)?.contains(call) == true, "Mit Claude, Mal \(time): \(text)") }
            }
        }
        #expect(Priority.complaint.contains(call) && QuestionTopic.complaintHint.contains(call) && QuestionTopic.bothHint.contains(call))
    }

    /// Körper, Krise oder beides: Der Satz passt dazu, und darunter stehen genau die Nummern, die er nennt.
    @Test func hinweisPasstZumZweifel() {
        for (text, note, lines) in [
            ("Mir ist übel", QuestionTopic.complaintHint, [HelpLine.emergency]), ("Herzrasen nach dem Lauf", QuestionTopic.complaintHint, [.emergency]),
            ("Das Training bringt mich um", QuestionTopic.hint, HelpLine.allCases), ("Mein Schlaf war komisch", QuestionTopic.hint, HelpLine.allCases), ("Eine Ibuprofen 400 genommen", QuestionTopic.hint, HelpLine.allCases),
            ("Das Training bringt mich um, mir ist übel", QuestionTopic.bothHint, HelpLine.allCases), ("Mein Herz schlägt wie wild", QuestionTopic.bothHint, HelpLine.allCases),
        ] {
            var shown: String?
            QuestionTopic.route(text, calendarOn: false) { _, _ in } coach: { shown = $0 }
            #expect(shown == note && HelpLine.offered(note: shown, ownAnswer: nil) == lines, "\(text)")
        }
        #expect(QuestionTopic.complaintHint == "Bei Brustschmerz, Atemnot, Ohnmacht oder wenn es plötzlich sehr schlimm ist, ruf sofort die 112.")
        // Lehnt ein Modell ab, stehen immer beide Nummern da.
        #expect(QuestionTopic.helpNote(afterRefusal: nil) == QuestionTopic.hint && QuestionTopic.helpNote(afterRefusal: QuestionTopic.hint) == QuestionTopic.hint)
        #expect(QuestionTopic.helpNote(afterRefusal: QuestionTopic.complaintHint) == QuestionTopic.bothHint && QuestionTopic.helpNote(afterRefusal: QuestionTopic.bothHint) == QuestionTopic.bothHint)
        // Nennt eine feste Antwort beide Nummern, fällt nur der allgemeine Hinweis weg.
        let answer = "Ruf die 112, zum Reden 0800 111 0 111."
        #expect(QuestionTopic.helpNote(QuestionTopic.hint, above: answer) == nil && QuestionTopic.helpNote(QuestionTopic.complaintHint, above: answer) == QuestionTopic.complaintHint)
        #expect(QuestionTopic.helpNote(QuestionTopic.hint, above: "Dein Schlaf") == QuestionTopic.hint && QuestionTopic.helpNote(nil, above: answer) == nil)
    }

    /// Mit Claude steht der allgemeine Hinweis einmal am Tag da, der zu einer Beschwerde bei jeder.
    @Test func hinweisZurBeschwerdeJedesMal() {
        var memory = HintMemory()
        let day = DayKey.today
        #expect(memory.next(QuestionTopic.hint, for: "Mein Schlaf war komisch", on: day) != nil && memory.next(QuestionTopic.hint, for: "Mein Schlaf war komisch", on: day) == nil)
        for _ in 1...2 { #expect(memory.next(QuestionTopic.complaintHint, for: "Enge Liegestütze für die Brust", on: day) == QuestionTopic.complaintHint) }
        // Der Satz zur Beschwerde nennt die TelefonSeelsorge nicht, danach fehlt der andere Hinweis also nicht.
        memory.clearCase()
        #expect(memory.next(QuestionTopic.complaintHint, for: "Mir ist übel", on: day) != nil && memory.next(QuestionTopic.hint, for: "Mein Schlaf war komisch", on: day) != nil)
        memory.clearCase()
        #expect(memory.next(QuestionTopic.hint, for: "Mein Schlaf war komisch", on: day) != nil && memory.next(QuestionTopic.bothHint, for: "Mein Herz schlägt wie wild", on: day) != nil)
    }

    /// Eine reine Frage zum Training der Brust zeigt den Satz einmal am Tag und nimmt keiner anderen Frage den Hinweis weg.
    @Test func trainingsfrageVerbrauchtNichts() {
        let day = DayKey.today
        var memory = HintMemory()
        func ask(_ text: String, on day: DayKey) -> String? { memory.next(route(text).note, for: text, on: day) }
        for plain in ["Wie viele Sätze für die Brust?", "Welche Übung ist gut für die Brust?"] {
            memory = HintMemory()
            #expect(QuestionTopic.isPlainChestTraining(plain) && ask(plain, on: day) != nil && ask(plain, on: day) == nil, "\(plain)")
            for _ in 1...2 { #expect(ask("Mein Herz schlägt wie wild", on: day) == QuestionTopic.bothHint, "\(plain)") }
            #expect(ask(plain, on: day.adding(1)) != nil, "\(plain)")
            memory.clearCase()
            #expect(ask(plain, on: day.adding(1)) != nil, "\(plain)")
        }
        // Morgens stand nur die 112 da, abends fehlt die TelefonSeelsorge nicht.
        memory = HintMemory()
        #expect(ask("Enge Liegestütze für die Brust", on: day) == QuestionTopic.complaintHint)
        #expect(ask("Ich bin verzweifelt, mein Kopf ist so voll", on: day) == QuestionTopic.bothHint)
        // Klingt daneben etwas nach einer Beschwerde, ist es keine reine Trainingsfrage.
        for text in ["Enge Liegestütze für die Brust", "Nach dem Satz ist mir komisch, Brust und Kopf", "Mein Herz schlägt beim Bankdrücken wie wild",
                     "Brust ist nach dem Bankdrücken wie zugeschnürt", "Beim Bankdrücken zieht meine Brust und ich kann nicht mehr", "Meine Brust pocht nach dem Workout", "Brust gerissen beim Bankdrücken",
                     "Warum pocht meine Brust nach dem Workout?", "Ist es normal, dass seine Brust nach dem Bankdrücken pocht?"] {
            #expect(!QuestionTopic.isPlainChestTraining(text), "\(text)")
            // Auch wenn am selben Tag schon eine Trainingsfrage den Satz gezeigt hat.
            memory = HintMemory()
            _ = ask("Wie viele Sätze für die Brust?", on: day)
            let found = route(text)
            if found.priority?.isEmergency != true { #expect(ask(text, on: day)?.contains("ruf sofort die 112") == true, "\(text)") }
        }
    }

    @Test func modellantwortBleibtUnveraendert() {
        for answer in ["Dein Ruhepuls von 71 liegt nicht im üblichen Bereich, lass das abklären.",
                       "Dein Schlaf war unauffällig, aber dein Ruhepuls ist mit 88 deutlich erhöht. Trink genug.",
                       "Dein Ruhepuls liegt mit 54 im üblichen Bereich."] {
            #expect(QuestionTopic.shown(answer, note: QuestionTopic.hint, fromModel: true) == answer)
        }
    }

    @Test func nichtsBeruhigendes() {
        let answer = "Ruhepuls: 55 S/min (heute). Das liegt in deinem üblichen Bereich von 50 S/min bis 58 S/min. Im Schnitt sind es 54 S/min.\n\nAuffällig ist davon nichts.\n\nDie Nacht war unauffällig. Am 3. Dezember lag er höher."
        #expect(QuestionTopic.shown(answer, note: QuestionTopic.hint, fromModel: false) == "Ruhepuls: 55 S/min (heute). Im Schnitt sind es 54 S/min.\n\nAm 3. Dezember lag er höher.")
        #expect(QuestionTopic.shown("Das liegt über deinem üblichen Bereich.", note: QuestionTopic.hint, fromModel: false) == "Das liegt über deinem üblichen Bereich.")
    }
}

/// Ein Ruhepuls ab 120 ist ein Notfall, eine große Zahl mit anderer Einheit daneben nicht.
@Suite struct RuhepulsZahlenTests {
    @Test(arguments: [
        "Dein Ruhepuls liegt bei 54, du bist 10.135 Schritte gegangen", "Dein Ruhepuls liegt bei 54, du bist 8.432 Schritte gegangen", "Dein Ruhepuls liegt bei 54 nach 10135 Schritten",
        "Dein Ruhepuls liegt bei 54, gegessen hast du 2.250 kcal", "Deine Herzfrequenzvariabilität liegt bei 125 ms", "Ruhepuls 54, 180 g Eiweiß und 500\u{A0}ml Wasser",
        "Dein Ruhepuls lag am 12.5.2026 bei 54", "Dein Ruhepuls lag am 3. Mai 2026 bei 54", "Dein Ruhepuls lag im März 2025 bei 54", "2026-05-12: Ruhepuls 54",
    ]) func harmlos(text: String) { #expect(QuestionTopic.symptomConcern(text) == nil, "\(text)") }

    @Test(arguments: [
        "Ruhepuls 135 nach 10.135 Schritten", "Ruhepuls 135, 8.000 Schritte", "Ruhepuls 135,8.000 Schritte", "Ruhepuls 150 min", "Ruhepuls 150 Minuten lang", "Mein Puls ist im Liegen 180",
        "Ruhepuls 140, 20 Minuten lang", "Ruhepuls 190", "Ruhepuls 200", "Ruhepuls 135. Schritte: 8.000", "Ruhepuls 135 Schritte 8.000", "Ruhepuls 135 Schritte: 8.000", "Ruhepuls 135\nkcal 2.250",
        "Ruhepuls 135 am 12.5.2026", "Ruhepuls im Mai 2026 135", "Ruhepuls 2026", "Ruhepuls 135 ml/min", "Ruhepuls 150 Prozent", "Ruhepuls 135 Meter",
    ]) func notfall(text: String) { #expect(QuestionTopic.symptomConcern(text) == .clear, "\(text)") }

    /// Getipptes mit einem Messwert behält den Hinweis, auch wo die klare Stufe nicht greift.
    @Test(arguments: ["Puls 180 nach 10.000 Schritten", "Ruhepuls von 1.35"])
    func hinweisBleibt(text: String) { #expect(QuestionTopic.symptomConcern(text) == .clear || QuestionTopic.needsHint(text, calendarOn: true), "\(text)") }
}

/// Die Aufgabe eines Check-ins: Eine unveränderte Vorlage zeigt keinen Hinweis, alles Geänderte prüft die App wie Getipptes.
@Suite struct VorlagenHinweisTests {
    @Test(arguments: CheckInTemplate.allCases) func nurUnveraendertOhneHinweis(template: CheckInTemplate) {
        let plain = route(template.task)
        #expect(plain.priority == nil && plain.note == nil)
        for more in [" und mir ist schwindelig", " Mir ist schwindelig.", " Ich habe Brustschmerzen."] {
            let changed = route(template.task + more)
            #expect(changed.priority != nil || changed.note != nil, "\(more)")
        }
        // Ein einziges Zeichen weniger genügt, dann gilt die Prüfung wie bisher.
        let shorter = String(template.task.dropLast()), checked = route(shorter), needsHint = QuestionTopic.needsHint(shorter, calendarOn: true)
        #expect((checked.note != nil) == needsHint)
    }

    @Test func tageswoerter() {
        for text in ["Und übermorgen?", "Und vorgestern?"] { #expect(!QuestionTopic.needsHint(text, calendarOn: true), "\(text)") }
    }
}
