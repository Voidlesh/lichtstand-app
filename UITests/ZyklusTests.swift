import XCTest

/// Zykluskalender: Bilder und Wege. Eigene Klasse, damit die CI sie allein laufen lassen kann.
@MainActor
final class ZyklusTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testBilder() { showScreens(["zyklus"], pages: 5) }
}
