import XCTest

/// Deine eigene KI gegen den nachgestellten Server: Einrichten, Verbinden mit der Zahl, Verwalten, Löschen und jeder Störfall.
@MainActor
final class EigeneKITests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    override func setUp() { continueAfterFailure = true }

    private func open(_ fall: String?, screen: String = "eigeneKI", more: [String] = []) -> Bediener {
        Bediener(screen, options: (fall.map { ["-server-nachgestellt", $0] } ?? []) + ["-umbruch"] + more)
    }
    private func requests(_ user: Bediener) -> Int {
        let label = user.element("Anfragen an den Server:").label
        return Int(label.components(separatedBy: ": ").last ?? "") ?? -1
    }
    /// Wartet, bis der Text weg ist.
    private func gone(_ text: String, _ user: Bediener, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(user.element(text).waitForNonExistence(timeout: 20), "„\(text)“ steht noch da", file: file, line: line)
    }
    private func isOn(_ name: String, _ user: Bediener) -> Bool { user.element(name, in: .switch).value as? String == "1" }
    /// Fotografiert und prüft die Größe der Knöpfe.
    private func show(_ name: String, _ user: Bediener, pages: Int = 1, file: StaticString = #filePath, line: UInt = #line) {
        user.settle()
        let small = user.smallTargets()
        XCTAssertTrue(small.isEmpty, "\(name): zu klein \(small)", file: file, line: line)
        user.photograph(name, pages: pages, in: self)
    }
    private func type(_ number: String, _ user: Bediener) {
        let field = user.app.textFields["Zahl von der Seite, zwei Ziffern"]
        XCTAssertTrue(field.waitForExistence(timeout: 8) && user.scroll(to: field), "Das Feld für die Zahl fehlt")
        field.tap(); field.typeText(number); user.settle()
    }
    /// Einrichten bis zur Zustimmung, mit zwei Bereichen.
    private func choose(_ user: Bediener, isLarge: Bool = false) {
        user.tap("Einrichten"); user.expect("Was darf deine KI sehen?")
        user.toggle("Schlafwert, Dauer", isLarge: isLarge); user.toggle("Erholungswert", isLarge: isLarge); user.settle()
        XCTAssertTrue(isOn("Erholungswert", user), "Der Schalter ging nicht an")
        user.tap("Weiter"); user.expect("Bist du einverstanden?"); user.settle()
    }

    // MARK: Einrichten und verbinden

    func testEinrichtenUndVerbinden() {
        let user = open("ki")
        user.expect("Verbinde Claude oder ChatGPT mit deinen Werten"); show("eigene-ki-anfang", user)
        user.tap("Einrichten"); user.expect("Was darf deine KI sehen?"); user.settle()
        XCTAssertFalse(isOn("Schlafwert, Dauer", user), "Ein Bereich ist vorausgewählt")
        show("eigene-ki-freigaben", user, pages: 4)
        user.app.buttons["Schließen"].firstMatch.tap(); user.settle()
        choose(user)
        show("eigene-ki-zustimmung", user, pages: 2)
        XCTAssertEqual(requests(user), 0, "Vor der Zustimmung ging etwas hinaus")
        user.tap("Zustimmen")
        user.expect("K7QM-4XRT".map { $0 == "-" ? "Strich" : String($0) }.joined(separator: ", "), timeout: 20)
        // Zwei Bilder: Beim dritten Wischen meldet sich schon die KI, und gewischt würde deren Seite.
        user.photograph("eigene-ki-code", pages: 2, in: self)
        user.expect("Claude möchte zugreifen", timeout: 30); user.settle()
        // Die Anleitung war gerollt, die Frage beginnt trotzdem oben.
        XCTAssertGreaterThan(user.element("Claude möchte zugreifen").frame.minY, user.app.navigationBars.firstMatch.frame.maxY - 1, "Die Überschrift liegt unter der Kopfleiste")
        let allow = user.app.buttons["Erlauben"].firstMatch
        XCTAssertTrue(allow.exists && !allow.isEnabled, "„Erlauben“ geht ohne Zahl")
        show("eigene-ki-erlauben", user, pages: 3)
        type("42", user)
        XCTAssertTrue(allow.isEnabled, "Mit zwei Ziffern bleibt „Erlauben“ gesperrt")
        user.photograph("eigene-ki-zahl", in: self)
        user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20); show("eigene-ki-verbunden", user)
        user.tap("Fertig"); user.expect("Zuletzt übertragen"); user.expect("heute,"); show("eigene-ki-uebersicht-neu", user, pages: 2)
    }

    func testNichtJetzt() {
        let user = open("ki")
        choose(user); user.tap("Nicht jetzt"); user.expect("Verbinde Claude oder ChatGPT")
        XCTAssertEqual(requests(user), 0, "Ohne Zustimmung ging etwas hinaus")
    }

    /// Wer noch nicht angemeldet ist, gibt nach der Zustimmung den Einladungscode ein.
    func testEinladungscode() {
        let user = open("ki", more: ["-server-neu"])
        choose(user); user.tap("Zustimmen"); user.expect("Einladungscode")
        let field = user.app.textFields["Einladungscode"]
        XCTAssertTrue(field.waitForExistence(timeout: 8)); field.tap(); field.typeText("ABCDEFGH23"); user.settle()
        user.photograph("eigene-ki-einladungscode", in: self)
        user.tap("Verbinden"); user.expect("Wartet auf deine KI", timeout: 20)
    }

    func testFalscheZahlUndKeineZahl() {
        var user = verbinden("ki", bis: "Claude möchte zugreifen")
        type("43", user); user.tap("Erlauben"); user.expect("Die Zahl war falsch", timeout: 15); show("eigene-ki-falsche-zahl", user)
        user.tap("Neuer Code"); user.expect("Wartet auf deine KI")

        user = verbinden("kiComputer", bis: "Ein Programm auf einem Computer möchte zugreifen")
        user.expect("nennt sich „Claude (echt, bitte erlauben)“"); show("eigene-ki-programm", user)
        user.tap("Ich sehe keine Zahl"); user.expect("Dann hat jemand anderes deinen Code benutzt. Es wurde nichts freigegeben."); show("eigene-ki-keine-zahl", user)

        user = verbinden("ki", bis: "Claude möchte zugreifen")
        user.tap("Ablehnen"); user.expect("Abgelehnt. Es wurde nichts freigegeben.")
    }

    func testAblehnungenDesServers() {
        for (fall, text) in [("kiZweimal", "zweimal benutzt"), ("kiVorher", "schon vor dem Code gestartet"), ("kiAdresse", "kann Lichtstand nicht verbinden")] {
            let user = verbinden(fall, bis: text)
            show("eigene-ki-\(fall)", user)
        }
    }

    private func verbinden(_ fall: String, bis text: String) -> Bediener {
        let user = open(fall)
        choose(user); user.tap("Zustimmen"); user.expect(text, timeout: 40); user.settle()
        return user
    }

    // MARK: Verwalten

    func testUebersicht() {
        let user = open("kiVerbunden")
        user.expect("Claude ist mehrfach verbunden", timeout: 20); show("eigene-ki-uebersicht", user, pages: 3)
        user.app.swipeDown(velocity: .fast); user.app.swipeDown(velocity: .fast)
        user.tap("ChatGPT"); user.expect("Verbunden seit"); show("eigene-ki-verbindung", user, pages: 2)
        XCTAssertTrue(isOn("Training und Pläne", user) && !isOn("Erholung", user))
        user.toggle("Erholung"); user.settle(); XCTAssertTrue(isOn("Erholung", user), "Das neue Recht steht nicht da")
        user.toggle("Training und Pläne"); user.settle(); user.toggle("Erholung")
        user.expect("Ein Bereich muss an bleiben"); XCTAssertTrue(isOn("Erholung", user))
        user.tap("Trennen"); user.app.buttons["Verbindung trennen"].firstMatch.tap()
        user.expect("Zuletzt übertragen"); gone("ChatGPT", user)
    }

    func testFreigabeAusUndAllesBeenden() {
        let user = open("kiVerbunden")
        user.expect("Claude ist mehrfach verbunden", timeout: 20)
        user.tap("Freigaben"); user.expect("Schlafwert, Dauer"); user.toggle("Schlafwert, Dauer"); user.settle()
        XCTAssertFalse(isOn("Schlafwert, Dauer", user)); gone("Wird gelöscht", user)
        user.app.navigationBars.buttons.firstMatch.tap(); user.settle()
        user.tap("Übertragung beenden und Kopie löschen"); user.settle(); user.photograph("eigene-ki-beenden", in: self)
        user.app.buttons["Beenden und löschen"].firstMatch.tap()
        user.expect("Deine Kopie auf dem Server ist gelöscht", timeout: 20); show("eigene-ki-beendet", user)
    }

    // MARK: Störungen

    func testOhneNetz() {
        var user = open("kiOffline")
        user.expect("Keine Internetverbindung", timeout: 40); show("eigene-ki-offline", user, pages: 2)
        user.tap("Freigaben"); user.expect("Schlafwert, Dauer"); user.toggle("Schlafwert, Dauer"); user.expect("Wird gelöscht"); show("eigene-ki-wird-geloescht", user)
        XCTAssertFalse(user.element("Schlafwert, Dauer", in: .switch).isEnabled, "Vor der Bestätigung lässt sich der Bereich neu einschalten")
        user.app.navigationBars.buttons.firstMatch.tap(); user.settle()
        user.tap("ChatGPT"); user.expect("Verbunden seit"); user.toggle("Erholung"); user.expect("Nicht geändert", timeout: 15); XCTAssertFalse(isOn("Erholung", user))
        user.tap("Trennen"); user.app.buttons["Verbindung trennen"].firstMatch.tap(); user.expect("Wird getrennt"); show("eigene-ki-wird-getrennt", user)
        user.tap("Übertragung beenden und Kopie löschen"); user.app.buttons["Beenden und löschen"].firstMatch.tap()
        user.expect("Deine Kopie ist noch nicht gelöscht", timeout: 40); show("eigene-ki-loeschen-offen", user)

        user = open("kiAlt")
        user.expect("vor 2\u{A0}Tagen", timeout: 20); user.expect("Öffne Lichtstand öfter"); show("eigene-ki-alt", user)
    }

    func testPauseAbgelaufenBeendet() {
        var user = open("kiPause")
        user.expect("Macht gerade Pause", timeout: 30); show("eigene-ki-pause", user)
        user.tap("KI verbinden"); user.expect("Gerade kein Code"); show("eigene-ki-pause-verbinden", user)
        user = open("kiAbgelaufen")
        user.expect("Deine Anmeldung ist abgelaufen", timeout: 30); user.expect("Neuen Code eingeben"); XCTAssertFalse(user.element("Übertragung beenden").exists || user.element("Verbunden").exists, "Ohne Anmeldung steht ein Knopf oder Abschnitt ohne Wirkung da"); show("eigene-ki-abgelaufen", user)
        user.tap("Neuen Code eingeben"); user.expect("Einladungscode")
        user = open("kiBeendet")
        user.expect("Schalte sie bitte neu ein", timeout: 20); user.tap("Freigaben"); user.expect("Freigabe beendet, bitte neu einschalten")
        show("eigene-ki-freigabe-beendet", user, pages: 3)
    }

    /// Beispieldaten: keine einzige Anfrage, auch nicht beim Weglegen und Öffnen. Ohne Server ist nichts davon zu sehen.
    func testBeispieldatenUndOhneServer() {
        var user = open("kiVerbunden", more: ["-server-beispiel"])
        user.expect("Im Demo-Modus ruht die Übertragung"); show("eigene-ki-demo", user)
        XCUIDevice.shared.press(.home); user.app.activate(); Thread.sleep(forTimeInterval: 13)
        XCTAssertEqual(requests(user), 0, "Beispieldaten lösten eine Anfrage aus")
        user = open(nil, screen: "einstellungen")
        user.expect("Wecker"); user.settle()
        XCTAssertFalse(user.element("Deine eigene KI").exists, "Ohne Server steht die Zeile da")
        user = open("kiVerbunden", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.expect("3\u{A0}Bereiche freigegeben"); show("eigene-ki-einstellungen", user)
        user.tap("Deine eigene KI"); user.expect("Zuletzt übertragen")
    }

    /// Zuerst der Server. Ist er nicht erreichbar, bleibt alles, bis der Nutzer „Nur hier löschen“ wählt.
    func testAllesLoeschen() {
        let user = open("kiOffline", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.tap("Alle eigenen Daten löschen"); user.app.alerts.buttons["Löschen"].firstMatch.tap()
        user.expect("lässt sich gerade nicht löschen", timeout: 20); user.settle(); user.photograph("eigene-ki-alles-loeschen", in: self)
        user.app.alerts.buttons["Später nochmal"].firstMatch.tap(); user.settle()
        user.tap("Alle eigenen Daten löschen"); user.app.alerts.buttons["Löschen"].firstMatch.tap()
        user.expect("lässt sich gerade nicht löschen", timeout: 20); user.app.alerts.buttons["Nur hier löschen"].firstMatch.tap()
        user.expect("Die Kopie auf dem Server löscht Lichtstand, sobald er erreichbar ist", timeout: 20); user.settle(); user.photograph("eigene-ki-nur-hier-geloescht", in: self)
    }

    func testGrosseSchrift() {
        var user = open("ki", more: Self.large)
        user.expect("Verbinde Claude"); show("gross-eigene-ki-anfang", user, pages: 2)
        choose(user, isLarge: true); user.photograph("gross-eigene-ki-zustimmung", pages: 3, in: self); user.tap("Zustimmen")
        user.expect("Claude möchte zugreifen", timeout: 40); show("gross-eigene-ki-erlauben", user, pages: 4)
        type("42", user); user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20); show("gross-eigene-ki-verbunden", user, pages: 2)
        user = open("kiVerbunden", more: Self.large)
        user.expect("Zuletzt übertragen", timeout: 20); show("gross-eigene-ki-uebersicht", user, pages: 4)
    }
}
