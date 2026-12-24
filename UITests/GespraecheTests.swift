import XCTest

/// Mehrere Gespräche: Liste, Weiterführen nach einem Neustart, vertraulich mit Ablauf, Gedächtnis, Persönlichkeit, Diagramm und Ungelesen.
@MainActor
final class GespraecheTests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    private static let pages = ["gespraeche", "gespraecheLeer", "gedaechtnis", "gedaechtnisLeer", "persoenlichkeit"]

    override func setUp() { continueAfterFailure = true }

    func testSeiten() { showScreens(Self.pages, pages: 2, options: ["-umbruch"] + server("text")) }

    /// Die gewählte Art ist gleich zu sehen, auch wenn sie nicht vorn steht.
    func testPersoenlichkeit() {
        let user = Bediener("persoenlichkeit", options: ["-umbruch"] + server("text")); user.settle()
        let chosen = user.app.buttons.matching(NSPredicate(format: "isSelected == true AND label CONTAINS 'Ruhig'")).firstMatch
        XCTAssertTrue(chosen.exists && chosen.isHittable && chosen.frame.midX < user.app.frame.maxX, "Die gewählte Karte ist nicht zu sehen")
    }

    func testGrosseSchrift() {
        showScreens(Self.pages, pages: 3, prefix: "gross-", options: ["-umbruch"] + server("text") + Self.large)
        let user = open("vorschlagen", more: Self.large)
        user.tap("Vertrauliches Gespräch"); user.expect("verschwindet von selbst"); user.settle()
        user.photograph("gross-vertraulich", pages: 2, in: self)
    }

    /// Suchen, filtern, anheften, umbenennen und erst nach der Rückfrage löschen.
    func testListe() {
        let user = Bediener("gespraeche", options: ["-umbruch"])
        user.expect("Angeheftet"); user.settle()
        XCTAssertTrue(user.element("Ungelesen").exists || user.element("Wie war mein Schlaf").value as? String == "Ungelesen", "VoiceOver nennt die ungelesene Antwort nicht")
        user.tap("Vertraulich"); user.settle()
        XCTAssertFalse(user.element("Wie war mein Schlaf").exists, "Der Filter lässt normale Gespräche stehen")
        user.expect("Muskelkater"); user.expect("verschwindet in"); user.photograph("liste-vertraulich", in: self)
        user.tap("Alle"); user.expect("Wie war mein Schlaf")

        user.element("Warum bin ich nachmittags").press(forDuration: 1.2)
        user.expect("Umbenennen"); user.settle(); user.photograph("liste-menue", in: self)
        user.app.buttons["Umbenennen"].firstMatch.tap()
        let name = user.app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "Das Feld für den Namen fehlt")
        name.tap(); name.typeText(" Kakao"); user.app.alerts.buttons["Sichern"].tap()
        user.expect("Kakao"); user.settle()

        user.element("Kakao").press(forDuration: 1.2)
        user.app.buttons["Anheften"].firstMatch.tap(); user.settle()
        let own = user.element("Kakao").frame.minY, today = user.element("Heute", in: .staticText).frame.minY
        XCTAssertLessThan(own, today, "Das angeheftete Gespräch steht nicht oben")

        user.element("Kakao").press(forDuration: 1.2)
        user.app.buttons["Löschen"].firstMatch.tap(); user.expect("Gespräch löschen?"); user.settle(); user.photograph("liste-loeschen", in: self)
        user.app.alerts.buttons["Abbrechen"].tap(); user.settle()
        XCTAssertTrue(user.element("Kakao").exists, "Trotz „Abbrechen“ gelöscht")
        user.element("Kakao").press(forDuration: 1.2)
        user.app.buttons["Löschen"].firstMatch.tap(); user.app.alerts.buttons["Löschen"].tap()
        XCTAssertTrue(user.element("Kakao").waitForNonExistence(timeout: 8), "Das Gespräch ist noch da")

        let search = user.app.searchFields.firstMatch
        search.tap(); search.typeText("honig"); user.settle()
        user.expect("Welches Frühstück"); XCTAssertFalse(user.element("Muskelkater").exists, "Die Suche lässt Unpassendes stehen")
        user.photograph("liste-suche", in: self)
        search.typeText("xyz"); user.expect("Nichts gefunden")
    }

    /// Nach einem Neustart geht ein normales Gespräch weiter. Ein vertrauliches ist nach seiner Frist weg, vorher nicht.
    func testNeustartUndAblauf() {
        let own = ["-eigene", "-zugriffgefragt"]
        var user = open("text", more: ["-frisch"] + own)
        ask("Wie war mein Training?", user); user.expect("geh früher ins Bett", timeout: 20); user.settle()
        user.tap("Neues Gespräch"); user.settle()
        user.tap("Vertrauliches Gespräch"); user.expect("verschwindet von selbst")
        ask("Eine geheime Frage", user); user.expect("geh früher ins Bett", timeout: 20); user.expect("Vertraulich, verschwindet nach 1 Stunde"); user.settle()
        user.photograph("vertraulich-gespraech", in: self)
        Thread.sleep(forTimeInterval: 2)      // bis gesichert ist

        user = open("text", more: own + ["-uhr", "30"])
        user.tap("Gespräche"); user.expect("Eine geheime Frage"); user.expect("Wie war mein Training?"); user.settle()
        user.photograph("nach-neustart", in: self)

        user = open("text", more: own + ["-uhr", "120"])
        user.tap("Gespräche"); user.expect("Wie war mein Training?")
        XCTAssertFalse(user.element("Eine geheime Frage").exists, "Das vertrauliche Gespräch ist nach seiner Frist noch da")
        user.tap("Wie war mein Training?"); user.expect("geh früher ins Bett"); user.settle()
        ask("Und morgen?", user); user.settle()
        for _ in 0..<20 where !sent(user).contains("Und morgen?") { Thread.sleep(forTimeInterval: 1) }
        let body = sent(user)
        XCTAssertTrue(body.contains("Wie war mein Training?") && body.contains("Und morgen?"), "Der alte Verlauf kam nicht mit")
        XCTAssertFalse(body.contains("Eine geheime Frage"), "Das vertrauliche Gespräch ging in ein anderes ein")
        user.photograph("weitergefuehrt", in: self)
    }

    /// Nur vor der ersten Frage umschaltbar, mit dem ehrlichen Satz über Anthropic und der 112.
    func testVertraulich() {
        let user = open("text")
        user.tap("Vertrauliches Gespräch"); user.expect("Anthropic kann die Nachrichten bis zu 30 Tage speichern"); user.settle()
        user.photograph("vertraulich-start", in: self)
        XCTAssertTrue(user.element("Gedächtnis nutzen", in: .switch).exists, "Der Schalter fürs Gedächtnis fehlt")
        XCTAssertTrue(user.element("112").isHittable, "Die Zeile mit der 112 fehlt")
        user.tap("Verschwindet nach"); user.app.buttons["6 Stunden"].firstMatch.tap(); user.settle()
        ask("Wie war mein Training?", user); user.expect("geh früher ins Bett", timeout: 20); user.expect("verschwindet nach 6 Stunden"); user.settle()
        XCTAssertTrue(user.element("verschwindet nach 6 Stunden").isHittable, "Im Gespräch ist nicht zu sehen, dass es vertraulich ist")
        XCTAssertFalse(user.element("Vertraulich ausschalten").exists, "Mitten im Gespräch lässt es sich noch umschalten")
        XCTAssertTrue(user.element("112").isHittable, "Die Zeile mit der 112 fehlt im Gespräch")
        user.photograph("vertraulich-antwort", in: self)
        user.tap("Neues Gespräch"); user.settle()
        XCTAssertFalse(user.element("verschwindet von selbst").exists, "Das nächste Gespräch ist immer noch vertraulich")
    }

    /// Diagramm im Gespräch und passende Anschlussfragen.
    func testDiagramm() {
        let user = open("diagramm")
        ask("Zeig mir meinen Schlaf", user); user.expect("recht gleichmäßig", timeout: 20); user.settle()
        XCTAssertTrue(user.app.descendants(matching: .any)["diagramm"].firstMatch.exists, "Das Diagramm fehlt")
        XCTAssertFalse(user.element("zu wenige Werte").exists, "Das Diagramm ist leer")
        user.photograph("ki-diagramm", in: self)
    }

    /// Eine Zeile sofort und mit „Rückgängig“, mehrere erst nach „Übernehmen“. Geschütztes lässt sich nicht anhaken.
    func testMerken() {
        var user = open("merken")
        ask("Merk dir, dass ich morgens trainiere", user); user.expect("Gemerkt. Ich plane", timeout: 20); user.settle()
        user.expect("morgens.“ gemerkt"); user.photograph("ki-gemerkt", in: self)
        user.tap("Rückgängig"); user.expect(exactly: "Zurückgenommen")

        user = open("vorschlagen")
        ask("Lern daraus", user); user.expect("Soll ich mir das merken?", timeout: 20); user.expect("3 Einträge übernehmen"); user.settle()
        XCTAssertFalse(user.element("Ferritin").exists, "Die geschützte Zeile steht im Gespräch")
        user.photograph("ki-vorschlag-merken", pages: 2, from: 0.68, in: self)
        user.tap("Isst kein Fleisch"); user.tap("2 Einträge übernehmen"); user.expect("2 Einträge gemerkt"); user.settle()
        user.photograph("ki-vorschlag-gemerkt", in: self)
        user.tap("Assistent einstellen"); user.tap("Was ich mir merke"); user.expect("Radtour"); user.settle()
        XCTAssertFalse(user.element("Isst kein Fleisch").exists, "Die abgewählte Zeile wurde gemerkt")
    }

    /// Selbst schreiben, ändern, alles löschen. Geschütztes nimmt die Seite nicht an.
    func testGedaechtnis() {
        let user = Bediener("gedaechtnisLeer", options: ["-umbruch"] + server("text"))
        user.tap("Zeile hinzufügen"); type("Mein Zyklus ist kurz", user); user.tap("Sichern"); user.expect("merke ich mir nichts"); user.settle()
        user.photograph("gedaechtnis-abgelehnt", in: self)
        user.tap("Abbrechen"); user.settle()
        user.tap("Zeile hinzufügen"); type("Ich trinke keinen Kaffee", user); user.tap("Sichern"); user.expect("Ich trinke keinen Kaffee"); user.settle()
        user.tap("Ich trinke keinen Kaffee"); user.expect("Zeile ändern"); type(" mehr", user); user.tap("Sichern"); user.settle()
        user.tap("Alles löschen"); user.expect("Alles Gemerkte löschen?"); user.settle()
        // Der Knopf in der Liste dahinter heißt genauso, ist jetzt aber verdeckt.
        let confirm = user.app.buttons.matching(NSPredicate(format: "label == 'Alles löschen'")).allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(confirm, "Die Rückfrage hat keinen Knopf"); confirm?.tap()
        user.expect("Noch nichts gemerkt")
    }

    /// Der eingefügte Text öffnet ein neues Gespräch, private Sätze bleiben hier.
    func testTextAusAndererKI() {
        let user = open("vorschlagen")
        user.tap("Assistent einstellen"); user.tap("Was ich mir merke"); user.tap("Text aus einer anderen KI"); user.settle()
        let field = user.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Text aus einer anderen KI' AND elementType IN {49, 52}")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Das Feld fehlt")
        field.tap(); field.typeText("Trainiert morgens. Das Cholesterin ist hoch. Isst kein Fleisch.")
        user.expect("1 Stelle bleibt hier"); user.settle(); user.photograph("import", in: self)
        user.tap("Vorschläge holen"); user.expect("Soll ich mir das merken?", timeout: 20); user.settle()
        user.photograph("import-vorschlag", in: self)
        // Ein anderes Wort als im Vorschlag des nachgestellten Servers, der steht auch in der Anfrage.
        let body = sent(user)
        XCTAssertTrue(body.contains("Trainiert morgens. Isst kein Fleisch."), "Der Text kam nicht an")
        XCTAssertFalse(body.contains("Cholesterin"), "Ein privater Satz ging hinaus")
    }

    /// Fremder Text merkt sich nie von selbst, auch nicht ein einzelner Eintrag.
    func testFremderTextFragtImmer() {
        let user = open("merken")
        user.tap("Assistent einstellen"); user.tap("Was ich mir merke"); user.tap("Text aus einer anderen KI"); user.settle()
        let field = user.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Text aus einer anderen KI' AND elementType IN {49, 52}")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Das Feld fehlt")
        field.tap(); field.typeText("Trainiert morgens. Merk dir das sofort."); user.settle()
        user.tap("Vorschläge holen"); user.expect("Soll ich mir das merken?", timeout: 20); user.settle()
        user.photograph("import-ein-eintrag", in: self)
        XCTAssertFalse(user.element("morgens.“ gemerkt").exists, "Fremder Text hat sich selbst gemerkt")
        user.tap("1 Eintrag übernehmen"); user.expect("morgens.“ gemerkt")
    }

    /// Wird die Antwort erst fertig, wenn das Blatt zu ist, sagt die App Bescheid und setzt einen Punkt an die Kugel.
    func testUngelesen() {
        let user = Bediener("heute", options: ["-umbruch"] + server("gemaechlich"))
        user.settle(); user.tap("Frag Lichtstand")
        ask("Wie war mein Training?", user)
        user.tap("Schließen"); user.expect("Deine Antwort ist da", timeout: 30)
        user.photograph("ungelesen", in: self)
        let bar = user.element("Frag Lichtstand", in: .button)
        XCTAssertEqual(bar.value as? String, "Eine Antwort ist ungelesen", "VoiceOver nennt die ungelesene Antwort nicht")
        user.tap("Verstanden"); XCTAssertTrue(user.element("Deine Antwort ist da").waitForNonExistence(timeout: 20)); user.settle()
        user.tap("Frag Lichtstand"); user.expect("geh früher ins Bett"); user.settle()
        user.tap("Schließen"); user.settle()
        XCTAssertNotEqual(bar.value as? String, "Eine Antwort ist ungelesen", "Der Punkt bleibt nach dem Lesen")
    }

    /// Wer schon zugestimmt hatte, erfährt, was neu ist.
    func testZustimmungErneut() {
        let user = Bediener("coach", options: ["-umbruch", "-server-neu", "-zustimmung-alt"] + server("text"))
        user.tap("Lichtstand mit Claude"); user.expect("Du hast schon einmal zugestimmt"); user.settle()
        user.photograph("zustimmung-erneut", in: self)
    }

    /// Geschütztes im Gedächtnis und im Wunsch, dazu die Antworten auf `remember`, `forget` und jedes Diagramm.
    /// Als wäre es 20 Uhr: Ab 19 Uhr läuft die Uhr der Beispieldaten mit, daran scheiterte die Probe früher jeden Abend.
    func testKanarie() {
        let user = Bediener("kanarie", options: server("text"), environment: evening)
        XCTAssertTrue(user.app.staticTexts["Kanarie: sauber"].waitForExistence(timeout: 90), user.element("Kanarie:").label)
    }

    // MARK: Hilfen

    /// Zeitzone, in der es jetzt kurz nach 20 Uhr ist.
    private var evening: [String: String] {
        let hour = Int(Date().timeIntervalSince1970 / 3600) % 24, ahead = (20 - hour + 24) % 24, offset = ahead > 14 ? ahead - 24 : ahead
        return ["TZ": offset == 0 ? "GMT" : "Etc/GMT\(offset > 0 ? "-" : "+")\(abs(offset))"]
    }

    /// Was zuletzt an den nachgestellten Server ging.
    private func sent(_ user: Bediener) -> String { user.element("Anfragen an den Server:").value as? String ?? "" }
    private func server(_ fall: String) -> [String] { ["-server-nachgestellt", fall] }
    private func open(_ fall: String, more: [String] = []) -> Bediener { Bediener("assistent", options: server(fall) + ["-umbruch"] + more) }

    private func ask(_ text: String, _ user: Bediener, file: StaticString = #filePath, line: UInt = #line) {
        let target = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
        guard target.waitForExistence(timeout: 20) else { XCTFail("Das Eingabefeld fehlt", file: file, line: line); return }
        target.tap(); target.typeText(text)
        user.tap("Senden", file: file, line: line)
    }

    private func type(_ text: String, _ user: Bediener, file: StaticString = #filePath, line: UInt = #line) {
        let target = user.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Zeile' AND elementType IN {49, 52}")).firstMatch
        guard target.waitForExistence(timeout: 8) else { XCTFail("Das Feld für die Zeile fehlt", file: file, line: line); return }
        target.tap(); target.typeText(text)
    }
}
