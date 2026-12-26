import Testing
import LichtstandKit

struct GespraechsrollenTests {
    private func target(_ visible: Double, _ question: Double, _ help: Double?) -> ChatScroll {
        ChatScroll.target(visible: visible, question: question, help: help, gaps: 40)
    }

    /// Kleines iPhone: Mit offener Tastatur passt die Hilfe nicht, danach schon. Die Entscheidung folgt der Höhe.
    @Test func tastaturOffenDannZu() {
        #expect(target(175, 40, 160) == .help)
        #expect(target(435, 40, 160) == .question)
    }

    @Test func langeFrage() { #expect(target(435, 300, 160) == .help) }
    @Test func grosseSchrift() { #expect(target(450, 130, 370) == .help) }
    @Test func genauPassend() { #expect(target(240, 40, 160) == .question) }
    @Test func ohneHilfe() { #expect(target(100, 300, nil) == .question) }

    /// Satz und Knöpfe einer zurückgehaltenen Beschreibung: Ein langer Hinweis davor schiebt sie nie aus dem Bild.
    @Test func satzUndKnoepfe() {
        func piece(_ above: Double, _ height: Double) -> ChatScroll.Piece { ChatScroll.piece(visible: 435, above: above, height: height) }
        #expect(piece(80, 210) == .everything && piece(225, 210) == .everything)
        #expect(piece(226, 210) == .whole && piece(900, 435) == .whole)
        #expect(piece(80, 436) == .start && piece(900, 700) == .start)
    }

    /// In größter Schrift ist das Feld höher als der Platz über der Tastatur: Die Zeile, in der jemand schreibt, liegt ganz darin, egal wo im Text.
    @Test func zeileMitSchreibmarke() {
        #expect(ChatScroll.anchor(visible: 300, field: 300, lineEnd: 288, edge: 12) == nil)
        #expect(ChatScroll.anchor(visible: 300, field: 400, lineEnd: 388, edge: 12) == 1 && ChatScroll.anchor(visible: 300, field: 400, lineEnd: 74, edge: 12) == 0)
        for end in stride(from: 74.0, through: 388, by: 62.8) {
            guard let anchor = ChatScroll.anchor(visible: 300, field: 400, lineEnd: end, edge: 12) else { Issue.record("Kein Ziel für \(end)"); continue }
            let top = anchor * 100
            #expect(end - 62 >= top - 0.001 && end + 12 <= top + 300.001, "Zeile bis \(end), sichtbar ab \(top)")
        }
    }

    /// Lehnt Claude ab, weicht der Notrufhinweis nie der Fehlerkarte. Bei anderen Fehlern bleibt die Karte vorn.
    @Test func hinweisBeiAblehnung() {
        func first(_ help: Double, _ card: Double, isRefused: Bool = true) -> Bool { ChatScroll.putsHelpFirst(isRefused: isRefused, visible: 435, help: help, card: card, gap: 24) }
        #expect(!first(90, 200) && !first(211, 200) && first(212, 200) && first(600, 200) && first(90, 700))
        #expect(!first(600, 700, isRefused: false) && !first(0, 700))
    }

    @Test func schwankungIstKeineNeueLage() {
        #expect(ChatScroll.height(411.6, after: 0) == 412)
        var height = 412.0
        for measured in [411.99, 412, 411.4, 412.9, 411.01] { height = ChatScroll.height(measured, after: height); #expect(height == 412, "\(measured)") }
        #expect(ChatScroll.height(413, after: 412) == 413 && ChatScroll.height(300.4, after: 412) == 300 && ChatScroll.height(0, after: 412) == 0)
    }

    /// Ändert sich die Lage endlos, endet das Rollen trotzdem. Die nächste Runde beginnt von vorn.
    @Test func jeRundeHoechstensZehnmal() {
        var round = ChatScroll.Round()
        #expect((0..<50).filter { _ in round.roll("a") }.count == ChatScroll.Round.limit && !round.isOpen("a"))
        #expect(round.isOpen("b") && round.roll("b") && round.count == 1)
    }

    @Test func nachDerRuheKeinRollen() {
        var round = ChatScroll.Round()
        #expect(round.roll("a") && round.isOpen("a"))
        round.settle("a")
        #expect(!round.isOpen("a") && !round.roll("a") && round.count == 1)
        // Rollt der Nutzer, bevor überhaupt entschieden wurde, gilt das für diese Runde genauso.
        round.settle("b")
        #expect(!round.roll("b") && round.roll("c"))
    }

    /// Zahlen aus den Bildern vom kleinen iPhone: Frage 40, Hinweis mit Knöpfen 87, mit Tastatur bleiben 143 Punkt bis zum Übergang.
    @Test func hinweisMitTastatur() {
        #expect(target(403, 40, 87) == .question && target(143, 40, 87) == .help)
        var round = ChatScroll.Round()
        // `#expect` übersetzt keinen Aufruf, der sein Ziel ändert.
        func rolls(_ answer: String) -> Bool { round.roll(answer) }
        #expect(rolls("a")); round.settle("a")
        round.reopen("a")
        #expect(round.isAgain && rolls("a"))
        round.settle("a")
        // Wird die Tastatur höher, wieder. Geht sie zu, nicht.
        round.reopen("a"); #expect(round.isOpen("a"))
        round.close("a"); #expect(!round.isOpen("a"))
        // Oft auf und zu zählt nicht gegen die Grenze, eine neue Antwort beginnt von vorn.
        for _ in 0..<20 { round.reopen("a"); #expect(rolls("a")); round.settle("a") }
        #expect(rolls("b") && !round.isAgain)
        round.close("b"); #expect(round.isOpen("b"))
    }

    @Test func selbstGerolltBleibtStehen() {
        var round = ChatScroll.Round()
        // `#expect` übersetzt keinen Aufruf, der sein Ziel ändert.
        func rolls(_ answer: String) -> Bool { round.roll(answer) }
        #expect(rolls("a"))
        round.leave("a"); round.reopen("a")
        #expect(!round.isOpen("a") && !round.isAgain)
        round.reopen("b")
        #expect(round.isAgain && rolls("b"))
    }
}
