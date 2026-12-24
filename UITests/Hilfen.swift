import XCTest

/// Startet die App deutsch, tippt nach Beschriftung und legt Bilder im Testergebnis ab.
@MainActor
struct Bediener {
    let app = XCUIApplication()

    /// `screen`: Ansicht aus `Pruefansicht` mit Beispieldaten. `nil`: ganz neu, wie nach der Installation.
    init(_ screen: String? = nil, options: [String] = []) {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + (screen.map { ["-pruefansicht", $0] } ?? ["-frisch"]) + options
        #if targetEnvironment(simulator)
        app.launch()
        #else
        fatalError("Diese Tests legen Daten an und löschen sie. Starte sie nur im Simulator.")
        #endif
    }

    /// Startet mit genau diesen Argumenten, z. B. ein zweites Mal mit den gesicherten Daten.
    init(launching arguments: [String]) {
        app.launchArguments = arguments
        #if targetEnvironment(simulator)
        app.launch()
        #else
        fatalError("Diese Tests legen Daten an und löschen sie. Starte sie nur im Simulator.")
        #endif
    }

    /// Wartet, bis geladen ist und Balken und Bögen eingelaufen sind.
    func settle() {
        _ = app.otherElements["Lichtstand lädt"].waitForNonExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 1.2)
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

    /// Legt einen Schalter in einer Liste um. Getippt wird rechts auf den Schalter, die Beschriftung daneben reagiert nicht.
    func toggle(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(text, in: .switch)
        guard target.waitForExistence(timeout: 8) || scroll(to: target), isFree(target) || scroll(to: target) else {
            XCTFail("Schalter „\(text)“ fehlt", file: file, line: line); return
        }
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    /// So lange darf iOS für seinen Rechte-Dialog brauchen. Auf einem frisch gestarteten Simulator waren 21 Sekunden schon zu wenig.
    static let healthDialog: TimeInterval = 90

    /// Tippt das erste Element, das genau eine der Beschriftungen trägt. `picture`: vorher fotografieren.
    func tapFirst(_ labels: [String], timeout: TimeInterval = 15, picture: (name: String, test: XCTestCase)? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        let isThere = target.waitForExistence(timeout: timeout)
        if let picture { settle(); photograph(picture.name, in: picture.test) }
        guard isThere else { XCTFail("Keines von \(labels) da", file: file, line: line); return }
        target.tap()
    }

    func expect(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        guard !element(text).waitForExistence(timeout: timeout) else { return }
        // Das Bild zeigt, was stattdessen da war.
        XCTContext.runActivity(named: "Bild zum Fehler") { step in
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "fehler-zeile-\(line)"; picture.lifetime = .keepAlways
            step.add(picture)
        }
        XCTFail("„\(text)“ erscheint nicht", file: file, line: line)
    }

    /// Das Gespräch muss zur Ruhe kommen. Braucht `-rollzaehler`; der Bericht steht auch bei Erfolg im Protokoll.
    func expectCalm(_ moment: String, file: StaticString = #filePath, line: UInt = #line) {
        let counter = app.descendants(matching: .any)["rollzaehler"]
        XCTAssertTrue(counter.waitForExistence(timeout: 8), "Der Rollzähler fehlt", file: file, line: line)
        func read(_ when: String) -> (values: [String: Int], text: String) {
            let text = counter.label
            XCTContext.runActivity(named: "Rollen \(moment), \(when): \(text)") { _ in }
            let pairs = text.split(separator: " ").compactMap { part -> (String, Int)? in
                let sides = part.split(separator: "=")
                return sides.count == 2 ? Int(sides[1]).map { (String(sides[0]), $0) } : nil
            }
            return (Dictionary(pairs) { first, _ in first }, text)
        }
        let first = read("zuerst")
        Thread.sleep(forTimeInterval: 3)
        let second = read("3 s später")
        XCTAssertTrue(second.text.contains("phase=idle"), "Das Gespräch rollt \(moment) immer noch: \(second.text)", file: file, line: line)
        XCTAssertTrue((0..<10).contains(second.values["gerollt"] ?? .max), "Das Gespräch rollt \(moment) zu oft: \(second.text)", file: file, line: line)
        // In Ruhe wird nichts mehr vermessen oder gezeichnet, höchstens noch ein Nachzügler.
        for part in second.values.keys.sorted() where part != "gerollt" {
            let more = second.values[part, default: 0] - first.values[part, default: 0]
            XCTAssertTrue(more <= 3, "\(part) wächst \(moment) in Ruhe um \(more): \(second.text)", file: file, line: line)
        }
    }

    /// Eigene Knöpfe, die kleiner als 44 × 44 Punkt sind. Bedienelemente von iOS legen ihre Trefferfläche selbst fest.
    func smallTargets() -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [String] = [], open: [any XCUIElementSnapshot] = [root]
        let system: Set<XCUIElement.ElementType> = [.navigationBar, .toolbar, .tabBar, .segmentedControl, .stepper, .datePicker, .keyboard]
        while let next = open.popLast() {
            if system.contains(next.elementType) { continue }
            let size = next.frame.size
            // Die Griffe zum Umsortieren zeichnet iOS selbst.
            if next.elementType == .button, !next.label.contains("neu anordnen"), size.width > 0, size.height > 0, min(size.width, size.height) < 43.5 {
                found.append("\(next.label) (\(Int(size.width)) × \(Int(size.height)))")
            }
            open += next.children
        }
        return found
    }

    func scroll(to target: XCUIElement) -> Bool {
        for _ in 0..<8 { if isFree(target) { return true }; app.swipeUp(velocity: .slow) }
        return target.exists && target.isHittable
    }

    /// Ganz unten fängt iOS das Tippen für die Home-Geste ab.
    private func isFree(_ target: XCUIElement) -> Bool { target.exists && target.isHittable && target.frame.maxY < app.frame.maxY - 40 }

    /// Ein Bild je Bildschirmhöhe bis zum Seitenende.
    func photograph(_ name: String, pages: Int = 1, in test: XCTestCase) {
        var last: [String]?
        for page in 1...pages {
            let now = pages > 1 ? visibleTexts() : nil
            if page > 1, now == last { return }      // Seite steht still, das Ende ist erreicht
            last = now
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = pages == 1 ? name : "\(name)-\(page)"
            attachment.lifetime = .keepAlways
            test.add(attachment)
            if page < pages {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.78)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.18))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
            }
        }
    }

    /// Texte mit ihrer Höhe auf dem Bildschirm, ohne die Leisten.
    private func visibleTexts() -> [String]? {
        guard let root = try? app.snapshot() else { return nil }
        var found: [String] = [], open: [any XCUIElementSnapshot] = [root]
        while let next = open.popLast() {
            if [.tabBar, .navigationBar].contains(next.elementType) { continue }
            if next.elementType == .staticText { found.append("\(next.label)|\(Int(next.frame.minY))") }
            open += next.children
        }
        return found
    }

    /// Wechselt den Bereich. Nach dem Scrollen ist die Leiste eingeklappt und muss erst wieder aufgehen.
    func open(tab: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.tabBars.buttons[tab]
        for _ in 0..<4 where !button.exists { app.swipeDown(velocity: .fast) }
        guard button.waitForExistence(timeout: 5) else { XCTFail("Bereich „\(tab)“ fehlt", file: file, line: line); return }
        button.tap()
    }
}

extension XCTestCase {
    /// Öffnet jede Ansicht, prüft Knopfgrößen und fotografiert sie von oben bis unten.
    @MainActor
    func showScreens(_ screens: [String], pages: Int, prefix: String = "", options: [String] = []) {
        for screen in screens {
            let user = Bediener(screen, options: options)
            XCTAssertTrue(user.app.staticTexts.firstMatch.waitForExistence(timeout: 20), "\(screen) bleibt leer")
            user.settle()
            let small = user.smallTargets()
            XCTAssertTrue(small.isEmpty, "Zu kleine Knöpfe in \(prefix)\(screen): \(small.joined(separator: ", "))")
            user.photograph(prefix + screen, pages: pages, in: self)
            XCTAssertEqual(user.app.state, .runningForeground, "\(screen) ist abgestürzt")
        }
    }
}
