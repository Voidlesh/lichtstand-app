import XCTest

/// Fotografiert jede Ansicht mit Beispieldaten von oben bis unten und prüft, dass keine abstürzt.
@MainActor
final class BilderTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHauptseiten() { showScreens(["heute", "tagebuch", "training", "koerper"], pages: 7) }
    func testTagesdetails() { showScreens(["schlaf", "erholung", "belastung", "stress", "energie", "vitalwerte", "puls"], pages: 5) }
    func testWeitereSeiten() { showScreens(["ernaehrung", "einblicke", "verlauf", "trainingsdetail", "einstellungen"], pages: 4) }
    func testBlaetter() { showScreens(["start", "eintrag", "assistent", "essen", "nachtragen"], pages: 2) }

    /// Große Schrift darf nichts abschneiden.
    func testGrosseSchrift() {
        showScreens(["heute", "tagebuch", "training", "koerper", "schlaf"], pages: 3, prefix: "gross-",
             options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }
}
