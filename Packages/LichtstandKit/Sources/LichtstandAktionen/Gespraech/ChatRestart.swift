import Foundation
import LichtstandKit

/// Was von einem Gespräch bleibt, das der Server nicht mehr fortsetzt.
public struct ChatRestart: Sendable, Equatable {
    /// Gehört ins Eingabefeld. Leer, wenn die Frage schon etwas bewirkt hat: Noch einmal gesendet, stünde es doppelt da.
    public let draft: String
    public let carry: ChatCarry?
    /// Sagt, was von der offenen Frage schon erledigt ist.
    public let note: String?

    /// `reply`: die gescheiterte Antwort. `earlier`: die Antworten davor. `chat`: der Verlauf, aus dem sie stammen.
    /// `plan`: die Einstellungen des beendeten Gesprächs. Aus einem vertraulichen geht das Ende nur in ein vertrauliches.
    public init(question: String, reply: ChatReply?, earlier: [ChatReply], changes: [ChangeRecord], isTooLong: Bool, chat: ChatRecord? = nil, plan: ConversationStage.Plan) {
        let effects = reply?.effects(in: changes) ?? []
        draft = effects.isEmpty ? question : ""
        carry = isTooLong ? ChatCarry(earlier.last { $0.state == .done && !$0.text.isEmpty }, from: chat, plan: plan) : nil
        let waiting = effects.filter { $0.state == .waiting }, done = effects.filter { $0.state != .waiting }
        func list(_ records: [ChangeRecord]) -> String { records.map { "„\($0.summary)“" }.joined(separator: ", ") }
        note = effects.isEmpty ? nil : [
            done.isEmpty ? nil : "Schon erledigt: \(list(done)).",
            waiting.isEmpty ? nil : "Wartet in den Einstellungen unter „Änderungen“ auf dich: \(list(waiting)).",
            "Frag nur noch nach dem, was fehlt.",
        ].compactMap { $0 }.joined(separator: " ")
    }
}
