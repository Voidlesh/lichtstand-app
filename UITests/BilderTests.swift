import XCTest

/// Fotografiert jede Ansicht mit Beispieldaten von oben bis unten und prüft, dass keine abstürzt.
@MainActor
final class BilderTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHauptseiten() { show(["heute", "tagebuch", "training", "koerper"], pages: 7) }
    func testTagesdetails() { show(["schlaf", "erholung", "belastung", "stress", "energie", "vitalwerte"], pages: 5) }
    func testWeitereSeiten() { show(["ernaehrung", "einblicke", "verlauf", "trainingsdetail", "einstellungen"], pages: 4) }
    func testBlaetter() { show(["start", "eintrag", "falter", "essen", "nachtragen"], pages: 2) }

    /// Große Schrift darf nichts abschneiden.
    func testGrosseSchrift() {
        show(["heute", "tagebuch", "training", "koerper", "schlaf"], pages: 3, prefix: "gross-",
             options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    private func show(_ screens: [String], pages: Int, prefix: String = "", options: [String] = []) {
        for screen in screens {
            let user = Bediener(screen, options: options)
            XCTAssertTrue(user.app.staticTexts.firstMatch.waitForExistence(timeout: 20), "\(screen) bleibt leer")
            _ = user.app.otherElements["Lichtstand lädt"].waitForNonExistence(timeout: 20)
            Thread.sleep(forTimeInterval: 1.2)      // Balken und Bögen laufen beim Erscheinen ein
            let small = user.smallTargets()
            XCTAssertTrue(small.isEmpty, "Zu kleine Knöpfe in \(prefix)\(screen): \(small.joined(separator: ", "))")
            user.photograph(prefix + screen, pages: pages, in: self)
            XCTAssertEqual(user.app.state, .runningForeground, "\(screen) ist abgestürzt")
        }
    }
}
