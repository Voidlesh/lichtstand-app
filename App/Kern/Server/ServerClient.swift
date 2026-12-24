import Foundation
import LichtstandAktionen

/// Adresse und öffentlicher Schlüssel unseres Servers. Beides kommt aus der Bau-Einstellung (`SERVER_HOST`, `SERVER_KEY`) und steht
/// nicht im Repo. Fehlt eins davon, gibt es Claude in der App nicht.
struct ServerAdresse: Sendable {
    let base: URL, key: String

    static let current: ServerAdresse? = {
        #if DEBUG
        if NachgestellterServer.isOn { return ServerAdresse(host: "server.invalid", key: "test") }
        #endif
        func value(_ name: String) -> String { (Bundle.main.object(forInfoDictionaryKey: name) as? String ?? "").trimmingCharacters(in: .whitespaces) }
        return ServerAdresse(host: value("LSServerHost"), key: value("LSServerKey"))
    }()

    private init?(host: String, key: String) {
        guard !host.isEmpty, !key.isEmpty, let base = URL(string: "https://\(host)"), base.host() == host else { return nil }
        self.base = base; self.key = key
    }
}

/// Schickt eine fertige Anfrage ab. Was sie enthält, steht in `ServerCall`; hier kommen nur Adresse und Schlüssel dazu.
/// Es wird nichts protokolliert und nichts zwischengespeichert.
struct ServerClient: ServerTransport {
    private let address: ServerAdresse, session: URLSession

    init(_ address: ServerAdresse) {
        self.address = address
        let settings = URLSessionConfiguration.ephemeral
        // Der Server beendet eine Antwort nach 130 Sekunden selbst und schickt dazwischen Lebenszeichen.
        settings.timeoutIntervalForRequest = 60
        settings.timeoutIntervalForResource = 180
        settings.urlCache = nil
        settings.httpCookieStorage = nil
        settings.httpAdditionalHeaders = ["User-Agent": "Lichtstand"]
        #if DEBUG
        if NachgestellterServer.isOn { settings.protocolClasses = [NachgestellterServer.self] }
        #endif
        session = URLSession(configuration: settings)
    }

    func send(_ request: ServerRequest) async throws -> ServerResponse {
        guard let url = URL(string: address.base.absoluteString + request.call.path) else { throw ServerProblem(.unavailable) }
        var http = URLRequest(url: url)
        http.httpMethod = request.call.method
        http.setValue(address.key, forHTTPHeaderField: "apikey")
        if let access = request.access { http.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        // Die Funktionen sollen in der EU laufen.
        if request.call.path.hasPrefix("/functions/") { http.setValue("eu-central-1", forHTTPHeaderField: "x-region") }
        if let body = request.call.body {
            http.httpBody = body
            http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (bytes, response) = try await session.bytes(for: http)
            guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ServerProblem(.unavailable) }
            return ServerResponse(status: status, body: Self.chunks(bytes))
        } catch { throw Self.readable(error, isOpen: false) }
    }

    /// Reicht den Strom zeilenweise weiter. Bricht der Leser ab, endet auch die Verbindung.
    private static func chunks(_ bytes: URLSession.AsyncBytes) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var line = Data()
                do {
                    for try await byte in bytes {
                        line.append(byte)
                        if byte == 0x0A { continuation.yield(line); line = Data() }
                    }
                    if !line.isEmpty { continuation.yield(line) }
                    continuation.finish()
                } catch { continuation.finish(throwing: readable(error, isOpen: true)) }
            }
            continuation.onTermination = { _ in task.cancel(); bytes.task.cancel() }
        }
    }

    /// `isOpen`: Die Antwort lief schon.
    private static func readable(_ error: any Error, isOpen: Bool) -> any Error {
        if error is CancellationError || error is ServerProblem { return error }
        guard let network = error as? URLError else { return ServerProblem(isOpen ? .interrupted : .unavailable) }
        switch network.code {
        case .cancelled: return CancellationError()
        case .timedOut: return ServerProblem(.timeout)
        case _ where isOpen: return ServerProblem(.interrupted)
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive: return ServerProblem(.offline)
        case .networkConnectionLost: return ServerProblem(.interrupted)
        default: return ServerProblem(.unavailable)
        }
    }
}
