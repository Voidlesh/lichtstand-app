import XCTest

/// Laborwerte: Bilder aller Seiten und die Wege zum Eintragen.
@MainActor
final class LaborTests: XCTestCase {
    private let pages = ["labor", "laborwert", "blutalter", "laborEintrag"]

    override func setUp() { continueAfterFailure = false }

    func testSeiten() {
        showScreens(pages, pages: 4)
        showScreens(["koerper"], pages: 4, prefix: "labor-")
    }

    func testGrosseSchrift() {
        showScreens(pages + ["koerper"], pages: 3, prefix: "labor-gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    func testLeer() {
        let user = start()
        user.tap("Blutwerte aus deinem Befund")
        user.expect("Noch keine Laborwerte")
        user.photograph("labor-leer", in: self)
    }

    /// Eintragen mit Bereich und vertauschter Einheit, sichern, neu starten: Der Wert ist noch da.
    func testBefundEintragen() {
        var user = start()
        openSheet(user)
        enter("ldl", "128", search: "LDL", user)
        type("116", into: "labor-ldl-bis", user)
        user.tap("Fertig")
        user.expect("Über dem Bereich")
        clearSearch(user)
        enter("cholesterol", "5,1", search: "Gesamtchol", user)
        user.tap("Fertig")
        user.expect("Ist das in mmol/l?")
        user.photograph("labor-einheit", in: self)
        user.tap("mmol/l nehmen")
        user.tap("Sichern")
        user.expect("Laborwerte")
        user = restart()
        user.open(tab: "Biologie")
        user.tap("Zuletzt am")
        user.expect("Über dem Bereich")
        user.expect("5,1 mmol/l")
        user.photograph("labor-gesichert", in: self)
    }

    func testUnmoeglicherWert() {
        let user = start()
        openSheet(user)
        enter("hemoglobin", "900", search: "Hämoglobin", user)
        user.tap("Fertig")
        user.expect("Das kann nicht stimmen")
        XCTAssertFalse(user.app.navigationBars.buttons["Sichern (1)"].isEnabled, "Sichern ist trotz unmöglichem Wert frei")
        user.photograph("labor-unmoeglich", in: self)
    }

    func testEigenerWert() {
        let user = start()
        openSheet(user)
        search("Kupfer", user)
        user.tap("als eigenen Wert anlegen")
        type("µg/dl", into: "labor-neu-einheit", user)
        user.tap("Anlegen")
        let field = user.app.textFields.matching(NSPredicate(format: "label == %@", "Kupfer")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Der neue Wert fehlt in der Liste")
        field.tap(); field.typeText("98")
        user.tap("Sichern")
        user.tap("Zuletzt am")
        user.tap("Kupfer")
        user.expect("98 µg/dl")
        user.photograph("labor-eigener", in: self)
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
        XCTAssertTrue(user.app.navigationBars["Befund eintragen"].waitForExistence(timeout: 8))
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
