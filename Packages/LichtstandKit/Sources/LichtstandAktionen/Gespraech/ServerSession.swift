import Foundation
import LichtstandKit

/// Zugang zum Server. Liegt im Schlüsselbund dieses iPhones.
public struct ServerToken: Codable, Sendable, Equatable {
    var access: String, refresh: String, expires: Date
    /// Der Server erneuert ihn nicht mehr. Dann hilft nur ein neuer Einladungscode.
    var isExpired = false
    /// Kennung dieser Anmeldung. Sie bleibt beim Erneuern und geht nie hinaus. Zustimmung und Freigaben gelten nur zusammen mit ihr.
    var signIn: String?
    /// Mit dieser Anmeldung wurde schon einmal eine eigene KI eingerichtet. Übersteht wie sie das Löschen und Neuladen der App.
    var hadCopy: Bool?

    init?(_ value: JSONValue?, now: Date) {
        guard let access = value?["access_token"]?.text, let refresh = value?["refresh_token"]?.text, !access.isEmpty, !refresh.isEmpty else { return nil }
        signIn = UUID().uuidString
        self.access = access; self.refresh = refresh; expires = now.addingTimeInterval(value?["expires_in"]?.double ?? 3600)
    }
}

public protocol TokenStore: Sendable {
    func read() throws -> ServerToken?
    func save(_ token: ServerToken) throws
    func delete() throws
}

/// Was wirklich ins Netz geht: Anfrage und Zugang, ohne Adresse.
public struct ServerRequest: Sendable, Equatable {
    public let call: ServerCall
    /// `nil` beim Anmelden und Erneuern.
    public let access: String?
}
public struct ServerResponse: Sendable {
    let status: Int, body: AsyncThrowingStream<Data, any Error>
    public init(status: Int, body: AsyncThrowingStream<Data, any Error>) { self.status = status; self.body = body }
}
/// Wirft nur `ServerProblem` (`offline`, `timeout`, `interrupted`) oder `CancellationError`.
public protocol ServerTransport: Sendable { func send(_ request: ServerRequest) async throws -> ServerResponse }

/// Hält den Zugang und schickt jede Anfrage. Der einzige Weg zum Server.
public actor ServerSession: ChatServer {
    /// `unreadable`: Der Schlüsselbund ist gesperrt. Das ist nicht dasselbe wie „nicht angemeldet“.
    public enum Access: Sendable, Equatable { case none, ready, expired, unreadable }
    struct SignIn: Sendable, Equatable { let id: String, isExpired: Bool, hadCopy: Bool }

    private let transport: any ServerTransport, store: any TokenStore
    /// Zustimmung liegt vor und es sind keine Beispieldaten. Wird direkt vor jedem Senden gefragt.
    private let isAllowed: @Sendable () async -> Bool
    /// Dasselbe für die eigene KI: Zustimmung, keine Beispieldaten und der Bereich ist noch freigegeben.
    private let mayCopy: @Sendable (ServerCall) async -> Bool
    private let now: @Sendable () -> Date
    private var token: ServerToken?, isRead = false
    /// Neues Token, das der Schlüsselbund noch nicht angenommen hat. Das alte gilt auf dem Server schon nicht mehr.
    private var unsaved: ServerToken?
    private var renewal: Task<ServerToken, any Error>?
    /// Zählt Anmelden und Löschen. Ein Ergebnis aus der Zeit davor gilt nicht mehr.
    private var round = 0

    public init(transport: any ServerTransport, store: any TokenStore, isAllowed: @escaping @Sendable () async -> Bool,
                mayCopy: @escaping @Sendable (ServerCall) async -> Bool = { _ in false }, now: @escaping @Sendable () -> Date = { Date() }) {
        self.transport = transport; self.store = store; self.isAllowed = isAllowed; self.mayCopy = mayCopy; self.now = now
    }

    // MARK: Zugang

    public func access() -> Access {
        do { return try current().map { $0.isExpired ? .expired : .ready } ?? .none } catch { return .unreadable }
    }
    /// `nil`: nicht angemeldet. Wirft, solange der Schlüsselbund gesperrt ist.
    func signIn() throws -> SignIn? { try current().map { SignIn(id: $0.signIn ?? "", isExpired: $0.isExpired, hadCopy: $0.hadCopy == true) } }
    /// Vor der ersten Übertragung. Lässt es sich nicht sichern, wirft es.
    func noteCopy() throws {
        if let unsaved { try keep(unsaved) }
        guard var found = try current(), found.hadCopy != true else { return }
        found.hadCopy = true
        do { try store.save(found) } catch { throw ServerProblem(.notSaved) }
        token = found
    }
    /// `nil`, wenn der Schlüsselbund gesperrt ist. Dann steht nicht fest, ob ein Zugang da ist.
    public func knownAccess() -> Access? { let access = access(); return access == .unreadable ? nil : access }

    /// Der Schlüsselbund kann beim ersten Mal noch gesperrt sein, dann fragt der nächste Aufruf wieder.
    private func current() throws -> ServerToken? {
        if !isRead {
            do {
                var found = try store.read()
                // Aus einer Fassung ohne Kennung.
                if found != nil, found?.signIn == nil { found?.signIn = UUID().uuidString; if let found { try store.save(found) } }
                token = found; isRead = true
            } catch { throw ServerProblem(.notSaved) }
        }
        return token
    }

    private func keep(_ new: ServerToken) throws {
        unsaved = new
        do { try store.save(new) } catch { throw ServerProblem(.notSaved) }
        token = new; isRead = true; unsaved = nil
    }

    /// Legt ein Konto an. Ist schon eins angelegt und nur nicht gesichert, verbraucht ein zweiter Versuch keinen Code.
    public func signUp(_ invite: InviteCode) async throws {
        if let unsaved { try keep(unsaved); return }
        round += 1; renewal?.cancel(); renewal = nil
        let (status, body) = try await answer(.signUp(invite), access: nil)
        switch status {
        case 200...299:
            guard let new = ServerToken(body, now: now()) else { throw ServerProblem(.unavailable) }
            try keep(new)
        // Den Code lehnt ein Hook ab (403) oder, wenn ihn gerade jemand anderes verbraucht hat, die Datenbank (500).
        case 400, 401, 403, 422, 500: throw ServerProblem(.inviteInvalid)
        case 429: throw ServerProblem(.tooManyTries)
        default: throw ServerProblem(.unavailable)
        }
    }

    public func account() async throws -> AccountState {
        let (status, body) = try await authorized(.account)
        guard (200...299).contains(status) else { throw ServerProblem(body, status: status) }
        guard let state = AccountState(body) else { throw ServerProblem(.unavailable) }
        return state
    }

    /// Löscht das Konto auf dem Server und danach den Zugang hier. Geht das erste nicht, bleibt beides.
    public func deleteAccount() async throws {
        let (status, body) = try await authorized(.deleteAccount)
        guard (200...299).contains(status) || status == 404 else { throw ServerProblem(body, status: status) }
        try forget()
    }

    /// Vergisst den Zugang nur auf diesem iPhone.
    public func forget() throws {
        round += 1; renewal?.cancel(); renewal = nil
        do { try store.delete() } catch { throw ServerProblem(.notSaved) }
        token = nil; unsaved = nil; isRead = true
    }

    // MARK: Fragen

    public func open(_ call: ServerCall) async throws -> AsyncThrowingStream<Data, any Error> {
        let response = try await sendAuthorized(call)
        guard response.status == 200 else { throw ServerProblem(try await Self.json(response.body), status: response.status) }
        return response.body
    }

    // MARK: Deine eigene KI

    /// Antwort einer gelungenen Anfrage, sonst der Grund.
    @discardableResult func perform(_ call: ServerCall) async throws -> JSONValue? {
        let (status, body) = try await authorized(call)
        guard (200...299).contains(status) else { throw ServerProblem(body, status: status) }
        return body
    }

    // MARK: Senden

    func authorized(_ call: ServerCall) async throws -> (Int, JSONValue?) {
        let response = try await sendAuthorized(call)
        return (response.status, try await Self.json(response.body, longest: call.longestAnswer))
    }
    private func answer(_ call: ServerCall, access: String?) async throws -> (Int, JSONValue?) {
        let response = try await send(ServerRequest(call: call, access: access))
        return (response.status, try await Self.json(response.body))
    }

    /// Lehnt der Server den Zugang ab, erneuert die App ihn einmal und fragt noch einmal.
    private func sendAuthorized(_ call: ServerCall) async throws -> ServerResponse {
        // Vor dem Erneuern, sonst ginge schon dafür etwas hinaus.
        try await check(call)
        let first = try await valid(for: call)
        let response = try await send(ServerRequest(call: call, access: first.access))
        guard response.status == 401 else { return response }
        let second = try await renewed(insteadOf: first)
        return try await send(ServerRequest(call: call, access: second.access))
    }

    private func check(_ call: ServerCall) async throws {
        let isFine = switch call.consent {
        case .none: true
        case .claude: await isAllowed()
        case .copy: await mayCopy(call)
        case .any: await isAllowed() ? true : await mayCopy(call)
        }
        guard isFine else { throw ServerProblem(.noConsent) }
    }

    private func send(_ request: ServerRequest) async throws -> ServerResponse {
        try await check(request.call)
        try Task.checkCancellation()
        return try await transport.send(request)
    }

    private func valid(for call: ServerCall) async throws -> ServerToken {
        if let unsaved { try keep(unsaved) }
        guard let token = try current(), !token.isExpired else { throw ServerProblem(.unauthorized) }
        return token.expires.timeIntervalSince(now()) > 60 ? token : try await renewed(insteadOf: token)
    }

    /// Höchstens eine Erneuerung gleichzeitig: Jede macht das alte Token ungültig. Wer dazukommt, wartet auf dieselbe.
    private func renewed(insteadOf old: ServerToken) async throws -> ServerToken {
        if let renewal { return try await renewal.value }
        if let unsaved { try keep(unsaved) }
        guard let token = try current(), !token.isExpired else { throw ServerProblem(.unauthorized) }
        if token.access != old.access { return token }
        let started = round
        // Eigener Lauf: Bricht die Frage ab, darf das neue Token nicht verloren gehen.
        let task = Task { try await renew(token, in: started) }
        renewal = task
        defer { if started == round { renewal = nil } }
        return try await task.value
    }

    private func renew(_ old: ServerToken, in started: Int) async throws -> ServerToken {
        let (status, body) = try await answer(.refresh(old.refresh), access: nil)
        guard started == round else { throw ServerProblem(.unauthorized) }
        switch status {
        case 200...299:
            guard var new = ServerToken(body, now: now()) else { throw ServerProblem(.unavailable) }
            new.signIn = old.signIn; new.hadCopy = token?.hadCopy ?? old.hadCopy
            try keep(new)
            return new
        case 400, 401:
            var expired = old
            expired.isExpired = true; expired.hadCopy = token?.hadCopy ?? old.hadCopy
            // Auch ohne Schlüsselbund gilt es für diesen Lauf der App.
            token = expired; try? store.save(expired)
            throw ServerProblem(.unauthorized)
        default: throw ServerProblem(body, status: status)
        }
    }

    /// Was länger ist als erlaubt, liest niemand zu Ende.
    private static func json(_ body: AsyncThrowingStream<Data, any Error>, longest: Int = 65_536) async throws -> JSONValue? {
        var data = Data()
        for try await chunk in body { data += chunk; if data.count > longest { break } }
        return try? JSONValue(data: data)
    }
}
