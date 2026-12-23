import XCTest

/// Zykluskalender: Bilder und Wege. Eigene Klasse, damit die CI sie allein laufen lassen kann.
@MainActor
final class ZyklusTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testBilder() { showScreens(["zyklus", "zyklusEintrag", "zyklusEinstellungen", "zyklusFaelle"], pages: 5) }

    func testGrosseSchrift() {
        showScreens(["zyklus", "zyklusFaelle"], pages: 5, prefix: "gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    func testEinstiege() {
        for (screen, text) in [("heute", "Zyklus"), ("tagebuch", "Periode"), ("koerper", "Zyklus")] {
            let user = Bediener(screen, options: ["-zyklus"])
            user.settle()
            let entry = user.element(text, in: .button)
            XCTAssertTrue(entry.waitForExistence(timeout: 15) && user.scroll(to: entry), "\(screen): „\(text)“ fehlt")
            user.photograph("zyklus-einstieg-\(screen)", in: self)
        }
    }

    func testAusBleibtUnsichtbar() {
        for screen in ["heute", "tagebuch", "koerper"] {
            let user = Bediener(screen)
            user.settle()
            XCTAssertTrue(user.app.staticTexts.firstMatch.waitForExistence(timeout: 20))
            XCTAssertFalse(user.element("Periode").exists, "\(screen) zeigt „Periode“, obwohl der Zyklus aus ist")
            XCTAssertFalse(user.element("Zyklus").exists, "\(screen) zeigt „Zyklus“, obwohl der Zyklus aus ist")
        }
    }

    func testEinschaltenEintragenLoeschen() {
        let user = start()
        enable(user)
        user.tapFirst(["Turn On All", "Alle aktivieren", "Alles aktivieren"])
        user.tapFirst(["Allow", "Erlauben"])
        user.expect("Nächste Periode schätzen", timeout: 20)
        user.photograph("zyklus-eingeschaltet", in: self)
        close(user)
        user.open(tab: "Journal")
        user.tap("Periode")
        user.tap("Mittel")
        XCTAssertTrue(user.app.buttons["Mittel"].isSelected)
        user.photograph("zyklus-eingetragen", in: self)
        user.tap("Abbrechen")
        user.expect("Mittel")

        // Neu starten ohne `-frisch`: Der Eintrag bleibt.
        user.app.terminate()
        user.app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        user.app.launch()
        user.settle()
        user.open(tab: "Journal")
        user.expect("Mittel", timeout: 20)
        user.tap("Periode")
        user.tap("Löschen")
        XCTAssertTrue(user.app.buttons["Mittel"].waitForExistence(timeout: 8))
        XCTAssertFalse(user.app.buttons["Mittel"].isSelected)
        user.tap("Abbrechen")
        XCTAssertFalse(user.element("Mittel").waitForExistence(timeout: 3))

        user.open(tab: "Übersicht")                             // nur dort liegen die Einstellungen
        user.tap("Einstellungen")
        user.tap("Zyklus")
        user.toggle("Zykluskalender")
        user.expect("Zyklus einschalten")
        close(user)
        user.open(tab: "Journal")
        XCTAssertFalse(user.element("Periode").exists)
    }

    func testDemoSchreibtNicht() {
        let user = Bediener("heute", options: ["-zyklus"])
        user.settle()
        user.tap("Periode ab etwa")
        user.tap("Stark")
        XCTAssertTrue(user.app.buttons["Stark"].isSelected)
        user.app.navigationBars.buttons.firstMatch.tap()
        user.tap("Einstellungen")
        user.toggle("Demo-Modus")
        XCTAssertTrue(user.app.navigationBars["Einstellungen"].waitForNonExistence(timeout: 10))
        user.settle()
        user.tap("Noch keine Einträge")
        user.expect("Noch keine Periode eingetragen")
        user.photograph("zyklus-demo-aus", in: self)
    }
}

/// Den Health-Dialog zeigt iOS nur einmal. `Scripts/uitests.sh` setzt den Simulator deshalb vor dieser Klasse zurück.
@MainActor
final class ZyklusAblehnenTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testDialogAbgelehnt() {
        let user = start()
        enable(user)
        user.tapFirst(["Don’t Allow", "Don't Allow", "Nicht erlauben"])
        user.expect("Nächste Periode schätzen", timeout: 20)
        close(user)
        user.open(tab: "Journal")
        user.tap("Periode")
        user.tap("Mittel")
        user.expect("nur in Lichtstand")
        user.photograph("zyklus-ohne-zugriff", in: self)
    }
}

@MainActor
private extension XCTestCase {
    func start() -> Bediener {
        let user = Bediener()
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        return user
    }

    func enable(_ user: Bediener) {
        user.tap("Einstellungen")
        user.tap("Zyklus")
        user.tap("Zyklus einschalten")
        Thread.sleep(forTimeInterval: 5)
    }

    func close(_ user: Bediener) {
        user.app.navigationBars.buttons.firstMatch.tap()       // zurück zu den Einstellungen
        user.tap("Schließen")
    }
}
