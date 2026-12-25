import Foundation
import LichtstandAktionen
import LichtstandKit

/// Suche im Netz aus einer Antwort heraus. Hinaus geht nur, was beim Antippen im Feld steht, und nur von hier aus. Gefundenes kommt auf
/// die Karte und nirgends sonst hin.
extension CoachGespraech {
    var isSearching: Bool { messages.contains { $0.research?.isSearching ?? false } }
    /// Eine Antwort oder eine Suche läuft noch.
    var isBusy: Bool { isAnswering || isSearching }

    /// Dieselbe Regel wie beim Weiterfragen: Wer jetzt anders gewählt hat, schickt aus einem alten Gespräch nichts mehr an Claude.
    func maySearch(_ model: AppModel) -> Bool { Gespraeche.shared.continuation(model, of: self) == .possible }

    /// Was nach Zyklus, Blutzucker, Blutdruck oder Laborwert klingt, bleibt hier wie im Gespräch. `isCleared` hebt nur das Laborwort auf.
    func search(_ id: UUID, isCleared: Bool, _ model: AppModel) {
        guard !model.isServerBlocked, maySearch(model), let typed = messages.first(where: { $0.id == id })?.research?.question,
              let question = RegelCoach.research(typed, isCleared: isCleared, model: model) else { return }
        // Ab hier steht auf der Karte genau das, was hinausgeht.
        var begun: ResearchCard?
        change(research: id) { if $0.begin(question.text) { begun = $0 } }
        guard let card = begun else { return }
        save(model)
        searches[id] = Task { [weak self] in
            let (result, needsHelp) = await ClaudeLeitung.finishing { await Self.result(question) }
            // Nach „Abbrechen“, Löschen oder dem Wechsel der Daten kommt nichts mehr an.
            guard !Task.isCancelled, let self else { return }
            searches[id] = nil
            change(research: id) { $0.end(result, needsHelp: needsHelp) }
            if case .found = result { note(.research(isEdited: card.isEdited)) }
            save(model)
            Gespraeche.shared.ended(self, model, search: result)
        }
    }

    private static func result(_ question: ResearchQuestion) async -> (ResearchCard.State, needsHelp: Bool) {
        do {
            guard let session = ServerZugang.shared.session else { throw ServerProblem(.unavailable) }
            let answer = try await ResearchServer.search(question, on: session)
            ServerZugang.shared.note(answer.quota)
            return (answer.findings.map { ResearchCard.State.found($0) } ?? .nothing, answer.needsHelp)
        } catch {
            let problem = error as? ServerProblem ?? ServerProblem(.unavailable)
            if problem.code == .unauthorized { await ServerZugang.shared.refreshAccess() }
            return (ResearchCard.State(problem), false)
        }
    }

    func stopSearch(_ id: UUID, _ model: AppModel) {
        searches.removeValue(forKey: id)?.cancel()
        change(research: id) { $0.stop() }
        save(model)
    }

    func decline(research id: UUID, _ model: AppModel) { change(research: id) { $0.decline() }; save(model) }
    func reopen(research id: UUID, _ model: AppModel) { change(research: id) { $0.reopen() }; save(model) }
}

extension ResearchCard {
    /// Die Karte zu einer Antwort. Was schon benutzt ist, bleibt, auch wenn ein neuer Versuch etwas anderes vorschlägt.
    static func shown(_ old: ResearchCard?, in reply: ChatReply) -> ResearchCard? {
        guard let proposed = reply.parts.lazy.compactMap({ if case .research(let text) = $0 { text } else { nil } }).first else { return old }
        if let old, old.state != .open || old.isEdited || old.proposed == proposed { return old }
        return ResearchCard(proposed)
    }
}
