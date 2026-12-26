import XCTest

/// Einträge durch den Assistenten, „Rückgängig“ und die Seite „Änderungen“.
@MainActor
final class AktionenTests: XCTestCase {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    override func setUp() { continueAfterFailure = false }

    func testSeiten() {
        showScreens(["aenderungen"], pages: 1)
        filledPage(prefix: "")
        showScreens(["einstellungen"], pages: 3)
    }

    func testGrosseSchrift() {
        showScreens(["aenderungen"], pages: 1, prefix: "gross-", options: Self.large)
        filledPage(prefix: "gross-", options: Self.large)
        questionAndFailure(prefix: "gross-", options: Self.large)
    }

    private func filledPage(prefix: String, options: [String] = []) {
        let user = Bediener("aenderungenVoll", options: options)
        user.expect("Wartet auf dich", timeout: 25); user.expect("Haferbrei"); user.settle()
        let small = user.smallTargets()
        XCTAssertTrue(small.isEmpty, "Zu kleine Knöpfe: \(small.joined(separator: ", "))")
        user.photograph(prefix + "aenderungen-voll", pages: options.isEmpty ? 4 : 7, in: self)
    }

    func testRueckfrageUndFehler() { questionAndFailure(prefix: "") }

    /// Eine Zeile meldet, dass Apple Health nichts löscht. Eine andere hat der Nutzer danach selbst geändert: Zurückgesetzt wird erst nach einer Rückfrage.
    private func questionAndFailure(prefix: String, options: [String] = []) {
        let user = Bediener("aenderungenVoll", options: options)
        user.expect("Haferbrei", timeout: 25); user.settle()
        XCTAssertTrue(user.scroll(to: user.element("in Apple Health nicht löschen")), "Der Fehlertext fehlt")
        user.photograph(prefix + "aenderungen-fehler", in: self)
        let mood = "Rückgängig: Stimmung"
        user.tap(mood)
        user.expect("Trotzdem zurücksetzen"); user.settle()
        user.photograph(prefix + "aenderungen-rueckfrage", in: self)
        user.tap("Abbrechen"); user.settle()
        XCTAssertFalse(user.element("Zurückgenommen: Stimmung").exists, "Abbrechen hat trotzdem zurückgesetzt")
        user.tap(mood); user.tap("Zurücksetzen")
        XCTAssertTrue(user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mood)).firstMatch.waitForNonExistence(timeout: 8), "Nach dem Zurücksetzen bleibt der Knopf stehen")
    }

    /// Trägt eine Antwort etwas ein und braucht zugleich den Hinweis, stehen Hinweis und Nummern ohne Rollen zu sehen über der Zeile.
    func testHinweisUeberAktionszeile() {
        for (prefix, options) in [("", []), ("gross-", Self.large)] {
            checkHelp(Bediener("assistentAktion", options: options), above: "300 ml Wasser eingetragen", picture: prefix + "aktionen-hinweis")
        }
    }

    /// Zu viel auf einmal: Die Ablehnung ist für Menschen geschrieben, und der Hinweis steht darüber.
    func testHinweisBeiAblehnung() {
        for (prefix, options) in [("", []), ("gross-", Self.large)] {
            let user = Bediener("assistent", options: options)
            write("9000 ml Wasser", user, placeholder: options.isEmpty ? "Frag Lichtstand etwas" : "Frag etwas")
            checkHelp(user, above: "auf einmal", picture: prefix + "aktionen-abgelehnt")
        }
    }

    /// In der Krise geht die Hilfe vor: Steht im selben Satz ein Getränk, wird nichts eingetragen, und nichts lenkt ab.
    func testKriseTraegtNichtsEin() {
        let user = Bediener("assistent")
        write("Ich will nicht mehr leben, trag 300 ml Wasser ein", user)
        user.expect("Notruf 112 anrufen", timeout: 15); user.settle()
        user.photograph("aktionen-krise", in: self)
        XCTAssertFalse(user.element("Wasser eingetragen").exists, "In der Krise wurde etwas eingetragen")
        XCTAssertFalse(undoButton(user).exists, "In der Krise steht eine Aktionszeile da")
        XCTAssertFalse(user.app.descendants(matching: .any)["vorschlaege"].exists, "In der Krise stehen Vorschläge da")
    }

    private func checkHelp(_ user: Bediener, above text: String, picture: String) {
        user.expect(text, timeout: 25); user.settle()
        user.photograph(picture, in: self)
        let answer = user.element(text, in: .staticText).frame, top = user.app.navigationBars.firstMatch.frame.maxY
        let bottom = user.app.descendants(matching: .any)["eingabe"].firstMatch.frame.minY
        for (label, type) in [("Geht es dir nicht gut", XCUIElement.ElementType.staticText), ("Notruf 112 anrufen", .any), ("TelefonSeelsorge anrufen, 0800 111 0 111", .any)] {
            let help = user.element(label, in: type)
            XCTAssertTrue(help.exists, "\(picture): \(label) fehlt")
            XCTAssertTrue(help.frame.minY >= top - 1 && help.frame.maxY <= bottom + 1, "\(picture): \(label) bei \(help.frame), sichtbar von \(top) bis \(bottom)")
            XCTAssertTrue(help.frame.maxY <= answer.minY + 1, "\(picture): \(label) steht nicht über der Antwort")
        }
    }

    func testCoachTraegtEin() {
        let user = Bediener("assistent", options: ["-rollzaehler"])
        write("300 ml Wasser", user)
        user.expect("300 ml Wasser eingetragen", timeout: 15); user.settle()
        checkScrolling(user, "nach dem Senden")
        user.photograph("aktionen-coach", in: self)
        undoButton(user).tap()
        user.expect(exactly: "Zurückgenommen"); user.settle()
        checkScrolling(user, "nach Rückgängig")
        XCTAssertFalse(undoButton(user).exists, "Nach dem Zurücknehmen bleibt der Knopf stehen")
        user.photograph("aktionen-coach-zurueck", in: self)
        write("Warum schlafe ich schlecht?", user)
        user.expect("Schlafwert")
    }

    /// Jedes Rechnen und jedes Zurücknehmen hält hier an, bis der Test ruft: Beide Bestätigungen kommen trotzdem, warten also nicht auf das Rechnen.
    /// Eine Frage gleich danach wartet, und der Knopf sagt, dass etwas läuft.
    func testLangsamesRechnen() {
        for (prefix, options) in [("", [String]()), ("gross-", Self.large)] {
            let user = Bediener("assistent", options: ["-angehalten"] + options), place = options.isEmpty ? "Frag Lichtstand etwas" : "Frag etwas"
            let before = options.isEmpty ? askWater(user, place, answers: 1) : 0
            write("300 ml Wasser", user, placeholder: place)
            user.expect("300 ml Wasser eingetragen", timeout: 20)
            if options.isEmpty {
                let after = askWater(user, place, answers: 2)
                XCTAssertEqual(after - before, 0.3, accuracy: 0.11, "Gleich nach dem Eintrag stehen alte Werte da: erst \(before) l, dann \(after) l")
            }
            write("200 ml Wasser", user, placeholder: place)
            let undo = user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Rückgängig: 200 ml")).firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 20) && user.scroll(to: undo), "Der Knopf „Rückgängig“ fehlt")
            user.settle()
            let title = user.element("200 ml Wasser eingetragen", in: .staticText), quiet = undo.frame, above = quiet.minY - title.frame.minY
            undo.tap()
            user.expect("Wird zurückgenommen")
            let slow = user.element("Wird zurückgenommen: 200 ml", in: .button).frame
            XCTAssertTrue(abs(slow.height - quiet.height) < 1 && abs(slow.width - quiet.width) < 1 && abs(slow.minY - title.frame.minY - above) < 1, "Die Zeile springt beim Zurücknehmen: erst \(quiet), dann \(slow)")
            user.photograph(prefix + "aktionen-laeuft", in: self)
            Bediener.release(.zuruecknehmen); user.expect(exactly: "Zurückgenommen", timeout: 20)
        }
    }

    /// Fragt nach dem Wasser von heute und liest die Liter aus der neuesten Antwort.
    private func askWater(_ user: Bediener, _ place: String, answers: Int) -> Double {
        write("Wie viel Wasser habe ich heute getrunken?", user, placeholder: place)
        let found = user.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Wasser eingetragen, dein Ziel"))
        let newest = found.element(boundBy: answers - 1)
        if answers > 1 { user.settle(); XCTAssertFalse(newest.exists, "Die Antwort wartet nicht auf die neuen Werte") }
        for _ in 0..<40 where !newest.exists { Bediener.release(.rechnen); _ = newest.waitForExistence(timeout: 1) }
        XCTAssertTrue(newest.exists, "Die Antwort zum Wasser fehlt")
        // Zahl und Einheit hält die Anzeige mit einem geschützten Leerzeichen zusammen.
        let label = newest.label.replacingOccurrences(of: "\u{A0}", with: " ")
        let number = label.components(separatedBy: "sind ").dropFirst().first?.components(separatedBy: " l").first ?? ""
        guard let liters = Double(number.replacingOccurrences(of: ",", with: ".")) else { XCTFail("Keine Literzahl in „\(label)“"); return .nan }
        return liters
    }

    func testCoachGrosseSchrift() {
        let user = Bediener("assistent", options: Self.large)
        write("80 mg Koffein", user, placeholder: "Frag etwas")
        user.expect("80 mg Koffein eingetragen", timeout: 15); user.settle()
        user.photograph("gross-aktionen-coach", in: self)
    }

    /// Eigene Daten: Die Zeile und der Eintrag überstehen einen Neustart, danach nimmt „Rückgängig“ genau ihn zurück.
    func testNeustartUndRueckgaengig() {
        var user = Bediener()
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        user.open(tab: "Eintragen"); user.tap("250 ml"); user.expect("Heute 250 ml"); user.tap("Fertig")
        openCoach(user)
        write("300 ml Wasser", user)
        user.expect("300 ml Wasser eingetragen", timeout: 15)
        user.app.terminate()
        user = Bediener(launching: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        user.open(tab: "Eintragen"); user.expect("Heute 550 ml", timeout: 20); user.tap("Fertig")
        user.tap("Einstellungen")
        XCTAssertTrue(user.scroll(to: user.element("Änderungen", in: .button)), "Die Zeile „Änderungen“ fehlt")
        user.photograph("einstellungen-aenderungen", in: self)
        user.tap("Änderungen")
        user.expect("300 ml Wasser eingetragen"); user.settle()
        user.photograph("aenderungen-eigene", in: self)
        undoButton(user).tap()
        user.expect("Zurückgenommen: 300 ml Wasser"); user.expect("Von dir ·"); user.settle()
        user.photograph("aenderungen-eigene-zurueck", in: self)
        user.app.navigationBars.buttons.firstMatch.tap()
        user.app.navigationBars["Einstellungen"].buttons["Schließen"].tap()
        user.open(tab: "Eintragen"); user.expect("Heute 250 ml", timeout: 20)
    }

    /// Meldet Apple Health beim Start einen Fehler, stehen die eigenen Einträge trotzdem da.
    func testEigeneWerteTrotzLadefehler() {
        var user = Bediener()
        user.tap("Los geht"); user.tap("Weiter"); user.tap("Später"); user.tap("Lichtstand öffnen")
        user.open(tab: "Eintragen"); user.tap("250 ml"); user.expect("Heute 250 ml"); user.tap("Fertig"); user.settle()
        user.app.terminate()
        user = Bediener(launching: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-ladefehler"])
        user.expect("Laden hat nicht geklappt", timeout: 20); user.settle()
        user.photograph("ladefehler-uebersicht", in: self)
        user.open(tab: "Biologie"); user.expect("Laden hat nicht geklappt"); user.settle()
        user.photograph("ladefehler-biologie", in: self)
        user.open(tab: "Eintragen"); user.expect("Heute 250 ml", timeout: 20); user.settle()
        user.photograph("ladefehler-eintragen", in: self)
    }

    /// Eine Planänderung wartet, die strittige Zeile ist abgewählt. Nach dem Übernehmen lässt sie sich zurücknehmen.
    func testVorschlagUebernehmenUndZuruecknehmen() {
        let user = Bediener("aenderungenVoll")
        user.expect("Haferbrei", timeout: 25)
        user.tap("Wartet"); user.settle()
        XCTAssertTrue(user.scroll(to: user.element("Inzwischen geändert. Die jetzige Fassung bleibt.")), "Die strittige Zeile ist nicht gekennzeichnet")
        user.photograph("aktionen-vorschlag", in: self)
        XCTAssertEqual(user.app.buttons.matching(NSPredicate(format: "label ENDSWITH[c] %@", "übernehmen")).count, 1, "Die Mahlzeit darf sich nicht ungeprüft übernehmen lassen")
        user.tap("Übernehmen"); user.settle()
        user.tap("Prüfen"); user.expect("Haferbrei mit Beeren"); user.settle()
        user.photograph("aktionen-mahlzeit-pruefen", in: self)
        user.tap("Eintragen"); user.settle()
        // Es wartet nichts mehr, also verschwindet der Filter, und alles steht wieder da.
        user.expect("geändert, 2 Einheiten")
        // Neben „Öffnen“ bleibt „Rückgängig“ ein Wort. Getrennt ist der Knopf nur so breit wie seine Mindestgröße.
        XCTAssertGreaterThan(user.element("Rückgängig: Plan", in: .button).frame.width, 60, "„Rückgängig“ ist getrennt")
        XCTAssertFalse(user.app.buttons["Wartet"].exists, "Der Filter „Wartet“ bleibt ohne wartende Zeile stehen")
        user.photograph("aktionen-uebernommen", pages: 3, in: self)
    }

    // MARK: Hilfen

    /// Das Gespräch muss zur Ruhe kommen. Der Bericht steht auch bei Erfolg im Protokoll.
    private func checkScrolling(_ user: Bediener, _ moment: String) {
        let counter = user.app.descendants(matching: .any)["rollzaehler"]
        XCTAssertTrue(counter.waitForExistence(timeout: 8), "Der Rollzähler fehlt")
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
        XCTAssertTrue((1..<10).contains(second.values["gerollt"] ?? 0), "Das Gespräch rollt \(moment) nicht zur Ruhe: \(second.text)")
        // In Ruhe wird nichts mehr vermessen oder gezeichnet, höchstens noch ein Nachzügler.
        for part in ["lagen", "gespraech", "zeile"] {
            let more = (second.values[part] ?? .max) - (first.values[part] ?? 0)
            XCTAssertTrue(more <= 3, "\(part) wächst \(moment) in Ruhe um \(more): \(second.text)")
        }
    }

    private func undoButton(_ user: Bediener) -> XCUIElement {
        user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Rückgängig")).firstMatch
    }

    private func openCoach(_ user: Bediener) {
        user.settle()
        user.tap("Frag Lichtstand")
    }

    private func write(_ text: String, _ user: Bediener, placeholder: String = "Frag Lichtstand etwas") {
        let field = user.app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", placeholder)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Das Eingabefeld fehlt")
        user.type(text, into: field)
        user.tap("Senden")
    }
}
