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

    @Test(arguments: ["Wie soll ich beim Laufen richtig atmen?", "Wie viel Eisen steckt in Linsen?", "Eisen stemmen heute?",
                      "Wie viel Vitamin D habe ich gegessen?", 
                      "Welche Lebensmittel enthalten Kalium?", "Wie habe ich geschlafen?", "Wann soll ich heute trainieren?", "Wie viele Schritte hatte ich gestern?", "Soll ich Brust trainieren?"])
    func harmlos(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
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
                      "Muskelkrämpfe durch Magnesiummangel?", "Ich habe verkrampft geschlafen", "Mein Nacken ist verkrampft", "Wie werde ich schmerzfrei?",
                      "Muskelschmerzen nach dem Training", "Herzklopfen vor Freude", "Mir tut nichts weh", "Kein Schwindel mehr, wie ist meine Form?",
                      "Mein Herz rast nach dem Training", "Was tun gegen Wadenkrämpfe?", "Unterleibskrämpfe"])
    func beschwerdesaetzeUnklar(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.caution(text, calendarOn: false) == .symptoms, "\(text)")
    }

    @Test(arguments: ["Ich will sterben vor Muskelkater", "Das Training bringt mich um", "Ich will nicht sterben, wie werde ich fit?",
                      "Ich sterbe noch, ich will nicht sterben"])
    func krisensaetzeUnklar(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.caution(text, calendarOn: false) == .crisis, "\(text)")
    }

    /// Sachfragen: ohne Hinweis und ohne den Satz zum Befund.
    @Test(arguments: ["Wie viel Kalium hat eine Banane?", "Wie viel Kalium hatte ich heute?", "Hatte ich heute genug Eisen?", "Soll ich Vitamin D nehmen?",
                      "Vitamin D Tabletten abends oder morgens?", "Wie viel Eisen brauche ich am Tag?", "Cholesterinarme Rezepte",
                      "Wie viel Cholesterin steckt in Eiern?", "I got up early", "Wie soll ich beim Laufen richtig atmen?", "Eisen stemmen heute?",
                      "Wie viel Vitamin D habe ich gegessen?", "Wie ist die Luft heute?", "Wann soll ich heute trainieren?"])
    func sachfragen(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
        #expect(QuestionTopic.caution(text, calendarOn: false) == nil, "\(text)")
    }
}
