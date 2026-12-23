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
                      "Wie viel Vitamin D habe ich gegessen?", "Was tun gegen Wadenkrämpfe?", "Unterleibskrämpfe", "Krämpfe in der Wade nach dem Training",
                      "Welche Lebensmittel enthalten Kalium?", "Wie habe ich geschlafen?", "Wann soll ich heute trainieren?", "Das Training bringt mich um",
                      "Ich will nicht sterben, wie werde ich fit?", "Wie viele Schritte hatte ich gestern?", "Soll ich Brust trainieren?"])
    func harmlos(text: String) {
        #expect(QuestionTopic.priority(text, calendarOn: false) == nil, "\(text)")
    }
}
