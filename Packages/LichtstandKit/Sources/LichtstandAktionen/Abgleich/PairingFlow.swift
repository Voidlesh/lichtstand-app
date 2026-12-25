import Foundation
import LichtstandKit
import Observation

/// Verbindet eine KI: Code holen, warten, bis sie zugreifen möchte, mit der Zahl von der Seite erlauben.
/// Lebt länger als die Seite, denn der Nutzer wechselt dabei in eine andere App.
@MainActor @Observable
public final class PairingFlow {
    public enum Phase: Equatable, Sendable {
        case idle, loading
        case waiting(code: String, expires: Date)
        /// Eine KI hat den Code benutzt.
        case asking(AIService)
        case approving(AIService)
        case connected(AIService)
        /// Vorbei. Außer bei `withdrawn` steht fest, dass nichts freigegeben wurde.
        case ended(Ending)
        /// Es gab gar keinen Code.
        case failed(ServerProblem)
    }
    public enum Ending: Equatable, Sendable {
        case declined, noNumber, server(ServerProblem.Code)
        /// Abgelehnt, nachdem ein Erlauben ohne Antwort geblieben war. Was daraus wurde, sagt `PairingFlow.text(of:)`.
        case withdrawn

        public var text: String {
            switch self {
            case .declined: ServerProblem(.denied).copyText()
            case .noNumber: "Ohne Zahl hat vielleicht jemand anderes deinen Code benutzt. Es wurde nichts freigegeben, und der Code gilt nicht mehr. Hol dir nur einen neuen, wenn du selbst gerade verbindest."
            case .server(let code): ServerProblem(code).copyText()
            case .withdrawn: "Abgelehnt. Lichtstand weiß noch nicht, ob dein Erlauben vorher schon angekommen war. Falls ja, trennt Lichtstand die Verbindung, sobald der Server antwortet. Bis dahin kann die KI vielleicht lesen."
            }
        }
    }

    public private(set) var phase = Phase.idle
    /// Die letzte Frage nach dem Stand oder das Erlauben ging nicht. Es lohnt sich, es weiter zu versuchen.
    public private(set) var problem: ServerProblem?
    /// Ein Erlauben ging hinaus, die Antwort fehlt. Bis der Server es sagt, darf niemand „nichts freigegeben“ behaupten.
    public private(set) var isUnclear = false

    /// Was die KI mit diesem Verbinden lesen darf.
    public private(set) var granted: [ShareArea] = []
    /// Steht nach dem Verbinden da. Nur eine Frage, die sich mit dieser Verbindung beantworten lässt.
    public var example: String? { granted.first?.question }

    /// Dort gibt man den Code ein und liest die Zahl ab. Ohne diese Adresse könnte niemand eine nachgebaute Seite erkennen,
    /// deshalb gibt es ohne sie kein Verbinden.
    public let page: String?
    public var canConnect: Bool { page != nil }
    /// Steht unter dem Code.
    public var codeNote: String { "Gib den Code nur auf \(page ?? "") ein und nenne ihn niemandem." }
    /// Steht bei der Zahl.
    public var numberNote: String { "Tippe sie nur ein, wenn du \(page ?? "") selbst geöffnet hast. Nenne die Zahl niemandem. Du hast einen Versuch." }

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Zählt die Codes. Eine Antwort zu einem früheren gilt nicht mehr.
    @ObservationIgnored private var round = 0
    /// Schon erledigte Schritte des Erlaubens. Die Zahl lässt sich nur einmal schicken.
    @ObservationIgnored private var hasSentNumber = false
    @ObservationIgnored private var authorization: String?
    @ObservationIgnored private var redirect: String?
    /// Verbindungen direkt vor dem Erlauben und die Auswahl, die dabei hinausging.
    @ObservationIgnored private var known: [String: Date] = [:]
    @ObservationIgnored private var sentAreas: [ShareArea] = []
    @ObservationIgnored private var sentWriting: [ShareArea] = []

    public init(engine: SyncEngine, page: String?, now: @escaping @Sendable () -> Date = { Date() }) { self.engine = engine; self.page = page; self.now = now }

    private var session: ServerSession { engine.session }
    public var isOpen: Bool { switch phase { case .waiting, .asking, .approving: true; default: false } }

    private func begin(_ next: Phase) {
        round += 1; phase = next; problem = nil
        hasSentNumber = false; authorization = nil; redirect = nil
        isUnclear = false; known = [:]; sentAreas = []; sentWriting = []; granted = []
        engine.isConnecting = false
    }

    public func text(of ending: Ending) -> String {
        guard ending == .withdrawn, engine.hasWithdrawn else { return ending.text }
        return "Abgelehnt. Es besteht keine neue Verbindung." + (engine.hasLostEarlier ? " Diese KI war schon vorher verbunden. Auch das ist jetzt getrennt, denn dein Erlauben hatte die frühere Verbindung ersetzt. Verbinde sie neu, wenn sie weiter lesen soll." : "")
    }
    /// Der Server hat bestätigt, dass nichts verbunden ist.
    public func isCertain(_ ending: Ending) -> Bool { ending != .withdrawn || engine.hasWithdrawn }

    /// Ein neuer Code macht den alten ungültig.
    public func requestCode() async {
        guard canConnect else { begin(.failed(ServerProblem(.mcpOff))); return }
        begin(.loading)
        let started = round
        do {
            // Zuerst muss das letzte Ablehnen oder Trennen erledigt sein: Es träfe sonst den neuen Vorgang.
            try await engine.finishCuts()
            guard started == round else { return }
            let answer = try await session.perform(.newPairing)
            guard started == round else { return }
            guard let code = answer?["code"]?.text, let expires = answer?["expires_at"]?.text.flatMap(Date.init(serverText:)) else { throw ServerProblem(.unavailable) }
            phase = .waiting(code: code, expires: expires)
        } catch {
            guard started == round else { return }
            phase = .failed(error as? ServerProblem ?? ServerProblem(.unavailable))
        }
    }

    public func reset() { begin(.idle) }

    /// Die Seite ist zu. Ist ein Erlauben noch offen, fragt sonst niemand mehr nach.
    public func closed() async {
        while case .approving = phase, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        guard engine.isApprovalOpen else { return }
        await engine.loadConnections()
        if engine.isApprovalOpen { engine.changed() }
    }

    /// Fragt alle zwei Sekunden, solange die Seite offen ist.
    public func follow() async {
        while !Task.isCancelled {
            switch phase { case .waiting, .asking: await poll(); case .approving, .loading: break; default: return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    public func poll() async {
        let started = round
        switch phase { case .waiting, .asking: break; default: return }
        let answer: JSONValue?
        do { answer = try await session.perform(.pairing) } catch {
            if started == round, let found = error as? ServerProblem {
                problem = found
                if case .waiting(_, let expires) = phase, expires <= now() { begin(.ended(.server(.codeExpired))) }
            }
            return
        }
        guard started == round else { return }
        switch phase { case .waiting, .asking: break; default: return }      // Inzwischen läuft das Erlauben.
        // Beim Erlauben bleibt der Grund stehen, bis es gelingt.
        if case .waiting = phase { problem = nil }
        switch answer?["state"]?.text {
        case "open": break
        case "claimed": if let answer { phase = .asking(AIService(answer)) }
        // Bestätigt, aber noch nicht erlaubt: Das geht nur von hier aus weiter.
        case "confirmed": if authorization == nil { begin(.ended(.server(.notReady))) }
        case "approved": if let answer { await succeed(AIService(answer)) }
        case "denied": await end(answer?["reason"]?.text.flatMap(ServerProblem.Code.init(rawValue:)) ?? .denied)
        case "expired": await end(.codeExpired)
        default: problem = ServerProblem(.unavailable)
        }
    }

    /// Der Vorgang ist vorbei. Nach einem Erlauben ohne Antwort heißt das nicht, dass nichts verbunden ist: Der Server vergisst auch gelungene
    /// Vorgänge. Dann entscheidet die Liste der Verbindungen.
    private func end(_ code: ServerProblem.Code) async {
        guard isUnclear, case .asking(let who) = phase else { begin(.ended(.server(code))); return }
        let started = round
        do {
            let list = try await engine.knownConnections()
            guard started == round, phase == .asking(who) else { return }
            if list.contains(where: { known[$0.key] != $0.value }) { await succeed(who) } else { begin(.ended(.server(code))) }
        } catch {
            guard started == round, phase == .asking(who) else { return }
            problem = error as? ServerProblem ?? ServerProblem(.interrupted)
        }
    }

    /// `number`: die zwei Ziffern von der Seite. Ein zweiter Versuch nach einer Störung macht dort weiter, wo es hing.
    /// `writing`: Bereiche, in denen die KI auch ändern darf. Ohne Angabe keine.
    public func approve(number: Int, areas: [ShareArea], writing: [ShareArea] = []) async {
        guard case .asking(let who) = phase, (10...99).contains(number), !areas.isEmpty else { return }
        let started = round
        phase = .approving(who); problem = nil
        do {
            // Vor der Zustimmung bei der Anmeldung, denn ein alter Widerruf nähme sie zurück.
            if redirect == nil {
                try await engine.finishCuts()
                guard started == round else { return }
                engine.isConnecting = true
            }
            if authorization == nil {
                let isSecond = hasSentNumber
                hasSentNumber = true
                do {
                    guard let id = try await session.perform(.confirmPairing(number))?["authorization_id"]?.text else { throw ServerProblem(.unavailable) }
                    guard started == round else { return }
                    authorization = id
                } catch let found as ServerProblem where found.code == .notReady && !isSecond { throw ServerProblem(.requestExpired) }
            }
            if redirect == nil, let authorization {
                guard let look = ServerCall.authorization(authorization), let agree = ServerCall.consentToClient(authorization) else { throw ServerProblem(.unavailable) }
                // Hat das Programm die Zustimmung schon, nennt der erste Schritt gleich das Ziel.
                var target = try await session.perform(look)?["redirect_url"]?.text
                if target == nil { target = try await session.perform(agree)?["redirect_url"]?.text }
                guard started == round else { return }
                guard let target else { throw ServerProblem(.unavailable) }
                redirect = target
            }
            guard let redirect else { throw ServerProblem(.unavailable) }
            if !isUnclear {
                let before = try await engine.knownConnections()
                guard started == round else { return }
                known = before; sentAreas = areas; sentWriting = writing.filter { areas.contains($0) && ShareArea.changeable.contains($0) }
            }
            // Während der Schritte kann eine Freigabe geendet haben. Ein zweiter Versuch schickt dieselbe Auswahl: Vielleicht gilt sie schon.
            let allowed = sentAreas.filter { engine.state.shared.contains($0) }
            guard !allowed.isEmpty else { throw ServerProblem(.sharingStopped) }
            let wasUnclear = isUnclear
            isUnclear = true
            do { try await engine.approve(allowed, writing: sentWriting.filter(allowed.contains), redirect: redirect) } catch let found as ServerProblem where !found.isPassing {
                // Der Server hat geantwortet, dieses Erlauben gilt nicht. Ein früheres vielleicht doch.
                if started == round, !wasUnclear { isUnclear = false }
                throw found
            }
            guard started == round else { return }
            await succeed(who)
        } catch {
            guard started == round else { return }
            var found = error as? ServerProblem ?? ServerProblem(.interrupted)
            // Nach einem Erlauben ohne Antwort heißt „geht nicht mehr“ oft: Es hatte schon geklappt.
            if isUnclear, !found.isPassing {
                do {
                    let answer = try await session.perform(.pairing)
                    guard started == round else { return }
                    if answer?["state"]?.text == "approved" { await succeed(who); return }
                } catch {
                    guard started == round else { return }
                    found = error as? ServerProblem ?? ServerProblem(.interrupted)
                    phase = .asking(who); problem = found
                    return
                }
            }
            phase = .asking(who)
            switch found.code {
            case .wrongNumber, .usedTwice, .codeExpired, .requestExpired, .denied, .addressNotAllowed, .startedBefore, .notReady: await end(found.code)
            default: problem = found
            }
        }
    }

    private func succeed(_ who: AIService) async {
        let areas = sentAreas.filter { engine.state.shared.contains($0) }
        begin(.connected(who)); granted = areas
        await engine.loadConnections()
        engine.changed(after: .zero)
    }

    /// `isStranger`: Auf der Seite steht keine Zahl. Ohne Erlauben bekommt niemand etwas, auch wenn das Ablehnen nicht ankommt.
    /// Ging schon ein Erlauben hinaus, reicht Ablehnen nicht: Steht die Verbindung, ändert es am Server nichts. Dann trennt sie der Löschauftrag.
    public func refuse(isStranger: Bool = false) async {
        guard isOpen else { return }
        if isUnclear {
            let before = known
            begin(.ended(.withdrawn))
            await engine.withdraw(known: before)
            return
        }
        begin(.ended(isStranger ? .noNumber : .declined))
        let started = round
        for wait in [0, 2, 8] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard started == round else { return }      // Ein neuer Code hat den alten schon abgelöst.
            do { try await session.perform(.denyPairing); return } catch { guard (error as? ServerProblem)?.isPassing == true else { return } }
        }
    }
}
