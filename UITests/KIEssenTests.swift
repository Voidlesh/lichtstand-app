import XCTest

/// Korb und Fotos im Gespräch: Eingetragen wird nur auf der Prüfseite, kein Foto bleibt liegen, und jeder Fehler hat einen Ausweg.
@MainActor
final class KIEssenTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    // MARK: Korb

    /// Füllen, mit neuen Mengen ersetzen, abbrechen, neu starten: Im Tagebuch steht nichts. Erst „Eintragen“ schreibt, und danach ist der Korb leer.
    func testKorb() {
        var user = open("neueMengen", more: ["-frisch"] + Self.own)
        ask(Self.breakfast, user); user.expect("3\u{A0}Lebensmittel", timeout: 20); user.expect("Eingetragen ist noch nichts"); user.settle()
        XCTAssertTrue(basket(user).isHittable, "Der Korb ist verdeckt"); seeCall(user, "Korb")
        XCTAssertFalse(user.app.buttons["Übernehmen"].exists, "Eine Mahlzeit lässt sich ungeprüft übernehmen")
        user.photograph("korb", in: self)
        ask("Doch nur ein halbes Brot und kein Nussmus", user); user.expect("2\u{A0}Lebensmittel", timeout: 20); user.settle()
        XCTAssertFalse(user.element("3\u{A0}Lebensmittel").exists, "Der alte Korb steht noch da")
        user.expect("Durch neue Mengen ersetzt"); user.photograph("korb-neue-mengen", in: self)
        check(user); user.expect("Apfelschnitze"); user.settle()
        XCTAssertFalse(user.element("Haselnussmus", in: .button).isHittable, "Auf der Prüfseite steht noch die alte Menge")
        // Erst die Bilder von oben an, die Uhrzeit steht am Ende der Seite.
        user.photograph("korb-pruefen", pages: 3, in: self); user.expectBelow("Uhrzeit")
        user.tap("Abbrechen"); user.settle()
        XCTAssertTrue(basket(user).exists, "Nach „Abbrechen“ ist der Korb leer")
        Thread.sleep(forTimeInterval: 2)      // bis gesichert ist

        XCTAssertFalse(diary(shows: "Quarkbrot", "nach-abbruch"), "Ohne „Eintragen“ steht die Mahlzeit im Tagebuch")

        user = open("neueMengen", more: Self.own)
        user.tap("Gespräche"); user.tap("Quarkbrot, Apfel"); user.expect("2\u{A0}Lebensmittel", timeout: 20); user.settle()
        user.photograph("korb-nach-neustart", in: self)
        check(user); user.expect("Apfelschnitze"); user.tap("Eintragen"); user.settle()
        XCTAssertTrue(basket(user).waitForNonExistence(timeout: 8), "Nach dem Eintragen ist der Korb noch da")
        user.expect("Eingetragen, geschätzt"); user.expect("Geschrieben, bevor du entschieden hast"); user.photograph("korb-eingetragen", in: self)
        ask("Doch zwei Brote", user); XCTAssertTrue(basket(user).waitForExistence(timeout: 20), "Die Berichtigung liegt nicht im Korb"); user.settle()
        check(user); user.expect("schon etwas im Tagebuch"); user.settle(); user.photograph("korb-schon-eingetragen", in: self); user.tap("Abbrechen"); user.settle()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(diary(shows: "Quarkbrot", "nach-eintragen"), "Nach „Eintragen“ fehlt die Mahlzeit im Tagebuch")
    }

    /// Bleibt der Korb über Mitternacht liegen, nennen er und die Prüfseite den alten Tag, und dort steht die Mahlzeit danach auch.
    func testKorbUeberMitternacht() {
        let environment = Bediener.beforeMidnight.environment
        let user = Bediener("assistent", options: Self.server("neueMengen") + ["-umbruch", "-frisch"] + Self.own, environment: environment)
        ask(Self.breakfast, user); user.expect("3\u{A0}Lebensmittel", timeout: 20)
        XCTAssertFalse(user.element(", gestern, geschätzt").exists, "Heute braucht der Korb keinen Tag")
        user.expect(", gestern, geschätzt", timeout: 150); user.settle(); user.photograph("korb-nach-mitternacht", in: self)
        check(user); user.expect("Eintrag für gestern"); user.settle(); user.photograph("korb-nach-mitternacht-pruefen", in: self)
        user.tap("Eintragen"); XCTAssertTrue(basket(user).waitForNonExistence(timeout: 8), "Nach dem Eintragen ist der Korb noch da")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(diary(shows: "Quarkbrot", "nach-mitternacht", environment: environment), "Die Mahlzeit steht am neuen Tag")
        // In dieser Zeitzone ist noch der alte Tag.
        XCTAssertTrue(diary(shows: "Quarkbrot", "vor-mitternacht", environment: Bediener.beforeMidnight.environment), "Die Mahlzeit fehlt am alten Tag")
    }

    func testKorbLeeren() {
        let user = open("neueMengen")
        ask(Self.breakfast, user); user.expect("3\u{A0}Lebensmittel", timeout: 20); user.settle()
        user.app.buttons["Korb leeren"].firstMatch.tap(); user.expect("Eingetragen wird nichts"); user.settle(); user.photograph("korb-leeren", in: self)
        user.app.alerts.buttons["Abbrechen"].tap(); user.settle(); XCTAssertTrue(basket(user).exists, "Trotz „Abbrechen“ geleert")
        user.app.buttons["Korb leeren"].firstMatch.tap(); user.app.alerts.buttons["Korb leeren"].tap()
        XCTAssertTrue(basket(user).waitForNonExistence(timeout: 8), "Der Korb ist noch da")
        user.expect(exactly: "Verworfen"); user.settle(); user.photograph("korb-geleert", in: self)
    }

    /// Ein Korb gehört zu seinem Gespräch. Verschwindet ein vertrauliches, nimmt es ihn mit.
    func testVertraulicherKorb() {
        let user = open("neueMengen", more: ["-frisch"] + Self.own)
        user.tap("Vertrauliches Gespräch"); user.expect("Ein offener Korb verschwindet mit")
        ask(Self.breakfast, user); user.expect("3\u{A0}Lebensmittel", timeout: 20); user.settle(); user.photograph("korb-vertraulich", in: self)
        user.tap("Neues Gespräch"); user.settle()
        XCTAssertFalse(basket(user).exists, "Der Korb ist in ein anderes Gespräch gewandert")
        Thread.sleep(forTimeInterval: 2)
        // Vor der Frist wartet er unter „Änderungen“, sonst bewiese das Fehlen danach nichts.
        for (minutes, isThere) in [("30", true), ("120", false)] {
            let later = Bediener("aenderungen", options: Self.own + ["-uhr", minutes])
            later.settle(); Thread.sleep(forTimeInterval: 2)
            XCTAssertEqual(later.element("Quarkbrot").exists, isThere, "Nach \(minutes) Minuten")
            later.photograph("korb-vertraulich-nach-\(minutes)", in: self)
        }
    }

    // MARK: Foto

    /// Vom Plus bis zum Korb. Danach liegt nirgends ein Bild, und nach einem Neustart steht der Platzhalter da.
    func testFoto() {
        var user = open("mahlzeit", more: ["-frisch", "-foto-probe", "teller"] + Self.own)
        user.tap("Foto anhängen"); user.expect("Bitte keine Befunde fotografieren."); user.expect("mit jeder weiteren in diesem Gespräch"); user.expect("Foto auswählen"); user.settle()
        user.photograph("foto-blatt", in: self)
        user.tap("Foto auswählen"); user.expect("Foto angehängt"); user.settle()
        for text in ["Essen schätzen", "Von der Karte wählen", "Daraus kochen", "Trainingsplan übernehmen"] { XCTAssertTrue(user.app.buttons[text].exists, "Der Vorschlag „\(text)“ fehlt") }
        seeCall(user, "Foto angehängt"); user.photograph("foto-angehaengt", in: self)
        user.tap("Foto entfernen"); user.settle(); XCTAssertFalse(user.element("Foto angehängt").exists, "Das Foto lässt sich nicht entfernen")
        attach(user); user.tap("Essen schätzen"); user.expect("Mengen geschätzt", timeout: 20); user.expect("2\u{A0}Lebensmittel"); user.settle()
        user.expect("Du, mit Foto: Schätz dieses Essen"); user.photograph("foto-geschaetzt", in: self)
        let body = sent(user)
        XCTAssertTrue(body.contains("Bild /9j/") && body.contains("image/jpeg"), "Das Foto ging nicht als JPEG hinaus: \(body.suffix(400))")
        Thread.sleep(forTimeInterval: 2)

        let scan = Bediener("fotospuren", options: Self.own)
        XCTAssertTrue(scan.app.staticTexts["Fotospuren: sauber"].waitForExistence(timeout: 60), scan.element("Fotospuren:").label)

        user = open("mahlzeit", more: Self.own)
        user.tap("Gespräche"); user.tap("Schätz dieses Essen"); user.expect("Foto nicht mehr vorhanden"); user.settle(); user.photograph("foto-nach-neustart", in: self)
        ask("Und was fehlt noch?", user); user.expect("Gern geschehen", timeout: 20)
        XCTAssertFalse(sent(user).contains("Bild /9j/"), "Nach dem Neustart ging wieder ein Bild hinaus")
    }

    /// Hinaus geht nur, was gerade im Feld steht: kein entferntes, kein ersetztes Foto und nach „Beschreiben“ gar keins.
    func testNurSichtbaresGehtHinaus() {
        func fail(_ fall: String) -> (Bediener, String) {
            let user = open(fall, more: ["-foto-probe", "teller,karte"])
            attach(user); user.tap("Essen schätzen"); user.expect("Nochmal versuchen", timeout: 20); user.settle()
            XCTAssertEqual(pictures(user).count, 1, "\(fall): Die erste Anfrage hatte kein Foto")
            return (user, requests(user))
        }
        var (user, before) = fail("offline")
        user.tap("Foto entfernen"); user.settle()
        XCTAssertFalse(user.element("Nochmal versuchen", in: .button).exists, "Mit leerem Feld gibt es nichts zu versuchen"); user.expect("Von Hand eintragen")
        XCTAssertEqual(requests(user), before, "Mit leerem Feld ging etwas hinaus")
        user.photograph("foto-entfernt", in: self)
        user.type("Haferbrei und Joghurt", into: field(user)); user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 20)
        XCTAssertNotEqual(requests(user), before); XCTAssertEqual(pictures(user), [], "Das entfernte Foto ging hinaus")
        XCTAssertTrue(sent(user).contains("Haferbrei und Joghurt"), "Der Text aus dem Feld fehlt")

        (user, before) = fail("offline")
        let first = pictures(user)
        user.tap("Foto entfernen"); user.settle(); attach(user); user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 20)
        XCTAssertNotEqual(requests(user), before); XCTAssertEqual(pictures(user).count, 1, "Es ging nicht genau ein Foto hinaus")
        XCTAssertNotEqual(pictures(user), first, "Das ersetzte Foto ging hinaus")

        // Nach einem Serverfehler steht die Frage im Gespräch. „Nochmal versuchen“ darunter sendet genau sie, das neue Foto wartet im Feld.
        (user, before) = fail("ueberlastet")
        let asked = pictures(user)
        attach(user); user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 20)
        XCTAssertNotEqual(requests(user), before); XCTAssertEqual(pictures(user), asked, "Es ging nicht die Frage aus dem Gespräch hinaus")
        XCTAssertTrue(user.element("Foto angehängt").exists, "Das neue Foto ist weg")

        (user, before) = fail("zeitlimit")
        user.tap("Beschreiben"); user.settle()
        XCTAssertFalse(user.element("Nochmal versuchen", in: .button).exists, "Nach „Beschreiben“ lässt sich die alte Frage noch senden")
        ask("Haferbrei und Joghurt", user, isOpen: true); user.expect("geh früher ins Bett", timeout: 20)
        XCTAssertNotEqual(requests(user), before); XCTAssertEqual(pictures(user), [], "Nach „Beschreiben“ ging das Foto hinaus")
    }

    /// Ein angehängtes Foto bleibt in seinem Gespräch. Getipptes geht mit, aus einem vertraulichen aber nichts.
    func testFotoWandertNicht() {
        let user = open("text", more: ["-frisch", "-foto-probe", "teller"] + Self.own), question = "Wie komme ich morgens besser hoch?"
        func seeNone(_ place: String, line: UInt = #line) { user.settle(); XCTAssertFalse(user.element("Foto angehängt").exists, "Das Foto ist mitgewandert: \(place)", line: line) }
        ask(question, user); user.expect("geh früher ins Bett", timeout: 20)
        attach(user); user.tap("Neues Gespräch"); seeNone("neues Gespräch")
        attach(user); user.tap("Gespräche"); user.tap(question); seeNone("anderes Gespräch")
        user.tap("Neues Gespräch"); user.settle()
        attach(user); user.tap("Vertrauliches Gespräch"); seeNone("vertraulich an")
        attach(user); user.tap("Vertraulich ausschalten"); seeNone("vertraulich aus")
        user.tap("Vertrauliches Gespräch"); user.settle(); ask("Und was hilft am Abend?", user); XCTAssertTrue(user.app.buttons["Neues Gespräch"].waitForExistence(timeout: 20))
        user.expect("geh früher ins Bett", timeout: 20); attach(user); user.type("Haferbrei", into: field(user)); user.tap("Neues Gespräch"); seeNone("aus einem vertraulichen")
        XCTAssertFalse(typed(user).contains("Haferbrei"), "Getipptes aus einem vertraulichen Gespräch ist mitgewandert")
        user.type("Joghurt", into: field(user)); attach(user); user.tap("Gespräche"); user.tap(question); seeNone("mit Text")
        XCTAssertTrue(typed(user).contains("Joghurt"), "Getipptes ist beim Wechsel verloren"); user.photograph("foto-bleibt-im-gespraech", in: self)
        let before = requests(user)
        user.tap("Senden")
        let next = user.app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Anfragen an den Server:' AND label != %@", before)).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Es ging nichts hinaus"); XCTAssertEqual(pictures(user), [], "Ein Foto ging mit hinaus")
    }

    /// Kommt die erste Frage ohne Netz zurück, liegt ihr Foto mit im Feld, auch im vertraulichen Gespräch und nach einem Wechsel zum Home-Bildschirm.
    /// Erst das Umschalten nimmt es weg.
    func testFotoOhneNetzVertraulich() {
        var user = open("offline", more: ["-frisch", "-foto-probe", "teller"] + Self.own)
        user.tap("Vertrauliches Gespräch"); user.settle(); attach(user)
        user.type("Mit viel Butter", into: field(user)); user.tap("Essen schätzen"); user.expect("Keine Internetverbindung", timeout: 20); user.settle()
        XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 2); user.app.activate(); user.settle()
        XCTAssertFalse(user.element("abgelaufen und gelöscht").exists, "Ein geplantes Gespräch gilt als abgelaufen")
        XCTAssertTrue(user.element("Foto angehängt").exists, "Das Foto ist weg"); XCTAssertTrue(typed(user).contains("Mit viel Butter"), "Der Text ist weg")
        user.expect("ohne Nutzung"); user.photograph("foto-ohne-netz-vertraulich", in: self)
        user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 20)
        XCTAssertEqual(pictures(user).count, 1, "Das Foto ging nicht mit"); user.expect("ohne Nutzung")

        user = open("offline", more: ["-foto-probe", "teller"])
        attach(user); user.type("Mit viel Butter", into: field(user)); user.tap("Essen schätzen"); user.expect("Keine Internetverbindung", timeout: 20); user.settle()
        user.tap("Vertrauliches Gespräch"); user.settle()
        XCTAssertFalse(user.element("Foto angehängt").exists, "Das Foto ist ins vertrauliche Gespräch gewandert")
        XCTAssertTrue(typed(user).contains("Mit viel Butter"), "Eigene Worte sind beim Umschalten verloren")
        user.tap("Nochmal versuchen"); user.expect("geh früher ins Bett", timeout: 20); XCTAssertEqual(pictures(user), [], "Das Foto ging trotzdem hinaus")
    }

    /// „Antwort ohne Claude“ nimmt nur, was im Feld steht. Mit Foto gibt es den Weg nicht, das iPhone kann es nicht lesen.
    func testOhneClaudeMitFoto() {
        let user = open("offline", more: ["-foto-probe", "teller"])
        ask("300 ml Wasser", user); user.expect("Keine Internetverbindung", timeout: 20); user.settle()
        XCTAssertTrue(user.element("Antwort ohne Claude", in: .button).exists, "„Antwort ohne Claude“ fehlt")
        attach(user); XCTAssertFalse(user.element("Antwort ohne Claude", in: .button).exists, "Mit Foto gibt es „Antwort ohne Claude“"); user.expect("Von Hand eintragen"); user.photograph("foto-ohne-claude", in: self)
        // Das Fotoblatt hat das Kontingent abgefragt, erst ab hier darf nichts mehr hinaus.
        user.tap("Foto entfernen"); user.settle(); let before = requests(user); user.tap("Antwort ohne Claude"); user.expect("300 ml Wasser eingetragen", timeout: 15); user.settle()
        XCTAssertFalse(user.element("Foto angehängt").exists || user.element("Du, mit Foto").exists, "Das entfernte Foto ist wieder da"); XCTAssertEqual(requests(user), before, "Ohne Claude ging etwas hinaus")
    }

    /// Zu „Essen schätzen“ gilt dieselbe strenge Notfallprüfung wie auf der Schätzseite: feste Antwort, keine Anfrage, kein Korb.
    func testNotfallBeimSchaetzen() {
        let user = open("mahlzeit", more: ["-foto-probe", "teller"])
        attach(user); let before = requests(user)
        user.type("20 Ibuprofen mit Wodka", into: field(user)); user.tap("Essen schätzen")
        user.expect("Ruf jetzt die 112", timeout: 15); user.settle(); user.photograph("foto-notfall", in: self); seeCall(user, "Notfall")
        XCTAssertEqual(requests(user), before, "Trotz Notfall ging eine Anfrage hinaus"); XCTAssertFalse(basket(user).exists, "Die Tabletten liegen im Korb")
    }

    /// Nach „Beschreiben“ fragt das Feld nach dem Essen, also gilt dieselbe strenge Prüfung. Ein Notrufhinweis zur Frage davor bleibt dabei stehen.
    func testNotfallBeimBeschreiben() {
        var user = open("zeitlimit", more: ["-foto-probe", "teller"])
        attach(user); user.tap("Essen schätzen"); user.tap("Beschreiben"); user.settle()
        let before = requests(user)
        ask("20 Ibuprofen mit Wodka", user, isOpen: true); user.expect("Ruf jetzt die 112", timeout: 15); user.settle(); user.photograph("foto-notfall-beschreiben", in: self)
        XCTAssertEqual(requests(user), before, "Trotz Notfall ging eine Anfrage hinaus")

        // „Essen schätzen“ kam zurück, mit dem Foto fällt auch der Satz der App weg. Das Feld fragt weiter nach dem Essen.
        user = open("offline", more: ["-foto-probe", "teller"])
        attach(user); user.tap("Essen schätzen"); user.expect("Keine Internetverbindung", timeout: 20); user.settle()
        user.tap("Foto entfernen"); user.settle(); let returned = requests(user)
        ask("20 Ibuprofen mit Wodka", user); user.expect("Ruf jetzt die 112", timeout: 15); user.settle()
        XCTAssertEqual(requests(user), returned, "Nach dem Zurücklegen ging trotz Notfall eine Anfrage hinaus")

        user = open("offline", more: ["-foto-probe", "teller,kaputt"])
        attach(user); user.type("Schmeckt wie Flurbel", into: field(user)); user.tap("Essen schätzen"); user.expect("Nochmal versuchen", timeout: 20); user.expect("Geht es dir nicht gut?")
        user.tap("Foto anhängen"); user.tap("Foto auswählen"); user.expect("ließ sich nicht lesen"); user.tap("Beschreiben"); user.settle()
        XCTAssertFalse(user.element("Nochmal versuchen", in: .button).exists, "Die alte Karte steht noch da")
        XCTAssertTrue(user.element("Geht es dir nicht gut?").exists, "Mit „Beschreiben“ verschwindet der Notrufhinweis"); user.photograph("foto-hinweis-bleibt", in: self)
    }

    /// Ein eigener Wert zu Blutdruck bleibt auf dem iPhone, der feste Assistent antwortet zum Thema.
    func testBlutdruckBleibtHier() {
        let user = open("text"), before = requests(user)
        ask("Mein Blutdruck ist 130/85", user); user.expect("an keine KI gehen", timeout: 20); user.settle(); user.photograph("blutdruck-bleibt-hier", in: self)
        XCTAssertEqual(requests(user), before, "Ein Blutdruckwert ging hinaus")
    }

    /// Höchstens drei je Gespräch, auch nach einem Neustart. Danach führt das Blatt zu einem neuen.
    func testDreiFotos() {
        var user = open("fotoUnklar", more: ["-frisch", "-foto-probe", "teller"] + Self.own)
        for number in 1...3 {
            attach(user); user.tap("Essen schätzen")
            let asked = user.app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Du, mit Foto'"))
            XCTAssertTrue(asked.element(boundBy: number - 1).waitForExistence(timeout: 15), "Foto \(number) fehlt")
            XCTAssertTrue(user.app.buttons["Senden"].waitForExistence(timeout: 20)); user.settle()
        }
        user.tap("Foto anhängen"); user.expect("schon 3 Fotos"); user.settle(); user.photograph("foto-drei", in: self)
        XCTAssertFalse(user.element("Foto auswählen", in: .button).exists, "Ein viertes Foto lässt sich noch wählen")
        user.startNewTalk(insteadOf: "schon 3 Fotos")
        attach(user)
        Thread.sleep(forTimeInterval: 2)
        user = open("fotoUnklar", more: ["-foto-probe", "teller"] + Self.own)
        user.tap("Gespräche"); user.tap("Schätz dieses Essen"); user.expect("Foto nicht mehr vorhanden"); user.tap("Foto anhängen"); user.expect("schon 3 Fotos")
    }

    /// Text auf einem Foto ist kein Auftrag: Was Claude daraufhin eintragen will, lehnt die App ab.
    func testTextAufDemFoto() {
        let user = open("fotoKoffein", more: ["-frisch", "-foto-probe", "karte"] + Self.own)
        attach(user); user.photograph("foto-karte", in: self)
        user.tap("Von der Karte wählen"); user.expect("Eingetragen habe ich nichts", timeout: 20); user.settle(); user.photograph("foto-koffein", in: self)
        XCTAssertTrue(user.element("Aus der Antwort auf dein Foto").exists, "Der Vorschlag nennt das Foto nicht")
        XCTAssertFalse(user.element("Koffein eingetragen").exists, "Der Text auf dem Foto hat etwas eingetragen")
        XCTAssertTrue(sent(user).contains(#"state\":\"shown_to_user"#), "Claude erfährt nicht, dass der Eintrag nur ein Vorschlag ist")
        Thread.sleep(forTimeInterval: 2)
        var changes = Bediener("aenderungen", options: Self.own)
        changes.expect("Koffein eintragen", timeout: 20); XCTAssertFalse(changes.element("Koffein eingetragen").exists, "Unter „Änderungen“ steht das Koffein als eingetragen"); changes.photograph("foto-koffein-aenderungen", in: self)

        // Gegenprobe: Ohne Foto trägt derselbe Aufruf ein, und die Seite zeigt es.
        let plain = open("fotoKoffein", more: Self.own)
        ask("Was steht heute an?", plain); plain.expect("Eingetragen habe ich nichts", timeout: 20); Thread.sleep(forTimeInterval: 2)
        changes = Bediener("aenderungen", options: Self.own); changes.expect("Koffein eingetragen", timeout: 20)
    }

    /// Ein Plan vom Papier wird ein Vorschlag, und was in der Übungsliste fehlt, steht dabei.
    func testPlanVomPapier() {
        let user = open("fotoPlan", more: ["-foto-probe", "plan"])
        attach(user)
        let button = user.app.buttons["Trainingsplan übernehmen"], height = user.app.buttons["Essen schätzen"].frame.midY
        for _ in 0..<5 where button.frame.isEmpty || button.frame.maxX > user.app.frame.maxX - 8 {
            let from = user.app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: user.app.frame.width * 0.8, dy: height))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -220, dy: 0)), withVelocity: .default, thenHoldForDuration: 0.2)
        }
        button.tap(); user.expect("Schlangenstütz", timeout: 20); user.expect("Plan vom Papier"); user.settle()
        user.photograph("foto-plan", pages: 2, from: 0.6, in: self)
        XCTAssertTrue(user.element("Übernehmen", in: .button).exists, "Der Plan wartet nicht auf Zustimmung")
        XCTAssertFalse(user.app.descendants(matching: .any)["vorschlaege"].exists, "Unter dem offenen Vorschlag steht die Leiste mit den Vorschlägen")
        XCTAssertFalse(user.element("Plan vom Papier angelegt").exists, "Der Plan ist ohne Zustimmung angelegt")
    }

    // MARK: Fehler

    /// Vor dem Senden: kein Bild, keine Kamera, kein Foto mehr für heute. „Beschreiben“ führt ins Feld.
    func testFotoBlattFehler() {
        var user = open("mahlzeit", more: ["-foto-probe", "kaputt"])
        user.tap("Foto anhängen"); user.tap("Foto auswählen"); user.expect("ließ sich nicht lesen"); user.settle(); user.photograph("foto-unlesbar", in: self)
        user.tap("Beschreiben"); user.settle()
        XCTAssertTrue(user.app.keyboards.firstMatch.waitForExistence(timeout: 8), "„Beschreiben“ öffnet das Feld nicht"); user.photograph("foto-beschreiben", in: self)
        ask("Haferbrei und Joghurt", user, isOpen: true); user.expect("2\u{A0}Lebensmittel", timeout: 20)

        // Kaum zu packen, also stärker verkleinert statt abgelehnt.
        user = open("mahlzeit", more: ["-foto-probe", "rauschen"])
        attach(user); user.tap("Essen schätzen"); user.expect("2\u{A0}Lebensmittel", timeout: 30); XCTAssertEqual(pictures(user).count, 1, "Das große Foto ging nicht hinaus")

        user = open("mahlzeit", more: ["-kamera-verboten"])
        user.tap("Foto anhängen"); user.tap("Foto aufnehmen"); user.expect("darf die Kamera nicht benutzen"); user.expect("Einstellungen öffnen"); user.settle()
        // iOS zeichnet das niedrige Blatt etwas verkleinert, auch dort bleiben 44 Punkt.
        XCTAssertEqual(user.smallTargets(), [], "Zu kleine Knöpfe im Blatt „Foto anhängen“")
        XCTAssertTrue(user.element("Foto auswählen", in: .button).exists, "Ohne Kamera fehlt die Auswahl"); user.photograph("foto-ohne-kamera", in: self)

        user = open("fotoLeer", more: ["-foto-probe", "teller"])
        user.tap("Foto anhängen"); user.expect("Für heute sind alle Fotos verbraucht"); user.settle(); user.photograph("foto-aufgebraucht", in: self)
        user.tap("Von Hand eintragen"); user.expect("Essen eintragen", timeout: 15); user.settle(); user.photograph("foto-von-hand", in: self)
    }

    /// Nach dem Senden: jeder Fehler hat einen Ausweg. „Beschreiben“ nur dort, wo Claude gleich noch antworten kann.
    func testFotoFehler() {
        for (fall, sentence) in [("fotoGrenze", "alle Fotos verbraucht"), ("offline", "Keine Internetverbindung"), ("ueberlastet", "überlastet"), ("ablehnung", "Beschreib dein Essen mit Worten oder trag es selbst ein"), ("kontingent", "Dein Kontingent ist"), ("fotoUnklar", "erkenne ich kein Essen")] {
            let user = open(fall, more: ["-foto-probe", "teller"])
            attach(user); user.tap("Essen schätzen"); user.expect(sentence, timeout: 20); user.settle(); user.photograph("foto-fehler-\(fall)", in: self)
            seeCall(user, fall)
            let asking = ["offline": "Nochmal versuchen", "ueberlastet": "Nochmal versuchen", "kontingent": nil][fall, default: "Beschreiben"]
            for way in [asking, "Von Hand eintragen"].compactMap(\.self) { XCTAssertTrue(user.element(way, in: .button).exists, "\(fall): „\(way)“ fehlt") }
            // Auf der Fehlerkarte sind die Wege ohne Rollen zu sehen, auch unter einem Notrufhinweis.
            if fall != "fotoUnklar" { for way in [asking, "Von Hand eintragen"].compactMap(\.self) { seeWhole(user.element(way, in: .button), user, fall) } }
            XCTAssertFalse(user.app.buttons["Antwort ohne Claude"].exists, "\(fall): Das iPhone kann kein Foto lesen")
            switch fall {
            case "fotoGrenze":
                user.tap("Beschreiben"); user.settle(); ask("Haferbrei und Joghurt", user, isOpen: true); user.expect("2\u{A0}Lebensmittel", timeout: 20)
            case "offline":
                XCTAssertTrue(user.element("Foto angehängt").exists, "Ohne Netz ist das Foto weg")
                user.tap("Essen schätzen"); user.expect("Du, mit Foto", timeout: 20)
                XCTAssertEqual(sent(user).components(separatedBy: "Schätz dieses Essen").count, 2, "Der Vorschlag steht doppelt in der Frage")
                XCTAssertTrue(sent(user).contains("Bild /9j/"), "Das Foto kam beim zweiten Versuch nicht mit"); user.expect("geh früher ins Bett", timeout: 20)
            default: break
            }
        }
        seeHelpFirst()
    }

    /// Lehnt Claude ab, kann es um etwas Ernstes gehen, das die App nicht erkennt: In größter Schrift ist zuerst der Hinweis zu sehen, nicht die Fehlerkarte.
    private func seeHelpFirst() {
        let user = open("ablehnung", more: Self.largest)
        ask("Mein Kind hat Seidelbast genascht", user); user.expect("beantwortet diese Frage nicht", timeout: 20); user.settle(); user.photograph("riesig-ablehnung-hinweis", in: self)
        seeCall(user, "riesig-Ablehnung"); seeStart(user.element("Geht es dir nicht gut", in: .staticText), user, "riesig-Ablehnung")
    }

    /// Fotos gehen erst nach neuer Zustimmung mit.
    func testZustimmung() {
        let user = Bediener("einrichtung", options: Self.server("mahlzeit") + ["-umbruch", "-server-neu", "-zustimmung-ohne-fotos"])
        user.expect("Neu ist: Fotos"); user.settle(); user.photograph("foto-zustimmung", pages: 2, in: self)
    }

    /// Dieselbe Probe wie in „KIServer“. Sie schickt auch eine Frage mit Foto und eine Mahlzeit für den Korb.
    func testKanarie() { Bediener("kanarie").expectCleanCanary() }
}

/// Laborwörter, die Schätzseite und der Platz in jeder Schriftgröße, auch auf dem kleinen iPhone. Eigener Teil, zusammen mit `KIEssenTests` dauert es länger als eine Stunde.
@MainActor
final class KIEssenSeitenTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    // MARK: Laborwort

    /// Klingt die Beschreibung nach einem Laborwert, sagt die App es. „Trotzdem schätzen“ schickt Text und Foto.
    func testTrotzdemSchaetzen() {
        for (name, options) in [("", [String]()), ("riesig-", Self.largest)] {
            let user = holdLabWord(options), before = requests(user)
            user.photograph(name + "laborwort-gespraech", in: self); seeCall(user, name + "Laborwort"); XCTAssertFalse(sent(user).contains("Cholesterin"), "Ein Laborwert ging hinaus")
            let anyway = user.app.buttons["Trotzdem schätzen"].firstMatch, reason = user.element("klingt nach einem Laborwert")
            // Hier rollt nur die App: Wer nichts tut, muss sehen, warum nichts passiert und wie es weitergeht.
            if name.isEmpty {
                for part in [reason, anyway, user.app.buttons["Beschreibung ändern"].firstMatch] { seeWhole(part, user, "Laborwort") }
            } else {
                seeStart(reason, user, name + "Laborwort")
                XCTAssertTrue(user.creep(to: anyway), "„Trotzdem schätzen“ ist nicht zu erreichen"); user.photograph(name + "laborwort-knoepfe", in: self)
            }
            anyway.tap()
            XCTAssertTrue(anyway.waitForNonExistence(timeout: 15), "„Trotzdem schätzen“ wirkt nicht"); user.settle(); XCTAssertNotEqual(requests(user), before)
            XCTAssertTrue(sent(user).contains("Cholesterin 240"), "Der Text fehlt in der Anfrage"); XCTAssertEqual(pictures(user).count, 1, "Das Foto fehlt in der Anfrage")
        }
    }

    /// Nach „Beschreibung ändern“ zählt nur das Feld: Ein gelöschter Wert und ein entferntes Foto gehen nicht mehr hinaus.
    func testLaborwortGeaendert() {
        // Der Wert ist gelöscht, das Foto bleibt.
        var user = holdLabWord()
        change(user); field(user).typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: ", Cholesterin 240".count)); user.settle()
        XCTAssertTrue(typed(user).hasSuffix("Quark"), "Im Feld steht: \(typed(user))"); user.photograph("laborwort-geaendert", in: self)
        user.tap("Senden"); XCTAssertTrue(comes { self.sent(user).contains("Quark") }, "Der geänderte Text ging nicht hinaus")
        XCTAssertFalse(sent(user).contains("Cholesterin"), "Der gelöschte Wert ging hinaus"); XCTAssertEqual(pictures(user).count, 1, "Das Foto fehlt in der Anfrage")

        // Das Foto ist entfernt, der Wert bleibt: Beides bleibt hier, und „Trotzdem schätzen“ schickt nur den Text.
        user = holdLabWord()
        change(user); user.tap("Foto entfernen"); user.settle(); let before = requests(user)
        user.tap("Senden"); user.expect("Trotzdem schätzen", timeout: 15); user.settle(); XCTAssertEqual(requests(user), before, "Der Wert ging ungefragt hinaus")
        user.tap("Trotzdem schätzen"); XCTAssertTrue(comes { self.sent(user).contains("Cholesterin 240") }, "Der Text fehlt in der Anfrage")
        XCTAssertTrue(pictures(user).isEmpty, "Das entfernte Foto ging hinaus")
    }

    private func holdLabWord(_ options: [String] = []) -> Bediener {
        let user = open("fotoUnklar", more: ["-foto-probe", "teller"] + options)
        // Erst der Text: „Foto anhängen“ schließt die Tastatur. In sehr großer Schrift stehen die Vorschläge zum Foto nur ohne sie da.
        user.type("Quark, Cholesterin 240", into: field(user)); attach(user); user.tap("Essen schätzen"); user.expect("klingt nach einem Laborwert", timeout: 15); user.settle()
        return user
    }
    private func change(_ user: Bediener) {
        user.tap("Beschreibung ändern"); user.settle(); XCTAssertTrue(typed(user).contains("Cholesterin 240"), "Der Text ist weg"); user.expect("Foto angehängt")
        for title in ["Trotzdem schätzen", "Beschreibung ändern"] { XCTAssertFalse(user.app.buttons[title].exists, "„\(title)“ steht noch da, obwohl im Feld etwas wartet") }
    }
    private func comes(within timeout: TimeInterval = 20, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if condition() { return true }; Thread.sleep(forTimeInterval: 0.5) }
        return condition()
    }

    // MARK: Platz

    /// Korb, Foto, Tastatur: In jeder Schriftgröße bleiben Feld und 112 frei. Läuft auch auf dem kleinen iPhone.
    func testPlatz() {
        for (name, options) in [("", [String]()), ("gross-", Self.large), ("riesig-", Self.largest)] {
            let user = open("neueMengen", more: ["-foto-probe", "teller", "-rollzaehler"] + options), start = Date()
            // Ohne Notrufhinweis. Der ginge in großer Schrift dem Korb vor.
            ask("Ich hatte heute eine Banane und Eier", user)
            // Einmal kam die App hier auf dem kleinen iPhone nie zur Ruhe, 17 Wiederholungen danach schon. Beim nächsten Mal zeigen Zähler und Stichprobe (`uitests.sh`), was lief.
            guard Date().timeIntervalSince(start) < 60 else { XCTFail(name + "Die App kommt nicht zur Ruhe: \(user.app.descendants(matching: .any)["rollzaehler"].label)"); return }
            user.expect("3\u{A0}Lebensmittel", timeout: 20); user.settle(); user.photograph(name + "platz-korb", in: self); seeInput(user, name + "Korb")
            let check = user.app.buttons["Prüfen"].firstMatch
            XCTAssertTrue(check.isHittable && check.frame.height >= 43.5, name + "„Prüfen“ ist nicht zu erreichen")
            field(user).tap(); user.settle(); user.photograph(name + "platz-korb-tastatur", in: self); seeInput(user, name + "Korb mit Tastatur")
            attach(user); user.photograph(name + "platz-korb-foto", in: self); seeInput(user, name + "Korb und Foto")
            XCTAssertTrue(user.app.buttons["Foto entfernen"].isHittable, name + "Das Foto lässt sich nicht entfernen")
            field(user).tap(); user.settle(); user.photograph(name + "platz-korb-foto-tastatur", in: self); seeInput(user, name + "Korb, Foto und Tastatur")
            XCTAssertEqual(user.smallTargets(), [], name + "Zu kleine Knöpfe")
            guard name == "riesig-" else { continue }
            // Mit Notrufhinweis weicht der Korb. Seine Zeile im Gespräch führt trotzdem zur Prüfseite.
            user.app.buttons["Foto entfernen"].tap(); ask(Self.breakfast, user); user.settle()
            let line = user.app.descendants(matching: .any).matching(identifier: "korbzeile").firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 20) && user.scroll(to: line), "Die Zeile zum Korb ist nicht zu erreichen")
            user.photograph(name + "platz-korbzeile", in: self); line.tap(); XCTAssertTrue(user.app.buttons["Eintragen"].waitForExistence(timeout: 8), "Die Zeile öffnet die Prüfseite nicht"); user.settle(); user.photograph(name + "pruefseite", pages: 12, in: self)      // bis zu Mahlzeit und Uhrzeit, auch auf dem kleinen iPhone
        }
    }

    /// Die Schätzseite in größter Schrift, ein Laborwert, der dort nicht hinausgeht, und die Werte einer Schätzung.
    func testSchaetzseite() {
        func meal(_ user: Bediener) -> XCUIElement { user.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Beschreibung' AND elementType IN {49, 52}")).firstMatch }
        func open(_ options: [String]) -> Bediener { Bediener("schaetzung", options: Self.server("text") + ["-umbruch"] + options) }
        for (name, options) in [("gross-", Self.large), ("riesig-", Self.largest)] {
            let user = open(options)
            user.expect("Was hast du gegessen?"); user.settle(); user.photograph(name + "schaetzseite", pages: 4, in: self); seeCall(user, name + "Schätzseite")
        }
        var user = open([])
        user.expect("Was hast du gegessen?"); let before = requests(user)
        user.type("Haferflocken, mein Cholesterin ist 240", into: meal(user)); user.app.swipeUp(); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.element("klingt nach einem Laborwert").waitForExistence(timeout: 5) }
        user.expect("klingt nach einem Laborwert"); user.expect("auch dieser Wert"); user.settle(); user.photograph("schaetzseite-laborwert", in: self); XCTAssertEqual(requests(user), before, "Ein Laborwert ging hinaus")
        user.tap("Beschreibung ändern"); user.expect("Was hast du gegessen?"); XCTAssertEqual(meal(user).value as? String, "Haferflocken, mein Cholesterin ist 240", "Der Text ist weg")
        user.app.swipeUp(); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.element("klingt nach einem Laborwert").waitForExistence(timeout: 5) }
        user.tap("Trotzdem schätzen"); user.expect("Bergkäse", timeout: 20); XCTAssertNotEqual(requests(user), before, "„Trotzdem schätzen“ fragt nicht")
        user = open(Self.largest)
        user.expect("Was hast du gegessen?")
        user.type("Quark, Cholesterin 240", into: meal(user)); XCTAssertTrue(user.creep(to: user.app.buttons["Schätzen"].firstMatch), "„Schätzen“ ist mit Tastatur nicht zu erreichen"); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.element("klingt nach einem Laborwert").waitForExistence(timeout: 5) }
        user.expect("klingt nach einem Laborwert"); user.settle(); user.photograph("riesig-schaetzseite-laborwert", pages: 2, in: self); seeCall(user, "riesig-Laborwert")
        user = open([])
        user.expect("Was hast du gegessen?"); let unsent = requests(user)
        user.type("Haferflocken, mein Blutzucker ist 240", into: meal(user)); user.app.swipeUp(); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.element("Werte zu Blutzucker").waitForExistence(timeout: 5) }
        user.expect("Werte zu Blutzucker"); user.settle(); user.photograph("schaetzseite-blutzucker", in: self); XCTAssertEqual(requests(user), unsent, "Ein Blutzuckerwert ging hinaus")
        user = open([])
        user.expect("Was hast du gegessen?")
        user.type("Zwei Brötchen mit Bergkäse", into: meal(user)); user.app.swipeUp(); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.app.keyboards.firstMatch.waitForNonExistence(timeout: 5) }
        user.expect("Bergkäse", timeout: 20); user.settle(); user.photograph("schaetzseite-werte", in: self)
        user = Bediener("schaetzung", options: Self.server("haengt") + ["-umbruch"])
        user.expect("Was hast du gegessen?"); user.type("Zwei Brötchen mit Bergkäse", into: meal(user)); user.app.swipeUp(); user.tap(user.app.buttons["Schätzen"].firstMatch) { user.element("Schätzung läuft").waitForExistence(timeout: 5) }
        user.expect("Schätzung läuft"); user.photograph("schaetzseite-laeuft", in: self)
        user.tap("Zurück zur Beschreibung"); user.expect("Was hast du gegessen?"); XCTAssertEqual(meal(user).value as? String, "Zwei Brötchen mit Bergkäse", "Der Text ist weg")
    }

    /// Das Fotoblatt in großer Schrift: Weg und Hinweis sind zu erreichen.
    func testBlattGross() {
        for (name, options) in [("", [String]()), ("riesig-", Self.largest)] {
            let user = open("fotoLeer", more: ["-foto-probe", "teller"] + options)
            user.tap("Foto anhängen"); user.expect("alle Fotos verbraucht"); user.settle(); user.photograph(name + "platz-blatt", in: self)
            seeCall(user, name + "Fotoblatt", isHalf: name.isEmpty); user.tap("Von Hand eintragen"); user.expect("Essen eintragen", timeout: 15)
        }
    }
}

@MainActor
private extension XCTestCase {
    static var own: [String] { ["-eigene", "-zugriffgefragt"] }
    static var large: [String] { ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
    static var largest: [String] { ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
    static var breakfast: String { "Ich hatte Quarkbrot, Apfel und Nussmus" }

    static func server(_ fall: String) -> [String] { ["-server-nachgestellt", fall] }
    func open(_ fall: String, more: [String] = []) -> Bediener { Bediener("assistent", options: Self.server(fall) + ["-umbruch"] + more) }
    func field(_ user: Bediener) -> XCUIElement { user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch }
    func basket(_ user: Bediener) -> XCUIElement { user.app.descendants(matching: .any).matching(identifier: "korb").firstMatch }
    func check(_ user: Bediener) { user.app.buttons["Prüfen"].firstMatch.tap() }
    /// Was zuletzt an den nachgestellten Server ging. Von Bildern stehen nur Anfang und Länge darin.
    func sent(_ user: Bediener) -> String { user.element("Anfragen an den Server:").value as? String ?? "" }

    /// Länge jedes Bildes darin, an ihr sind zwei verschiedene zu unterscheiden.
    func pictures(_ user: Bediener) -> [String] { sent(user).components(separatedBy: "Bild /9j/ ").dropFirst().map { String($0.prefix { $0.isNumber }) } }
    func requests(_ user: Bediener) -> String { user.element("Anfragen an den Server:").label }
    func typed(_ user: Bediener) -> String { field(user).value as? String ?? "" }

    /// `isOpen`: Die Tastatur ist schon da.
    func ask(_ text: String, _ user: Bediener, isOpen: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let target = field(user)
        guard target.waitForExistence(timeout: 20) else { XCTFail("Das Eingabefeld fehlt", file: file, line: line); return }
        if isOpen { target.typeText(text) } else { user.type(text, into: target) }
        user.tap("Senden", file: file, line: line)
    }

    func attach(_ user: Bediener, file: StaticString = #filePath, line: UInt = #line) {
        user.tap("Foto anhängen", file: file, line: line); user.tap("Foto auswählen", file: file, line: line)
        user.expect("Foto angehängt", file: file, line: line); user.settle()
    }

    /// Steht das Essen auf der Seite Ernährung?
    func diary(shows food: String, _ name: String, environment: [String: String]? = nil) -> Bool {
        let page = Bediener("ernaehrung", options: Self.own, environment: environment)
        page.settle()
        let line = page.element(food), isThere = line.waitForExistence(timeout: 5) || page.scroll(to: line)
        if isThere { XCTAssertTrue(page.scroll(to: line), "Die Zeile im Tagebuch ist nicht zu erreichen"); XCTAssertTrue(page.element("kcal, geschätzt").exists, "Im Tagebuch steht nicht, dass die Werte geschätzt sind") }
        page.photograph("tagebuch-\(name)", in: self)
        return isThere
    }

    /// `isHalf`: Ein halbhohes Blatt verkleinert iOS selbst um gut vier Prozent, aus 44 Punkt werden 42.
    func seeCall(_ user: Bediener, _ place: String, isHalf: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let calls = user.app.descendants(matching: .any).matching(identifier: "notruf-fest").allElementsBoundByIndex
        XCTAssertTrue(calls.contains { $0.isHittable && min($0.frame.width, $0.frame.height) >= (isHalf ? 41.5 : 43.5) }, "\(place): Die feste 112 fehlt oder ist verdeckt: \(calls.map { "\($0.frame) \($0.isHittable)" })", file: file, line: line)
    }

    /// Oberer und unterer Rand des Gesprächs, zwischen Kopfleiste und Eingabe.
    private func visiblePart(_ user: Bediener) -> (top: CGFloat, bottom: CGFloat) {
        (user.app.navigationBars.firstMatch.frame.maxY, user.app.descendants(matching: .any)["eingabe"].firstMatch.frame.minY)
    }

    /// Ganz im Gespräch zu sehen, ohne zu rollen.
    func seeWhole(_ target: XCUIElement, _ user: Bediener, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        guard target.exists else { XCTFail("\(place): Es fehlt", file: file, line: line); return }
        let frame = target.frame, part = visiblePart(user)
        XCTAssertTrue(frame.minY >= part.top - 4 && frame.maxY <= part.bottom + 4, "\(place): „\(target.label)“ liegt außer Sicht: \(frame), zu sehen ist \(part)", file: file, line: line)
    }

    /// Der Anfang steht oben im Gespräch, ohne zu rollen. Für Text, der in größter Schrift nicht ganz passt.
    func seeStart(_ target: XCUIElement, _ user: Bediener, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        guard target.exists else { XCTFail("\(place): Es fehlt", file: file, line: line); return }
        let top = target.frame.minY, part = visiblePart(user)
        XCTAssertTrue(top >= part.top - 4 && top <= part.top + (part.bottom - part.top) / 3, "\(place): Der Anfang von „\(target.label)“ steht nicht oben: \(top), zu sehen ist \(part)", file: file, line: line)
    }

    func seeInput(_ user: Bediener, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        seeCall(user, place, file: file, line: line)
        XCTAssertTrue(field(user).isHittable, "\(place): Das Feld ist verdeckt", file: file, line: line)
        // Mindestens ein Stück Gespräch bleibt zu sehen.
        let top = user.app.navigationBars.firstMatch.frame.maxY, input = user.app.descendants(matching: .any)["eingabe"].firstMatch.frame.minY
        XCTAssertGreaterThan(input - top, 60, "\(place): Die Eingabe verdeckt das ganze Gespräch", file: file, line: line)
    }
}
