import XCTest

/// Der Wecker: alle Zustände als Bild und die Wege, bei denen er nie unbemerkt ausfallen darf.
/// AlarmKit ist durch `WeckerProbe` ersetzt, das echte Klingeln lässt sich nur auf Geräten prüfen.
@MainActor
final class WeckerTests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    override func setUp() { continueAfterFailure = false }

    /// Je Zustand der obere Teil, „bereit“ steht in `testHauptseiten`.
    func testBilder() {
        continueAfterFailure = true
        for state in ["leer", "uhroffen", "uhrfehlt", "uhrapp", "uhrproblem", "uhrerlaubnis", "uhrhaengt", "uhrfehler", "fehler", "bestaetigt", "einmalig", "wochenende", "ablauf", "aus"] {
            showScreens(["wecker"], pages: 1, prefix: "\(state)-", options: ["-weckerprobe", state])
        }
    }

    /// Läuft auch auf dem kleinsten iPhone, siehe `Scripts/uitests.sh`.
    func testHauptseiten() {
        continueAfterFailure = true
        showScreens(["wecker"], pages: 3, prefix: "bereit-", options: ["-weckerprobe", "bereit"])
        showScreens(["wecker"], pages: 1, prefix: "abgelehnt-", options: ["-weckerprobe", "abgelehnt"])
        showScreens(["wecker", "weckerStellen"], pages: 2, prefix: "demo-")
        showScreens(["weckerStellen"], pages: 2, options: ["-weckerprobe", "bereit"])
    }

    /// Die Karte „Heute Nacht“ nennt den Wecker nur dann als Weg aus dem Bett, wenn er klingelt.
    func testHeuteNacht() {
        continueAfterFailure = true
        let promise = "Aufstehen mit deinem Wecker"
        let sentences = [("bereit", promise), ("abgelehnt", "Dein Wecker klingelt nicht, die Erlaubnis fehlt"), ("fehler", "Dein Wecker ist nicht gestellt"),
                         ("ablauf", "die App läuft vorher ab"), ("aus", "Dein Wecker ist aus"), ("demo", "er klingelt nicht")]
        for (state, sentence) in sentences {
            let user = Bediener("schlaf", options: state == "demo" ? [] : ["-weckerprobe", state], environment: Bediener.noon)
            XCTAssertTrue(user.app.staticTexts.firstMatch.waitForExistence(timeout: 20), "Die Schlafseite bleibt leer")
            // Der Satz steht am Ende der Karte, die Überschrift ist dann mit im Bild.
            let line = user.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", sentence, "07:00")).firstMatch
            XCTAssertTrue(user.scroll(to: line), "\(state): „\(sentence)“ fehlt")
            if state != "bereit" { XCTAssertFalse(user.element(promise).exists, "\(state): Der Wecker klingelt nicht, die Karte verspricht es aber") }
            user.photograph("\(state)-heute-nacht", in: self)
        }
    }

    /// Wer die App über Mitternacht offen hat, sieht danach den neuen Tag, und die Schlafseite nennt den Wecker wieder.
    func testUeberMitternacht() {
        continueAfterFailure = true
        for screen in ["schlaf", "heute", "assistent"] {
            let (environment, old, new) = Bediener.beforeMidnight, user = Bediener(screen, options: ["-weckerprobe", "fehler"], environment: environment)
            user.expect(old, timeout: 30)
            user.expect(new, timeout: 150); user.settle()
            XCTAssertFalse(user.element(old).exists, "\(screen): Der alte Tag steht noch da")
            user.photograph("mitternacht-\(screen)", in: self)
            guard screen == "schlaf" else { continue }
            XCTAssertTrue(user.scroll(to: user.element("Dein Wecker ist nicht gestellt")), "Nach Mitternacht fehlt „Heute Nacht“")
        }
    }

    /// iOS hat die App am Vorabend im Hintergrund gestartet, geöffnet wird sie erst heute.
    func testStartAmVorabend() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE"); formatter.dateFormat = "d. MMMM"
        let user = Bediener("heute", options: ["-vortag"], environment: Bediener.noon)
        formatter.timeZone = TimeZone(identifier: Bediener.noon["TZ"] ?? "GMT")
        let old = formatter.string(from: Date().addingTimeInterval(-86_400)), new = formatter.string(from: Date())
        user.expect(new, timeout: 30); user.settle()
        XCTAssertFalse(user.element(old).exists, "Die App zeigt noch gestern")
        user.photograph("vorabend-heute", in: self)
    }

    /// Ein Blatt, das über Mitternacht offen bleibt, nennt danach den alten Tag und trägt dort ein, nicht am neuen.
    func testBlattUeberMitternacht() {
        let (environment, old, new) = Bediener.beforeMidnight, user = Bediener("tagebuch", environment: environment)
        user.expect("Heutige Einträge", timeout: 30); user.settle()
        user.tap("Stimmung"); user.expect("Wie geht es dir?")
        XCTAssertFalse(user.element("Eintrag für").exists, "Heute braucht das Blatt keinen Tag")
        user.expect("Eintrag für gestern", timeout: 150)
        // Danach lädt die App den neuen Tag, erst dann zählt der Tipp.
        Thread.sleep(forTimeInterval: 15); user.settle()
        user.photograph("mitternacht-blatt", in: self)
        // Ein Tipp auf die gewählte Antwort löschte sie.
        let best = user.element("Stimmung: 5 von 5", in: .button), isBest = best.isSelected
        user.tap(isBest ? "Stimmung: 1 von 5" : "Stimmung: 5 von 5"); user.settle()
        user.expect("Heutige Einträge")
        let row = user.app.buttons["Stimmung"].firstMatch
        XCTAssertTrue(row.exists || user.scroll(to: row))
        XCTAssertEqual(row.value as? String, "nicht beantwortet", "Die Antwort steht am neuen Tag")
        user.photograph("mitternacht-blatt-heute", in: self)
        for _ in 0..<6 where !user.element(new, in: .button).isHittable { user.app.swipeDown() }
        // Beginnt mit dem neuen Tag eine Woche, steht gestern in der davor.
        let yesterday = user.element(old, in: .button)
        if !yesterday.isHittable { user.element(new, in: .button).swipeRight(); user.settle() }
        yesterday.tap(); user.expect("Einträge von gestern")
        XCTAssertEqual(row.value as? String, isBest ? "Sehr schlecht" : "Sehr gut", "Die Antwort fehlt am alten Tag")
    }

    /// Schlafseite, Einstellungen und Übersicht müssen dasselbe sagen wie die Wecker-Seite.
    func testAndereSeiten() {
        continueAfterFailure = true
        for state in ["bereit", "uhroffen", "abgelehnt", "fehler", "wochenende", "ablauf", "leer"] {
            showScreens(["schlaf", "einstellungen"], pages: 1, prefix: "\(state)-", options: ["-weckerprobe", state])
        }
        for state in ["abgelehnt", "fehler", "ablauf"] { showScreens(["heute"], pages: 1, prefix: "\(state)-", options: ["-weckerprobe", state]) }
        showScreens(["schlaf", "einstellungen"], pages: 1, prefix: "demo-")
    }

    func testGrosseSchrift() {
        continueAfterFailure = true
        for state in ["bereit", "abgelehnt"] { showScreens(["wecker"], pages: 4, prefix: "gross-\(state)-", options: Self.large + ["-weckerprobe", state]) }
        showScreens(["weckerStellen"], pages: 4, prefix: "gross-", options: Self.large + ["-weckerprobe", "bereit"])
        showScreens(["heute", "schlaf", "einstellungen"], pages: 2, prefix: "gross-abgelehnt-", options: Self.large + ["-weckerprobe", "abgelehnt"])
    }

    func testStellenAendernAusschalten() {
        let user = openFresh("uhrfehlt")
        user.expect("Noch kein Wecker")
        user.photograph("wecker-leer", in: self)
        user.tap("Wecker stellen")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "06")
        user.tap("Samstag")
        user.expect("Mo bis Sa")
        user.photograph("wecker-stellen-entwurf", in: self)
        confirm(user)
        expectRinging(user, "06:00")
        user.photograph("wecker-gestellt", in: self)

        user.tap("Ändern")
        user.tap("Samstag")
        confirm(user)
        user.expect("Mo bis Fr")
        user.tap("Erklärung")
        user.photograph("wecker-info", in: self)
        user.app.swipeDown(velocity: .fast)

        user.app.switches["Wecker"].firstMatch.tap()
        XCTAssertTrue(user.element("Klingelt spätestens").waitForNonExistence(timeout: 8), "Der Wecker bleibt an")
        user.expect("Aus")
        user.photograph("wecker-ausgeschaltet", in: self)
    }

    func testAbgelehnt() {
        let user = openFresh("abgelehnt")
        user.tap("Wecker stellen")
        confirm(user, closes: false)
        user.expect("Lichtstand braucht deine Erlaubnis")
        user.expect("Einstellungen öffnen")
        user.photograph("wecker-ohne-erlaubnis", in: self)
        user.tap("Schließen")
        user.expect("Noch kein Wecker")
    }

    /// Nimmt iOS die Änderung nicht an, gilt der alte Wecker weiter. Gibt es keinen, sagt die App auch das.
    func testFehler() {
        let user = openFresh("fehler")
        user.tap("Wecker stellen")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "06")
        confirm(user, closes: false)
        user.expect("Es ist kein Wecker gestellt")
        user.photograph("wecker-nicht-angenommen-erster", in: self)
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "07")
        confirm(user)
        expectRinging(user, "07:00")
        user.tap("Ändern")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "06")
        confirm(user, closes: false)
        user.expect("Dein bisheriger Wecker gilt weiter, als Nächstes")
        user.photograph("wecker-nicht-angenommen", in: self)
        user.tap("Schließen")
        expectRinging(user, "07:00")
    }

    /// Neues iPhone aus der Sicherung: Der Wecker ist an, aber iOS führt ihn nicht. Die App sagt es von sich aus und stellt ihn auf Knopfdruck.
    func testAusfallNachNeustart() {
        let first = openFresh("uhrfehlt")
        first.tap("Wecker stellen")
        confirm(first)
        expectRinging(first, "07:00")
        first.app.terminate()

        let user = Bediener(keepsData: true, options: ["-weckerprobe", "unbekannt"])
        user.expect("Dein Wecker ist nicht gestellt", timeout: 20)
        user.photograph("wecker-hinweis", in: self)
        user.tap("Verstanden")
        user.expect("Dein Wecker ist nicht gestellt")
        user.photograph("wecker-uebersicht-ausfall", in: self)
        user.tap("Noch einmal stellen")
        XCTAssertTrue(user.element("Dein Wecker ist nicht gestellt").waitForNonExistence(timeout: 8), "Der Ausfall bleibt stehen")
        user.tap("Einstellungen"); user.tap("Wecker")
        expectRinging(user, "07:00")
    }

    /// Antwortet iOS nicht, öffnet sich die App trotzdem und sagt nach kurzer Zeit, dass der Wecker nicht gestellt ist.
    func testStartBeiHaengendemWecker() {
        let first = openFresh("uhrfehlt")
        first.tap("Wecker stellen")
        confirm(first)
        expectRinging(first, "07:00")
        first.app.terminate()

        let user = Bediener(keepsData: true, options: ["-weckerprobe", "haengt"])
        XCTAssertTrue(user.app.tabBars.buttons["Journal"].waitForExistence(timeout: 20), "Die App wartet beim Start auf den Wecker")
        user.expect("Dein Wecker ist nicht gestellt", timeout: 25)
        user.open(tab: "Journal")
        XCTAssertFalse(user.element("Lichtstand lädt").exists, "Die App lädt noch")
    }

    /// Antwortet iOS nicht, ist beim Löschen trotzdem alles weg, und der Wecker kommt beim nächsten Start nicht zurück.
    func testLoeschenBeiHaengendemWecker() {
        let first = openFresh("uhrfehlt")
        first.tap("Wecker stellen")
        confirm(first)
        expectRinging(first, "07:00")
        first.app.terminate()

        let user = Bediener(keepsData: true, options: ["-weckerprobe", "haengt"])
        user.tap("Einstellungen")
        user.tap("Alle eigenen Daten löschen")
        let erase = user.app.alerts.buttons["Löschen"]
        XCTAssertTrue(erase.waitForExistence(timeout: 8), "Die Rückfrage fehlt")
        erase.tap()
        user.expect("Los geht")
        user.app.terminate()

        let next = Bediener(keepsData: true, options: ["-weckerprobe", "uhrfehlt"])
        openAlarm(next)
        next.expect("Noch kein Wecker")
    }

    func testDemo() {
        let user = Bediener("wecker")
        user.expect("Nur ein Beispiel. Er klingelt nicht")
        user.expect("Du siehst ein Beispiel, es klingelt nicht")
        XCTAssertFalse(user.element("Klingelt spätestens").exists, "Der Beispielwecker verspricht zu klingeln")
        user.tap("Ändern")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "05")
        confirm(user)
        user.expect("05:")
        XCTAssertFalse(user.element("Klingelt spätestens").exists, "Der Beispielwecker verspricht zu klingeln")
    }

    private func expectRinging(_ user: Bediener, _ time: String, file: StaticString = #filePath, line: UInt = #line) {
        let match = user.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Klingelt spätestens", "um \(time)")).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 8), "„Klingelt spätestens … um \(time)“ erscheint nicht", file: file, line: line)
    }

    private func openFresh(_ state: String) -> Bediener {
        let user = Bediener(options: ["-weckerprobe", state])
        openAlarm(user)
        return user
    }

    /// Vom ersten Bildschirm nach der Installation bis zur Wecker-Seite.
    private func openAlarm(_ user: Bediener) {
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        user.tap("Einstellungen")
        user.tap("Wecker")
    }

    /// Der Knopf unten im Blatt trägt denselben Namen wie der Titel und der Knopf der leeren Seite.
    private func confirm(_ user: Bediener, closes: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let title = user.app.navigationBars["Wecker stellen"]
        XCTAssertTrue(title.waitForExistence(timeout: 8), "Das Blatt ist nicht offen", file: file, line: line)
        let buttons = user.app.buttons.matching(NSPredicate(format: "label == %@", "Wecker stellen")).allElementsBoundByIndex
        guard let button = buttons.last(where: \.isHittable) else { return XCTFail("Knopf fehlt", file: file, line: line) }
        button.tap()
        if closes { XCTAssertTrue(title.waitForNonExistence(timeout: 8), "Das Blatt bleibt offen", file: file, line: line) }
    }
}
