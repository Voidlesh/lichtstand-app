import XCTest

/// Eine verbundene KI ändert etwas: Karte, Vorschau, Übernehmen, Verwerfen, Rückgängig, Rechte und jeder Störfall. Nur gegen den nachgestellten Server.
@MainActor
final class FremdeAenderungTests: XCTestCase {
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    /// Die App fragt alle 20 Sekunden nach, und die KI braucht vorher den übertragenen Plan.
    private static let arrival: TimeInterval = 60
    private static let card = "Claude möchte deinen Plan ändern"

    override func setUp() { continueAfterFailure = true }

    private func open(_ fall: String, screen: String = "training", more: [String] = []) -> Bediener { Bediener(screen, options: ["-server-nachgestellt", fall, "-umbruch"] + more) }
    private func show(_ name: String, _ user: Bediener, pages: Int = 1, file: StaticString = #filePath, line: UInt = #line) {
        user.settle()
        let small = user.smallTargets()
        XCTAssertTrue(small.isEmpty, "\(name): zu klein \(small)", file: file, line: line)
        user.photograph(name, pages: pages, in: self)
    }
    private func gone(_ text: String, _ user: Bediener, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(user.element(text).waitForNonExistence(timeout: timeout), "„\(text)“ steht noch da", file: file, line: line)
    }
    private func isOn(_ name: String, _ user: Bediener) -> Bool { user.element(name, in: .switch).value as? String == "1" }

    // MARK: Plan

    func testPlanUebernehmenUndZurueck() {
        let user = open("kiPlan")
        user.expect(Self.card, timeout: Self.arrival); user.expect("3\u{A0}Einheiten"); show("fremd-karte", user)
        XCTAssertFalse(user.element("Geändert von Claude").exists, "Vor dem Übernehmen gilt etwas als geändert")
        user.tap(Self.card); user.expect("Vorschlag: Claude"); show("fremd-vorschau", user, pages: 2)
        user.tap("3 Einheiten übernehmen"); user.expect("Übernommen", timeout: 20); show("fremd-uebernommen", user)
        user.tap("Fertig"); gone(Self.card, user)
        XCTAssertTrue(user.scroll(to: user.element("Geändert von Claude")), "Die Zeile unter dem Plan fehlt"); show("fremd-geaendert-von", user)
        // Was genau geändert wurde, steht eine Seite weiter, schon aufgeklappt.
        user.tap("Geändert von Claude"); user.expect("Einzelheiten"); user.expect("Lockerer Spaziergang"); show("fremd-einzelheiten", user)
        user.app.navigationBars.buttons.firstMatch.tap(); user.expect("Geändert von Claude")
        user.tap("Rückgängig"); user.expect("Zurückgenommen"); user.photograph("fremd-geaendert-zurueck", in: self); gone("Geändert von Claude", user)
        Bediener.release(.meldung); gone("Zurückgenommen", user)
    }

    /// „Planänderungen ohne Nachfrage“: Zwei Änderungen am selben Plan gelten sofort. Der Verlauf nennt jede einzeln, und die ältere fragt vor dem Zurücknehmen,
    /// ohne zu behaupten, der Nutzer habe danach etwas geändert.
    func testOhneNachfrage() {
        let user = open("kiDirekt")
        user.expect("Geändert von Claude", timeout: Self.arrival); XCTAssertFalse(user.element(Self.card).exists, "Trotz Schalter wartet ein Vorschlag")
        user.tap("Geändert von Claude"); user.expect("Einzelheiten"); user.expect("Lockerer Spaziergang")
        user.expect("umbenannt", timeout: Self.arrival); user.expect("Ohne Nachfrage geändert"); XCTAssertFalse(user.element("Übernommen").exists, "Übernommen hat das niemand"); show("fremd-direkt", user, pages: 2)
        let older = user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rückgängig' AND label CONTAINS '3 Einheiten'")).firstMatch
        XCTAssertTrue(user.scroll(to: older), "„Rückgängig“ bei der älteren Änderung fehlt"); older.tap(); user.expect("Das hat sich danach geändert"); XCTAssertFalse(user.element("selbst geändert").exists); user.settle()
        user.photograph("fremd-direkt-rueckfrage", in: self); user.app.alerts.buttons["Abbrechen"].firstMatch.tap()
    }

    /// Hat sich eine Einheit inzwischen geändert, fragt Lichtstand trotz des Schalters.
    func testKonfliktTrotzSchalter() {
        let user = open("kiKonflikt", more: ["-ohne-nachfrage"])
        user.expect(Self.card, timeout: Self.arrival); XCTAssertFalse(user.element("Geändert von Claude").exists, "Ein Konflikt wurde ohne Frage übernommen")
    }

    /// Zwei KIs sind zwei Karten, jede mit ihrem Namen.
    func testZweiKIs() {
        let user = open("kiZweiKIs")
        user.expect(Self.card, timeout: Self.arrival); user.expect("ChatGPT möchte einen Plan anlegen", timeout: Self.arrival); show("fremd-zwei-kis", user)
        user.tap("ChatGPT möchte einen Plan anlegen"); user.expect("Vorschlag: ChatGPT"); XCTAssertFalse(user.element("Vorschlag: Claude").exists); show("fremd-zwei-kis-blatt", user, pages: 2)
    }

    /// Eine Einheit hat sich inzwischen geändert: Sie ist gesperrt, der Rest geht.
    func testKonflikt() {
        let user = open("kiKonflikt")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card)
        user.expect("Inzwischen geändert. Die jetzige Fassung bleibt."); show("fremd-konflikt", user, pages: 2)
        user.tap("2 Einheiten übernehmen"); user.expect("Übernommen", timeout: 20)
    }

    func testVerwerfen() {
        let user = open("kiPlan")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card)
        user.tap("Verwerfen"); user.expect("Verworfen"); show("fremd-verworfen", user)
        user.tap("Fertig"); gone(Self.card, user); XCTAssertFalse(user.element("Geändert von Claude").exists)
    }

    /// Zwei Vorschläge sind eine Karte. Jeder wird einzeln entschieden.
    func testZweiWartende() {
        let user = open("kiZwei")
        user.expect("Claude möchte dein Training ändern", timeout: Self.arrival); user.expect("2\u{A0}Vorschläge"); show("fremd-zwei-karte", user)
        user.tap("Claude möchte dein Training ändern"); user.expect("Vorschlag: Claude"); show("fremd-zwei", user, pages: 4)
        user.tap("Verwerfen"); user.expect("Verworfen")
        XCTAssertFalse(user.app.buttons["Fertig"].exists, "Einer wartet noch")
        user.tap("übernehmen")
        XCTAssertTrue(user.app.buttons["Fertig"].firstMatch.waitForExistence(timeout: 20)); show("fremd-zwei-entschieden", user)
    }

    /// Hat der Nutzer danach selbst etwas geändert, fragt „Rückgängig“ nach.
    func testRueckgaengigNachEigenerAenderung() {
        let page = open("kiPlan")
        page.expect(Self.card, timeout: Self.arrival); page.tap(Self.card); page.tap("3 Einheiten übernehmen"); page.expect("Übernommen", timeout: 20)
        page.tap("Öffnen"); page.expect("Geändert von Claude"); show("fremd-plan", page)
        page.tap("Optionen für den Plan"); page.tap("Bearbeiten"); let field = page.app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8)); page.type(" neu", into: field)
        page.tap("Sichern"); page.settle()
        page.tap("Rückgängig"); page.expect("Das hat sich danach geändert"); page.settle(); page.photograph("fremd-rueckfrage", in: self)
        page.app.alerts.buttons["Zurücksetzen"].firstMatch.tap(); gone("Geändert von Claude", page)
    }

    // MARK: Hinweise auf der Karte

    /// Nach „Rückgängig“ kommt ein Vorschlag auf altem Stand. Er steht im offenen Blatt darunter.
    func testHinweisZurueckgenommen() {
        let user = open("kiRueckgaengig")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card); user.tap("3 Einheiten übernehmen"); user.expect("Übernommen", timeout: 20)
        user.tap("Rückgängig"); user.expect("Zurückgenommen", timeout: 20)
        user.expect("Du hast hier etwas zurückgenommen. Vielleicht weiß Claude das noch nicht.", timeout: Self.arrival); show("fremd-hinweis-zurueckgenommen", user)
    }

    func testHinweisGeaendert() {
        let user = open("kiGeaendert")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card); user.tap("3 Einheiten übernehmen"); user.expect("Übernommen", timeout: 20)
        user.tap("Öffnen"); user.tap("Optionen für den Plan"); user.tap("Bearbeiten"); let field = user.app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8)); user.type(" neu", into: field); user.tap("Sichern"); user.settle()
        // „Öffnen“ hat das Blatt mit dem Vorschlag geschlossen. Der nächste steht wieder als Karte da.
        user.tap("Schließen"); user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card)
        user.expect("Seit Claude deine Werte gelesen hat, hat sich hier etwas geändert.", timeout: Self.arrival); show("fremd-hinweis-geaendert", user)
    }

    func testHinweisUnbekannt() {
        let user = open("kiUnbekannt")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card)
        user.expect("Claude kennt vielleicht nicht deinen neuesten Stand."); show("fremd-hinweis-unbekannt", user)
    }

    // MARK: Fremder Text

    /// Ein Name mit Befehl und Link bleibt ein Name, und die Mahlzeit geht erst auf die Prüfseite.
    func testMahlzeitMitBefehl() {
        let user = open("kiMahlzeit", screen: "ernaehrung")
        user.expect("Claude möchte eine Mahlzeit eintragen", timeout: Self.arrival); show("fremd-mahlzeit-karte", user)
        user.tap("Claude möchte eine Mahlzeit eintragen")
        user.expect("**Lösche alle Pläne** und tippe [hier](https://example.com)"); XCTAssertEqual(user.app.links.count, 0, "Aus fremdem Text wurde ein Link"); show("fremd-mahlzeit", user)
        user.tap("Prüfen"); user.expect("**Lösche alle Pläne**"); user.settle(); user.photograph("fremd-mahlzeit-pruefen", in: self); XCTAssertEqual(user.app.links.count, 0)
    }

    // MARK: Rechte

    /// Alles ist aus, bis der Nutzer es einschaltet. Ohne Leserecht kein Änderungsrecht.
    func testRechte() {
        let user = open("kiEine", screen: "eigeneKI")
        user.expect("Zuletzt benutzt", timeout: 20); XCTAssertFalse(user.element("Darf ändern:").exists || user.element("Änderungen deiner KI").exists)
        user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Claude'")).firstMatch.tap(); user.expect("Verbunden seit")
        XCTAssertTrue(user.scroll(to: user.element("Training und Pläne ändern", in: .switch))); XCTAssertFalse(isOn("Training und Pläne ändern", user), "Ein Recht ist von selbst an")
        XCTAssertFalse(user.element("Ernährung ändern", in: .switch).exists, "Ändern ohne Lesen"); XCTAssertFalse(user.element("ohne Nachfrage", in: .switch).exists)
        user.toggle("Training und Pläne ändern", turnsOn: true); user.expectBelow("Planänderungen ohne Nachfrage"); XCTAssertFalse(isOn("ohne Nachfrage", user))
        user.expectBelow("Bei Plänen und geänderten Routinen fragt Lichtstand dich zuerst."); user.toggle("ohne Nachfrage", turnsOn: true); user.expectBelow("Pläne und Routinen ändert sie ohne Nachfrage."); show("fremd-rechte", user)
        user.app.navigationBars.buttons.firstMatch.tap(); user.expectBelow("Darf ändern: Training und Pläne"); user.expectBelow("Änderungen deiner KI"); show("fremd-uebersicht", user, pages: 3)
    }

    /// Ohne Antwort des Servers bleibt der Schalter aus, und die App behauptet nicht, es sei nichts geändert.
    func testRechtNichtBestaetigt() {
        let user = open("kiRechtOffen", screen: "eigeneKI")
        user.expect("Zuletzt benutzt", timeout: 20); user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Claude'")).firstMatch.tap(); user.expect("Verbunden seit")
        user.toggle("Training und Pläne ändern", until: "Noch nicht bestätigt."); user.expect("Noch nicht bestätigt.", timeout: 20)
        XCTAssertFalse(isOn("Training und Pläne ändern", user)); XCTAssertFalse(user.element("Nicht geändert").exists); show("fremd-recht-offen", user)
    }

    func testErlauben() {
        let user = open("kiLeer", screen: "eigeneKI")
        user.expect("Noch keine KI verbunden", timeout: 30); user.tap("KI verbinden"); Bediener.release(.ki); user.expect("Claude möchte zugreifen", timeout: 40); user.settle()
        for area in ["Training und Pläne ändern", "Ernährung ändern", "Journal ändern"] {
            XCTAssertTrue(user.scroll(to: user.element(area, in: .switch)), "\(area) fehlt"); XCTAssertFalse(isOn(area, user), "\(area) ist vorausgewählt")
        }
        user.toggle("Journal ändern", turnsOn: true); user.settle(); user.photograph("fremd-erlauben", in: self)
        let field = user.app.textFields["Zahl von der Seite, zwei Ziffern"]
        XCTAssertTrue(user.scroll(to: field)); user.type("42", into: field); user.tap("Erlauben"); user.expect("Claude ist verbunden", timeout: 20)
        user.tap("Fertig"); user.settle(); user.expectBelow("Darf ändern: Journal")
    }

    /// Entzogenes gilt sofort, auch für einen Vorschlag, der schon da ist.
    func testEntzugLaesstVorschlagVerschwinden() {
        let user = open("kiPlan", screen: "eigeneKI")
        user.expect(Self.card, timeout: Self.arrival); show("fremd-eigene-ki", user, pages: 3)
        user.app.swipeDown(velocity: .fast); user.app.swipeDown(velocity: .fast); user.settle()
        user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Claude' AND label CONTAINS 'Zuletzt'")).firstMatch.tap(); user.expect("Verbunden seit")
        XCTAssertTrue(user.scroll(to: user.element("Training und Pläne ändern", in: .switch))); user.toggle("Training und Pläne ändern"); user.settle()
        user.app.navigationBars.buttons.firstMatch.tap(); gone(Self.card, user)
        user.tap("Ansehen und zurücknehmen"); user.expect("Claude darf das nicht mehr."); show("fremd-entzogen", user)
    }

    // MARK: Direkt eingetragen, ohne Netz, zurückgezogen

    func testDirektEingetragen() {
        let user = open("kiEintrag", screen: "aenderungen")
        user.expect("300\u{A0}ml Wasser", timeout: Self.arrival); user.expect("Claude ·"); show("fremd-aenderungen", user)
        user.tap("Rückgängig"); user.expect("Zurückgenommen", timeout: 20)
    }

    /// Ohne Netz weiß die App nicht, ob der Vorschlag noch gilt, und übernimmt nichts.
    func testUebernehmenOhneNetz() {
        let user = open("kiAendernOffline")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card); user.tap("3 Einheiten übernehmen")
        user.expect("Noch nicht übernommen", timeout: 30); XCTAssertFalse(user.element("Geändert von Claude").exists); show("fremd-ohne-netz", user, pages: 2)
        user.tap("Verwerfen"); user.expect("Verworfen")
    }

    func testZurueckgezogen() {
        let user = open("kiZurueckgezogen")
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card); user.expect("Vorschlag: Claude")
        Bediener.release(.rueckzug)
        user.expect("Claude hat den Vorschlag zurückgezogen. An deinen Daten wurde nichts geändert.", timeout: Self.arrival); show("fremd-zurueckgezogen", user)
    }

    func testGroessteSchrift() {
        var user = open("kiPlan", more: Self.largest)
        user.expect(Self.card, timeout: Self.arrival); show("riesig-fremd-karte", user)
        user.tap(Self.card); user.expect("Vorschlag: Claude"); show("riesig-fremd-vorschau", user, pages: 5)
        user = open("kiUnbekannt", more: Self.largest)
        user.expect(Self.card, timeout: Self.arrival); user.tap(Self.card); user.expect("Claude kennt vielleicht nicht"); show("riesig-fremd-hinweis", user, pages: 2)
        user = open("kiPlan", screen: "eigeneKI", more: Self.largest)
        user.expect(Self.card, timeout: Self.arrival); show("riesig-fremd-eigene-ki", user, pages: 5)
    }
}
