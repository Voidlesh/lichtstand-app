import XCTest

/// Der große Übungskatalog: Liste, Suche, Filter, Detailseite und der Weg in eine Routine.
@MainActor
final class UebungenTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testListeSucheFilterUndDetail() {
        let user = Bediener("katalog")
        user.expect("Alle Übungen"); user.settle()
        XCTAssertGreaterThanOrEqual(count(user), 700)
        user.photograph("uebungen-liste", pages: 2, in: self)
        search(user, "bench press")
        user.expect("Treffer"); user.settle()
        user.expect("Bankdrücken")
        XCTAssertFalse(user.element("Klimmzug", in: .button).exists, "Die Suche filtert nicht")
        XCTAssertTrue((1..<100).contains(count(user)))
        user.photograph("uebungen-suche-englisch", in: self)
        clear(user)
        search(user, "kh curl")
        user.expect("Treffer"); user.settle()
        user.expect("Bizepscurl mit Kurzhanteln")
        XCTAssertFalse(user.element("Bizepscurl mit Langhantel", in: .button).exists, "Das Kürzel filtert nicht")
        XCTAssertTrue((1..<100).contains(count(user)))
        user.photograph("uebungen-suche-kuerzel", in: self)
        clear(user)
        search(user, "trap bar")
        user.tap("Kreuzheben mit der Trap Bar")
        user.expect("In der Stange stehen"); user.settle()
        XCTAssertTrue(user.smallTargets().isEmpty)
        user.photograph("uebungen-detail", in: self)
    }

    func testFilterUndKeinTreffer() {
        let user = Bediener("katalog")
        user.expect("Alle Übungen")
        user.tap("Muskel"); user.tap("Waden")
        user.tap("Gerät"); user.tap("Kurzhantel")
        user.expect("Treffer"); user.settle()
        XCTAssertTrue((1..<100).contains(count(user)))
        XCTAssertTrue(user.smallTargets().isEmpty)
        user.photograph("uebungen-filter", in: self)
        search(user, "xyzq")
        user.expect("Keine passende Übung"); user.settle()
        XCTAssertEqual(count(user), 0)
        user.photograph("uebungen-kein-treffer", in: self)
    }

    func testNeueUebungInRoutine() {
        let user = Bediener("routinen")
        user.tap("Optionen für Ganzkörper A"); user.tap("Bearbeiten")
        user.tap("Übung hinzufügen")
        search(user, "trap bar")
        user.tap("Kreuzheben mit der Trap Bar")
        user.photograph("uebungen-auswahl", in: self)
        user.tap("1 hinzufügen")
        user.expect("Trap Bar")
        user.tap("Sichern")
        user.expect("Trap Bar"); user.settle()
        user.photograph("uebungen-routine", in: self)
        user.tap("Optionen für Ganzkörper A"); user.tap("Bearbeiten")
        // Am Namensanfang, sonst träfe auch die Zusammenfassung auf der Routinenkarte dahinter.
        let row = user.app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Kreuzheben mit der Trap Bar")).firstMatch
        XCTAssertTrue(user.scroll(to: row), "Die Übung fehlt in der gespeicherten Routine")
    }

    func testGrosseSchrift() {
        showScreens(["katalog", "uebungen"], pages: 2, prefix: "gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    /// Die Anzahl neben „Alle Übungen“ und „Treffer“, die einzige reine Zahl auf dem Bildschirm.
    private func count(_ user: Bediener) -> Int {
        let number = user.app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+")).firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 8), "Die Anzahl fehlt")
        return Int(number.label) ?? -1
    }

    private func search(_ user: Bediener, _ text: String) {
        let field = user.app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap(); field.typeText(text)
    }

    /// Leert das Suchfeld über den Knopf von iOS.
    private func clear(_ user: Bediener) {
        let button = user.app.searchFields.firstMatch.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }
}
