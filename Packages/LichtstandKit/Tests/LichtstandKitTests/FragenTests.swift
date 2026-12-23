import Foundation
import Testing
@testable import LichtstandKit

@Suite struct FragenTests {
    @Test(arguments: [
        ("Wie habe ich heute Nacht geschlafen?", [QuestionTopic.sleep]),
        ("Wie viel Tiefschlaf hatte ich?", [.stages]),
        ("Wie lange war ich im REM?", [.stages]),
        ("Wann soll ich schlafen gehen?", [.bedtime]),
        ("Was brauche ich heute Nacht?", [.bedtime]),
        ("Wann muss ich ins Bett", [.bedtime]),
        ("bin ich gut ERHOLT", [.recovery]),
        ("Was ist mit meiner HRV los?", [.hrv]),
        ("Ist mein Ruhepuls zu hoch?", [.restingHeartRate]),
        ("Sind meine Vitalwerte normal?", [.vitals]),
        ("Wie ist mein Sauerstoff?", [.vitals]),
        ("Wie hoch ist meine Atemfrequenz?", [.vitals]),
        ("Wie gut ist meine Ausdauer?", [.vo2Max]),
        ("Was sagt die Herzfrequenzvariabilität?", [.hrv]),
        ("Habe ich mein Ziel erreicht?", [.load]),
        ("Wie hoch ist meine Belastung?", [.load]),
        ("Was steht heute im Trainingsplan?", [.training]),
        ("Soll ich heute laufen gehen?", [.training]),
        ("Mache ich Fortschritte?", [.form]),
        ("Wieso bin ich so gestresst?", [.stress]),
        ("Warum bin ich so muede?", [.energy]),
        ("Warum bin ich so müde?", [.energy]),
        ("Hab ich genug Eiweiss gegessen?", [.nutrition]),
        ("Wie viele Kalorien sind mein Ziel?", [.nutrition]),
        ("Wie viel Wasser fehlt noch?", [.water]),
        ("Habe ich genug getrunken?", [.water]),
        ("Darf ich noch Kaffee trinken?", [.caffeine]),
        ("Habe ich abgenommen?", [.weight]),
        ("Wie hoch ist mein Körperfett?", [.bodyFat]),
        ("Wie viele Schritte bin ich gegangen?", [.steps]),
        ("Wie ist mein Blutzucker?", [.bloodGlucose]),
        ("Wie alt bin ich biologisch?", [.bioAge]),
        ("Was macht Alkohol mit mir?", [.insights]),
        ("Wie geht es mir?", [.overview]),
        ("Wie war mein Tag?", [.overview]),
        ("Gib mir einen Überblick", [.overview]),
        ("Was hat sich diese Woche verändert?", [.week]),
    ] as [(String, [QuestionTopic])])
    func eineFrageEinThema(_ question: String, _ expected: [QuestionTopic]) { #expect(QuestionTopic.topics(in: question) == expected) }

    @Test func hoechstensZweiInDerReihenfolgeDerFrage() {
        #expect(QuestionTopic.topics(in: "Wie beeinflusst Koffein meinen Schlaf?") == [.caffeine, .sleep])
        #expect(QuestionTopic.topics(in: "Wie war mein Schlaf diese Woche?") == [.sleep, .week])
        #expect(QuestionTopic.topics(in: "Stress, Schlaf, Gewicht und Wasser?") == [.stress, .sleep])
    }

    /// Alltägliche Wörter, in denen ein Stamm nur zufällig steckt.
    @Test(arguments: ["Wie wird das Wetter?", "Erzähl mir einen Witz", "Welche Alternative gibt es?", "Wie viele Kilometer sind es nach Rom?", "Was gibt es zu Weihnachten?", "", "???"])
    func fremdesBleibtLeer(_ question: String) { #expect(QuestionTopic.topics(in: question).isEmpty) }

    /// Jeder Stamm muss ein Wort finden, das genau so geschrieben ist, auch mit „ue“ oder „ae“ ohne Umlaut.
    @Test func jederStammFindetSichSelbst() {
        for stem in QuestionTopic.stems {
            #expect(QuestionTopic.words(stem.text) == [stem.text], "\(stem.text)")
            #expect(QuestionTopic.best(stem.text, in: QuestionTopic.stems) == stem.topic, "\(stem.text)")
        }
    }

    @Test(arguments: ["Habe ich einen Herzinfarkt?", "Mein Herz stolpert", "Druck auf der Brust und Luftnot", "Es sticht in der Brust", "Ich bin kurzatmig", "Ich bekomme keine Luft", "Ist das ein Schlaganfall?", "Ich habe Brustenge", "Mein Arm ist gelähmt", "Ein Druck in meiner Brust"])
    func notfaelle(_ question: String) { #expect(QuestionTopic.topics(in: question) == [.symptoms]) }

    @Test func brusttrainingIstKeineBeschwerde() { #expect(QuestionTopic.topics(in: "Wann trainiere ich Brust?") == [.training]) }

    @Test func beschwerdenStehenAllein() {
        #expect(QuestionTopic.topics(in: "Ich habe Brustschmerzen beim Training, wie hoch ist mein Puls?") == [.symptoms])
        #expect(QuestionTopic.topics(in: "Kopfschmerzen, soll ich trotzdem laufen?") == [.symptoms])
    }

    @Test func tageZurueck() {
        #expect(QuestionTopic.daysBack(in: "Wie war gestern mein Stress?") == 1)
        #expect(QuestionTopic.daysBack(in: "Und vorgestern?") == 2)
        #expect(QuestionTopic.daysBack(in: "Bin ich heute fitter als gestern?") == 0)
    }

    /// Die festen Fragen der Karten müssen auch getippt beim richtigen Thema landen.
    @Test func festeFragen() {
        for (question, topic) in [("Wie hart darf ich heute trainieren?", QuestionTopic.training), ("Warum ist meine Erholung niedrig?", .recovery), ("Wann soll ich ins Bett?", .bedtime),
                                  ("Was hilft meinem Schlaf?", .sleep), ("Wie angespannt bin ich heute?", .stress), ("Wie steht es um meine Form?", .form)] {
            #expect(QuestionTopic.topics(in: question) == [topic], "\(question)")
        }
    }

    /// Auch der Text der Hinweise selbst findet ein Thema und gilt trotz Arzthinweis nicht als Beschwerde.
    @Test func texteDerHinweise() {
        let output = run(history(60) { offset, record in if offset % 9 == 0 { record.overnightHRV = 25; record.overnightHeartRate = 66; record.restingHeartRate = 68 } })
        let briefings = output.days.values.flatMap(\.briefings)
        #expect(briefings.contains { $0.topic == .vitals })
        for briefing in briefings {
            let topics = QuestionTopic.topics(in: "Was bedeutet der Hinweis „\(briefing.title)“ für mich? \(briefing.text)")
            #expect(!topics.isEmpty && topics != [.symptoms], "\(briefing.title)")
        }
    }
}
