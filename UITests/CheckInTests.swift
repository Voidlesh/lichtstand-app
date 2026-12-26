import XCTest

/// Check-ins anlegen, öffnen und verwalten, dazu die Karten vom Assistenten auf Übersicht und Fitness.
@MainActor
final class CheckInTests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    private func server(_ fall: String) -> [String] { ["-umbruch", "-server-nachgestellt", fall] }
    private func sent(_ user: Bediener) -> String { user.element("Anfragen an den Server:").value as? String ?? "" }
    private func field(_ label: String, _ user: Bediener) -> XCUIElement {
        user.app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN {49, 52}", label)).firstMatch
    }

    override func setUp() { continueAfterFailure = true }

    // MARK: Verwalten

    /// Leer, Vorlage, geschützte Aufgabe, eigener Check-in, Verwerfen.
    func testAnlegen() {
        let user = Bediener("checkInsLeer", options: server("text"))
        user.expect("Noch keine Check-ins", timeout: 20); user.settle(); user.photograph("checkins-leer", in: self)
        user.tap("Trainingstag"); user.expect("Neuer Check-in"); user.expect("geht Wort für Wort an Claude"); user.settle()
        XCTAssertTrue(user.app.descendants(matching: .any).matching(identifier: "notruf-fest").allElementsBoundByIndex.contains(where: \.isHittable), "Beim Schreiben der Aufgabe fehlt die 112")
        user.photograph("checkin-vorlage", pages: 2, in: self)
        user.app.buttons["Sichern"].firstMatch.tap()
        user.expect("1 von 5 aktiv"); user.expect("Nächster:")

        user.tap("Eigener Check-in"); user.expect("Neuer Check-in")
        user.app.buttons["Sichern"].firstMatch.tap(); user.expect("Gib dem Check-in einen Namen"); user.settle(); user.photograph("checkin-ohne-namen", in: self)
        user.type("Blut", into: field("Name", user)); user.type("Was sagen meine Blutwerte?", into: field("Aufgabe", user))
        user.app.buttons["Sichern"].firstMatch.tap(); user.expect("kennt der Assistent nicht"); user.settle(); user.photograph("checkin-geschuetzt", in: self)
        // Getipptes geht nicht still verloren.
        user.tap("Abbrechen"); user.expect("Änderungen verwerfen?"); user.settle(); user.photograph("checkin-verwerfen", in: self)
        user.app.buttons["Verwerfen"].firstMatch.tap()
        XCTAssertTrue(user.element("Neuer Check-in").waitForNonExistence(timeout: 8), "Das Blatt ist noch offen")
        user.expect("1 von 5 aktiv")
    }

    /// Jeder Zustand in der Liste, pausieren und löschen erst nach der Rückfrage.
    func testListe() {
        let user = Bediener("checkIns", options: server("text"))
        user.expect("1 von 5 aktiv", timeout: 20)
        for text in ["Nächster:", "Pausiert", "Beendet", "um geschützte Werte"] { user.expect(text) }
        user.settle(); user.photograph("checkins", pages: 2, in: self)
        // Die Bilder enden unten auf der Seite.
        user.app.swipeDown(velocity: .fast); user.app.swipeDown(velocity: .fast); user.settle()
        let first = user.app.descendants(matching: .any).matching(identifier: "check-in-zeile").firstMatch
        XCTAssertTrue(first.isHittable && first.label.contains("Morgen"), first.label)
        first.swipeLeft(); user.settle(); user.photograph("checkins-wischen", in: self)
        user.app.buttons["Pausieren"].firstMatch.tap(); user.expect("0 von 5 aktiv")
        first.swipeLeft(); user.app.buttons["Löschen"].firstMatch.tap(); user.expect("Check-in löschen?"); user.settle(); user.photograph("checkin-loeschen", in: self)
        user.app.alerts.buttons["Abbrechen"].tap(); user.settle(); XCTAssertTrue(first.label.contains("Morgen"), "Abgebrochen und doch gelöscht")
        first.swipeLeft(); user.app.buttons["Löschen"].firstMatch.tap(); user.app.alerts.buttons["Löschen"].tap()
        // „Täglich um 08:00“ steht auch an der Vorlage darunter, deshalb zählt die erste Zeile.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Woche'"), object: first)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 8), .completed, "Der Check-in ist noch da")
        // Beim Ändern dieselbe Rückfrage wie in der Liste, mit „Abbrechen“.
        first.tap(); user.tap("Check-in löschen"); user.expect("Check-in löschen?"); user.settle(); user.photograph("checkin-loeschen-beim-aendern", in: self)
        XCTAssertTrue(user.app.alerts.buttons["Abbrechen"].exists, "Hier fehlt „Abbrechen“")
        user.app.alerts.buttons["Löschen"].tap(); XCTAssertTrue(user.element("Check-in löschen", in: .button).waitForNonExistence(timeout: 8), "Das Blatt ist noch offen")
    }

    /// Ohne Claude und mit Beispieldaten kommt nichts, und die Seite sagt es.
    func testOhneClaude() {
        let user = Bediener("checkIns", options: ["-umbruch"])
        user.expect("Nicht mit Beispieldaten", timeout: 20); user.settle(); user.photograph("checkins-beispieldaten", in: self)
        XCTAssertFalse(user.element("Eigener Check-in").exists, "Anlegen geht, obwohl nichts käme"); XCTAssertTrue(user.app.buttons["Demo-Modus ausschalten"].isHittable, "Der Weg aus dem Demo-Modus fehlt")
        Bediener("checkIns", options: server("text") + ["-server-neu"]).expect("Check-ins beantwortet nur Claude", timeout: 20)
    }

    // MARK: Lauf

    /// Die angetippte Mitteilung führt in ein eigenes Gespräch. Darin ändert die App nichts, danach gelten die normalen Regeln.
    func testMitteilungAngetippt() {
        let user = Bediener("heute", options: server("checkInLauf") + ["-check-in-getippt"])
        user.expect("Fass meinen Tag kurz zusammen", timeout: 30); user.expect("Trink noch ein Glas Wasser", timeout: 30)
        user.expect("In einem Check-in"); user.settle(); user.photograph("checkin-lauf", in: self)
        XCTAssertTrue(user.element("112").isHittable, "Die Zeile mit der 112 fehlt")
        XCTAssertFalse(user.element("Wasser eingetragen").exists, "Der Lauf hat etwas eingetragen")
        XCTAssertTrue(sent(user).contains("Fass meinen Tag kurz zusammen"), "Die Aufgabe ging nicht hinaus")
        user.tap("Gespräche"); user.expect("Abend"); user.settle(); user.photograph("checkin-gespraeche", in: self)
    }

    /// Von selbst fragt niemand: Erst der Tipp auf den offenen Check-in stellt die Aufgabe.
    func testOffenerCheckIn() {
        let user = Bediener("heute", options: server("text") + ["-check-in-offen"])
        user.settle()
        XCTAssertTrue(user.app.buttons["Frag Lichtstand etwas"].waitForExistence(timeout: 20))
        XCTAssertEqual(user.app.buttons["Frag Lichtstand etwas"].value as? String, "Ein Check-in ist offen"); user.photograph("checkin-punkt", in: self)
        user.tap("Frag Lichtstand"); user.expect("Check-in von"); user.settle(); user.photograph("checkin-offen", in: self)
        XCTAssertTrue(user.element("Anfragen an den Server: 0").exists || !sent(user).contains("Fass meinen Tag"), "Gefragt ohne Tipp")
        user.app.descendants(matching: .any).matching(identifier: "check-in-offen").firstMatch.tap()
        user.expect("geh früher ins Bett", timeout: 30)
        user.tap("Neues Gespräch"); user.settle()
        XCTAssertFalse(user.element("Check-in von").exists, "Nach dem Lauf steht er noch als offen da")
    }

    /// Der Punkt führt auch dann zum Check-in, wenn noch ein Gespräch offen ist. In einem vertraulichen verspricht er nichts.
    func testOffenImGespraech() {
        let user = Bediener("heute", options: server("text") + ["-check-in-offen"])
        let bar = user.app.buttons["Frag Lichtstand etwas"], due = user.app.descendants(matching: .any).matching(identifier: "check-in-offen").firstMatch
        func ask() {
            let input = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
            XCTAssertTrue(input.waitForExistence(timeout: 20)); user.type("Schlaf?", into: input); user.tap("Senden"); user.expect("geh früher ins Bett", timeout: 30)
        }
        XCTAssertTrue(bar.waitForExistence(timeout: 20)); user.tap("Frag Lichtstand etwas"); ask()
        user.tap("Schließen"); XCTAssertTrue(bar.waitForExistence(timeout: 10)); XCTAssertEqual(bar.value as? String, "Ein Check-in ist offen")
        user.tap("Frag Lichtstand etwas"); XCTAssertTrue(due.waitForExistence(timeout: 10), "Der Punkt führt ins Leere"); user.settle(); user.photograph("checkin-offen-im-gespraech", in: self)

        user.tap("Neues Gespräch"); user.tap("Vertrauliches Gespräch"); user.settle(); XCTAssertFalse(due.exists, "Offener Check-in im vertraulichen Gespräch"); ask()
        user.settle(); XCTAssertFalse(due.exists, "Offener Check-in im vertraulichen Gespräch"); user.photograph("checkin-vertraulich", in: self)
        user.tap("Schließen"); XCTAssertTrue(bar.waitForExistence(timeout: 10)); XCTAssertNotEqual(bar.value as? String, "Ein Check-in ist offen", "Der Punkt verspricht, was dort nicht steht")
        user.tap("Frag Lichtstand etwas"); user.tap("Neues Gespräch"); XCTAssertTrue(due.waitForExistence(timeout: 10)); due.tap()
        user.expect("Fass meinen Tag kurz zusammen", timeout: 30)
    }

    /// Wird ein Check-in fällig, während das Gespräch offen ist, erscheint die Zeile von selbst. Fällig wird er erst, wenn der Test die Uhr vorstellt.
    func testWirdImGespraechFaellig() {
        let user = Bediener("heute", options: server("text") + ["-check-in-gleich"])
        ask(user)
        let due = user.app.descendants(matching: .any).matching(identifier: "check-in-offen").firstMatch
        XCTAssertFalse(due.exists, "Schon vor dem Termin offen")
        Bediener.call("lichtstand.uhr.vor")
        XCTAssertTrue(due.waitForExistence(timeout: 180), "Der Check-in erscheint erst nach einem Wechsel der Seite")
    }

    /// Größte Schrift, langer Name und zwei offene: Zeile, Eingabe und 112 passen zusammen auf den Schirm, und vom Gespräch bleibt etwas zu sehen.
    func testGrossImGespraech() {
        let user = Bediener("heute", options: server("text") + ["-check-in-zwei", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        ask(user)
        let due = user.app.descendants(matching: .any).matching(identifier: "check-in-offen").firstMatch
        XCTAssertTrue(due.waitForExistence(timeout: 10)); user.settle(); user.photograph("groesste-checkin-im-gespraech", in: self)
        XCTAssertTrue(due.isHittable && due.label.contains("noch 1 offen"), due.label); XCTAssertTrue(user.element("112").isHittable, "Die Zeile mit der 112 fehlt")
        let input = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch
        XCTAssertLessThan(due.frame.height, user.app.frame.height / 4, "Die Zeile verdeckt das Gespräch"); XCTAssertGreaterThan(input.frame.minY, user.app.frame.height * 0.45, "Vom Gespräch bleibt zu wenig")
    }

    private func ask(_ user: Bediener) {
        let bar = user.app.buttons["Frag Lichtstand etwas"], input = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20)); user.tap("Frag Lichtstand etwas")
        XCTAssertTrue(input.waitForExistence(timeout: 20)); user.type("Schlaf?", into: input); user.tap("Senden"); user.expect("geh früher ins Bett", timeout: 30)
    }

    /// Ohne Netz bleibt die Aufgabe im Gespräch und lässt sich noch einmal stellen.
    func testLaufOhneNetz() {
        let user = Bediener("heute", options: server("offline") + ["-check-in-getippt"])
        user.expect("Fass meinen Tag kurz zusammen", timeout: 30); user.expect("Nochmal versuchen", timeout: 20); user.settle(); user.photograph("checkin-offline", in: self)
        user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 30)
    }

    /// Im Gespräch angelegt: Zeitpunkt und ganze Aufgabe stehen da, „Rückgängig“ nimmt ihn zurück.
    func testImGespraech() {
        let user = Bediener("assistent", options: server("checkIn"))
        let input = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 20)); user.type("Erinnere mich jeden Abend", into: input); user.tap("Senden")
        user.expect("Ich melde mich jeden Abend", timeout: 30); user.expect("Täglich um 20:00 Uhr"); user.expect("Wie war mein Tag?"); user.expect("geht bei jedem Öffnen an Claude")
        user.settle(); user.photograph("checkin-im-gespraech", in: self)
        user.tap("Rückgängig"); user.expect("Zurückgenommen", timeout: 15)
    }

    /// Dreizehn Läufe verdecken die anderen Gespräche nicht.
    func testGruppe() {
        let user = Bediener("gespraecheCheckIns", options: server("text"))
        user.expect("Check-in, 10 Gespräche", timeout: 20); user.expect("Welches Frühstück"); user.settle(); user.photograph("gespraeche-gruppe", in: self)
        user.app.descendants(matching: .any).matching(identifier: "check-in-gruppe").firstMatch.tap(); user.settle()
        XCTAssertTrue(user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Heute, ' OR label BEGINSWITH 'Gestern, '")).firstMatch.exists, "In der Gruppe ist der Zeitpunkt nicht der Titel")
        user.photograph("gespraeche-gruppe-offen", pages: 2, in: self)
    }

    // MARK: Karten

    /// Nur eingeschaltet, nur mit bekannten Zahlen, und die Frage dazu ist vor dem Senden zu lesen.
    func testKarten() {
        let user = Bediener("heute", options: server("text") + ["-karten"])
        user.expect("Deine Nacht im Blick", timeout: 40); user.settle(); user.photograph("karten-uebersicht", in: self)
        XCTAssertFalse(user.element("Erfundene Karte").exists, "Eine erfundene Zahl steht da")
        user.app.descendants(matching: .any).matching(identifier: "karte").firstMatch.tap()
        user.expect("kann sich irren"); user.expect("Was hilft mir heute Abend beim Einschlafen?"); user.settle(); user.photograph("karte", in: self)
        user.tap("Dazu nachfragen"); user.expect("geh früher ins Bett", timeout: 30); user.settle(); user.photograph("karte-nachgefragt", in: self)
        XCTAssertTrue(sent(user).contains("Was hilft mir heute Abend beim Einschlafen?"), "Die Frage ging nicht hinaus")
        XCTAssertFalse(user.element("Geht es dir nicht gut?").exists, "Der Notfallhinweis steht unter einer harmlosen Karte")
        XCTAssertTrue(user.app.descendants(matching: .any).matching(identifier: "notruf-fest").firstMatch.isHittable, "Die Zeile mit der 112 fehlt")
        user.tap("Schließen"); user.open(tab: "Fitness"); user.expect("Heute lieber locker"); user.settle(); user.photograph("karten-fitness", in: self)
    }

    /// „Dazu nachfragen“ liegt nie auf dem Text: in normaler Schrift passt alles ohne Rollen, in großer steht am Ende jede Zeile über dem Knopf.
    func testKnopfVerdecktNichts() {
        for (size, name) in [(nil, "normal"), ("UICTContentSizeCategoryAccessibilityL", "gross"), ("UICTContentSizeCategoryAccessibilityXXXL", "groesste")] as [(String?, String)] {
            for (kind, options) in [("karte", ["-karten"]), ("hinweis", [])] {
                let place = "\(kind)-\(name)", user = Bediener("heute", options: server("text") + options + (size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []))
                let item = user.app.descendants(matching: .any).matching(identifier: kind).firstMatch
                guard item.waitForExistence(timeout: 40) else { XCTFail("\(place): fehlt auf der Übersicht"); continue }
                user.settle()
                if !item.isHittable { _ = user.scroll(to: item) }
                item.tap()
                let text = user.app.descendants(matching: .any).matching(identifier: "blatttext").firstMatch, button = user.element("Dazu nachfragen", in: .button)
                guard text.waitForExistence(timeout: 10), button.waitForExistence(timeout: 10) else { XCTFail("\(place): Das Blatt ist nicht offen"); continue }
                user.settle(); user.photograph("blatt-\(place)", in: self)
                if size == nil { XCTAssertEqual(user.smallTargets(), [], "\(place): Zu kleine Knöpfe im Blatt") }
                if size != nil {
                    // Bis der Text stehen bleibt. Unterwegs scheint er weder oben noch unten durch.
                    var last = CGFloat.infinity
                    for step in 1...15 where text.frame.maxY < last - 1 {
                        last = text.frame.maxY
                        user.app.swipeUp(velocity: .slow); user.settle()
                        let close = user.app.buttons["Schließen"].firstMatch.frame
                        seeCleanHead(user, "\(place), Schritt \(step)", bar: CGRect(x: close.minX, y: close.minY, width: close.width, height: close.height + 10))
                        seeCleanFoot(user, "\(place), Schritt \(step)", under: button.frame)
                    }
                    user.photograph("blatt-\(place)-ende", in: self)
                } else {
                    XCTAssertGreaterThanOrEqual(text.frame.minY, user.app.buttons["Schließen"].firstMatch.frame.maxY - 1, "\(place): Der Text beginnt unter der Kopfleiste")
                }
                XCTAssertLessThanOrEqual(text.frame.maxY, button.frame.minY, "\(place): Der Knopf liegt auf dem Text")
                XCTAssertTrue(button.isHittable, "\(place): Der Knopf ist verdeckt")
            }
        }
    }

    /// Ausgeschaltet, ohne Zustimmung, ohne Kontingent, ohne Netz und mit Beispieldaten stehen die festen Texte da, ohne Meldung.
    func testKartenFehlen() {
        for (name, options) in [("aus", server("text")), ("ohne-zustimmung", server("text") + ["-server-neu", "-karten"]), ("kontingent", server("kontingent") + ["-karten"]),
                                ("offline", server("offlineImmer") + ["-karten"]), ("beispiel", ["-umbruch", "-karten"])] {
            let user = Bediener("heute", options: options)
            XCTAssertTrue(user.app.descendants(matching: .any).matching(identifier: "hinweis").firstMatch.waitForExistence(timeout: 30), "\(name): Der feste Hinweis fehlt")
            user.settle(); Thread.sleep(forTimeInterval: 4)
            XCTAssertFalse(user.app.descendants(matching: .any).matching(identifier: "karte").firstMatch.exists, "\(name): Eine Karte steht da")
            XCTAssertFalse(user.app.alerts.firstMatch.exists, "\(name): Eine Meldung stört"); user.photograph("karten-\(name)", in: self)
        }
    }

    // MARK: Schrift und kleines iPhone

    func testGrosseSchrift() {
        showScreens(["checkIns", "checkInsLeer", "gespraecheCheckIns", "coach"], pages: 3, prefix: "gross-", options: server("text") + Self.large)
        var user = Bediener("checkInsLeer", options: server("text") + Self.large)
        user.tap("Woche"); user.expect("Neuer Check-in"); user.settle(); user.photograph("gross-checkin-bearbeiten", pages: 4, in: self)
        user = Bediener("heute", options: server("text") + ["-check-in-offen"] + Self.large)
        user.tap("Frag Lichtstand"); user.expect("Check-in von"); user.settle(); user.photograph("gross-checkin-offen", in: self)
        XCTAssertTrue(user.app.descendants(matching: .any).matching(identifier: "check-in-offen").firstMatch.isHittable, "Der offene Check-in ist nicht zu sehen")
        user = Bediener("heute", options: server("text") + ["-karten"] + Self.large)
        user.expect("Deine Nacht im Blick", timeout: 40); user.app.descendants(matching: .any).matching(identifier: "karte").firstMatch.tap()
        user.expect("kann sich irren"); user.settle(); user.photograph("gross-karte", pages: 2, in: self)
    }
}
