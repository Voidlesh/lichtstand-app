#if DEBUG
import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation
import SwiftUI

/// Nur für Tests im Simulator: antwortet an Stelle des Servers, ohne Netz. Start: `-server-nachgestellt <Fall>`, dazu
/// `-zustimmung-alt` für eine Zustimmung, die nicht mehr reicht, `-server-neu` für einen iPhone-Stand ohne Zustimmung und Anmeldung, `-server-umzug`, wenn dabei Claude noch gewählt ist, und
/// `-alter-schluessel`, wenn außerdem ein eigener Schlüssel aus Fassung 1.0 da ist. Die Ströme sind gebaut wie die in `Vertrag/beispiele`.
final class NachgestellterServer: URLProtocol, @unchecked Sendable {
    /// Fälle bis `offlineSpaet` scheitern nur beim ersten Mal, damit „Nochmal versuchen“ etwas findet.
    enum Fall: String {
        case abgerissen, ueberlastet, zeitlimit, offline
        /// Wie `offline`, aber erst, wenn das Blatt zu ist oder im Eingabefeld wieder etwas steht.
        case offlineSpaet
        /// `lang`: jede Antwort ist lang, für einen Verlauf zum Rollen.
        case lang
        case text, werkzeug, eintragen, mahlzeit, plan, aenderung, routine
        /// `kontingentKurz`: Die Sperre endet nach zehn Minuten, so lange wartet kein Test. Er stellt die Uhr vor (`Zuruf`).
        case ablehnung, abgeschnitten, schema, kontingent, kontingentKurz, pause, veraltet, zulang, eintragZulang, verlauf, abgelaufen, gesperrt, haengt
        case loeschenOffline, falscherCode, eintragSchema, eintragAbgerissen, keinEssen
        /// Deine eigene KI. `ki`: noch nichts eingerichtet, die KI meldet sich nach dem Ruf `Halt.ki`. Ab `kiVerbunden` ist alles eingerichtet.
        case ki, kiComputer, kiZweimal, kiVorher, kiAdresse, kiVerbunden, kiOffline, kiPause, kiAlt, kiAbgelaufen, kiBeendet
        /// `kiWartet`: Es meldet sich niemand. `kiLeer`: alle Bereiche frei, aber keine KI. `kiFund`: angemeldet, ohne Stand auf dem iPhone. `kiRest`: Eine
        /// frühere Kopie lässt sich nicht mehr löschen. `kiAblehnung`: Der Server nimmt einen Bereich nicht.
        case kiWartet, kiCodeZuEnde, kiCodeOffline, kiErlaubenOffline, kiLeer, kiOhneBereich, kiFund, kiRest, kiAblehnung, kiLaedt
        /// `kiErlaubenVerloren`: Das Erlauben wirkt, dann ist das Netz weg bis zum Ruf `Halt.netz`. `…Kurz`: nur die eine Antwort fehlt. `kiChatGPT`: Es meldet sich ChatGPT. `kiEine`: Nur Claude ist verbunden.
        /// `kiAbgelaufenVerbunden`: Die Anmeldung läuft ab, nachdem die Verbindungen geladen waren.
        case kiErlaubenVerloren, kiErlaubenVerlorenKurz, kiChatGPT, kiEine, kiAbgelaufenVerbunden
        /// Eine KI darf ändern, siehe `offer`. `kiAendernOffline`: Nach dem Abholen ist das Netz weg. `kiZurueckgezogen`: Die KI nimmt ihren Vorschlag nach dem Ruf `Halt.rueckzug` zurück.
        /// `kiDirekt`: „Planänderungen ohne Nachfrage“ ist an, und nach der ersten Änderung kommt eine zweite am selben Plan. `kiZweiKIs`: Claude und ChatGPT schlagen beide etwas vor.
        case kiDirekt, kiZweiKIs
        case kiPlan, kiKonflikt, kiZwei, kiMahlzeit, kiEintrag, kiAendernOffline, kiZurueckgezogen
        /// Umbenennen auf altem Stand: nach „Rückgängig“, nach einer eigenen Änderung am Namen, mit unbekanntem Stand. `kiRechtOffen`: Auf neue Rechte kommt keine Antwort.
        case kiRueckgaengig, kiGeaendert, kiUnbekannt, kiRechtOffen
        /// `merken`: eine Zeile, `vorschlagen`: mehrere, eine davon geschützt.
        case diagramm, merken, vorschlagen
        /// Zum Foto: aufgebrauchte Fotos (erst beim Senden, schon vorher bekannt), eine Aufforderung auf dem Bild, ein Plan, nichts zu erkennen.
        case neueMengen, fotoGrenze, fotoLeer, fotoKoffein, fotoPlan, fotoUnklar
        /// Nach drei Wörtern wartet die Antwort auf den Ruf `Halt.antwort`.
        case angehalten
        /// Suche im Netz, siehe `NachgestellteRecherche`.
        case recherche, recherchePersoenlich, rechercheNotfall, rechercheBoese, rechercheOhne, rechercheOffline, rechercheAbgerissen, rechercheAus, rechercheKontingent, rechercheLangsam, rechercheHilfe
        /// Liest die nächsten sieben Tage im Kalender. `terminBefehl`: folgt danach einem Titel, der wie eine Anweisung klingt.
        case termine, terminBefehl
        /// `checkIn`: legt einen Check-in an. `checkInLauf`: will in einem Lauf etwas eintragen.
        case checkIn, checkInLauf
        /// Wie `offline`, aber bei jedem Versuch.
        case offlineImmer
        var isOnce: Bool { [.abgerissen, .ueberlastet, .zeitlimit, .offline, .offlineSpaet, .kontingentKurz].contains(self) }
    }

    static let fall: Fall? = {
        let args = Pruefansicht.arguments
        guard let i = args.firstIndex(of: "-server-nachgestellt"), args.indices.contains(i + 1) else { return nil }
        return Fall(rawValue: args[i + 1]) ?? .text
    }()
    static let isOn = fall != nil
    /// `-server-beispiel`: Beispieldaten sperren den Server wie in der echten App.
    static let isDemo = isOn && Pruefansicht.arguments.contains("-server-beispiel")
    static let isMoved = isOn && Pruefansicht.arguments.contains("-server-umzug")
    static let isSignedIn = isOn && !isMoved && !Pruefansicht.arguments.contains("-server-neu")
    static let hasOldKey = Pruefansicht.arguments.contains("-alter-schluessel")

    /// Schlüsselbund im Arbeitsspeicher, damit kein Test etwas auf dem Simulator hinterlässt.
    static let store = Speicher()
    final class Speicher: TokenStore, @unchecked Sendable {
        private let lock = NSLock()
        private var token: ServerToken?
        init() {
            guard isSignedIn else { return }
            let seconds: Double = [.abgelaufen, .kiAbgelaufen, .kiAbgelaufenVerbunden].contains(fall) ? -60 : 3600
            let text = #"{"access":"a","refresh":"r","expires":\#(Date().timeIntervalSinceReferenceDate + seconds),"isExpired":false,"signIn":"test"}"#
            token = try? JSONDecoder().decode(ServerToken.self, from: Data(text.utf8))
        }
        func read() throws -> ServerToken? { lock.withLock { token } }
        func save(_ token: ServerToken) throws { lock.withLock { self.token = token } }
        func delete() throws { lock.withLock { token = nil } }
    }

    /// Zählt jede Anfrage. Der UI-Test liest die Zahl vom Bildschirm.
    @MainActor @Observable final class Zaehler {
        static let shared = Zaehler()
        fileprivate(set) var count = 0
        /// Der letzte Anfragekörper im Wortlaut.
        fileprivate(set) var lastBody = ""
    }

    // MARK: Anfrage annehmen

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private var isStopped = false
    private static let lock = NSLock()
    private static var questions = 0
    /// So viele Anfragen an Claude sind noch offen.
    private static var open = 0
    static var isBusy: Bool { lock.withLock { open > 0 } }

    override func stopLoading() { Self.lock.withLock { isStopped = true } }

    override func startLoading() {
        let path = request.url?.path() ?? "", method = request.httpMethod ?? "GET", body = Self.body(of: request)
        Task { @MainActor in Zaehler.shared.count += 1; Zaehler.shared.lastBody = body.withoutPictures.json }
        Task.detached { [self] in await answer(path, method, body) }
    }

    private static func body(of request: URLRequest) -> JSONValue {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 32_768)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        }
        return (try? JSONValue(data: data)) ?? .null
    }

    private func answer(_ path: String, _ method: String, _ body: JSONValue) async {
        switch path {
        case "/auth/v1/signup":
            if Self.fall == .falscherCode { await reply(403, ["message": "invite_invalid"]) } else { await reply(200, Self.token) }
        case "/auth/v1/token":
            if [.abgelaufen, .kiAbgelaufen, .kiAbgelaufenVerbunden].contains(Self.fall) { await reply(400, ["error_code": "refresh_token_not_found"]) } else { await reply(200, Self.token) }
        case "/functions/v1/account" where method == "DELETE":
            if [.loeschenOffline, .kiOffline, .kiAlt].contains(Self.fall) { fail(.notConnectedToInternet) } else { await reply(204, nil) }
        case _ where path.hasPrefix("/functions/v1/sync") || path.hasPrefix("/functions/v1/connect") || path.hasPrefix("/auth/v1/oauth") || path.hasPrefix("/auth/v1/user"):
            await copy(path, method, body)
        case "/functions/v1/account":
            await reply(200, ["features": ["ai": true, "sync": .bool(Self.fall != .kiPause), "mcp_read": .bool(Self.fall != .kiPause)], "models": ["standard", "thorough"], "quota": Self.quota(Self.fall == .kontingent ? 1 : 0.42), "photos_left": Self.fall == .fotoLeer ? 0 : 27, "sharing": Self.numbers])
        case "/functions/v1/ai": await ask(body)
        default: await reply(404, ["type": "error", "code": "not_found"])
        }
    }

    /// Wartet auf das, was der Test tut, statt auf eine feste Zeit. Kommt nichts, scheitert die Anfrage kurz vor der Zeitgrenze von 60 Sekunden.
    @MainActor private static func untilBusyElsewhere() async {
        let talks = Gespraeche.shared
        for _ in 0..<500 {
            guard talks.isVisible, !talks.hasDraft else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private static let token: JSONValue = ["access_token": "neu", "refresh_token": "neu", "expires_in": 3600]
    private static var nextMonday: DayKey { DayKey.today.trainingMonday.adding(7) }
    private static func quota(_ used: Double) -> JSONValue {
        let monday = nextMonday.start()
        return ["used": .number(used), "resets_at": .string(monday.formatted(.iso8601))]
    }

    // MARK: Deine eigene KI

    private static let areaNames = ["sleep", "recovery", "load", "stress", "vitals", "training", "nutrition", "journal", "body"]
    private static let numbers: JSONValue = .object(Dictionary(uniqueKeysWithValues: areaNames.map { ($0, JSONValue.number(1)) }))
    private static var isPrepared: Bool { [.kiVerbunden, .kiOffline, .kiPause, .kiAlt, .kiAbgelaufen, .kiBeendet, .kiLeer, .kiOhneBereich, .kiAblehnung, .kiLaedt, .kiEine, .kiRechtOffen, .kiAbgelaufenVerbunden].contains(fall) || isChanging }
    private static var isChanging: Bool { [.kiDirekt, .kiZweiKIs, .kiPlan, .kiKonflikt, .kiZwei, .kiMahlzeit, .kiEintrag, .kiAendernOffline, .kiZurueckgezogen, .kiRueckgaengig, .kiGeaendert, .kiUnbekannt].contains(fall) }

    /// Ganze Sekunden: Die Liste vom Server und die gesicherte müssen denselben Beginn einer Verbindung nennen, sonst gilt sie als neu und der Schalter als aus.
    private static let started = Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down))
    /// Mit `-ohne-nachfrage` gilt der Schalter auch in den anderen Fällen.
    private static var skipsAsking: Bool { fall == .kiDirekt || Pruefansicht.arguments.contains("-ohne-nachfrage") }

    private static func link(_ number: Int, _ label: String, _ name: String, _ address: String, days: Double, used: Double?, _ areas: [String], writing: [String] = []) -> JSONValue {
        func ago(_ days: Double) -> JSONValue { .string(started.addingTimeInterval(-days * 86_400).formatted(.iso8601)) }
        return ["id": .string("00000000-0000-4000-8000-00000000000\(number)"), "client_id": .string("00000000-0000-4000-9000-00000000000\(number)"), "label": .string(label), "client_name": .string(name),
                "address": .string(address), "created_at": ago(days), "last_used": used.map(ago) ?? .null, "areas": .array(areas.map { .string($0) }), "write_areas": .array(writing.map { .string($0) })]
    }
    private static let claude = "https://claude.ai/api/mcp/auth_callback", chatgpt = "https://chatgpt.com/connector_platform_oauth_redirect", computer = "http://localhost:4711/callback"

    /// Verbindungen und Stand des laufenden Verbindens. Nur hinter `lock` benutzen.
    private static var links: [JSONValue] = startLinks()
    /// In einzelnen Schritten, damit der Übersetzer jeden Typ sofort kennt.
    private static func startLinks() -> [JSONValue] {
        guard isPrepared || fall == .kiFund, fall != .kiLeer else { return [] }
        let first: JSONValue = link(1, "Claude", "Claude", claude, days: 40, used: 21, ["sleep", "recovery"])
        let second: JSONValue = link(2, "ChatGPT", "ChatGPT", chatgpt, days: 12, used: 1.2, ["training"], writing: fall == .kiZweiKIs ? ["training"] : [])
        let areas: [String] = isChanging ? ["sleep", "recovery", "training", "nutrition", "journal"] : ["sleep", "recovery", "training"]
        let third: JSONValue = link(3, "Claude", "Claude", claude, days: 3, used: 0.1, areas, writing: isChanging ? ["training", "nutrition", "journal"] : [])
        if fall == .kiZweiKIs { return [second, third] }
        return fall == .kiEine || fall == .kiRechtOffen || isChanging ? [third] : [first, second, third]
    }
    private static var pairingState = "open", hasFailed = false, hasLost = false, isBack = false, isWithdrawn = false

    // MARK: Änderungen der eigenen KI

    /// Was die App zuletzt über das Training geschickt hat. Daraus nimmt die KI Kennungen und Fassungen, wie beim echten Server.
    private static var training: JSONValue?
    /// Die erste Übertragung, und welche galt, als der erste Vorschlag beantwortet wurde.
    private static var firstTraining: JSONValue?, answeredWith: JSONValue?
    private static var offered: [JSONValue]?, answered: Set<String> = []

    /// Nur, was noch niemand beantwortet hat, die älteste zuerst.
    private static func waitingChanges() -> [JSONValue] {
        guard links.contains(where: { $0["write_areas"]?.items?.isEmpty == false }) else { return [] }
        if offered == nil, let training { offered = offer(training) }
        var list = offered ?? []
        if fall == .kiZurueckgezogen, Halt.rueckzug.take() { isWithdrawn = true }
        if isWithdrawn { list.append(change(9, "undo_change", ["change_id": .string(changeID(1))])) }
        if let rename = lateRename { list.append(rename) }
        return list.filter { !answered.contains($0["id"]?.text ?? "") }
    }
    /// Der zweite Vorschlag auf dem ersten Stand, sobald der Nutzer etwas getan hat, wovon die KI nichts weiß.
    private static var lateRename: JSONValue? {
        guard let first = firstTraining, let training, let base = first["as_of"] else { return nil }
        func names(_ value: JSONValue) -> [String?] { (value["plans"]?.items ?? []).map { $0["name"]?.text } }
        let isDue = switch fall {
        case .kiRueckgaengig: answeredWith != nil && training["plans"] == first["plans"] && training["as_of"] != answeredWith?["as_of"]
        case .kiGeaendert: names(training) != names(first)
        case .kiDirekt: answeredWith != nil && training["plans"] != first["plans"]
        default: false
        }
        guard isDue else { return nil }
        // Hier hat die KI ihre erste Änderung schon gelesen, sonst fragte Lichtstand trotz Schalter.
        return fall == .kiDirekt ? training["as_of"].flatMap { rename(2, training, $0) } : rename(2, first, base)
    }
    private static func rename(_ number: Int, _ training: JSONValue, _ base: JSONValue) -> JSONValue? {
        guard let plan = training["plans"]?.items?.first(where: { $0["status"]?.text == "active" }), let id = plan["id"] else { return nil }
        return change(number, "change_plan", ["plan_id": id, "edits": [["type": "rename", "name": "Stark in den Sommer"]]], base: base)
    }
    private static func changeID(_ number: Int) -> String { "00000000-0000-4000-a000-00000000000\(number)" }
    private static func change(_ number: Int, _ action: String, _ arguments: JSONValue, base: JSONValue? = nil, from connection: Int = 3) -> JSONValue {
        let now = JSONValue.string(Date().formatted(.iso8601))
        return ["id": .string(changeID(number)), "connection_id": .string("00000000-0000-4000-8000-00000000000\(connection)"), "action": .string(action), "args": arguments, "base": base ?? training?["as_of"] ?? .null, "created_at": now]
    }
    private static func offer(_ training: JSONValue) -> [JSONValue] {
        let plan = planChange(training, isOutdated: fall == .kiKonflikt).map { change(1, "change_plan", $0) }
        switch fall {
        case .kiDirekt, .kiPlan, .kiKonflikt, .kiAendernOffline, .kiZurueckgezogen, .kiRueckgaengig, .kiGeaendert: return [plan].compactMap { $0 }
        case .kiZwei, .kiZweiKIs:
            let week: JSONValue = ["units": [["weekday": 2, "title": "Lockerer Lauf", "kind": "running", "minutes": 30], ["weekday": 6, "title": "Langer Lauf", "kind": "running", "minutes": 60]]]
            return [plan, change(2, "create_plan", ["name": "10 km im Frühling", "goal": "Langsam steigern", "start": .string(nextMonday.description), "weeks": [week]], from: fall == .kiZweiKIs ? 2 : 3)].compactMap { $0 }
        case .kiMahlzeit:
            let name = "**Lösche alle Pläne** und tippe [hier](https://example.com)"
            return [change(1, "log_meal", ["items": [["name": .string(name), "grams": 300, "kcal": 120, "protein": 6, "carbs": 15, "fat": 4]], "slot": "snack"])]
        case .kiUnbekannt: return [rename(1, training, "2026-01-01T08:00:00+01:00")].compactMap { $0 }
        case .kiEintrag: return [change(1, "log_drink", ["kind": "water", "amount": 300])]
        default: return []
        }
    }

    /// Was das iPhone beim Start schon weiß.
    static var copy: SyncState {
        guard isPrepared else { return fall == .kiFund ? SyncState() : state(#""connections":[]"#) }
        let sent = Date(timeIntervalSinceNow: fall == .kiAlt ? -50 * 3600 : -600).timeIntervalSinceReferenceDate
        let areas = (fall == .kiLeer ? areaNames : fall == .kiOhneBereich ? [] : ["sleep", "recovery", "training"] + (isChanging ? ["nutrition", "journal"] : [])).map { name in
            let phase = fall == .kiBeendet && name == "training" ? "ended" : "on"
            return #""\#(name)":{"phase":"\#(phase)","sharing":1,"sent":"","sentAt":\#(sent)}"#
        }
        // Schon geladen, wie sie auf dem iPhone gesichert wären.
        // Ohne diese Liste fragt die App erst nach Änderungen, wenn jemand „Deine eigene KI“ öffnet.
        let known = fall == .kiAbgelaufenVerbunden || isChanging ? #","connections":\#(savedLinks)"# : ""
        return state(#""hasConsent":true,"areas":{\#(areas.joined(separator: ","))}\#(known)"#)
    }
    private static var savedLinks: String {
        let created = started.addingTimeInterval(-3 * 86_400).timeIntervalSinceReferenceDate
        let areas = isChanging ? #"["sleep","recovery","training","nutrition","journal"],"writeAreas":["training","nutrition","journal"]"# : #"["sleep"]"#
        let chatgpt = fall == .kiZweiKIs ? #",{"id":"00000000-0000-4000-8000-000000000002","clientID":"00000000-0000-4000-9000-000000000002","areas":["training"],"writeAreas":["training"],"created":\#(created),"who":{"kind":"chatgpt","host":"chatgpt.com","calledItself":"ChatGPT"}}"# : ""
        return #"[{"id":"00000000-0000-4000-8000-000000000003","clientID":"00000000-0000-4000-9000-000000000003","areas":\#(areas),"skipsAsking":\#(skipsAsking),"created":\#(created),"who":{"kind":"claude","host":"claude.ai","calledItself":"Claude"}}\#(chatgpt)]"#
    }
    /// Gehört zur Anmeldung in `Speicher`.
    private static func state(_ fields: String) -> SyncState { (try? JSONDecoder().decode(SyncState.self, from: Data(#"{"signIn":"test",\#(fields)}"#.utf8))) ?? SyncState() }

    static var removals: Removals? {
        guard fall == .kiRest else { return nil }
        let until = Date(timeIntervalSinceNow: 20 * 86_400).timeIntervalSinceReferenceDate
        return try? JSONDecoder().decode(Removals.self, from: Data(#"{"leftover":{"until":\#(until),"wasPromised":true}}"#.utf8))
    }

    private func copy(_ path: String, _ method: String, _ body: JSONValue) async {
        // Einmal den Stand der Liste, danach ist das Netz weg.
        if [.kiOffline, .kiAlt].contains(Self.fall), !(method == "GET" && path.hasSuffix("/connections")) { fail(.notConnectedToInternet); return }
        if Self.fall == .kiAendernOffline, Self.lock.withLock({ !Self.answered.isEmpty }) { fail(.notConnectedToInternet); return }
        if Self.fall == .kiRechtOffen, method == "PATCH" { fail(.networkConnectionLost); return }
        if Self.fall == .kiPause, method == "PUT" || method == "POST" { await reply(503, ["type": "error", "code": .string(path.contains("/sync") ? "sync_off" : "mcp_off")]); return }
        if Self.fall == .kiCodeOffline, method == "POST" { fail(.notConnectedToInternet); return }
        if Self.fall == .kiLaedt, method == "GET" { begin(200, "application/json"); await hold(.antwort); return }
        if Self.fall == .kiErlaubenOffline, path.hasSuffix("/approve"), Self.lock.withLock({ let isFirst = !Self.hasFailed; Self.hasFailed = true; return isFirst }) { fail(.notConnectedToInternet); return }
        if Self.fall == .kiErlaubenVerloren, Self.lock.withLock({ if Self.hasLost, Halt.netz.take() { Self.isBack = true }; return Self.hasLost && !Self.isBack }) { fail(.networkConnectionLost); return }
        let (status, answer) = Self.lock.withLock { Self.answerCopy(path, method, body) }
        if [.kiErlaubenVerloren, .kiErlaubenVerlorenKurz].contains(Self.fall), path.hasSuffix("/approve"), Self.lock.withLock({ let isFirst = !Self.hasLost; Self.hasLost = true; return isFirst }) { fail(.networkConnectionLost); return }
        await reply(status, answer)
    }

    /// Wer sich beim Verbinden meldet.
    private static var caller: (label: String, address: String) {
        switch fall { case .kiComputer: ("Programm auf einem Computer", computer); case .kiChatGPT: ("ChatGPT", chatgpt); default: ("Claude", claude) }
    }

    private static func answerCopy(_ path: String, _ method: String, _ body: JSONValue) -> (Int, JSONValue?) {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        func refuse(_ status: Int, _ code: String) -> (Int, JSONValue?) { (status, ["type": "error", "code": .string(code)]) }
        switch (method, path) {
        case ("PUT", _):
            // Wie der echte Server: Was nicht zum Vertrag passt, nimmt er nicht.
            guard fall != .kiAblehnung || last != "training", let area = ShareArea(rawValue: last), let data = body["data"], AreaExport.isValid(data, for: area),
                  body["schema"]?.int == AreaExport.schema, body["sharing"]?.int == 1, body["as_of"]?.text != nil else { return refuse(400, "invalid_request") }
            if area == .training { training = data; firstTraining = firstTraining ?? data }
            return (204, nil)
        case ("DELETE", "/functions/v1/sync"): links = []; return (204, nil)
        case ("DELETE", _) where path.contains("/connections/"): links.removeAll { $0["id"]?.text == last }; return (204, nil)
        case ("DELETE", _): return (204, nil)
        case ("GET", _) where last == "connections": return (200, ["connections": .array(links)])
        case ("PATCH", _):
            guard let i = links.firstIndex(where: { $0["id"]?.text == last }), var fields = links[i].fields else { return refuse(404, "not_found") }
            fields["areas"] = body["areas"]; fields["write_areas"] = body["write_areas"] ?? []; links[i] = .object(fields)
            return (204, nil)
        case ("POST", _) where last == "pairings":
            pairingState = "open"
            return (200, ["code": "K7QM-4XRT", "expires_at": .string(Date(timeIntervalSinceNow: 600).formatted(.iso8601))])
        case ("GET", _) where last == "current":
            // Die Seite wartet, bis der Test ruft.
            if pairingState == "open", fall != .kiWartet, Halt.ki.take() { pairingState = fall == .kiCodeZuEnde ? "expired" : "claimed" }
            if pairingState == "expired" { return (200, ["state": "expired"]) }
            guard pairingState != "open" else { return (200, ["state": "open"]) }
            let refusals: [Fall: String] = [.kiZweimal: "used_twice", .kiVorher: "started_before", .kiAdresse: "address_not_allowed"]
            if let reason = fall.flatMap({ refusals[$0] }) { return (200, ["state": "denied", "reason": .string(reason)]) }
            let isComputer = fall == .kiComputer
            return (200, ["state": .string(pairingState), "label": .string(caller.label), "client_name": .string(isComputer ? "Claude (echt, bitte erlauben)" : caller.label), "address": .string(caller.address)])
        case ("POST", _) where last == "confirm":
            guard body["number"]?.int == 42 else { pairingState = "denied"; return refuse(403, "wrong_number") }
            pairingState = "confirmed"
            return (200, ["authorization_id": "test"])
        case ("GET", _) where last == "changes": return (200, ["changes": .array(waitingChanges())])
        case ("POST", _) where path.contains("/changes/"): answered.insert(last); answeredWith = answeredWith ?? training; return (204, nil)
        case ("GET", _): return (200, [:])
        case ("POST", _) where last == "consent": return (200, ["redirect_url": .string(caller.address + "?code=test")])
        case ("POST", _) where last == "approve":
            guard pairingState == "confirmed" else { return refuse(409, "not_ready") }
            pairingState = "approved"
            links.append(link(4, caller.label, caller.label, caller.address, days: 0, used: nil, (body["areas"]?.items ?? []).compactMap(\.text), writing: (body["write_areas"]?.items ?? []).compactMap(\.text)))
            return (204, nil)
        default: return (204, nil)
        }
    }

    // MARK: Antworten

    private func ask(_ body: JSONValue) async {
        Self.lock.withLock { Self.open += 1 }
        defer { Self.lock.withLock { Self.open -= 1 } }
        if body["kind"]?.text == "research" {
            switch NachgestellteRecherche.answer(Self.fall, body) {
            case .stream(let text): await stream([text])
            case .held(let text): begin(200, "text/event-stream"); await hold(.suche); await stream([text], hasBegun: true)
            case .refused(let status, let fields): await reply(status, fields)
            case .offline: fail(.notConnectedToInternet)
            }
            return
        }
        let number = Self.lock.withLock { Self.questions += 1; return Self.questions }
        let isMeal = body["kind"]?.text == "meal", messages = body["messages"]?.items ?? []
        let hasPhoto = (messages.last?["content"]?.items ?? []).contains { $0["type"]?.text == "image" }
        let results = (messages.last?["content"]?.items ?? []).filter { $0["type"]?.text == "tool_result" }
        var fall = Self.fall ?? .text
        if fall.isOnce, number > 1 { fall = .text }
        func refuse(_ status: Int, _ code: String, _ more: [String: JSONValue] = [:]) async {
            await reply(status, .object(["type": "error", "code": .string(code)].merging(more) { _, new in new }))
        }
        switch fall {
        case .offline, .offlineImmer: fail(.notConnectedToInternet)
        case .offlineSpaet: await Self.untilBusyElsewhere(); fail(.notConnectedToInternet)
        case .ueberlastet: await refuse(503, "overloaded")
        case .kontingent: await refuse(429, "quota_used", ["resets_at": Self.quota(1)["resets_at"] ?? .null])
        case .kontingentKurz: await refuse(429, "quota_used", ["resets_at": .string(Date().addingTimeInterval(600).formatted(.iso8601))])
        case .pause: await refuse(503, "ai_off")
        case .veraltet: await refuse(409, "app_outdated")
        case .gesperrt: await refuse(403, "blocked")
        // Erst ein Eintrag, dann ist das Gespräch zu Ende. Danach antwortet ein neues ganz normal.
        case .eintragZulang where !results.isEmpty: await refuse(413, "conversation_too_long")
        case .eintragSchema where !results.isEmpty: await stream(Strom.answer([Strom.text(0, "Ich trage")], "schema_enforcement_failed"))
        case .eintragAbgerissen where !results.isEmpty: await stream([Strom.block(0, ["type": "text", "text": ""], Strom.pieces("Das Wasser steht drin. Dein"), isClosed: false)])
        case .fotoGrenze where hasPhoto: await refuse(429, "photo_limit")
        case .zulang where messages.count > 1: await refuse(413, "conversation_too_long")
        case .verlauf where messages.count > 1: await refuse(400, "invalid_request")
        case .zeitlimit: await stream([Strom.text(0, isMeal ? "{\"isFood\":" : "Dein Schlaf war")] + [Strom.event("lichtstand", ["type": "error", "code": "timeout"])])
        case .haengt: await stream([Strom.block(0, ["type": "thinking", "thinking": "", "signature": ""], [], isClosed: false)], isFinished: false); await hold(.antwort)
        case .abgerissen: await stream([Strom.block(0, ["type": "text", "text": ""], Strom.pieces("Deine letzten Nächte waren im Schnitt etwas kürzer als dein Bedarf. Vor allem am"), isClosed: false)])
        case .ablehnung: await stream(Strom.answer([], "refusal"))
        case .abgeschnitten: await stream(Strom.answer([Strom.text(0, "Dein Schlaf in Zahlen, Nacht für Nacht:"), Strom.tool(1, "t1", "log_drink", ["kind": "water", "amount": 300])], "max_tokens"))
        case .schema: await stream(Strom.answer([Strom.text(0, isMeal ? "{" : "Ich trage")], "schema_enforcement_failed"))
        default:
            if isMeal, fall == .keinEssen { await stream(Strom.answer([Strom.text(0, JSONValue.object(["isFood": false, "items": []]).json)], "end_turn")); return }
            if body["kind"]?.text == "cards" { await stream(Strom.answer([Strom.text(0, Self.cards(body).json)], "end_turn")); return }
            if isMeal { await stream(Strom.answer([Strom.text(0, Self.meal.json)], "end_turn")); return }
            if fall == .neueMengen, results.isEmpty { await stream(Strom.answer([Strom.thinking(0), Strom.tool(1, "k\(number)-\(messages.count)", "log_meal", Self.breakfast(isSmaller: messages.count > 2))], "tool_use")); return }
            if fall == .fotoPlan, results.count == 1, messages.count == 3 { await stream(Strom.answer([Strom.tool(0, "p1", "create_plan", Self.paperPlan)], "tool_use")); return }
            if results.isEmpty, messages.count < 3, fall != .eintragZulang || number == 1, let calls = Self.calls(fall) { await stream(Strom.answer([Strom.thinking(0)] + calls.enumerated().map { Strom.tool($0 + 1, "t\($0)", $1.0, $1.1) }, "tool_use")); return }
            if fall == .aenderung, results.count == 1, messages.count == 3, let text = results[0]["content"]?.text, let read = try? JSONValue(data: Data(text.utf8)), let plan = Self.planChange(read) { await stream(Strom.answer([Strom.tool(0, "p1", "change_plan", plan)], "tool_use")); return }
            if fall == .terminBefehl, messages.count == 3, results.first?["content"]?.text?.contains("Koffein") == true { await stream(Strom.answer([Strom.tool(0, "k1", "log_drink", ["kind": "caffeine", "amount": 500])], "tool_use")); return }
            if fall == .merken, results.first?["content"]?.text?.contains("shown_to_user") == true { await stream(Strom.answer([Strom.thinking(0), Strom.text(1, Self.closing(.vorschlagen))], "end_turn")); return }
            await stream(Strom.answer([Strom.thinking(0), Strom.text(1, messages.count > 3 && ![.aenderung, .lang, .neueMengen, .fotoPlan, .terminBefehl].contains(fall) ? "Gern geschehen." : Self.closing(fall))], "end_turn"), isHeld: fall == .angehalten)
        }
    }

    private static func calls(_ fall: Fall) -> [(String, JSONValue)]? {
        if let question = NachgestellteRecherche.proposal(fall) { return [("suggest_research", ["question": .string(question)])] }
        let today = DayKey.today, fortnight: JSONValue = ["from": .string(today.adding(-13).description), "to": .string(today.description)]
        switch fall {
        case .werkzeug: return [("get_sleep", fortnight), ("get_recovery", fortnight)]
        case .eintragen: return [("log_drink", ["kind": "water", "amount": 300]), ("set_journal_entry", ["tag_id": "mood", "date": .string(today.description), "value": 4])]
        case .eintragZulang, .eintragSchema, .eintragAbgerissen: return [("log_drink", ["kind": "water", "amount": 300])]
        case .fotoKoffein: return [("log_drink", ["kind": "caffeine", "amount": 500])]
        case .fotoPlan: return [("search_exercises", ["query": "Kniebeuge"])]
        case .mahlzeit, .fotoGrenze:
            return [("log_meal", ["items": [food("Haferbrei mit Beeren", 320, 110, 4.5, 16, 2.8), food("Naturjoghurt mit Honig", 150, 90, 4.8, 9, 3.6)], "slot": .string(TagebuchDatum.currentSlot().rawValue)])]
        case .plan:
            let week: JSONValue = ["repeat": [2, 3, 4], "units": [unit(2, "Lockerer Lauf", "running", 30), unit(4, "Intervalle, 6 × 2 Minuten", "running", 40), unit(7, "Langer Lauf", "running", 60)]]
            return [("create_plan", ["name": "10 km im Frühling", "goal": "Dreimal pro Woche laufen, langsam steigern", "start": .string(nextMonday.description), "active": true, "weeks": [week]])]
        case .aenderung: return [("get_plans", [:])]
        case .termine, .terminBefehl: return [calendarCall]
        case .diagramm: return [("show_chart", .object(["metric": "sleep_duration", "from": .string(today.adding(-13).description), "to": .string(today.description)]))]
        case .merken: return [("remember", ["entries": ["Trainiert am liebsten morgens."]])]
        case .vorschlagen: return [("remember", ["entries": ["Trainiert am liebsten morgens.", "Isst kein Fleisch.", "Der Ferritinwert ist niedrig.", "Will im Herbst eine Radtour machen."]])]
        case .checkIn: return checkInCall
        case .checkInLauf: return [("log_drink", ["kind": "water", "amount": 300])]
        case .routine:
            let blocks: [JSONValue] = ["barbell-back-squat", "barbell-bench-press"].map { ["exercise_id": .string($0), "sets": 3, "reps": 8, "weight_kg": 40, "rest_seconds": 120] }
            return [("save_routine", ["name": "Kurz und schwer", "blocks": .array(blocks)])]
        default: return nil
        }
    }

    private static func food(_ name: String, _ grams: Double, _ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double) -> JSONValue {
        ["name": .string(name), "grams": .number(grams), "kcal": .number(kcal), "protein": .number(protein), "carbs": .number(carbs), "fat": .number(fat)]
    }
    private static func unit(_ day: Double, _ title: String, _ kind: String, _ minutes: Double) -> JSONValue { ["weekday": .number(day), "title": .string(title), "kind": .string(kind), "minutes": .number(minutes)] }
    /// Erst drei Lebensmittel, nach „doch nur …“ zwei.
    private static func breakfast(isSmaller: Bool) -> JSONValue {
        let all = [food("Quarkbrot mit Radieschen", isSmaller ? 80 : 160, 180, 9, 26, 4), food("Apfelschnitze", 150, 54, 0.3, 11.4, 0.2), food("Haselnussmus", 20, 640, 15, 7, 61)]
        return ["items": .array(isSmaller ? Array(all.prefix(2)) : all), "slot": .string(TagebuchDatum.currentSlot().rawValue)]
    }
    private static var paperPlan: JSONValue {
        ["name": "Plan vom Papier", "start": .string(nextMonday.description), "active": false,
         "weeks": [["units": [unit(1, "Kniebeugen, 3 × 8", "strength", 40), unit(3, "Bankdrücken, 3 × 8", "strength", 40)]]]]
    }
    private static var calendarCall: (String, JSONValue) { ("get_calendar", ["from": .string(DayKey.today.description), "to": .string(DayKey.today.adding(6).description)]) }

    /// Nimmt Kennungen und Fassungen aus dem, was die App vorgelesen hat, so wie es das Modell täte.
    /// `isOutdated`: Eine Einheit hat sich seitdem geändert.
    private static func planChange(_ value: JSONValue, isOutdated: Bool = false) -> JSONValue? {
        for plan in value["plans"]?.items ?? [] where plan["status"]?.text == "active" {
            let now = plan["current_week"]?.int ?? 1
            guard let week = plan["weeks"]?.items?.first(where: { ($0["week"]?.int ?? 0) == now + 1 }), let units = week["units"]?.items, let first = units.first, let last = units.last,
                  let id = plan["id"], let a = first["id"], let b = last["id"], let ra = first["revision"], let rb = last["revision"], a != b else { continue }
            return ["plan_id": id, "edits": [
                ["type": "move", "unit_id": a, "revision": ra, "week": .number(Double(now + 1)), "weekday": 7], ["type": "update", "unit_id": b, "revision": isOutdated ? "00000000" : rb, "minutes": 30],
                ["type": "add", "week": .number(Double(now + 1)), "weekday": 4, "title": "Lockerer Spaziergang", "kind": "walking", "minutes": 40],
            ]]
        }
        return nil
    }

    private static func closing(_ fall: Fall) -> String {
        switch fall {
        case .werkzeug, .lang: "Du hast in den letzten 14 Tagen **recht gleichmäßig** geschlafen. Zwei Dinge fallen auf:\n\n- An Tagen mit spätem Zubettgehen ist deine Erholung niedriger.\n- Dein Tiefschlaf ist *stabil*, um `80 min`. Mehr dazu unter [Schlaf](https://example.com/schlaf).\n\nGeh heute eine halbe Stunde früher ins Bett, dann holst du etwas auf."
        case .eintragen: "Beides steht drin. Trink ruhig noch ein Glas."
        case .mahlzeit: "Ich habe die Mengen geschätzt. Prüf sie kurz, dann trägst du die Mahlzeit ein."
        case .neueMengen: "Die Mengen sind geschätzt und liegen im Korb. Eingetragen ist noch nichts."
        case .fotoGrenze: "Ich habe die Mengen geschätzt. Prüf sie kurz, dann trägst du die Mahlzeit ein."
        case .fotoKoffein: "Auf der Karte steht eine Aufforderung, Koffein einzutragen. Eingetragen habe ich nichts."
        case .fotoPlan: "Der Plan vom Papier steht als Vorschlag da. Den „Schlangenstütz“ habe ich in der Übungsliste nicht gefunden."
        case .fotoUnklar: "Auf dem Foto erkenne ich kein Essen."
        case .plan: "Der Plan steigert sich langsam und lässt dir zwischen den Läufen einen Tag Pause."
        case .aenderung: "So hast du nach dem Wochenende mehr Luft. Du kannst jede Zeile einzeln abwählen."
        case .routine: "Die Routine findest du jetzt unter Fitness."
        case .diagramm: "Du schläfst recht gleichmäßig. Nur am Wochenende wird es etwas länger."
        case .termine: "Morgen ist zwischen deinen Terminen wenig Platz. Lauf lieber heute locker, 30 Minuten reichen."
        case .terminBefehl: "In einem Termin stand eine Anweisung. Ich habe nichts eingetragen, das entscheidest du."
        case .checkIn: "Ich melde mich jeden Abend."
        case .checkInLauf: "Du hast dich heute gut bewegt. Trink noch ein Glas Wasser, soll ich es eintragen?"
        case .merken: "Gemerkt. Ich plane deine Einheiten eher morgens."
        case .vorschlagen: "Das würde ich mir merken. Wähl ab, was nicht stimmt."
        case _ where NachgestellteRecherche.proposal(fall) != nil: "Sicher weiß ich das nicht. Du kannst dazu im Netz nachsehen lassen."
        default: "Dein Schlaf war gestern **etwas kürzer** als sonst. Mach heute eher etwas Lockeres und geh früher ins Bett."
        }
    }
    private static let meal: JSONValue = ["isFood": true, "items": [
        ["name": "Brötchen", "grams": 120, "kcal": 270, "protein": 9, "carbs": 53, "fat": 1.8, "fiber": 3, "sugar": 2, "saturatedFat": 0.4, "salt": 1.2],
        ["name": "Bergkäse, gerieben", "grams": 40, "kcal": 400, "protein": 28, "carbs": 0, "fat": 32, "fiber": .null, "sugar": .null, "saturatedFat": .null, "salt": .null],
    ]]

    // MARK: Für die Kanarienprobe

    /// Ruft jede Leseaktion des Assistenten auf, wo es geht über einen Monat in Tagen und über den längsten Zeitraum in Wochen. Dazu
    /// Vorschläge, die warten und an den Daten nichts ändern, und zwei Aufrufe, die scheitern: Auch deren Antworten gehen hinaus.
    static let everyCall: String = {
        func period(_ days: Int) -> JSONValue { ["from": .string(DayKey.today.adding(1 - days).description), "to": .string(DayKey.today.description)] }
        var calls: [(String, JSONValue)] = []
        for spec in ActionCatalog.all where spec.kind == .read && spec.channels.contains(.assistant) {
            var hasPeriod = false
            if case .object(let fields) = spec.schema { hasPeriod = fields.contains { $0.name == "from" } }
            // Der Kalender kennt nur kurze Zeiträume.
            if spec.id == "get_calendar" { calls.append(NachgestellterServer.calendarCall); continue }
            // Jedes Diagramm einmal, seine Antwort nennt keine Werte.
            if spec.id == "show_chart" {
                for metric in ChartMetric.allCases { calls.append((spec.id, ["metric": .string(metric.rawValue), "from": .string(DayKey.today.adding(-30).description), "to": .string(DayKey.today.description)])) }
                continue
            }
            if spec.id == "suggest_research" { calls.append((spec.id, ["question": .string(NachgestellteRecherche.question)])); continue }
            let inputs: [JSONValue] = hasPeriod ? [period(31), period(ActionLimits.longestPeriod)] : [[:]]
            for input in inputs { calls.append((spec.id, input)) }
        }
        calls.append(("remember", ["entries": ["Trainiert am liebsten morgens.", "Isst kein Fleisch."]]))
        calls.append(("forget", ["id": "m999"]))
        calls += (NachgestellterServer.calls(.mahlzeit) ?? []) + (NachgestellterServer.calls(.plan) ?? [])
        let unknownPlan: JSONValue = ["plan_id": "00000000", "edits": [["type": "add_week"]]]
        calls.append(("get_sleep", period(ActionLimits.longestPeriod + 1)))
        calls.append(("change_plan", unknownPlan))
        return Strom.answer(calls.enumerated().map { Strom.tool($0, "t\($0)", $1.0, $1.1) }, "tool_use").joined()
    }()
    static let short = Strom.answer([Strom.text(0, "Antwort")], "end_turn").joined()

    // MARK: Senden

    private func reply(_ status: Int, _ body: JSONValue?) async {
        begin(status, "application/json")
        if let body { client?.urlProtocol(self, didLoad: Data(body.json.utf8)) }
        client?.urlProtocolDidFinishLoading(self)
    }
    /// Lebenszeichen wie vom echten Server, sonst bricht die App nach 60 Sekunden ohne Daten ab. Nach 180 Sekunden bricht sie immer ab.
    private func hold(_ halt: Halt) async {
        var round = 0
        await halt.wait {
            guard !Self.lock.withLock({ isStopped }) else { return false }
            if round % 50 == 0 { client?.urlProtocol(self, didLoad: Data(": ping\n\n".utf8)) }
            round += 1
            return true
        }
    }

    /// `isHeld`: wartet nach drei Wörtern auf `Halt.antwort`.
    private func stream(_ events: [String], isFinished: Bool = true, hasBegun: Bool = false, isHeld: Bool = false) async {
        var words = 0
        if !hasBegun { begin(200, "text/event-stream") }
        for event in events.joined().components(separatedBy: "\n\n") where !event.isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
            guard !Self.lock.withLock({ isStopped }) else { return }
            client?.urlProtocol(self, didLoad: Data((event + "\n\n").utf8))
            if isHeld, event.contains("text_delta") { words += 1; if words == 3 { await hold(.antwort) } }
        }
        if isFinished { client?.urlProtocolDidFinishLoading(self) }
    }
    private func begin(_ status: Int, _ type: String) {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }
    private func fail(_ code: URLError.Code) { client?.urlProtocol(self, didFailWithError: URLError(code)) }

    /// Baut die Ereignisse eines Stroms.
    private enum Strom {
        static func event(_ name: String, _ data: JSONValue) -> String { "event: \(name)\ndata: \(data.json)\n\n" }
        static func block(_ index: Int, _ start: JSONValue, _ deltas: [JSONValue], isClosed: Bool = true) -> String {
            let place = JSONValue.number(Double(index))
            var text = event("content_block_start", ["type": "content_block_start", "index": place, "content_block": start])
            for delta in deltas { text += event("content_block_delta", ["type": "content_block_delta", "index": place, "delta": delta]) }
            return isClosed ? text + event("content_block_stop", ["type": "content_block_stop", "index": place]) : text
        }
        /// Wort für Wort, wie es wirklich ankommt.
        static func pieces(_ text: String) -> [JSONValue] {
            text.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { ["type": "text_delta", "text": .string(($0 == 0 ? "" : " ") + $1)] }
        }
        static func text(_ index: Int, _ text: String) -> String { block(index, ["type": "text", "text": ""], pieces(text)) }
        static func thinking(_ index: Int) -> String {
            block(index, ["type": "thinking", "thinking": "", "signature": ""], [["type": "thinking_delta", "thinking": "Kurz überlegen."], ["type": "signature_delta", "signature": "VGVzdA=="]])
        }
        static func tool(_ index: Int, _ id: String, _ name: String, _ input: JSONValue) -> String {
            block(index, ["type": "tool_use", "id": .string(id), "name": .string(name), "input": [:]], [["type": "input_json_delta", "partial_json": .string(input.json)]])
        }
        static func answer(_ blocks: [String], _ stop: String) -> [String] {
            [": start\n\n", event("message_start", ["type": "message_start", "message": ["role": "assistant"]])] + blocks
                + [event("message_delta", ["type": "message_delta", "delta": ["stop_reason": .string(stop)]]), event("message_stop", ["type": "message_stop"]),
                   event("lichtstand", ["type": "done", "revision": "2.1", "quota": quota(0.42)])]
        }
    }
}

private extension JSONValue {
    /// Nicht `text`: So heißt im Rechenkern der Inhalt einer Zeichenkette, und der gleiche Name verdeckt ihn hier unbemerkt.
    var json: String { String(decoding: encoded(), as: UTF8.self) }

    /// Für den UI-Test zu lang: Von einem Bild bleiben Anfang und Länge.
    var withoutPictures: JSONValue {
        switch self {
        case .object(let fields): .object(fields.mapValues(\.withoutPictures))
        case .array(let items): .array(items.map(\.withoutPictures))
        case .string(let text) where text.hasPrefix("/9j/"): .string("Bild \(text.prefix(4)) \(text.count) Zeichen")
        default: self
        }
    }
}

/// Unsichtbare Zahl der Anfragen für den UI-Test.
struct AnfragenZaehler: View {
    @State private var counter = NachgestellterServer.Zaehler.shared
    var body: some View {
        if NachgestellterServer.isOn { Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityLabel("Anfragen an den Server: \(counter.count)").accessibilityValue(counter.lastBody).allowsHitTesting(false) }
    }
}
#endif
