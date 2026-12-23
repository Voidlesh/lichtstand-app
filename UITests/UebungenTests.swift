import XCTest

/// Der große Übungskatalog: Liste, Suche, Filter, Detailseite und der Weg in eine Routine.
@MainActor
final class UebungenTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testListeSucheFilterUndDetail() {
        let user = Bediener("katalog")
        user.expect("Alle Übungen"); user.settle()
        user.photograph("uebungen-liste", pages: 2, in: self)
        search(user, "bench press")
        user.expect("Bankdrücken"); user.settle()
        user.photograph("uebungen-suche-englisch", in: self)
        clear(user)
        search(user, "kh curl")
        user.expect("Bizepscurl mit Kurzhanteln"); user.settle()
        user.photograph("uebungen-suche-kuerzel", in: self)
        clear(user)
        search(user, "trap bar")
        user.tap("Sechskantstange")
        user.expect("Gelenkfreundlicher"); user.settle()
        XCTAssertTrue(user.smallTargets().isEmpty)
        user.photograph("uebungen-detail", in: self)
    }

    func testFilterUndKeinTreffer() {
        let user = Bediener("katalog")
        user.expect("Alle Übungen")
        user.tap("Muskel"); user.tap("Waden")
        user.tap("Gerät"); user.tap("Kurzhantel")
        user.expect("Treffer"); user.settle()
        XCTAssertTrue(user.smallTargets().isEmpty)
        user.photograph("uebungen-filter", in: self)
        search(user, "xyzq")
        user.expect("Keine passende Übung"); user.settle()
        user.photograph("uebungen-kein-treffer", in: self)
    }

    func testNeueUebungInRoutine() {
        let user = Bediener("routinen")
        user.tap("Optionen für Ganzkörper A"); user.tap("Bearbeiten")
        user.tap("Übung hinzufügen")
        search(user, "sechskant")
        user.tap("Kreuzheben mit der Sechskantstange")
        user.photograph("uebungen-auswahl", in: self)
        user.tap("1 hinzufügen")
        user.expect("Sechskantstange")
        user.tap("Sichern")
        user.expect("Sechskantstange"); user.settle()
        user.photograph("uebungen-routine", in: self)
        user.tap("Optionen für Ganzkörper A"); user.tap("Bearbeiten")
        XCTAssertTrue(user.scroll(to: user.element("Sechskantstange")), "Die Übung fehlt in der gespeicherten Routine")
    }

    func testGrosseSchrift() {
        showScreens(["katalog", "uebungen"], pages: 2, prefix: "gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    private func search(_ user: Bediener, _ text: String) {
        let field = user.app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap(); field.typeText(text)
    }

    /// Leert das Suchfeld über den Knopf von iOS.
    private func clear(_ user: Bediener) {
        let field = user.app.searchFields.firstMatch
        let button = field.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }
}
