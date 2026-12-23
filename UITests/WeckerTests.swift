import XCTest

/// Der Wecker: alle Zustände als Bild und die Wege, bei denen er nie unbemerkt ausfallen darf.
/// AlarmKit ist durch `WeckerProbe` ersetzt, das echte Klingeln lässt sich nur auf Geräten prüfen.
@MainActor
final class WeckerTests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    override func setUp() { continueAfterFailure = false }

    func testBilder() {
        continueAfterFailure = true
        for state in ["bereit", "uhrfehlt", "uhrproblem", "abgelehnt", "fehler", "bestaetigt", "aus"] {
            showScreens(["wecker"], pages: 3, prefix: "\(state)-", options: ["-weckerprobe", state])
        }
        showScreens(["weckerStellen"], pages: 2)
        showScreens(["schlaf"], pages: 5, prefix: "wecker-")
    }

    func testGrosseSchrift() {
        continueAfterFailure = true
        showScreens(["wecker", "weckerStellen"], pages: 4, prefix: "gross-", options: Self.large)
    }

    func testStellenAendernAusschalten() {
        let user = openFresh("uhrfehlt")
        user.expect("Noch kein Wecker")
        user.photograph("wecker-leer", in: self)
        user.tap("Wecker stellen")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "06")
        user.tap("Samstag")
        user.expect("Mo, Di, Mi, Do, Fr, Sa")
        user.photograph("wecker-stellen-entwurf", in: self)
        confirm(user)
        user.expect("Klingelt spätestens um 06:00")
        user.photograph("wecker-gestellt", in: self)

        user.tap("Ändern")
        user.tap("Samstag")
        confirm(user)
        user.expect("Mo bis Fr")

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
        user.expect("iPhone-Einstellungen öffnen")
        user.photograph("wecker-ohne-erlaubnis", in: self)
        user.tap("Schließen")
        user.expect("Noch kein Wecker")
    }

    /// Nimmt iOS die Änderung nicht an, gilt der alte Wecker weiter.
    func testFehler() {
        let user = openFresh("fehler")
        user.tap("Wecker stellen")
        confirm(user)
        user.expect("Klingelt spätestens um 07:00")
        user.tap("Ändern")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "06")
        confirm(user, closes: false)
        user.expect("Dein bisheriger Wecker gilt weiter")
        user.photograph("wecker-nicht-angenommen", in: self)
        user.tap("Schließen")
        user.expect("Klingelt spätestens um 07:00")
    }

    func testDemo() {
        let user = Bediener("wecker")
        user.expect("Klingelt spätestens")
        user.tap("Ändern")
        user.app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "05")
        confirm(user)
        user.expect("Klingelt spätestens um 05:")
        let hint = user.element("Er klingelt nicht")
        XCTAssertTrue(hint.exists || user.scroll(to: hint), "Der Hinweis auf den Beispielwecker fehlt")
    }

    private func openFresh(_ state: String) -> Bediener {
        let user = Bediener(options: ["-weckerprobe", state])
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        user.tap("Einstellungen")
        user.tap("Wecker")
        return user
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
