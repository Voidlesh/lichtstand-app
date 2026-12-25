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
        /// Vorbei. Es wurde nichts freigegeben.
        case ended(Ending)
        /// Es gab gar keinen Code.
        case failed(ServerProblem)
    }
    public enum Ending: Equatable, Sendable {
        case declined, noNumber, server(ServerProblem.Code)

        public var text: String {
            switch self {
            case .declined: ServerProblem(.denied).copyText()
            case .noNumber: "Ohne Zahl hat vielleicht jemand anderes deinen Code benutzt. Es wurde nichts freigegeben, und der Code gilt nicht mehr. Hol dir nur einen neuen, wenn du selbst gerade verbindest."
            case .server(let code): ServerProblem(code).copyText()
            }
        }
    }

    public private(set) var phase = Phase.idle
    /// Die letzte Frage nach dem Stand oder das Erlauben ging nicht. Es lohnt sich, es weiter zu versuchen.
    public private(set) var problem: ServerProblem?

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

    public init(engine: SyncEngine, page: String?, now: @escaping @Sendable () -> Date = { Date() }) { self.engine = engine; self.page = page; self.now = now }

    private var session: ServerSession { engine.session }
    public var isOpen: Bool { switch phase { case .waiting, .asking, .approving: true; default: false } }

    private func begin(_ next: Phase) {
        round += 1; phase = next; problem = nil
        hasSentNumber = false; authorization = nil; redirect = nil
    }

    /// Ein neuer Code macht den alten ungültig.
    public func requestCode() async {
        guard canConnect else { begin(.failed(ServerProblem(.mcpOff))); return }
        begin(.loading)
        let started = round
        do {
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
        case "denied": begin(.ended(.server(answer?["reason"]?.text.flatMap(ServerProblem.Code.init(rawValue:)) ?? .denied)))
        case "expired": begin(.ended(.server(.codeExpired)))
        default: problem = ServerProblem(.unavailable)
        }
    }

    /// `number`: die zwei Ziffern von der Seite. Ein zweiter Versuch nach einer Störung macht dort weiter, wo es hing.
    public func approve(number: Int, areas: [ShareArea]) async {
        guard case .asking(let who) = phase, (10...99).contains(number), !areas.isEmpty else { return }
        let started = round
        phase = .approving(who); problem = nil
        do {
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
            // Während der Schritte kann eine Freigabe geendet haben.
            let allowed = areas.filter { engine.state.shared.contains($0) }
            guard !allowed.isEmpty else { throw ServerProblem(.sharingStopped) }
            try await session.perform(.approvePairing(allowed, redirect: redirect))
            guard started == round else { return }
            await succeed(who)
        } catch {
            guard started == round else { return }
            let found = error as? ServerProblem ?? ServerProblem(.interrupted)
            switch found.code {
            case .wrongNumber, .usedTwice, .codeExpired, .requestExpired, .denied, .addressNotAllowed, .startedBefore, .notReady: begin(.ended(.server(found.code)))
            default: phase = .asking(who); problem = found
            }
        }
    }

    private func succeed(_ who: AIService) async {
        begin(.connected(who))
        await engine.loadConnections()
        engine.changed(after: .zero)
    }

    /// `isStranger`: Auf der Seite steht keine Zahl. Ohne Erlauben bekommt niemand etwas, auch wenn das Ablehnen nicht ankommt.
    public func refuse(isStranger: Bool = false) async {
        guard isOpen else { return }
        begin(.ended(isStranger ? .noNumber : .declined))
        let started = round
        for wait in [0, 2, 8] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard started == round else { return }      // Ein neuer Code hat den alten schon abgelöst.
            do { try await session.perform(.denyPairing); return } catch { guard (error as? ServerProblem)?.isPassing == true else { return } }
        }
    }
}
