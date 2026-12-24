import XCTest

/// Laborwerte: Bilder aller Seiten und die Wege zum Eintragen.
@MainActor
final class LaborTests: XCTestCase {
    private let pages = ["labor", "laborwert", "laborwechsel", "blutalter", "laborEintrag", "laborlang", "laborpunkt", "laborgeburt"]

    override func setUp() { continueAfterFailure = false }

    func testSeiten() {
        showScreens(pages, pages: 4)
        showScreens(["koerper"], pages: 4, prefix: "labor-")
    }

    func testGrosseSchrift() {
        showScreens(pages + ["koerper"], pages: 3, prefix: "labor-gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    func testAusserhalb() {
        let user = Bediener("labor")
        user.settle()
        user.tap("Außerhalb")
        user.expect("Vitamin D")
        user.photograph("labor-ausserhalb", in: self)
    }

    /// Auffällige Laborwerte ändern nichts am Text für ein Sprachmodell.
    func testKanarie() {
        Bediener("kanarie").expect("Kanarie: sauber", timeout: 40)
    }

    func testLeer() {
        let user = start()
        user.tap("Blutwerte aus deinem Befund")
        user.expect("Noch keine Laborwerte")
        user.photograph("labor-leer", in: self)
    }

    /// Eintragen mit Bereich und vertauschter Einheit, sichern, neu starten: Der Wert ist noch da. Dann Bereich übernehmen und ändern.
    func testBefundEintragen() {
        var user = start()
        openSheet(user)
        enter("ldl", "128", search: "LDL", user)
        user.photograph("labor-tastatur", in: self)
        // „Nächstes Feld“ geht Wert, „von“, „bis“.
        user.tap("Nächstes Feld"); user.tap("Nächstes Feld")
        user.app.typeText("116")
        XCTAssertEqual(user.app.textFields["labor-ldl-bis"].value as? String, "116")
        user.tap("Fertig")
        user.expect("Über dem Bereich")
        clearSearch(user)
        enter("cholesterol", "5,1", search: "Gesamtchol", user)
        user.tap("Fertig")
        user.expect("Ist das in mmol/l?")
        user.photograph("labor-einheit", in: self)
        user.tap("mmol/l nehmen")
        user.tap("Sichern")
        user.tap("Ja, heute sichern")
        user.expect("Laborwerte")
        user = restart()
        user.open(tab: "Biologie")
        user.tap("Zuletzt am")
        user.expect("Über dem Bereich")
        user.expect("5,1 mmol/l")
        user.photograph("labor-gesichert", in: self)

        // Der Bereich kommt erst auf Wunsch.
        user.tap("Befund eintragen")
        user.tap("Bereiche vom")
        type("130", into: "labor-ldl", user)
        user.tap("Fertig")
        user.expect("Passt er noch?")
        XCTAssertEqual(user.app.textFields["labor-ldl-bis"].value as? String, "116")
        user.photograph("labor-uebernommen", in: self)
        user.tap("Abbrechen")
        user.tap("Verwerfen")

        // Eintrag ändern.
        user.tap("LDL-Cholesterin")
        user.tap("128 mg/dl")
        let field = user.app.textFields["labor-ldl"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "5")
        user.photograph("labor-aendern", in: self)
        user.tap("Sichern")
        user.expect("125 mg/dl")
    }

    /// Drei von neun Werten: Die Karte nennt, was fehlt, und öffnet genau diese Felder.
    func testFehlende() {
        let user = start()
        openSheet(user)
        enter("albumin", "45", search: "Albumin", user)
        user.tap("Fertig")
        clearSearch(user)
        enter("mcv", "90", search: "MCV", user)
        user.tap("Fertig")
        user.tap("Sichern")
        user.tap("Ja, heute sichern")
        user.tap("Zuletzt am")
        user.expect("2 von 9")
        user.tap("Außerhalb")
        user.expect("Noch nichts zu vergleichen")
        user.photograph("labor-ausserhalb-ohne", in: self)
        user.tap("Alle")
        user.tap("Fehlende eintragen")
        user.expect("Fehlende")
        user.photograph("labor-fehlende", in: self)
        type("0,9", into: "labor-creatinine", user)
        user.tap("Sichern")
        user.expect("3 von 9")
    }

    func testUnmoeglicherWert() {
        let user = start()
        openSheet(user)
        enter("hemoglobin", "900", search: "Hämoglobin", user)
        user.tap("Fertig")
        user.expect("Das kann nicht stimmen")
        XCTAssertFalse(user.app.navigationBars.buttons["Sichern (1)"].isEnabled, "Sichern ist trotz unmöglichem Wert frei")
        user.photograph("labor-unmoeglich", in: self)
        // Liegt die Zeile außerhalb des Filters, führt ein Knopf zu ihr.
        clearSearch(user)
        user.tap("Weiße Blutkörperchen")
        user.expect("prüfen")
        user.photograph("labor-pruefen", in: self)
    }

    /// „<10“ bei einem Bereich bis 5 lässt sich nicht einordnen.
    func testNichtEindeutig() {
        let user = start()
        openSheet(user)
        enter("crp", "10", search: "CRP", user)
        user.tap("kleiner als")
        type("5", into: "labor-crp-bis", user)
        user.tap("Fertig")
        user.expect("Nicht eindeutig")
        user.photograph("labor-nicht-eindeutig", in: self)
    }

    func testEigenerWert() {
        let user = start()
        openSheet(user)
        search("Kupfer", user)
        user.tap("als eigenen Wert anlegen")
        type("µg/dl", into: "labor-neu-einheit", user)
        user.photograph("labor-neuer-wert", in: self)
        user.tap("Anlegen")
        let field = user.app.textFields.matching(NSPredicate(format: "label == %@", "Kupfer")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Der neue Wert fehlt in der Liste")
        field.tap(); field.typeText("98")
        user.tap("Sichern")
        user.tap("Ja, heute sichern")
        user.tap("Zuletzt am")
        user.tap("Kupfer")
        user.expect("98 µg/dl")
        user.photograph("labor-eigener", in: self)
        user.app.navigationBars.buttons["Mehr"].tap()
        user.tap("Umbenennen")
        let name = user.app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        name.typeText(" im Serum")
        user.tap("Sichern")
        XCTAssertTrue(user.app.navigationBars["Kupfer im Serum"].waitForExistence(timeout: 8), "Umbenennen hat nicht gewirkt")
        user.app.navigationBars.buttons["Mehr"].tap()
        user.tap("Wert löschen")
        user.tap("Löschen")
        user.expect("Noch keine Laborwerte")
    }

    // MARK: Hilfen

    /// Neu installiert, ohne Beispieldaten, auf der Seite Biologie.
    private func start() -> Bediener {
        let user = Bediener()
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        user.open(tab: "Biologie")
        return user
    }

    /// Zweiter Start ohne `-frisch`: liest die gesicherten Dateien.
    private func restart() -> Bediener {
        let app = XCUIApplication()
        app.terminate()
        let user = Bediener(launching: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        user.settle()
        return user
    }

    private func openSheet(_ user: Bediener) {
        user.tap("Befund eintragen")
        XCTAssertTrue(user.app.navigationBars["Befund"].waitForExistence(timeout: 8))
    }

    private func search(_ text: String, _ user: Bediener) {
        let field = user.app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap(); field.typeText(text)
    }

    private func clearSearch(_ user: Bediener) {
        let field = user.app.searchFields.firstMatch
        field.tap()
        let clear = field.buttons.firstMatch
        if clear.waitForExistence(timeout: 3) { clear.tap() }
    }

    private func enter(_ id: String, _ value: String, search text: String, _ user: Bediener) {
        search(text, user)
        type(value, into: "labor-\(id)", user)
    }

    private func type(_ text: String, into identifier: String, _ user: Bediener) {
        let field = user.app.textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Feld \(identifier) fehlt")
        field.tap(); field.typeText(text)
    }
}
