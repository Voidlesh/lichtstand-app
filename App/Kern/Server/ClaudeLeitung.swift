import LichtstandAktionen
import LichtstandKit
import SwiftUI
import UIKit

/// Ein Gespräch mit Claude: verbindet den Ablauf aus dem Rechenkern mit den Daten der App und dem Server.
@MainActor
final class ClaudeLeitung: ChatHost {
    let chatID = UUID()
    private unowned let model: AppModel
    private let server: any ChatServer
    private(set) lazy var engine = ChatEngine(server: server, host: self, runner: model.actions)

    init(_ model: AppModel, _ server: any ChatServer) { self.model = model; self.server = server }

    var chatFacts: ChatFacts { model.chatFacts }
    func readContext() async throws -> ReadContext { try await model.readContext() }

    /// Lässt eine laufende Antwort noch fertig werden, wenn die App in den Hintergrund geht. Reicht die Zeit nicht, reißt die
    /// Verbindung ab, und das Gespräch bietet „Nochmal versuchen“ an.
    static func finishing<Value>(_ work: @MainActor () async -> Value) async -> Value {
        let ticket = Ticket()
        ticket.id = UIApplication.shared.beginBackgroundTask { ticket.end() }
        defer { ticket.end() }
        return await work()
    }

    @MainActor private final class Ticket {
        var id = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id); id = .invalid
        }
    }
}

extension View {
    /// Merkt sich die Seite für das Gespräch. Seiten mit geschützten Werten rufen das nie auf, für sie gibt es keinen Fall.
    func shownPage(_ page: ShownPage?) -> some View { modifier(ShownPageMark(page: page)) }
}

private struct ShownPageMark: ViewModifier {
    @Environment(AppModel.self) private var model
    let page: ShownPage?
    func body(content: Content) -> some View { content.onAppear { if let page { model.lastPage = page } } }
}
