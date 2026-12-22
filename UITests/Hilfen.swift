import XCTest

/// Startet die App deutsch, tippt nach Beschriftung und legt Bilder im Testergebnis ab.
@MainActor
struct Bediener {
    let app = XCUIApplication()

    /// `screen`: Ansicht aus `Pruefansicht` mit Beispieldaten. `nil`: ganz neu, wie nach der Installation.
    init(_ screen: String? = nil, options: [String] = []) {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + (screen.map { ["-pruefansicht", $0] } ?? ["-frisch"]) + options
        app.launch()
    }

    /// Erstes Element, dessen Beschriftung den Text enthält.
    func element(_ text: String, in type: XCUIElement.ElementType = .any) -> XCUIElement {
        app.descendants(matching: type).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// Tippt; liegt das Element weiter unten, wird vorher gescrollt.
    func tap(_ text: String, in type: XCUIElement.ElementType = .button, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(text, in: type)
        guard target.waitForExistence(timeout: 8) || scroll(to: target) else { XCTFail("„\(text)“ fehlt", file: file, line: line); return }
        if !target.isHittable { _ = scroll(to: target) }
        guard target.isHittable else { XCTFail("„\(text)“ ist verdeckt", file: file, line: line); return }
        target.tap()
    }

    func expect(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(text).waitForExistence(timeout: timeout), "„\(text)“ erscheint nicht", file: file, line: line)
    }

    /// Knöpfe, die kleiner als 44 × 44 Punkt sind und sich deshalb schlecht treffen lassen.
    func smallTargets() -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [String] = [], open: [any XCUIElementSnapshot] = [root]
        while let next = open.popLast() {
            let size = next.frame.size
            if next.elementType == .button, size.width > 0, size.height > 0, min(size.width, size.height) < 43.5 {
                found.append("\(next.label) (\(Int(size.width)) × \(Int(size.height)))")
            }
            open += next.children
        }
        return found
    }

    private func scroll(to target: XCUIElement) -> Bool {
        for _ in 0..<8 { if target.exists && target.isHittable { return true }; app.swipeUp(velocity: .slow) }
        return target.exists && target.isHittable
    }

    /// Ein Bild je Bildschirmhöhe bis zum Seitenende.
    func photograph(_ name: String, pages: Int = 1, in test: XCTestCase) {
        var last: Data?
        for page in 1...pages {
            let shot = app.screenshot(), data = shot.pngRepresentation
            if data == last { return }
            last = data
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = pages == 1 ? name : "\(name)-\(page)"
            attachment.lifetime = .keepAlways
            test.add(attachment)
            if page < pages {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.78)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.18))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
            }
        }
    }
}
