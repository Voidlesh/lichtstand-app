import Foundation
import LichtstandAktionen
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
        /// Kleiner Satz mit den Notrufnummern, den die App unter die Antwort setzt.
        var note: String?
        /// Zeile im Verlauf, wenn die Antwort etwas eingetragen hat. Statt des Textes steht dann diese Zeile da.
        var change: UUID?
        /// Vorrangfall: von der App beantwortet und nie Teil des Verlaufs für ein Sprachmodell.
        var isOwn = false
    }

    private(set) var messages: [Message] = []
    private(set) var failure: CoachFehler?
    /// Hinweis zur gescheiterten Frage, steht bei der Fehlerkarte.
    private(set) var failureNote: String?
    var isAnswering: Bool { messages.last?.state == .running }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var identity = ""
    /// Stand der Werte zu Beginn des Gesprächs. Bleibt gleich, damit Antworten zueinander passen.
    @ObservationIgnored private var context: String?

    func reset() {
        task?.cancel(); task = nil
        messages = []; failure = nil; failureNote = nil; context = nil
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
        deliver(question, model)
    }

    /// Trägt „300 ml Wasser“ ein. Der Satz enthält dann nachweislich nur Menge und Getränk, darum steht der Hinweis nur unter einer Ablehnung.
    private func enter(_ drink: JSONValue, note: String?, _ model: AppModel) {
        let reply = Message(role: .coach, text: "", state: .running)
        messages.append(reply)
        Task { [weak self] in
            let answer = await model.actions.run("log_drink", drink, from: .rules)
            guard let self, let index = messages.firstIndex(where: { $0.id == reply.id }) else { return }
            switch answer {
            case .done(let record), .waiting(let record): messages[index].text = record.summary + "."; messages[index].change = record.id
            case .failed(let text): messages[index].text = text; messages[index].note = note
            case .changedSince: messages.remove(at: index); return
            }
            messages[index].state = .done
        }
    }

    func retry(_ model: AppModel) {
        guard !isAnswering, messages.last?.role == .user, let question = messages.last?.text else { return }
        deliver(question, model)
    }

    /// Der einzige Weg zu einer Antwort: Erst die Vorrang-Prüfung, dann die Wahl des Anbieters.
    private func deliver(_ question: String, _ model: AppModel) {
        failure = nil; failureNote = nil
        RegelCoach.route(question, model: model) { priority, note in
            messages.append(Message(role: .coach, text: RegelCoach.answer(priority).text, note: note, isOwn: true))
        } coach: { note in
            guard model.data.settings.coach == .rules else { respond(question, note: note, model); return }
            if let drink = DrinkSentence.arguments(question) { enter(drink, note: note, model); return }
            let answer = RegelCoach.answer(question, model: model)
            // Die Ausweichantwort nennt beide Nummern schon selbst.
            let shown = answer.text.contains("0800 111 0 111") ? nil : note
            messages.append(Message(role: .coach, text: note == nil ? answer.text : QuestionTopic.withoutReassurance(answer.text), suggestions: answer.suggestions, note: shown))
        }
    }

    func stop() { task?.cancel() }

    private func respond(_ question: String, note: String?, _ model: AppModel) {
        let history = rounds()
        let settings = model.data.settings
        let values = context ?? CoachKontext.text(model.coachValues, size: settings.coach == .onDevice ? .short : .full)
        context = values
        let reply = Message(role: .coach, text: "", state: .running, note: note)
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
        messages[index].text = messages[index].note == nil ? text : QuestionTopic.withoutReassurance(text)
    }

    /// Schließt eine Antwort ab. Nach einem Fehler verschwindet das Bruchstück, damit „Erneut versuchen“ sauber neu fragt.
    private func finish(_ id: UUID, state: Message.State, failure: CoachFehler?) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        self.failure = failure
        failureNote = failure == nil ? nil : messages[index].note
        // Ohne Text bleibt nur ein Hinweis stehen.
        if failure != nil || (messages[index].text.isEmpty && messages[index].note == nil) { messages.remove(at: index) } else { messages[index].state = state }
    }

    /// Bisherige Fragen mit Antwort, ohne die offene letzte Frage.
    private func rounds() -> [CoachRunde] {
        var result: [CoachRunde] = [], question: String?
        for message in messages {
            switch message.role {
            case .user: question = message.text
            case .coach:
                if let asked = question, !message.isOwn, !message.text.isEmpty { result.append(CoachRunde(question: asked, answer: message.text)) }
                question = nil
            }
        }
        return result
    }
}
