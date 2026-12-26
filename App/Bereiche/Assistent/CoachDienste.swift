import Foundation
import FoundationModels
import LichtstandAktionen
import LichtstandKit

/// Warum eine Antwort nicht ging, mit dem, was die App dazu anbietet.
struct CoachFehler: LocalizedError, Equatable {
    typealias Remedy = ServerProblem.Remedy
    private(set) var message: String
    let remedies: [Remedy]
    /// Bei Fehlern des Servers.
    var code: ServerProblem.Code?
    /// Ende der Sperre bei einem aufgebrauchten Kontingent.
    var resetsAt: Date?
    var errorDescription: String? { message }

    init(message: String, remedy: Remedy?) { self.init(message: message, remedies: remedy.map { [$0] } ?? []) }
    init(message: String, remedies: [Remedy]) { self.message = message; self.remedies = remedies }
    /// `effects`: was dieselbe Antwort vorher schon eingetragen oder vorgeschlagen hat.
    init(_ problem: ServerProblem, effects: [ChangeRecord] = [], hasPhoto: Bool = false) {
        message = problem.text(hasEntry: effects.contains { $0.state == .applied }, hasEffect: !effects.isEmpty, hasPhoto: hasPhoto); remedies = problem.remedies(hasEffect: !effects.isEmpty, hasPhoto: hasPhoto); code = problem.code; resetsAt = problem.resetsAt
    }

    func pause(at now: Date) -> Date? { code.flatMap { ServerProblem($0, resetsAt: resetsAt).pause(at: now) } }

    /// Nach dem Ende einer Kontingentsperre stimmt ihr Satz nicht mehr: Dann geht dieselbe Frage wieder.
    func updated(at now: Date) -> CoachFehler {
        guard let code, ServerProblem(code, resetsAt: resetsAt).isOver(at: now) else { return self }
        var copy = offering([.retry])
        copy.message = "Dein Kontingent ist wieder da."
        return copy
    }

    func without(_ remedy: Remedy) -> CoachFehler { offering(remedies.filter { $0 != remedy }) }
    func with(_ remedy: Remedy) -> CoachFehler { remedies.contains(remedy) ? self : offering(remedies + [remedy]) }
    private func offering(_ remedies: [Remedy]) -> CoachFehler {
        var copy = CoachFehler(message: message, remedies: remedies)
        copy.code = code; copy.resetsAt = resetsAt
        return copy
    }

    static let declined = CoachFehler(message: "Das Sprachmodell hat diese Frage abgelehnt. Formuliere sie anders.", remedy: nil)
}

// MARK: Auf dem Gerät

/// Apples Sprachmodell auf dem iPhone. Jede Frage bekommt eine frische Sitzung, damit das kleine Kontextfenster reicht.
@MainActor
enum GeraeteCoach {
    private static let notEligible = "Dieses iPhone unterstützt Apple Intelligence nicht. Nötig ist mindestens ein iPhone 15 Pro."
    /// `nil`, wenn das Modell bereit ist, sonst ein verständlicher Grund.
    static var unavailableReason: String? {
        #if DEBUG
        if Pruefansicht.lacksModel { return notEligible }
        #endif
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale(identifier: "de_DE")) ? nil : "Das Sprachmodell auf diesem iPhone kann noch kein Deutsch."
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return notEligible
            case .appleIntelligenceNotEnabled: return "Apple Intelligence ist ausgeschaltet. Schalte es in den iPhone-Einstellungen unter „Apple Intelligence & Siri“ ein."
            case .modelNotReady: return "Das Sprachmodell wird noch geladen. Lass das iPhone im WLAN und am Strom und versuche es später."
            @unknown default: return "Das Sprachmodell steht gerade nicht zur Verfügung."
            }
        }
    }

    static func answer(_ question: OutgoingText, context: String, history: [CoachRound], onText: (String) -> Void) async throws {
        if let reason = unavailableReason { throw CoachFehler(message: reason, remedy: .settings) }
        do {
            try await run(question, context: context, history: Array(history.suffix(2)), onText: onText)
        } catch where isContextOverflow(error) {
            onText("")
            do { try await run(question, context: context, history: [], onText: onText) } catch { throw readable(error) }
        } catch { throw readable(error) }
    }

    private static func run(_ question: OutgoingText, context: String, history: [CoachRound], onText: (String) -> Void) async throws {
        var instructions = CoachKontext.rules + "\n\nWerte:\n" + context
        if !history.isEmpty {
            instructions += "\n\nBisheriges Gespräch:\n" + history.map { "Frage: \($0.question.text.prefix(300))\nAntwort: \($0.answer.prefix(500))" }.joined(separator: "\n")
        }
        let session = LanguageModelSession(instructions: instructions)
        for try await snapshot in session.streamResponse(to: question.text) {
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
        if isContextOverflow(error) { return CoachFehler(message: "Die Frage ist zu lang für das Sprachmodell auf dem Gerät. Kürze sie.", remedy: nil) }
        if name.contains("guardrailviolation") || name.contains("refusal") { return CoachFehler.declined }
        if name.contains("ratelimited") || name.contains("concurrentrequests") { return CoachFehler(message: "Das Sprachmodell ist gerade ausgelastet. Warte einen Moment.", remedy: .retry) }
        if name.contains("unsupportedlanguage") { return CoachFehler(message: "Das Sprachmodell versteht diese Sprache nicht. Frag auf Deutsch.", remedy: nil) }
        return CoachFehler(message: "Das Sprachmodell auf dem Gerät konnte nicht antworten: \(error.localizedDescription)", remedy: .retry)
    }
}
