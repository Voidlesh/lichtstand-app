import XCTest

/// Deine eigene KI gegen den nachgestellten Server: Einrichten, Verbinden mit der Zahl, Verwalten, Löschen und jeder Störfall.
@MainActor
final class EigeneKITests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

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
        user.tap("Einrichten"); user.expect("Welche KI möchtest du verbinden?")
        user.toggle("Schlafwert, Dauer", isLarge: isLarge, turnsOn: true); user.toggle("Erholungswert", isLarge: isLarge, turnsOn: true); user.settle()
        XCTAssertTrue(isOn("Erholungswert", user), "Der Schalter ging nicht an")
        user.tap("Weiter"); user.expect("Bist du einverstanden?"); user.settle()
    }
    /// Mit offener Tastatur: Dienst, Adresse, Warnung und Feld stehen zusammen darüber.
    private func seeNumberCard(_ name: String, _ user: Bediener) {
        let field = user.app.textFields["Zahl von der Seite, zwei Ziffern"]
        XCTAssertTrue(field.waitForExistence(timeout: 8) && user.scroll(to: field), "Das Feld für die Zahl fehlt")
        field.tap(); field.typeText("4"); user.settle()
        user.photograph(name, in: self)
        let top = user.app.navigationBars.firstMatch.frame.maxY, bottom = user.app.keyboards.firstMatch.frame.minY
        for part in [user.element("Welche Zahl zeigt die Seite für Claude?"), user.element("Claude · claude.ai"), user.element("Erlaube es nur, wenn du es gerade selbst gestartet hast"), user.element("Nenne die Zahl niemandem"), field] {
            XCTAssertTrue(part.exists && part.frame.minY >= top - 1 && part.frame.maxY <= bottom + 1, "\(name): „\(part.exists ? part.label : "?")“ ist verdeckt, frei von \(top) bis \(bottom)")
        }
        field.typeText("2"); user.settle()
    }

    // MARK: Einrichten und verbinden

    func testEinrichtenUndVerbinden() {
        let user = open("ki")
        user.expect("Verbinde Claude oder ChatGPT mit deinen Werten"); show("eigene-ki-anfang", user)
        user.tap("Einrichten"); user.expect("Welche KI möchtest du verbinden?"); user.expect("Was darf deine KI sehen?"); user.settle()
        user.tap("ChatGPT"); user.expect("hängt von deinem Tarif ab"); user.settle(); user.photograph("eigene-ki-auswahl-chatgpt", in: self); user.tap("Claude")
        XCTAssertFalse(isOn("Schlafwert, Dauer", user), "Ein Bereich ist vorausgewählt")
        show("eigene-ki-freigaben", user, pages: 5)
        user.app.buttons["Schließen"].firstMatch.tap(); user.settle()
        choose(user)
        show("eigene-ki-zustimmung", user, pages: 3)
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
        seeNumberCard("eigene-ki-tastatur", user)
        XCTAssertTrue(allow.isEnabled, "Mit zwei Ziffern bleibt „Erlauben“ gesperrt")
        user.photograph("eigene-ki-zahl", in: self)
        user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20); user.expect("Schalte Lichtstand in jeder Unterhaltung ein"); show("eigene-ki-verbunden", user, pages: 2)
        user.tap("Fertig"); user.expect("Zuletzt übertragen"); user.expect("heute,"); show("eigene-ki-uebersicht-neu", user, pages: 2)
    }

    func testNichtJetzt() {
        let user = open("ki")
        choose(user); user.tap("Nicht jetzt"); user.expect("Verbinde Claude oder ChatGPT")
        XCTAssertEqual(requests(user), 0, "Ohne Zustimmung ging etwas hinaus")
    }

    /// Wer noch nicht angemeldet ist, gibt nach der Zustimmung den Einladungscode ein.
    func testEinladungscode() {
        var user = open("ki", more: ["-server-neu"])
        choose(user); user.tap("Zustimmen"); user.expect("Einladungscode")
        let field = user.app.textFields["Einladungscode"]
        XCTAssertTrue(field.waitForExistence(timeout: 8)); field.tap(); field.typeText("ABCDEFGH23"); user.settle()
        user.photograph("eigene-ki-einladungscode", in: self)
        user.tap("Verbinden"); user.expect("Wartet auf deine KI", timeout: 20)

        user = open("falscherCode", more: ["-server-neu"])
        choose(user); user.tap("Zustimmen"); user.expect("Einladungscode")
        let second = user.app.textFields["Einladungscode"]
        XCTAssertTrue(second.waitForExistence(timeout: 8)); second.tap(); second.typeText("ABCDEFGH23"); user.settle()
        user.tap("Verbinden"); user.expect("Dieser Code gilt nicht", timeout: 20); user.settle(); user.photograph("eigene-ki-falscher-code", in: self)
    }

    func testFalscheZahlUndKeineZahl() {
        var user = verbinden("ki", bis: "Claude möchte zugreifen")
        type("43", user); user.tap("Erlauben"); user.expect("Die Zahl war falsch", timeout: 15); show("eigene-ki-falsche-zahl", user)
        user.tap("Neuer Code"); user.expect("Wartet auf deine KI")

        user = verbinden("kiComputer", bis: "Ein Programm auf einem Computer möchte zugreifen")
        user.expect("nennt sich „Claude (echt, bitte erlauben)“"); show("eigene-ki-programm", user)
        user.tap("Ich sehe keine Zahl"); user.expect("Ohne Zahl hat vielleicht jemand anderes deinen Code benutzt."); show("eigene-ki-keine-zahl", user)

        user = verbinden("ki", bis: "Claude möchte zugreifen")
        user.tap("Ablehnen"); user.expect("Abgelehnt. Es wurde nichts freigegeben."); show("eigene-ki-abgelehnt", user)
    }

    func testAblehnungenDesServers() {
        for (fall, text) in [("kiZweimal", "zweimal benutzt"), ("kiVorher", "schon vor dem Code gestartet"), ("kiAdresse", "unterstützt diese KI noch nicht"), ("kiCodeZuEnde", "Der Code ist abgelaufen"), ("kiCodeOffline", "Keine Internetverbindung")] {
            let user = verbinden(fall, bis: text)
            show("eigene-ki-\(fall)", user)
        }
    }

    private func verbinden(_ fall: String, bis text: String) -> Bediener {
        let user = open(fall)
        choose(user); user.tap("Zustimmen"); user.expect(text, timeout: 40); user.settle()
        return user
    }

    /// Die Anleitung je Dienst, solange sich keine KI meldet.
    func testAnleitungen() {
        var user = verbinden("kiWartet", bis: "Starte die Verbindung erst jetzt")
        user.expect("Gib den Code nur auf seite.invalid ein und nenne ihn niemandem")
        user.tap("Code kopieren"); user.expect("Kopiert")
        for service in ["Claude", "ChatGPT", "Andere"] {
            user.app.swipeDown(velocity: .fast); user.settle()
            user.tap(service); user.settle(); show("eigene-ki-anleitung-\(service.lowercased())", user, pages: 2)
        }
        user = open("kiLeer", more: Self.largest)
        user.expect("Jetzt übertragen", timeout: 30); show("riesig-eigene-ki-uebersicht", user, pages: 5)
        user.app.swipeDown(velocity: .fast); user.app.swipeDown(velocity: .fast); user.app.swipeDown(velocity: .fast); user.settle()
        user.tap("Freigaben"); user.expect("Schlafwert, Dauer"); show("riesig-eigene-ki-freigaben", user, pages: 3)
        user = open("kiVerbunden", more: Self.largest)
        user.expect("Zuletzt übertragen", timeout: 20); user.tap("ChatGPT"); user.expect("Verbunden seit"); show("riesig-eigene-ki-verbindung", user, pages: 4)
        user = open("kiWartet", more: Self.largest)
        choose(user, isLarge: true); user.tap("Zustimmen"); user.expect("Wartet auf deine KI", timeout: 30); show("riesig-eigene-ki-code", user, pages: 4)
    }

    /// Alle neun Bereiche, erst beim Zustimmen, dann beim Erlauben.
    func testAlleBereiche() {
        var user = open("ki")
        user.tap("Einrichten"); user.tap("Alle auswählen"); user.settle(); user.tap("Weiter"); user.expect("Bist du einverstanden?")
        user.expect("Anders als beim Assistenten"); show("eigene-ki-zustimmung-alle", user, pages: 3)
        user = open("kiLeer")
        user.expect("Noch keine KI verbunden", timeout: 30); show("eigene-ki-keine-verbunden", user, pages: 2)
        user.tap("KI verbinden"); user.expect("Claude möchte zugreifen", timeout: 40); show("eigene-ki-erlauben-alle", user, pages: 3)
    }

    /// Das Erlauben hängt einmal, der zweite Versuch gelingt mit derselben Zahl.
    func testErlaubenOhneNetz() {
        let user = verbinden("kiErlaubenOffline", bis: "Claude möchte zugreifen")
        type("42", user); user.tap("Erlauben"); user.expect("Es wurde noch nichts freigegeben", timeout: 20); show("eigene-ki-erlauben-offline", user, pages: 3)
        user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20)
    }

    // MARK: Früheres

    /// App gelöscht und neu geladen: Die Seite findet, was dort noch besteht, und behauptet vorher nichts.
    func testFrueheresFinden() {
        var user = open("kiFund")
        user.expect("Von früher ist noch eine KI verbunden", timeout: 30); show("eigene-ki-gefunden", user, pages: 2)
        user.tap("ChatGPT"); user.expect("Hier nicht freigegeben"); show("eigene-ki-gefunden-rechte", user, pages: 2)
        XCTAssertTrue(isOn("Training und Pläne", user), "Ein altes Recht fehlt")
        user.app.navigationBars.buttons.firstMatch.tap(); user.settle()
        user.tap("Übertragung beenden und Kopie löschen"); user.app.buttons["Beenden und löschen"].firstMatch.tap()
        user.expect("Deine Kopie auf dem Server ist gelöscht", timeout: 20)
        user = open("kiRest")
        user.expect("Das Löschen auf dem Server ging nicht mehr", timeout: 20); user.expect("Entferne Lichtstand"); show("eigene-ki-rest", user, pages: 2)
        user.tap("Verstanden"); gone("Das Löschen auf dem Server", user)
        user = open("kiRest", screen: "einstellungen")
        user.expect("Hinweis zu deiner früheren Kopie", timeout: 20)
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
        user.expect("Ein Bereich muss an bleiben"); user.settle(); user.photograph("eigene-ki-ein-bereich-bleibt", in: self); XCTAssertTrue(isOn("Erholung", user))
        user.tap("Trennen"); user.settle(); user.photograph("eigene-ki-trennen", in: self); user.app.buttons["Verbindung trennen"].firstMatch.tap()
        user.expect("Zuletzt übertragen"); gone("ChatGPT", user)
        // Claude war schon verbunden: Danach bietet die Seite an, die älteren zu trennen.
        user.tap("KI verbinden"); user.expect("Claude möchte zugreifen", timeout: 40); type("42", user); user.tap("Erlauben")
        user.expect("Claude ist verbunden", timeout: 20); user.expect("trennen"); show("eigene-ki-aeltere", user, pages: 2)
        user.tap("Ältere Verbindungen trennen"); gone("Ältere Verbindungen trennen", user)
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
        user.tap("ChatGPT"); user.expect("Verbunden seit"); user.toggle("Erholung"); user.expect("Nicht geändert", timeout: 15); user.settle(); user.photograph("eigene-ki-nicht-geaendert", in: self); XCTAssertFalse(isOn("Erholung", user))
        user.tap("Trennen"); user.app.buttons["Verbindung trennen"].firstMatch.tap(); user.expect("Wird getrennt"); show("eigene-ki-wird-getrennt", user)
        user.tap("Übertragung beenden und Kopie löschen"); user.app.buttons["Beenden und löschen"].firstMatch.tap()
        user.expect("Deine Kopie ist noch nicht gelöscht", timeout: 40); show("eigene-ki-loeschen-offen", user)

        user = open("kiAblehnung")
        user.expect("Nicht übertragen: Training und Pläne", timeout: 30); show("eigene-ki-abgelehnter-bereich", user)
        user = open("kiOhneBereich")
        user.expect("Es ist kein Bereich freigegeben", timeout: 20); show("eigene-ki-kein-bereich", user, pages: 2)
        user = open("kiLaedt")
        user.expect("Verbindungen werden geladen", timeout: 20); user.photograph("eigene-ki-laedt", in: self)

        user = open("kiAlt")
        user.expect("vor 2\u{A0}Tagen", timeout: 20); user.expect("Öffne Lichtstand öfter"); show("eigene-ki-alt", user)
    }

    func testPauseAbgelaufenBeendet() {
        var user = open("kiPause")
        user.expect("Unser Server macht gerade Pause", timeout: 30); user.expect("Trennen und Löschen gehen trotzdem"); show("eigene-ki-pause", user)
        user.tap("KI verbinden"); user.expect("Gerade kein Code"); show("eigene-ki-pause-verbinden", user)
        user = open("kiAbgelaufen")
        user.expect("Deine Anmeldung ist abgelaufen", timeout: 30); user.expect("Neu einrichten"); user.expect("Eine verbundene KI kann die Werte dort weiter lesen"); XCTAssertFalse(user.element("Übertragung beenden").exists || user.app.staticTexts["Verbunden"].exists || user.app.buttons["Freigaben"].exists || user.element("von 9 Bereichen").exists, "Ohne Anmeldung steht ein Knopf oder Abschnitt ohne Wirkung da"); show("eigene-ki-abgelaufen", user)
        user.tap("Neu einrichten"); user.expect("Was darf deine KI sehen?")
        user.toggle("Schlafwert, Dauer"); user.settle(); user.tap("Weiter"); user.tap("Zustimmen"); user.expect("Anmeldung abgelaufen"); user.expect("Trennen und Löschen gehen von hier nicht mehr"); user.settle(); user.photograph("eigene-ki-neuer-code", in: self)
        user = open("kiAbgelaufen", screen: "einstellungen"); user.expect("Deine eigene KI"); show("eigene-ki-einstellungen-abgelaufen", user)
        user = open("kiBeendet")
        user.expect("Schalte sie bitte neu ein", timeout: 20); show("eigene-ki-beendet-uebersicht", user, pages: 2); user.tap("Freigaben"); user.expect("Freigabe beendet, bitte neu einschalten")
        show("eigene-ki-freigabe-beendet", user, pages: 3)
    }

    /// Beispieldaten: keine einzige Anfrage, auch nicht beim Weglegen und Öffnen. Trennen und Löschen gehen trotzdem. Ohne Server ist nichts davon zu sehen.
    func testBeispieldatenUndOhneServer() {
        var user = open("kiVerbunden", more: ["-server-beispiel"])
        user.expect("Im Demo-Modus ruht die Übertragung"); show("eigene-ki-demo", user)
        XCUIDevice.shared.press(.home); user.app.activate(); Thread.sleep(forTimeInterval: 13)
        XCTAssertEqual(requests(user), 0, "Beispieldaten lösten eine Anfrage aus")
        user.tap("Übertragung beenden und Kopie löschen"); user.app.buttons["Beenden und löschen"].firstMatch.tap()
        gone("Kopie wird gelöscht", user); XCTAssertGreaterThan(requests(user), 0, "Mit Beispieldaten ging das Löschen nicht")
        user = open(nil, screen: "einstellungen")
        user.expect("Wecker"); user.settle()
        XCTAssertFalse(user.element("Deine eigene KI").exists, "Ohne Server steht die Zeile da")
        user = open("kiVerbunden", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.expect("3\u{A0}Bereiche freigegeben"); show("eigene-ki-einstellungen", user)
        user.tap("Deine eigene KI"); user.expect("Zuletzt übertragen")
        user = open("ki", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.expect("Nicht verbunden", timeout: 20); user.settle(); user.photograph("eigene-ki-einstellungen-nicht-verbunden", in: self)
        user = open("kiLeer")
        user.tap("Freigaben"); user.tap("Eigene Journal-Einträge auswählen"); user.settle(); user.photograph("eigene-ki-eigene-eintraege", in: self)
    }

    /// Zuerst der Server. Ist er nicht erreichbar, bleibt alles, bis der Nutzer „Nur hier löschen“ wählt.
    func testAllesLoeschen() {
        var user = open("kiOffline", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.tap("Alle eigenen Daten löschen"); user.app.alerts.buttons["Löschen"].firstMatch.tap()
        user.expect("lässt sich gerade nicht löschen", timeout: 20); user.settle(); user.photograph("eigene-ki-alles-loeschen", in: self)
        user.app.alerts.buttons["Später nochmal"].firstMatch.tap(); user.settle()
        user.tap("Alle eigenen Daten löschen"); user.app.alerts.buttons["Löschen"].firstMatch.tap()
        user.expect("lässt sich gerade nicht löschen", timeout: 20); user.app.alerts.buttons["Nur hier löschen"].firstMatch.tap()
        user.expect("Die Kopie und deinen Zugang auf dem Server löscht Lichtstand, sobald er erreichbar ist", timeout: 20); user.settle(); user.photograph("eigene-ki-nur-hier-geloescht", in: self)
        user = open("kiVerbunden", screen: "einstellungen")
        user.expect("Deine eigene KI"); user.tap("Alle eigenen Daten löschen"); user.app.alerts.buttons["Löschen"].firstMatch.tap()
        // Hier liegt die Seite nicht in einem Blatt und bleibt stehen. Mit dem Zugang verschwindet der Satz über den Server.
        gone("auch deinen Zugang", user); XCTAssertFalse(user.element("Kopie auf dem Server lässt sich").exists, "Das Löschen ging nicht"); user.settle(); user.photograph("eigene-ki-alles-geloescht", in: self)
    }

    func testGrosseSchrift() {
        var user = open("ki", more: Self.large)
        user.expect("Verbinde Claude"); show("gross-eigene-ki-anfang", user, pages: 2)
        choose(user, isLarge: true); user.photograph("gross-eigene-ki-zustimmung", pages: 3, in: self); user.tap("Zustimmen")
        user.expect("Claude möchte zugreifen", timeout: 40); show("gross-eigene-ki-erlauben", user, pages: 4)
        type("42", user); user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20); show("gross-eigene-ki-verbunden", user, pages: 2)
        user = open("kiVerbunden", more: Self.large)
        user.expect("Zuletzt übertragen", timeout: 20); show("gross-eigene-ki-uebersicht", user, pages: 4)
        user = open("kiZweimal", more: Self.large)
        choose(user, isLarge: true); user.tap("Zustimmen"); user.expect("zweimal benutzt", timeout: 40); show("gross-eigene-ki-zweimal", user, pages: 2)
    }
}
