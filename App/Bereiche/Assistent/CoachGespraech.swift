import Foundation
import LichtstandKit
import Observation

/// Ein Gespräch mit dem Assistenten. Lebt nur im Arbeitsspeicher und endet mit Tag, Anbieter oder Datenquelle.
@MainActor @Observable
final class CoachGespraech {
    static let shared = CoachGespraech()

    struct Message: Identifiable, Equatable {
        enum Role { case user, coach }
        enum State { case done, running, stopped }
        let id = UUID()
        let role: Role
        var text: String
        var state: State = .done
        /// Fragen zum Antippen, wenn die Regeln keine Antwort hatten.
        var suggestions: [CoachFrage] = []
        var note: String?
        /// Zeile im Verlauf, wenn die Antwort etwas eingetragen hat. Statt des Textes steht dann diese Zeile da.
        var change: UUID?
    }

    private(set) var messages: [Message] = []
    private(set) var failure: CoachFehler?
    var isAnswering: Bool { messages.last?.state == .running }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var identity = ""
    /// Stand der Werte zu Beginn des Gesprächs. Bleibt gleich, damit Antworten zueinander passen.
    @ObservationIgnored private var context: String?

    func reset() {
        task?.cancel(); task = nil
        messages = []; failure = nil; context = nil
    }

    /// Verwirft das Gespräch, wenn es nicht mehr zu Tag, Anbieter oder Datenquelle passt.
    func prepare(for model: AppModel) {
        let settings = model.data.settings
        let current = "\(DayKey.today)|\(settings.coach.rawValue)|\(settings.demoMode)"
        if current != identity { reset(); identity = current }
    }

    func ask(_ question: CoachFrage, model: AppModel) { ask(question.title(model), model: model) }

    func ask(_ text: String, model: AppModel) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isAnswering, !question.isEmpty else { return }
        messages.append(Message(role: .user, text: question))
        guard model.data.settings.coach == .rules else { respond(model); return }
        if let drink = RegelCoach.drink(in: question, model: model) { enter(drink, model); return }
        let answer = RegelCoach.answer(question, model: model)
        messages.append(Message(role: .coach, text: answer.text, suggestions: answer.suggestions, note: answer.note))
    }

    private func enter(_ drink: JSONValue, _ model: AppModel) {
        let reply = Message(role: .coach, text: "", state: .running)
        messages.append(reply)
        Task { [weak self] in
            let answer = await model.actions.run("log_drink", drink, from: .rules)
            guard let self, let index = messages.firstIndex(where: { $0.id == reply.id }) else { return }
            switch answer {
            case .done(let record), .waiting(let record): messages[index].text = record.summary + "."; messages[index].change = record.id
            case .failed(let text): messages[index].text = text
            case .changedSince: messages.remove(at: index); return
            }
            messages[index].state = .done
        }
    }

    func retry(_ model: AppModel) {
        guard !isAnswering, messages.last?.role == .user else { return }
        respond(model)
    }

    func stop() { task?.cancel() }

    private func respond(_ model: AppModel) {
        guard let question = messages.last?.text else { return }
        failure = nil
        let history = rounds()
        let settings = model.data.settings
        let values = context ?? CoachKontext.text(model.coachValues, size: settings.coach == .onDevice ? .short : .full)
        context = values
        let reply = Message(role: .coach, text: "", state: .running)
        messages.append(reply)
        task = Task { [weak self] in
            do {
                let show: (String) -> Void = { text in self?.show(text, in: reply.id) }
                switch settings.coach {
                case .onDevice: try await GeraeteCoach.answer(question, context: values, history: history, onText: show)
                case .claude: try await ClaudeCoach.answer(question, context: values, history: history, model: .find(settings.claudeModel), onText: show)
                case .rules: break
                }
                self?.finish(reply.id, state: .done, failure: nil)
            } catch is CancellationError {
                self?.finish(reply.id, state: .stopped, failure: nil)
            } catch {
                self?.finish(reply.id, state: .stopped, failure: error as? CoachFehler ?? CoachFehler(message: error.localizedDescription, remedy: .retry))
            }
        }
    }

    private func show(_ text: String, in id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text = text
    }

    /// Schließt eine Antwort ab. Nach einem Fehler verschwindet das Bruchstück, damit „Erneut versuchen“ sauber neu fragt.
    private func finish(_ id: UUID, state: Message.State, failure: CoachFehler?) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        if failure != nil || messages[index].text.isEmpty { messages.remove(at: index) } else { messages[index].state = state }
        self.failure = failure
    }

    /// Bisherige Fragen mit Antwort, ohne die offene letzte Frage.
    private func rounds() -> [CoachRunde] {
        var result: [CoachRunde] = [], question: String?
        for message in messages {
            switch message.role {
            case .user: question = message.text
            case .coach:
                if let asked = question { result.append(CoachRunde(question: asked, answer: message.text)) }
                question = nil
            }
        }
        return result
    }
}
