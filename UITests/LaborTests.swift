import XCTest

/// Laborwerte: Bilder aller Seiten und die Wege zum Eintragen.
@MainActor
final class LaborTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSeiten() {
        showScreens(["labor"], pages: 4)
        showScreens(["koerper"], pages: 4, prefix: "labor-")
    }
}
