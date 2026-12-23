import XCTest

/// Große Schrift darf nichts abschneiden. Eigene Klasse, damit die CI sie neben den anderen Bildern aufnimmt.
@MainActor
final class SchriftTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testHauptseiten() { show(["heute", "tagebuch", "training", "koerper"], pages: 4) }
    func testDetails() { show(["schlaf", "erholung", "belastung", "stress", "ernaehrung", "eintrag", "assistent", "einstellungen", "startEnde"], pages: 2) }

    private func show(_ screens: [String], pages: Int) {
        showScreens(screens, pages: pages, prefix: "gross-", options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }
}
