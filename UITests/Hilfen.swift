import XCTest

/// Startet die App deutsch, tippt nach Beschriftung und legt Bilder im Testergebnis ab.
@MainActor
struct Bediener {
    let app = XCUIApplication()

    /// `screen`: Ansicht aus `Pruefansicht` mit Beispieldaten. `nil`: ganz neu, wie nach der Installation, oder mit `keepsData` wie beim nächsten Öffnen.
    /// `environment`: ohne Angabe ist es in der App später Vormittag, siehe `day`. `systemTime` nimmt die Uhr des Rechners.
    init(_ screen: String? = nil, keepsData: Bool = false, options: [String] = [], environment: [String: String]? = nil) {
        if environment == Self.systemTime { Self.passMidnight() }
        app.launchEnvironment = environment ?? Self.day
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + (screen.map { ["-pruefansicht", $0] } ?? (keepsData ? [] : ["-frisch"])) + options
        #if targetEnvironment(simulator)
        app.launch()
        #else
        fatalError("Diese Tests legen Daten an und löschen sie. Starte sie nur im Simulator.")
        #endif
    }

    /// Startet mit genau diesen Argumenten, z. B. ein zweites Mal mit den gesicherten Daten.
    init(launching arguments: [String]) {
        app.launchEnvironment = Self.day
        app.launchArguments = arguments
        #if targetEnvironment(simulator)
        app.launch()
        #else
        fatalError("Diese Tests legen Daten an und löschen sie. Starte sie nur im Simulator.")
        #endif
    }

    /// Kurz vor Mitternacht erst danach starten: Sonst zeigt die offene Seite mitten im Test den Vortag, und „Heute Nacht“ fehlt.
    private static func passMidnight() {
        let left = Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400)).timeIntervalSinceNow
        if left > 0, left < 90 { Thread.sleep(forTimeInterval: left + 2) }
    }

    private static var lastOffset: Int?

    /// So oft wurde in diesem Durchgang nachgetippt.
    private static var repeated = 0

    /// Die Uhr der App in jedem Test, der nichts anderes sagt: beim ersten Start 11 Uhr und danach mitlaufend, egal wann der Lauf beginnt. Sonst wäre eine
    /// Mahlzeit nachts ein Snack, und um Mitternacht wechselte mitten im Test der Tag. Einmal je Lauf bestimmt, damit sich zwischen zwei Starts nichts verschiebt.
    static let day: [String: String] = zone(at: 11)
    /// Die Uhr des Rechners, nur für den echten Kalender: iOS legt ganztägige Einträge nach der Zeitzone des Geräts ab.
    static let systemTime: [String: String] = [:]

    /// Ein Datum, wie die App es mit `day` schreibt. Der Rechner kann schon oder noch einen anderen Tag haben.
    static func written(_ format: Date.FormatStyle, daysAgo: Int = 0) -> String {
        var style = format.locale(Locale(identifier: "de_DE"))
        style.timeZone = TimeZone(identifier: day["TZ"] ?? "GMT") ?? .gmt
        return Date().addingTimeInterval(Double(-daysAgo) * 86_400).formatted(style)
    }

    /// Ab 19 Uhr läuft die Uhr der Beispieldaten mit.
    static var evening: [String: String] { zone(at: 20) }
    /// Weit weg von Mitternacht, zu jeder Zeit des Laufs.
    static var noon: [String: String] { zone(at: 12) }

    /// Zeitzone, in der es jetzt 23:58 Uhr ist, mit dem Tag davor und dem danach, geschrieben wie „24. Dezember“.
    static var beforeMidnight: (environment: [String: String], old: String, new: String) {
        let now = Date(), minute = Int(now.timeIntervalSince1970 / 60) % 1440, ahead = 23 * 60 + 58 - minute
        var offset = ahead > 14 * 60 ? ahead - 1440 : ahead
        // Ein zweiter Aufruf Minuten später meint denselben Tag, auch wenn dazwischen die Seite der Datumsgrenze wechselte.
        if let last = lastOffset, abs(offset - last) > 720 { offset += offset > last ? -1440 : 1440 }
        lastOffset = offset
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE"); formatter.timeZone = TimeZone(secondsFromGMT: offset * 60); formatter.dateFormat = "d. MMMM"
        return (["TZ": String(format: "GMT%@%02d%02d", offset < 0 ? "-" : "+", abs(offset) / 60, abs(offset) % 60)], formatter.string(from: now), formatter.string(from: now.addingTimeInterval(300)))
    }

    /// Zeitzone, in der diese Stunde gerade läuft.
    private static func zone(at wanted: Int) -> [String: String] {
        let hour = Int(Date().timeIntervalSince1970 / 3600) % 24, ahead = (wanted - hour + 24) % 24, offset = ahead > 14 ? ahead - 24 : ahead
        return ["TZ": offset == 0 ? "GMT" : "Etc/GMT\(offset > 0 ? "-" : "+")\(abs(offset))"]
    }

    /// Für `-pruefansicht kanarie`. Die Meldung nennt Wort, Fundstelle und die Abweichungen.
    func expectCleanCanary(timeout: TimeInterval = 40, file: StaticString = #filePath, line: UInt = #line) {
        guard !app.staticTexts["Kanarie: sauber"].waitForExistence(timeout: timeout) else { return }
        let shown = element("Kanarie:")
        XCTFail(shown.exists ? shown.label : "Die Probe erscheint nicht", file: file, line: line)
    }

    /// Ruft die laufende App, siehe `Zuruf`: `lichtstand.uhr.vor` stellt die Uhr der Gespräche eine Viertelstunde vor.
    static func call(_ name: String) { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true) }

    /// Lässt durch, was die App festhält, siehe `Halt` in `App/Kern/Zuruf.swift`. Wartet dort noch nichts, gilt der Ruf für das Nächste, nur beim Rechnen nicht.
    static func release(_ halt: Halt) { call("lichtstand.weiter.\(halt.rawValue)") }
    enum Halt: String {
        case antwort, suche, rechnen, zuruecknehmen
        case ki, netz, rueckzug
        case meldung
    }

    /// Schreibt ins Protokoll, was sich in der App gerade bewegt. `Scripts/ruhe.sh` und die Bilder nennen sonst nur, dass etwas hing, nicht was.
    private func noteMovement(_ occasion: String) {
        Self.call("lichtstand.bewegungen")
        let field = app.descendants(matching: .any)["bewegungen"].firstMatch
        let text = field.waitForExistence(timeout: 5) ? field.label : "Die App antwortet nicht"
        XCTContext.runActivity(named: "UNRUHE \(occasion): \(text)") { _ in }
    }

    /// Kommt die App nicht zur Ruhe, wartet XCTest in einem einzigen Schritt 60 Sekunden. So lange braucht sonst keiner.
    private func timed(_ occasion: String, _ step: () -> Void) {
        let start = Date()
        step()
        if Date().timeIntervalSince(start) > 50 { noteMovement("bei \(occasion)") }
    }

    /// Schreibt in ein Feld, sobald es die Eingabe hat.
    /// `place`: dorthin getippt landet die Schreibmarke, sonst in der Mitte des Feldes.
    func type(_ text: String, into target: XCUIElement, at place: XCUICoordinate? = nil) {
        tap(target, at: place) { app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == 1")).firstMatch.waitForExistence(timeout: 3) }
        timed("Tippen") { target.typeText(text) }
    }

    /// Vereinzelt kommt ein Tipp nicht an, die Ursache ist offen. Genau ein zweiter ist erlaubt. `Scripts/tipps.sh` macht daraus eine Warnung am Lauf, ab dem dritten je Teil wird er rot.
    /// `place`: getippt wird dort statt in der Mitte.
    func tap(_ target: XCUIElement, at place: XCUICoordinate? = nil, until hasArrived: () -> Bool) {
        waitForPlace(of: target)
        timed("Tipp") { if let place { place.tap() } else { target.tap() } }
        guard !hasArrived() else { return }
        Self.repeated += 1
        let name = target.identifier.isEmpty ? target.label : target.identifier
        XCTContext.runActivity(named: "NACHGETIPPT „\(name)“ bei \(target.frame), Bild nachgetippt-\(Self.repeated)") { step in
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "nachgetippt-\(Self.repeated)"; picture.lifetime = .keepAlways
            step.add(picture)
        }
        noteMovement("nach verlorenem Tipp")
        if let place { place.tap() } else { target.tap() }
    }

    /// Der große Knopf „Neues Gespräch“ auf einer Karte. Oben steht ein kleiner mit demselben Namen. `sentence`: Satz der Karte, er verschwindet mit ihr.
    func startNewTalk(insteadOf sentence: String, file: StaticString = #filePath, line: UInt = #line) {
        let buttons = app.buttons.matching(identifier: "Neues Gespräch").allElementsBoundByIndex
        guard let target = buttons.max(by: { $0.frame.width < $1.frame.width }) else { XCTFail("„Neues Gespräch“ fehlt", file: file, line: line); return }
        tap(target) { element(sentence).waitForNonExistence(timeout: 5) }
        XCTAssertTrue(element(sentence).waitForNonExistence(timeout: 5), "„Neues Gespräch“ bewirkt nichts", file: file, line: line)
        settle()
    }

    /// Wo das Element gerade liegt, ohne den Test abzubrechen. `nil`: Es ist nicht da oder iOS hat ihm noch keinen Platz gegeben.
    private func place(of target: XCUIElement) -> CGRect? {
        guard target.exists, let frame = (try? target.snapshot())?.frame, !frame.isEmpty, !frame.isInfinite, frame.minX.isFinite, frame.minY.isFinite else { return nil }
        return frame
    }

    /// Kurz nach dem Start steht ein Knopf schon im Baum, liegt aber noch nirgends. `isHittable` und `tap()` brechen dann den Test ab. Wartet, bis geladen
    /// ist und das Element an einem Ort bleibt. Liegt es weiter unten auf der Seite, wartet es nur kurz: Dorthin rollt der Aufrufer.
    private func waitForPlace(of target: XCUIElement) {
        _ = app.otherElements["Lichtstand lädt"].waitForNonExistence(timeout: 20)
        let start = Date(), screen = app.frame
        var last: CGRect?
        while Date().timeIntervalSince(start) < 8 {
            let now = place(of: target)
            if let now, now == last, screen.intersects(now) || Date().timeIntervalSince(start) > 1.5 { return }
            last = now
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// Wie `isHittable`, bricht aber nicht ab, wenn das Element keinen Platz hat oder neben dem Bildschirm liegt.
    func isReachable(_ target: XCUIElement) -> Bool {
        guard let frame = place(of: target), app.frame.intersects(frame) else { return false }
        return target.isHittable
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
        waitForPlace(of: target)
        // Den untersten Rand fängt iOS für die Home-Geste ab, dort kommt kein Tipp an. Das kleine iPhone hat sie nicht.
        if !isReachable(target) || (app.frame.height > 800 && target.frame.midY > app.frame.maxY - 40) { _ = scroll(to: target) }
        guard isReachable(target) else { XCTFail("„\(text)“ ist verdeckt", file: file, line: line); return }
        timed("„\(text)“") { target.tap() }
    }

    /// Legt einen Schalter in einer Liste um. Getippt wird rechts auf den Schalter, die Beschriftung daneben reagiert nicht.
    /// `isLarge`: In sehr großer Schrift steht der Schalter unten rechts unter dem Text.
    /// `turnsOn`: Der Schalter muss danach an sein, sonst gilt der Tipp als verloren. Wo die App ihn von selbst zurückstellen darf, stattdessen `until`:
    /// der Satz, an dem man erkennt, dass der Tipp ankam. Nach dem Rollen ans Seitenende ging der erste Tipp auf dem kleinen iPhone schon zweimal verloren.
    func toggle(_ text: String, isLarge: Bool = false, turnsOn: Bool = false, until sentence: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(text, in: .switch)
        let place = isLarge ? target.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 1)).withOffset(CGVector(dx: 0, dy: -22)) : target.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5))
        _ = target.waitForExistence(timeout: 8)
        guard reach(target, at: place) else { XCTFail("Schalter „\(text)“ fehlt", file: file, line: line); return }
        if isLarge { settle() }
        if let sentence { tap(target, at: place) { element(sentence).waitForExistence(timeout: 20) }; return }
        guard turnsOn else { place.tap(); return }
        tap(target, at: place) { XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: target)], timeout: 4) == .completed }
    }

    /// Rollt, bis `place` frei zwischen Kopfleiste und unterem Rand liegt. Ein ganzer Wisch schöbe ein Ziel knapp unter dem Rand auf dem kleinen
    /// iPhone bis unter die Kopfleiste, wo kein Tipp ankommt. Deshalb kleine Schritte, die am Ende halten, und notfalls einer zurück.
    private func reach(_ target: XCUIElement, at place: XCUICoordinate, margin: CGFloat = 40) -> Bool {
        func drag(from start: CGFloat, to end: CGFloat) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: end))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
        }
        for _ in 0..<40 {
            if target.exists {
                let top = app.navigationBars.allElementsBoundByIndex.map(\.frame.maxY).max() ?? 0, height = place.screenPoint.y
                if height > top + 16, isFree(target, margin: margin) { return true }
                if height <= top + 16 { drag(from: 0.4, to: 0.6); continue }
            }
            drag(from: 0.7, to: 0.35)
        }
        // Am Ende der Seite geht es nicht weiter.
        return isReachable(target)
    }

    /// Rollt in beide Richtungen, bis die Mitte frei liegt. Für Seiten, auf denen das Ziel auch weiter oben stehen kann.
    func reach(_ target: XCUIElement) -> Bool { reach(target, at: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), margin: app.frame.height > 800 ? 40 : 0) }

    /// So lange darf iOS für seinen Rechte-Dialog brauchen. Auf einem frisch gestarteten Simulator waren 21 Sekunden schon zu wenig.
    static let healthDialog: TimeInterval = 90

    /// Tippt das erste Element, das genau eine der Beschriftungen trägt. `picture`: vorher fotografieren.
    func tapFirst(_ labels: [String], timeout: TimeInterval = 15, picture: (name: String, test: XCTestCase)? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        let isThere = target.waitForExistence(timeout: timeout)
        if let picture { settle(); photograph(picture.name, in: picture.test) }
        guard isThere else { XCTFail("Keines von \(labels) da", file: file, line: line); return }
        waitForPlace(of: target)
        target.tap()
    }

    /// Ein Hinweis über der Seite, ohne Rollen zu sehen. `picture`: vor dem Schließen fotografieren.
    func confirmNotice(_ title: String, picture: (name: String, test: XCTestCase)? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let alert = app.alerts[title].firstMatch, button = alert.buttons["Verstanden"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 20), "Der Hinweis „\(title)“ fehlt", file: file, line: line)
        settle()
        if let picture { photograph(picture.name, in: picture.test) }
        guard button.exists, button.isHittable, app.frame.contains(alert.frame) else { XCTFail("Der Hinweis „\(title)“ ist nicht ganz zu sehen", file: file, line: line); return }
        button.tap(); settle()
    }

    func expect(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        expect(element(text), text, timeout, file, line)
    }

    /// Wie `expect`, rollt aber nach unten. Zeilen unter dem Rand gibt es in einer Liste oder einem Formular noch gar nicht.
    func expectBelow(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(text)
        guard !target.waitForExistence(timeout: 4) else { return }
        // Eine feste Zahl Wische reicht irgendwann nicht mehr: In größter Schrift ist die Seite des Assistenten auf dem kleinen iPhone 15 Bildschirme lang.
        // Deshalb bis zum Ende der Seite, dort bewegt ein Wisch nichts mehr. Die 60 begrenzt nur eine Seite, die nie stillsteht.
        var last: [String]?
        for _ in 0..<60 {
            if target.exists { break }
            let now = visibleTexts()
            if let now, now == last { break }
            last = now
            app.swipeUp(velocity: .slow)
        }
        expect(target, text, 2, file, line)
    }

    /// Genau dieser Text. „Wird zurückgenommen“ ist noch nicht „Zurückgenommen“.
    func expect(exactly text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        expect(app.staticTexts[text].firstMatch, text, timeout, file, line)
    }

    private func expect(_ target: XCUIElement, _ text: String, _ timeout: TimeInterval, _ file: StaticString, _ line: UInt) {
        guard !target.waitForExistence(timeout: timeout) else { return }
        // Das Bild zeigt, was stattdessen da war.
        XCTContext.runActivity(named: "Bild zum Fehler") { step in
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "fehler-zeile-\(line)"; picture.lifetime = .keepAlways
            step.add(picture)
        }
        // Wuchs „zeile“ nach einem Tipp, kam er an.
        let counter = app.descendants(matching: .any)["rollzaehler"]
        if counter.exists { XCTContext.runActivity(named: "Zähler zum Fehler: \(counter.label)") { _ in } }
        XCTFail("„\(text)“ erscheint nicht", file: file, line: line)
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
        // In größter Schrift ist eine Seite auf dem kleinen iPhone über zehn Bildschirme lang.
        for _ in 0..<20 { if isFree(target) { return true }; app.swipeUp(velocity: .slow) }
        return isReachable(target)
    }

    /// In kleinen Schritten ohne Schwung. Über der Tastatur ist in sehr großer Schrift so wenig zu sehen, dass `scroll` einen Knopf überspringt.
    func creep(to target: XCUIElement) -> Bool {
        for _ in 0..<20 {
            if isFree(target) { return true }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.22))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        return isFree(target)
    }

    /// Ganz unten fängt iOS das Tippen für die Home-Geste ab. Das kleine iPhone hat sie nicht, dort darf `margin` null sein.
    private func isFree(_ target: XCUIElement, margin: CGFloat = 40) -> Bool { isReachable(target) && target.frame.maxY < app.frame.maxY - margin }

    /// Ein Bild je Bildschirmhöhe bis zum Seitenende.
    func photograph(_ name: String, pages: Int = 1, from start: CGFloat = 0.78, in test: XCTestCase) {
        var last: [String]?
        for page in 1...pages {
            let now = pages > 1 ? visibleTexts() : nil
            // Nicht lesbar heißt, die App antwortet nicht. Das ist nie das Ende der Seite.
            if pages > 1, now == nil { XCTFail("\(name)-\(page): Die App antwortet nicht") }
            if page > 1, let now, now == last { return }      // Seite steht still, das Ende ist erreicht
            last = now
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = pages == 1 ? name : "\(name)-\(page)"
            attachment.lifetime = .keepAlways
            test.add(attachment)
            for mark in ["umbruch", "umbruch-zeichen", "umbruch-woerter", "umbruch-gekuerzt"] {
                let cut = app.descendants(matching: .any).matching(identifier: mark).firstMatch
                if cut.exists { XCTFail("\(attachment.name ?? name): \(cut.label)") }
            }
            if page < pages {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.18))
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
            // Die Restzeit eines Codes läuft weiter, auch wenn die Seite steht.
            if next.elementType == .staticText, !next.label.hasPrefix("Gilt noch") { found.append("\(next.label)|\(Int(next.frame.minY))") }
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
    /// Zwischen den Knöpfen der Kopfleiste liegt nur der dunkle Seitengrund. Text oder eine weiße Frage dahinter wäre viel heller.
    @MainActor
    func seeCleanHead(_ user: Bediener, _ place: String, bar given: CGRect? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let bar = given ?? user.app.navigationBars.firstMatch.frame, screen = user.app.frame
        guard bar.height > 20 else { XCTFail("\(place): Kein Bild der Kopfleiste", file: file, line: line); return }
        // Links stehen zwei Knöpfe, rechts zwei, ganz unten beginnt der Übergang.
        seeDark(user, "\(place), Kopfleiste", in: CGRect(x: screen.width * 0.32, y: bar.minY, width: screen.width * 0.30, height: bar.height - 13), file: file, line: line)
    }

    /// Unter einem fest stehenden Knopf liegt nur sein Grund.
    @MainActor
    func seeCleanFoot(_ user: Bediener, _ place: String, under button: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        seeDark(user, "\(place), unter dem Knopf", in: CGRect(x: button.minX, y: button.maxY + 1, width: button.width, height: 6), file: file, line: line)
    }

    /// Ganz unten in der Mitte liegt derselbe Grund wie links am Rand der Karte. Von einer leeren Leiste blieb dort ein dunkler Block stehen.
    @MainActor
    func seeUnbrokenCard(_ user: Bediener, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        let screen = user.app.frame
        guard let picture = user.app.screenshot().image.cgImage,
              let middle = brightness(picture, screen, at: screen.midX, y: screen.height - 28), let edge = brightness(picture, screen, at: 24, y: screen.height - 28) else { XCTFail("\(place): Kein Bild", file: file, line: line); return }
        XCTAssertGreaterThan(edge, 40, "\(place): Links unten liegt keine Karte, so prüft das Bild nichts", file: file, line: line)
        XCTAssertLessThan(abs(middle - edge), 8, "\(place): Unten in der Mitte liegt ein Block, Helligkeit \(middle) statt \(edge)", file: file, line: line)
    }

    private func brightness(_ picture: CGImage, _ screen: CGRect, at x: CGFloat, y: CGFloat) -> Int? {
        let scale = CGFloat(picture.width) / screen.width
        var byte: [UInt8] = [0]
        guard let part = picture.cropping(to: CGRect(x: (x * scale).rounded(), y: (y * scale).rounded(), width: 1, height: 1)) else { return nil }
        let isDrawn = byte.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return isDrawn ? Int(byte[0]) : nil
    }

    @MainActor
    private func seeDark(_ user: Bediener, _ place: String, in points: CGRect, file: StaticString, line: UInt) {
        guard let picture = user.app.screenshot().image.cgImage else { XCTFail("\(place): Kein Bild", file: file, line: line); return }
        let scale = CGFloat(picture.width) / user.app.frame.width, area = points.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        guard let part = picture.cropping(to: area) else { XCTFail("\(place): Kein Ausschnitt", file: file, line: line); return }
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            return true
        }
        let brightest = stride(from: 0, to: bytes.count, by: 4).map { min(bytes[$0], bytes[$0 + 1], bytes[$0 + 2]) }.max() ?? 255
        XCTAssertTrue(isDrawn && brightest < 100, "\(place): Es scheint etwas durch, hellster Punkt \(brightest) von 255", file: file, line: line)
    }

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
