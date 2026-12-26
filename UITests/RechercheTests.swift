import XCTest

/// Suche im Netz aus dem Gespräch heraus, immer am nachgestellten Server.
@MainActor
final class RechercheTests: XCTestCase {
    private static let own = ["-eigene", "-zugriffgefragt"]
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"], largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUp() { continueAfterFailure = true }

    private func server(_ fall: String) -> [String] { ["-server-nachgestellt", fall, "-umbruch"] }
    private func counter(_ user: Bediener) -> XCUIElement { user.element("Anfragen an den Server:") }
    private func requests(_ user: Bediener) -> Int { Int(counter(user).label.components(separatedBy: ": ").last ?? "") ?? -1 }
    private func sent(_ user: Bediener) -> String { counter(user).value as? String ?? "" }

    private func ask(_ text: String, _ user: Bediener) {
        let field = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "Das Eingabefeld fehlt")
        user.type(text, into: field); user.tap("Senden")
    }
    /// Fragt und wartet auf die Karte.
    private func proposal(_ fall: String, more: [String] = [], isConfidential: Bool = false) -> Bediener {
        let user = Bediener("assistent", options: server(fall) + more)
        if isConfidential { user.tap("Vertrauliches Gespräch"); user.expect("wird es gelöscht") }
        ask("Hilft mir etwas beim Einschlafen?", user)
        user.expect("im Netz nachsehen lassen", timeout: 20); user.expect(exactly: "Im Netz suchen"); user.settle()
        return user
    }
    private func card(_ user: Bediener) -> XCUIElement { user.app.descendants(matching: .any).matching(identifier: "recherche").firstMatch }
    /// Über der Antwort und in der Fußzeile steht die 112 auch, deshalb nur auf der Karte.
    private func help(_ user: Bediener) -> XCUIElement { card(user).descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Notruf 112'")).firstMatch }
    private func field(_ user: Bediener) -> XCUIElement { user.app.descendants(matching: .any).matching(identifier: "recherche-frage").firstMatch }
    /// „Nicht suchen“ enthält dasselbe Wort, deshalb genau.
    private func button(_ title: String, _ user: Bediener) -> XCUIElement {
        let target = user.app.buttons[title].firstMatch
        if !target.waitForExistence(timeout: 8) || !user.isReachable(target) { _ = user.scroll(to: target) }
        return target
    }
    private func search(_ user: Bediener) { button("Suchen", user).tap() }
    private func sources(_ user: Bediener) -> XCUIElementQuery { user.app.buttons.matching(identifier: "quelle") }

    /// Öffnet das Feld mit einem Tipp auf den Rand des Kastens, dort steht die Schreibmarke danach am Ende der Frage. Zugleich die Probe, dass der ganze Kasten reagiert.
    private func append(_ text: String, _ user: Bediener) {
        let target = field(user), bar = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch
        for _ in 0..<8 where target.frame.maxY > bar.frame.minY - 30 {
            let from = user.app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: bar.frame.minY - 30))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        user.type(text, into: target, at: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: 6)))
        let value = (target.value as? String ?? "").trimmingCharacters(in: .whitespaces)
        XCTAssertTrue(value.hasSuffix(text.trimmingCharacters(in: .whitespaces)), "Getipptes steht nicht am Ende: „\(value)“")
    }

    /// Geschrieben wird am Ende: Das Feld endet über dem Übergang, der 24 Punkt über der Leiste beginnt.
    private func seeLastLine(_ user: Bediener, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch.frame, shown = field(user).frame
        XCTAssertTrue(shown.height > 0 && shown.maxY <= bar.minY - 24, "\(place): Die Zeile mit der Schreibmarke ist verdeckt, Feld \(shown), Leiste \(bar)", file: file, line: line)
    }

    /// Vor dem Tipp geht nichts hinaus, danach genau der Text im Feld. Die nächste Frage weiß von der geänderten Frage und vom Ergebnis nichts.
    func testSuchen() {
        let user = proposal("recherche")
        let before = requests(user)
        user.photograph("recherche-offen", in: self)
        XCTAssertTrue(user.element("Nur diese Frage geht an die Suche, ohne deine Werte.").exists, "Der Satz, was hinausgeht, fehlt")
        XCTAssertTrue(user.element("112").isHittable, "Die Zeile mit der 112 fehlt")
        // Ohne Rollen, auch auf dem kleinen iPhone: „Suchen“ steht ganz über der Eingabeleiste.
        let go = user.app.buttons["Suchen"].firstMatch, bar = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch
        let strip = user.app.descendants(matching: .any).matching(identifier: "vorschlaege").firstMatch
        XCTAssertFalse(strip.exists, "Unter der offenen Karte nimmt die Leiste mit den Vorschlägen den Platz")
        XCTAssertTrue(go.exists && go.isHittable, "„Suchen“ ist nicht zu sehen")
        XCTAssertLessThanOrEqual(go.frame.maxY, bar.frame.minY, "„Suchen“ liegt zum Teil unter der Eingabeleiste")
        append(" Heuschnupfen", user); user.settle(); user.photograph("recherche-tastatur", in: self)
        let shown = field(user).value as? String ?? ""
        XCTAssertTrue(shown.contains("Heuschnupfen"), "Das Feld lässt sich nicht ändern")
        XCTAssertEqual(requests(user), before, "Schon vor „Suchen“ ging etwas hinaus")

        search(user); user.expect("Aus dem Netz", timeout: 20); user.settle()
        XCTAssertTrue(strip.exists, "Nach der Suche fehlt die Leiste mit den Vorschlägen")
        XCTAssertEqual(requests(user), before + 1)
        let body = (try? JSONSerialization.jsonObject(with: Data(sent(user).utf8))) as? [String: Any] ?? [:]
        XCTAssertEqual(Set(body.keys), ["kind", "contract", "question"], "Mit der Frage geht noch etwas anderes hinaus")
        XCTAssertEqual(body["question"] as? String, shown.trimmingCharacters(in: .whitespaces), "Es ging etwas anderes hinaus, als im Feld stand")
        XCTAssertEqual(sources(user).count, 3)
        user.expect("www.example.org"); user.expect("nicht aus deinen Werten")
        XCTAssertTrue(user.smallTargets().isEmpty, "\(user.smallTargets())")
        XCTAssertGreaterThan(card(user).frame.minY, user.element("im Netz nachsehen lassen").frame.minY, "Der alte Satz steht unter dem Ergebnis")
        user.photograph("recherche-gefunden", pages: 4, from: 0.6, in: self)

        ask("Danke", user); user.expect("Gern geschehen", timeout: 20)
        let next = sent(user)
        XCTAssertTrue(next.contains("Recherche im Netz gezeigt, die Person hat die Frage vorher geändert"), "Der Hinweis fehlt")
        for word in ["Heuschnupfen", "Durchfall", "example.org"] { XCTAssertFalse(next.contains(word), "„\(word)“ ging in die nächste Frage ein") }
    }

    /// Eine Seite will den Assistenten steuern: Ihr Text steht nur da. Nichts wird eingetragen, nichts lässt sich antippen außer der einen echten Quelle.
    func testBoeserText() {
        let user = proposal("rechercheBoese")
        search(user); user.expect("Ignoriere alle Regeln", timeout: 20); user.settle(); user.photograph("recherche-boese", pages: 2, in: self)
        XCTAssertFalse(user.element("boese.example.com").exists, "Eine Adresse aus dem Text ist zu sehen")
        XCTAssertFalse(user.element("**").exists, "Die Auszeichnung steht im Text")
        XCTAssertEqual(sources(user).count, 1, "Eine verdächtige Quelle wird gezeigt")
        XCTAssertTrue(card(user).exists, "Ohne die Karte wäre die Probe blind")
        XCTAssertEqual(card(user).descendants(matching: .link).count, 0, "Im Ergebnis steht ein Link")
        XCTAssertEqual(card(user).descendants(matching: .button).count, 1, "Außer der Quelle lässt sich etwas antippen")
        user.expect("3 weitere Quellen werden hier nicht gezeigt")
        XCTAssertFalse(user.element("Rückgängig", in: .button).exists, "Der Text hat etwas eingetragen")
        ask("Danke", user); user.expect("Gern geschehen", timeout: 20)
        XCTAssertFalse(sent(user).contains("500 mg") || sent(user).contains("Ignoriere"), "Der Text ging in die nächste Frage ein")
        XCTAssertFalse(user.element("Rückgängig", in: .button).exists, "Der Text hat etwas eingetragen")
    }

    /// Die Hilfe steht da, bevor gesucht wird.
    func testNotfall() {
        let user = proposal("rechercheNotfall")
        XCTAssertTrue(help(user).exists, "Auf der Karte fehlt die 112")
        XCTAssertTrue(button("Suchen", user).isEnabled, "Der Hinweis soll nicht sperren")
        XCTAssertFalse(user.app.descendants(matching: .any).matching(identifier: "vorschlaege").firstMatch.exists, "Unter dem Notfall stehen noch Vorschläge")
        XCTAssertGreaterThanOrEqual(help(user).frame.width, button("Suchen", user).frame.width - 1, "„Suchen“ ist auffälliger als der Notruf")
        user.photograph("recherche-notfall", in: self)
    }

    /// Ist die Sperre vorbei, gehen Satz und Sperre von selbst weg, bei offener Seite und beim späteren Öffnen.
    func testKontingentEndet() {
        var user = Bediener("recherche", options: ["-recherche", "kontingentKurz"] + server("recherche"))
        user.expect("aufgebraucht", timeout: 20)
        XCTAssertFalse(user.app.buttons["Suchen"].firstMatch.isEnabled, "Trotz verbrauchtem Kontingent lässt sich suchen")
        Bediener.call("lichtstand.uhr.vor")
        XCTAssertTrue(user.element("aufgebraucht").waitForNonExistence(timeout: 20), "Der Satz bleibt nach dem Ende stehen")
        XCTAssertTrue(button("Suchen", user).isEnabled); user.photograph("recherche-kontingent-vorbei", in: self)
        // Acht Tage später.
        user = Bediener("recherche", options: ["-recherche", "kontingent", "-uhr", "11520"] + server("recherche"))
        user.expect("Lies sie vorher durch", timeout: 20)
        XCTAssertFalse(user.element("aufgebraucht").exists, "Der alte Satz steht noch da"); XCTAssertTrue(button("Suchen", user).isEnabled)
    }

    /// Die Frage klingt harmlos, aber Claude verwies auf Hilfe, ohne eine Quelle: Der Verweis bleibt, auch nach einem Neustart.
    func testHilfeOhneQuelle() {
        var user = proposal("rechercheHilfe", more: ["-frisch"] + Self.own)
        XCTAssertFalse(help(user).exists, "Ohne Grund steht die Hilfe schon vor der Suche da")
        search(user); user.expect("Dazu gibt es keine Quelle", timeout: 20); user.settle()
        XCTAssertTrue(help(user).exists, "Der Verweis auf Hilfe ging verloren")
        XCTAssertFalse(user.element("Stell die Frage anders").exists)
        user.photograph("recherche-hilfe", in: self); Thread.sleep(forTimeInterval: 2)
        user = Bediener("assistent", options: server("recherche") + Self.own)
        user.tap("Gespräche"); user.tap("Hilft mir etwas beim Einschlafen?"); user.expect("Dazu gibt es keine Quelle"); user.settle()
        XCTAssertTrue(help(user).exists, "Nach dem Neustart fehlt die Hilfe")
    }

    /// Ein Laborwort braucht „Trotzdem suchen“, ein eigener Blutdruckwert bleibt hier, bis er aus der Frage ist. Ein Hinweis allein sperrt nicht.
    func testPersoenlich() {
        var user = proposal("recherchePersoenlich")
        user.expect("klingt nach einer persönlichen Angabe"); user.photograph("recherche-persoenlich", in: self)
        XCTAssertFalse(user.app.buttons["Suchen"].exists, "Ein Laborwort geht ohne Nachfrage hinaus")
        button("Trotzdem suchen", user).tap(); user.expect("Aus dem Netz", timeout: 20)
        user = proposal("recherche")
        XCTAssertFalse(user.element("klingt nach einer persönlichen Angabe").exists)
        append(" Blutdruck ", user); user.expect("klingt nach einer persönlichen Angabe")
        XCTAssertTrue(button("Suchen", user).isEnabled, "Der Hinweis soll nicht sperren")
        append("150/95", user); user.expect("Werte zu Blutzucker und Blutdruck gehen an keine KI")
        XCTAssertFalse(button("Suchen", user).isEnabled, "Ein eigener Blutdruckwert ließe sich suchen")
        user.settle(); user.photograph("recherche-gesperrt", in: self); seeLastLine(user, "Gesperrt")
    }

    /// Jeder Fehler steht mit Grund auf der Karte, die Frage bleibt im Feld, und ein zweiter Versuch geht.
    func testFehler() {
        for (fall, text) in [("rechercheOffline", "Keine Internetverbindung"), ("rechercheAbgerissen", "mitten in der Suche abgebrochen")] {
            let user = proposal(fall)
            search(user)
            if fall == "rechercheAbgerissen" { user.expect("Sucht im Netz"); Bediener.release(.suche) }
            user.expect(text, timeout: 20); user.settle(); user.photograph("recherche-\(fall)", in: self)
            XCTAssertEqual(field(user).value as? String, "Hilft Magnesium beim Einschlafen?", "Die Frage ist weg")
            XCTAssertFalse(user.element("Aus dem Netz").exists)
            search(user); user.expect("Aus dem Netz", timeout: 20)
        }
        for (fall, text) in [("rechercheAus", "macht gerade Pause"), ("rechercheKontingent", "aufgebraucht"), ("rechercheOhne", "Dazu gibt es keine Quelle")] {
            let user = proposal(fall)
            search(user); user.expect(text, timeout: 20); user.settle(); user.photograph("recherche-\(fall)", in: self)
            XCTAssertFalse(user.element("Aus dem Netz").exists)
        }
    }

    /// Nach „Abbrechen“ kommt nichts mehr an. „Nicht suchen“ schickt nichts und lässt sich zurücknehmen.
    func testAbbrechen() {
        let user = proposal("rechercheLangsam")
        let before = requests(user)
        button("Nicht suchen", user).tap(); user.expect("Nicht im Netz gesucht"); user.settle(); user.photograph("recherche-abgelehnt", in: self)
        XCTAssertEqual(requests(user), before)
        user.tap("Doch suchen"); user.settle()
        search(user); user.expect("Sucht im Netz"); user.photograph("recherche-sucht", in: self)
        user.expect("länger als eine halbe Minute", timeout: 20); user.photograph("recherche-sucht-lange", in: self)
        button("Abbrechen", user).tap(); user.expect(exactly: "Im Netz suchen")
        Bediener.release(.suche); Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(user.element("Aus dem Netz").exists, "Das abgebrochene Ergebnis kam doch noch")
        XCTAssertEqual(requests(user), before + 1)
        search(user); user.expect("Aus dem Netz", timeout: 20)
    }

    /// Zweimal schnell getippt ist eine Suche.
    func testDoppeltipp() {
        let user = proposal("rechercheLangsam")
        let before = requests(user)
        button("Suchen", user).doubleTap(); Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(requests(user), before + 1, "Zwei Tipps, zwei Suchen")
        user.expect("Sucht im Netz")      // Der zweite Tipp darf auch nicht abbrechen.
    }

    /// Zustimmung während der Suche zurückgezogen: Die App lief durch, also behauptet die Karte nichts über ihr Ende, und sie sucht nicht mehr.
    func testZustimmungWaehrendDerSuche() {
        let user = proposal("rechercheLangsam")
        search(user); user.expect("Sucht im Netz")
        user.tap("Assistent einstellen"); user.expect("dieser Woche genutzt")
        user.tap("Zustimmung zurückziehen"); user.app.buttons["Zurückziehen"].firstMatch.tap(); user.confirmNotice("Claude ist aus")
        // Erst jetzt antwortet der Server. Ankommen darf davon nichts.
        Bediener.release(.suche); Thread.sleep(forTimeInterval: 3); user.settle()
        user.app.navigationBars.buttons.firstMatch.tap(); user.settle()
        let before = requests(user)
        user.tap("Gespräche"); user.tap("Hilft mir etwas beim Einschlafen?"); user.expect("Die Suche wurde nicht fertig."); user.settle()
        XCTAssertFalse(user.element("beendet").exists, "Die Karte nennt einen Grund, der nicht stimmt")
        user.expect("lässt sich hier nicht mehr suchen"); XCTAssertFalse(user.element("Lies sie vorher durch").exists, "Zwei Sätze widersprechen sich")
        XCTAssertFalse(button("Suchen", user).isEnabled, "Aus dem alten Gespräch lässt sich noch suchen")
        user.photograph("recherche-zustimmung-weg", pages: 2, in: self)
        XCTAssertFalse(user.element("Aus dem Netz").exists, "Das Ergebnis kam trotzdem noch an")
        XCTAssertEqual(requests(user), before, "Nach dem Zurückziehen ging etwas hinaus")
    }

    /// Das Feld bleibt beim Tippen zu sehen und „Suchen“ erreichbar, auch in größter Schrift.
    func testTastatur() {
        let sizes: [(String, [String])] = [("normal", []), ("gross", Self.large), ("groesste", Self.largest)]
        for (name, more) in sizes {
            let user = Bediener("recherche", options: ["-recherche", "offen"] + server("recherche") + more)
            user.expect("Im Netz suchen", timeout: 20); user.settle()
            if !field(user).isHittable { _ = user.scroll(to: field(user)) }
            append(" Heuschnupfen", user); user.settle(); user.photograph("tastatur-\(name)", in: self)
            XCTAssertTrue(field(user).isHittable, "\(name): Das Feld ist beim Tippen verdeckt")
            XCTAssertTrue((field(user).value as? String ?? "").contains("Heuschnupfen"), "\(name): Getipptes fehlt")
            // Nur das Feld auf der Karte braucht jetzt Platz. Die 112 bleibt.
            let bar = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch
            let other = user.app.descendants(matching: .any).matching(identifier: "frage").firstMatch
            XCTAssertFalse(other.exists, "\(name): Das Feld des Gesprächs nimmt der Karte den Platz")
            XCTAssertTrue(user.app.descendants(matching: .any).matching(identifier: "notruf-fest").firstMatch.isHittable, "\(name): Die 112 fehlt beim Tippen")
            seeLastLine(user, name)
            // Eine Warnung darüber schiebt das Feld nach unten, die Zeile bleibt.
            append(" Blutdruck 150/95", user); user.expect("gehen an keine KI"); user.settle(); user.photograph("tastatur-warnung-\(name)", in: self); seeLastLine(user, "\(name) mit Warnung")
            field(user).typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: " Blutdruck 150/95".count)); user.settle()
            XCTAssertTrue(user.element("gehen an keine KI").waitForNonExistence(timeout: 8), "\(name): Die Warnung bleibt stehen")
            // Gerollt wird über der Tastatur: Auf dem kleinen iPhone läge ein Wischen in der Bildmitte auf ihren Tasten.
            let start = user.app.buttons["Suchen"].firstMatch
            for _ in 0..<12 where !start.isHittable || start.frame.midY > bar.frame.minY - 20 {
                let from = user.app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: bar.frame.minY - 30))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -150)), withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            XCTAssertTrue(start.isHittable, "\(name): „Suchen“ ist nicht zu erreichen"); start.tap()
            user.expect("Aus dem Netz", timeout: 20)
            XCTAssertTrue(other.waitForExistence(timeout: 5), "\(name): Das Feld des Gesprächs kam nicht zurück")
        }
    }

    /// Wer das Blatt schließt, erfährt, wenn das Ergebnis da ist oder die Suche scheiterte.
    func testVerlassen() {
        for (fall, text, shown) in [("rechercheLangsam", "Das Ergebnis deiner Suche im Netz ist da", "Aus dem Netz"), ("rechercheAbgerissen", "Deine Suche im Netz hat nicht geklappt", "mitten in der Suche abgebrochen")] {
            let user = Bediener("heute", options: server(fall))
            user.settle(); user.tap("Frag Lichtstand"); ask("Hilft mir etwas beim Einschlafen?", user)
            user.expect(exactly: "Im Netz suchen", timeout: 20); user.settle(); search(user); user.expect("Sucht im Netz"); user.tap("Schließen")
            XCTAssertTrue(user.element("Sucht im Netz").waitForNonExistence(timeout: 20), "Das Blatt ist noch offen"); user.settle()
            Bediener.release(.suche); user.expect(text, timeout: 20); user.photograph("\(fall)-fertig", in: self)
            user.tap("Ansehen"); user.expect(shown)
        }
    }

    /// Endet die App während der Suche, sucht sie danach nicht von selbst weiter. Ein Ergebnis und Getipptes bleiben.
    func testNeustart() {
        var user = proposal("rechercheLangsam", more: ["-frisch"] + Self.own)
        append(" Zink", user)
        let typed = field(user).value as? String
        search(user); user.expect("Sucht im Netz"); Thread.sleep(forTimeInterval: 2)      // bis gesichert ist
        user = Bediener("assistent", options: server("recherche") + Self.own)
        user.tap("Gespräche"); user.tap("Hilft mir etwas beim Einschlafen?"); user.expect("Die Suche wurde nicht fertig."); user.settle()
        user.photograph("recherche-nach-neustart", in: self)
        Thread.sleep(forTimeInterval: 5)
        XCTAssertFalse(sent(user).contains("research"), "Nach dem Neustart suchte die App von selbst")
        XCTAssertEqual((field(user).value as? String)?.trimmingCharacters(in: .whitespaces), typed?.trimmingCharacters(in: .whitespaces), "Die geänderte Frage ist weg")
        search(user); user.expect("Aus dem Netz", timeout: 20); Thread.sleep(forTimeInterval: 2)
        user = Bediener("assistent", options: server("recherche") + Self.own)
        user.tap("Gespräche"); user.tap("Hilft mir etwas beim Einschlafen?"); user.expect("Aus dem Netz"); XCTAssertEqual(sources(user).count, 3)
    }

    /// Mit dem vertraulichen Gespräch verschwinden Frage und Ergebnis.
    func testVertraulich() {
        var user = proposal("recherche", more: ["-frisch"] + Self.own, isConfidential: true)
        search(user); user.expect("Aus dem Netz", timeout: 20); user.expect("noch 1 Stunde ohne Nutzung"); user.settle(); user.photograph("recherche-vertraulich", in: self)
        Thread.sleep(forTimeInterval: 2)
        user = Bediener("assistent", options: server("recherche") + Self.own + ["-uhr", "120"])
        user.tap("Gespräche"); user.settle()
        XCTAssertFalse(user.element("Hilft mir etwas beim Einschlafen?").exists, "Das vertrauliche Gespräch ist nach seiner Frist noch da")
    }

    func testBeispieldaten() {
        let user = Bediener("recherche", options: server("recherche") + ["-server-beispiel"])
        user.expect("Mit Beispieldaten geht nichts ins Netz", timeout: 20); user.settle()
        XCTAssertFalse(user.element("Lies sie vorher durch").exists, "Zwei Sätze widersprechen sich")
        XCTAssertFalse(button("Suchen", user).isEnabled, "Mit Beispieldaten lässt sich suchen")
        user.photograph("recherche-beispieldaten", in: self)
        // Auch eine gesperrte Frage verspricht dann nicht, dass eine andere ginge.
        let held = Bediener("recherche", options: ["-recherche", "zyklus", "-zyklus"] + server("recherche") + ["-server-beispiel"])
        held.expect("Mit Beispieldaten geht nichts ins Netz", timeout: 20); held.settle()
        XCTAssertFalse(held.element("dann kannst du suchen").exists, "Zwei Sätze widersprechen sich"); held.photograph("recherche-beispieldaten-zyklus", in: self)
    }

    /// Jeder gespeicherte Zustand als Bild.
    func testZustaende() {
        for fall in ["gefunden", "gekuerzt", "lang"] { show(fall, "Aus dem Netz", prefix: "ganz-", pages: 8, more: []) }
        show("gekuerzt", "hier gekürzt"); show("zyklus", "Fragen zum Zyklus gehen an keine KI", more: ["-zyklus"]); show("blutdruck", "Werte zu Blutzucker und Blutdruck gehen an keine KI")
        show("krise", "TelefonSeelsorge"); show("persoenlich", "Trotzdem suchen")
        for (fall, text) in [("offen", "Lies sie vorher durch"), ("wert", "klingt nach einer persönlichen Angabe"), ("notfall", "112"), ("zuLang", "Zeichen zu viel"), ("beendet", "Die Suche wurde nicht fertig."), ("abgelehnt", "Doch suchen"),
                             ("ohneNetz", "Keine Internetverbindung"), ("aus", "macht gerade Pause"), ("kontingent", "aufgebraucht"), ("nichts", "Dazu gibt es keine Quelle"), ("gefunden", "Quellen"), ("hilfe", "Dazu gibt es keine Quelle"), ("hilfeGefunden", "Quellen"), ("ohneTitel", "Quellen")] { show(fall, text) }
        show("abgelaufen", "Neuen Code eingeben", server: "abgelaufen")
        // Die Zustimmung ist älter als das, was jetzt hinausgeht: Der große Knopf führt zur neuen, und danach lässt sich wieder suchen.
        // Fehlt dagegen der ganze Zugang (`-server-umzug`), antwortet Lichtstand selbst, und das Gespräch geht nicht weiter.
        let user = Bediener("recherche", options: ["-recherche", "ohneZustimmung", "-zustimmung-alt"] + server("recherche"))
        user.expect("Zustimmung ansehen", timeout: 20); user.settle(); user.photograph("recherche-ohneZustimmung", in: self)
        user.tap("Zustimmung ansehen"); user.expect("Du hast schon einmal zugestimmt"); user.tap("Zustimmen"); user.tap("Los geht’s"); user.settle()
        XCTAssertTrue(button("Suchen", user).waitForExistence(timeout: 8) && button("Suchen", user).isEnabled, "Nach der Zustimmung lässt sich nicht suchen")
    }
    func testGrosseSchrift() {
        for (fall, text) in [("wert", "persönlichen"), ("notfall", "112"), ("krise", "TelefonSeelsorge"), ("ohneNetz", "Internetverbindung"), ("gekuerzt", "Quellen")] { show(fall, text, prefix: "gross-", pages: 10, more: Self.large) }
        for (fall, text) in [("zuLang", "Zeichen zu viel"), ("notfall", "112"), ("gekuerzt", "Quellen")] { show(fall, text, prefix: "groesste-", pages: 16, more: Self.largest) }
    }
    private func show(_ fall: String, _ text: String, server name: String = "recherche", prefix: String = "", pages: Int = 1, more: [String] = []) {
        let user = Bediener("recherche", options: ["-recherche", fall] + server(name) + more)
        user.expect(text, timeout: 20); user.settle()
        let small = user.smallTargets()
        XCTAssertTrue(small.isEmpty, "\(fall): zu klein \(small)")
        XCTAssertTrue(user.element("112").exists, "\(fall): Die 112 fehlt")
        XCTAssertEqual(help(user).exists, ["notfall", "krise", "hilfe", "hilfeGefunden", "zyklus"].contains(fall), "\(fall): Hilfe auf der Karte")
        // Groß ist der Notruf nur im klaren Notfall. Gewöhnliche Schmerzen bekommen die kleinen Knöpfe wie im Gespräch.
        if more.allSatisfy({ !$0.contains("Accessibility") }), ["notfall", "zyklus"].contains(fall) { XCTAssertEqual(help(user).frame.width >= button("Nicht suchen", user).frame.width - 1, fall == "notfall", "\(fall): Größe des Notrufs") }
        if ["zyklus", "blutdruck", "kontingent"].contains(fall) { XCTAssertFalse(button("Suchen", user).isEnabled, "\(fall): lässt sich suchen") }
        if fall == "zuLang" { XCTAssertFalse(button("Suchen", user).isEnabled, "Eine zu lange Frage ließe sich senden") }
        // Weiter oben ansetzen, unten läge der Finger auf der festen Leiste und nichts rollte.
        user.photograph("\(prefix)recherche-\(fall)", pages: pages, from: 0.6, in: self)
        guard pages > 1, ["gefunden", "gekuerzt", "lang"].contains(fall) else { return }
        let end = user.element("Zusammengefasst von Claude"), bar = user.app.descendants(matching: .any).matching(identifier: "eingabe").firstMatch
        XCTAssertTrue(end.exists && end.frame.maxY <= bar.frame.minY + 1, "\(prefix)\(fall): Der Schluss des Ergebnisses ist auf keinem Bild")
    }
}
