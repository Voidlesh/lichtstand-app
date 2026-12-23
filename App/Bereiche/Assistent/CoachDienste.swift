import Foundation
import FoundationModels
import LichtstandKit

struct CoachFehler: LocalizedError, Equatable {
    enum Remedy: Equatable { case retry, settings, none }
    let message: String, remedy: Remedy
    var errorDescription: String? { message }

    static let offline = CoachFehler(message: "Keine Internetverbindung. Prüfe dein Netz und versuche es noch einmal.", remedy: .retry)
    static let interrupted = CoachFehler(message: "Die Verbindung ist mitten in der Antwort abgebrochen.", remedy: .retry)
    static let missingKey = CoachFehler(message: "Es ist kein Claude-Schlüssel gespeichert.", remedy: .settings)
    static let missingConsent = CoachFehler(message: "Du hast der Übertragung an Anthropic noch nicht zugestimmt.", remedy: .none)
    static let declined = CoachFehler(message: "Das Modell hat diese Frage abgelehnt. Formuliere sie anders.", remedy: .none)
}

struct CoachRunde: Sendable { let question: String, answer: String }

// MARK: Auf dem Gerät

/// Apples Sprachmodell auf dem iPhone. Jede Frage bekommt eine frische Sitzung, damit das kleine Kontextfenster reicht.
@MainActor
enum GeraeteCoach {
    /// `nil`, wenn das Modell bereit ist, sonst ein verständlicher Grund.
    static var unavailableReason: String? {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale(identifier: "de_DE")) ? nil : "Das Modell auf diesem iPhone kann noch kein Deutsch."
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "Dieses iPhone unterstützt Apple Intelligence nicht. Nötig ist mindestens ein iPhone 15 Pro."
            case .appleIntelligenceNotEnabled: return "Apple Intelligence ist ausgeschaltet. Schalte es in den iPhone-Einstellungen unter „Apple Intelligence & Siri“ ein."
            case .modelNotReady: return "Das Modell wird noch geladen. Lass das iPhone im WLAN und am Strom und versuche es später."
            @unknown default: return "Das Modell steht gerade nicht zur Verfügung."
            }
        }
    }

    static func answer(_ question: String, context: String, history: [CoachRunde], onText: (String) -> Void) async throws {
        if let reason = unavailableReason { throw CoachFehler(message: reason, remedy: .settings) }
        do {
            try await run(question, context: context, history: Array(history.suffix(2)), onText: onText)
        } catch where isContextOverflow(error) {
            onText("")
            do { try await run(question, context: context, history: [], onText: onText) } catch { throw readable(error) }
        } catch { throw readable(error) }
    }

    private static func run(_ question: String, context: String, history: [CoachRunde], onText: (String) -> Void) async throws {
        var instructions = CoachKontext.rules + "\n\nWerte:\n" + context
        if !history.isEmpty {
            instructions += "\n\nBisheriges Gespräch:\n" + history.map { "Frage: \($0.question.prefix(300))\nAntwort: \($0.answer.prefix(500))" }.joined(separator: "\n")
        }
        let session = LanguageModelSession(instructions: instructions)
        for try await snapshot in session.streamResponse(to: question) {
            try Task.checkCancellation()
            onText(snapshot.content)
        }
        try Task.checkCancellation()
    }

    // Der Fehlertyp heißt je nach Xcode-Version anders (GenerationError oder LanguageModelError), die Fallnamen sind gleich aufgebaut.
    private static func caseName(_ error: Error) -> String { String(describing: error).lowercased() }
    private static func isContextOverflow(_ error: Error) -> Bool {
        let name = caseName(error); return name.contains("exceededcontextwindowsize") || name.contains("contextsizeexceeded")
    }

    static func readable(_ error: Error) -> Error {
        if error is CancellationError || error is CoachFehler { return error }
        let name = caseName(error)
        if isContextOverflow(error) { return CoachFehler(message: "Die Frage ist zu lang für das Modell auf dem Gerät. Kürze sie.", remedy: .none) }
        if name.contains("guardrailviolation") || name.contains("refusal") { return CoachFehler.declined }
        if name.contains("ratelimited") || name.contains("concurrentrequests") { return CoachFehler(message: "Das Modell ist gerade ausgelastet. Warte einen Moment.", remedy: .retry) }
        if name.contains("unsupportedlanguage") { return CoachFehler(message: "Das Modell versteht diese Sprache nicht. Frag auf Deutsch.", remedy: .none) }
        return CoachFehler(message: "Das Modell auf dem Gerät konnte nicht antworten: \(error.localizedDescription)", remedy: .retry)
    }
}

// MARK: Claude

struct ClaudeModell: Identifiable, Hashable {
    let id: String, name: String, note: String
    /// Ob die Schnittstelle bei einer Ablehnung selbst auf ein anderes Modell ausweichen kann.
    let hasFallback: Bool

    static let all = [
        ClaudeModell(id: "claude-opus-5-6", name: "Opus 5.6", note: "Am gründlichsten. 4 $ je Million Eingabe-, 20 $ je Million Ausgabe-Token.", hasFallback: true),
        ClaudeModell(id: "claude-sonnet-5-6", name: "Sonnet 5.6", note: "Ausgewogen. 2 $ je Million Eingabe-, 10 $ je Million Ausgabe-Token.", hasFallback: true),
        ClaudeModell(id: "claude-haiku-5-5", name: "Haiku 5.5", note: "Am günstigsten. 0,10 $ je Million Eingabe-, 0,50 $ je Million Ausgabe-Token.", hasFallback: false)
    ]
    static func find(_ id: String) -> ClaudeModell { all.first { $0.id == id } ?? all[0] }
}

/// Claude Messages API mit dem eigenen Schlüssel des Nutzers. Es wird nichts protokolliert.
enum ClaudeCoach {
    /// Bei jeder Erweiterung der übertragenen Daten eine neue Nummer vergeben, damit erneut gefragt wird.
    static let consentKey = "coach.claude.zustimmung.1"
    static var hasConsent: Bool { UserDefaults.standard.bool(forKey: consentKey) }

    private static let base = URL(string: "https://api.anthropic.com/v1/")!
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 120
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static func makeRequest(_ path: String, key: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path))
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        return request
    }

    /// Fragt nur die Modellliste ab. Kostet nichts und überträgt keine Gesundheitswerte.
    static func check(key: String) async throws {
        do {
            let (data, response) = try await session.data(for: makeRequest("models", key: key))
            try validate(response, body: data)
        } catch { throw readable(error) }
    }

    @MainActor
    static func answer(_ question: String, context: String, history: [CoachRunde], model: ClaudeModell, onText: (String) -> Void) async throws {
        guard hasConsent else { throw CoachFehler.missingConsent }
        guard let key = SchluesselTresor.read() else { throw CoachFehler.missingKey }
        do {
            try await stream(try body(question, context: context, history: history, model: model, key: key), onText: onText)
        } catch { throw readable(error) }
    }

    private static func body(_ question: String, context: String, history: [CoachRunde], model: ClaudeModell, key: String) throws -> URLRequest {
        var messages: [[String: Any]] = []
        for round in history {
            messages.append(["role": "user", "content": round.question])
            messages.append(["role": "assistant", "content": round.answer])
        }
        messages.append(["role": "user", "content": question])
        let payload: [String: Any] = [
            "model": model.id, "max_tokens": 16_000, "stream": true,
            "thinking": ["type": "adaptive"], "output_config": ["effort": "medium"],
            "cache_control": ["type": "ephemeral"],
            "system": "\(CoachKontext.rules)\n\nWerte:\n\(context)",
            "messages": messages
        ]
        return try post(payload, model: model, key: key)
    }

    /// Fertige Anfrage. Lehnt das Modell ab, darf die Schnittstelle selbst auf ein anderes ausweichen, wenn es das unterstützt.
    static func post(_ payload: [String: Any], model: ClaudeModell, key: String) throws -> URLRequest {
        var payload = payload, request = makeRequest("messages", key: key)
        if model.hasFallback {
            payload["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    /// Ganze Antwort auf einmal, mit denselben Fehlertexten wie im Gespräch.
    static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try validate(response, body: data)
        return data
    }

    private struct Event: Decodable {
        struct Delta: Decodable { let type: String?, text: String?, stop_reason: String? }
        struct Failure: Decodable { let type: String? }
        let type: String, delta: Delta?, error: Failure?
    }

    @MainActor
    private static func stream(_ request: URLRequest, onText: (String) -> Void) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var body = Data()
            for try await byte in bytes { body.append(byte); if body.count > 20_000 { break } }
            try validate(response, body: body)
        }
        var text = "", isComplete = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:"), let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5).utf8)) else { continue }
            switch event.type {
            case "content_block_delta":
                if event.delta?.type == "text_delta", let piece = event.delta?.text { text += piece; onText(text) }
            case "message_delta":
                if event.delta?.stop_reason == "refusal" { onText(""); throw CoachFehler.declined }
            case "message_stop": isComplete = true
            case "error": throw failure(status: event.error?.type == "overloaded_error" ? 529 : 500, type: event.error?.type)
            default: break
            }
        }
        try Task.checkCancellation()
        guard isComplete else { throw CoachFehler.interrupted }
        if text.isEmpty { throw CoachFehler(message: "Claude hat keine Antwort geliefert.", remedy: .retry) }
    }

    private static func validate(_ response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw CoachFehler.interrupted }
        guard http.statusCode != 200 else { return }
        let type = (try? JSONDecoder().decode(Event.self, from: body))?.error?.type
        throw failure(status: http.statusCode, type: type)
    }

    private static func failure(status: Int, type: String?) -> CoachFehler {
        switch status {
        case 401: CoachFehler(message: "Der Claude-Schlüssel ist ungültig oder wurde gelöscht.", remedy: .settings)
        case 402: CoachFehler(message: "Dein Anthropic-Konto hat ein Problem mit der Bezahlung. Prüfe dein Guthaben in der Claude Console.", remedy: .retry)
        case 403: CoachFehler(message: "Dieser Schlüssel darf das nicht. Prüfe seine Rechte in der Claude Console.", remedy: .settings)
        case 404: CoachFehler(message: "Das gewählte Modell steht deinem Konto nicht zur Verfügung. Wähle ein anderes.", remedy: .settings)
        case 413: CoachFehler(message: "Das Gespräch ist zu lang geworden. Starte ein neues.", remedy: .none)
        case 429: CoachFehler(message: "Dein Limit bei Anthropic ist erreicht. Warte etwas oder prüfe dein Ausgabenlimit in der Claude Console.", remedy: .retry)
        case 500...599: CoachFehler(message: "Claude ist gerade überlastet oder gestört. Versuche es gleich noch einmal.", remedy: .retry)
        default: CoachFehler(message: "Claude hat die Anfrage abgelehnt (Code \(status)\(type.map { ", \($0)" } ?? "")).", remedy: .settings)
        }
    }

    static func readable(_ error: Error) -> Error {
        if error is CancellationError || error is CoachFehler { return error }
        guard let network = error as? URLError else { return CoachFehler(message: "Unerwarteter Fehler: \(error.localizedDescription)", remedy: .retry) }
        switch network.code {
        case .cancelled: return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff: return CoachFehler.offline
        case .timedOut: return CoachFehler(message: "Claude hat zu lange nicht geantwortet.", remedy: .retry)
        default: return CoachFehler.interrupted
        }
    }
}
