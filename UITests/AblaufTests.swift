import XCTest

/// Bedient die wichtigsten Wege wie ein Nutzer.
@MainActor
final class AblaufTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testErsterStartOhneDaten() {
        let user = Bediener()
        user.tap("Los geht")
        user.photograph("ablauf-start-profil", in: self)
        user.tap("Weiter")
        user.photograph("ablauf-start-health", in: self)
        user.tap("Später")
        user.photograph("ablauf-start-ende", in: self)
        user.tap("Lichtstand öffnen")
        for tab in ["Heute", "Tagebuch", "Training", "Körper"] {
            user.open(tab: tab)
            user.photograph("leer-\(tab)", pages: 4, in: self)
        }
    }

    func testErsterStartMitBeispieldaten() {
        let user = Bediener()
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später")
        user.tap("Mit Beispieldaten ansehen")
        user.expect("Erholung", timeout: 20)
    }

    func testWasserEintragenUndZuruecknehmen() {
        let user = Bediener("heute")
        user.tap("Schnell eintragen")
        user.tap("250 ml")
        user.expect("250 ml Wasser eingetragen")
        user.photograph("ablauf-wasser", in: self)
        user.tap("Letzten Eintrag löschen")
        user.expect("250 ml Wasser gelöscht")
    }

    func testMahlzeitEintragen() {
        let user = Bediener("essen")
        let search = user.app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap(); search.typeText("Banane")
        user.tap("Banane")
        user.photograph("ablauf-essen-menge", in: self)
        user.tap("Eintragen")
        user.expect("Banane eingetragen")
        user.photograph("ablauf-essen-fertig", in: self)
    }

    func testKrafttrainingVonAnfangBisEnde() {
        let user = Bediener("training")
        user.tap("Ganzkörper A")
        user.expect("Beenden")
        user.photograph("ablauf-kraft-start", pages: 2, in: self)
        user.app.swipeDown(velocity: .fast)
        user.tap("Satz 1 erledigt")
        user.photograph("ablauf-kraft-pause", in: self)
        user.tap("Pause überspringen")
        user.tap("Beenden")
        user.photograph("ablauf-kraft-ende", pages: 2, in: self)
    }

    func testFalterAntwortet() {
        let user = Bediener("falter")
        let question = user.app.scrollViews.buttons.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 15))
        question.tap()
        user.expect("Du:")
        Thread.sleep(forTimeInterval: 2)
        user.photograph("ablauf-falter", pages: 2, in: self)
    }

    func testEinstellungenUnterseiten() {
        let user = Bediener("einstellungen")
        for (row, name) in [("Profil", "profil"), ("Apple Health", "health"), ("Coach", "coach"), ("Wie wird gerechnet", "rechnung"), ("Datenquellen", "quellen")] {
            user.tap(row)
            Thread.sleep(forTimeInterval: 0.8)
            user.photograph("einstellungen-\(name)", pages: name == "rechnung" ? 6 : 2, in: self)
            user.app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testDetailsVonHeute() {
        let user = Bediener("heute")
        for name in ["Schlaf", "Erholung", "Belastung"] {
            user.tap(name)
            XCTAssertTrue(user.app.navigationBars[name].waitForExistence(timeout: 8), "\(name) öffnet sich nicht")
            user.app.navigationBars.buttons.firstMatch.tap()
        }
    }
}
