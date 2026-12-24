import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// Ein Gespräch mit dem Assistenten. Lebt nur im Arbeitsspeicher und endet mit Tag, Anbieter, Datenquelle oder Freigabe.
@MainActor @Observable
final class CoachGespraech {
    static let shared = CoachGespraech()

    struct Message: Identifiable, Equatable {
        enum Role { case user, coach }
        enum State { case done, running, stopped }
        let id = UUID()
        let role: Role
        var text: String
        /// Bei `user`: die Frage samt der Angabe, ob sie das iPhone verlassen darf.
        var question: CoachQuestion?
        var state: State = .done
        /// Fragen zum Antippen, wenn die Regeln keine Antwort hatten.
        var suggestions: [CoachFrage] = []
        /// Kleiner Satz mit den Notrufnummern, den die App zwischen Frage und Antwort setzt.
        var note: String?
        /// Nummern zum Antippen, zwischen Frage und Antwort. Ohne sie steht auch `note` nicht da.
        var calls: [HelpLine] = []
        /// Zeile im Verlauf, wenn die Antwort etwas eingetragen hat. Statt des Textes steht dann diese Zeile da, unter Hinweis und Nummern.
        var change: UUID?
        /// Von der App beantwortet und nie Teil des Verlaufs für ein Sprachmodell.
        var isOwn = false
        /// Suizid oder Beschwerden: Darunter steht nichts, was ablenkt, auch keine Fragekarten und keine Zeile aus dem Verlauf.
        var isEmergency = false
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

    /// Verwirft das Gespräch, wenn es nicht mehr zu Tag, Anbieter, Datenquelle oder Freigaben passt.
    func prepare(for model: AppModel) {
        let settings = model.data.settings
        // Wer eine Freigabe ändert, beginnt neu: Werte und Verlauf stammen sonst noch von vorher.
        let shared = model.data.tags.filter(\.isShared).map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let current = "\(DayKey.today)|\(settings.coach.rawValue)|\(settings.demoMode)|\(shared)"
        if current != identity { reset(); identity = current }
    }

    func ask(_ question: CoachFrage, model: AppModel) { ask(CoachQuestion(fixed: question.title(model)), model: model) }

    func ask(_ question: CoachQuestion, model: AppModel) {
        guard !isAnswering, !question.text.isEmpty else { return }
        messages.append(Message(role: .user, text: question.text, question: question))
        deliver(question, model)
    }

    /// Trägt „300 ml Wasser“ ein. Der Satz enthält dann nachweislich nur Menge und Getränk, darum steht der Hinweis nur bei einer Ablehnung.
    private func enter(_ drink: JSONValue, note: String?, _ model: AppModel) {
        let reply = Message(role: .coach, text: "", state: .running, isOwn: true)
        messages.append(reply)
        Task { [weak self] in
            let answer = await model.actions.run("log_drink", drink, from: .rules)
            guard let self, let index = messages.firstIndex(where: { $0.id == reply.id }) else { return }
            switch answer {
            case .done(let record), .waiting(let record): messages[index].text = record.summary + "."; messages[index].change = record.id
            case .failed(let text): messages[index].text = text; messages[index].note = note; messages[index].calls = HelpLine.offered(note: note, ownAnswer: nil)
            case .changedSince: messages.remove(at: index); return
            }
            messages[index].state = .done
        }
    }

    #if DEBUG
    /// Nur für Bilder und Tests: Hinweis und Aktionszeile in einer Antwort. Von selbst kommt das erst vor, wenn ein Sprachmodell etwas einträgt.
    func showEntryWithNote(_ model: AppModel) async {
        let question = "Mir ist komisch, trag 300 ml Wasser ein"
        guard case .done(let record) = await model.actions.run("log_drink", ["kind": "water", "amount": 300], from: .rules) else { return }
        messages = [Message(role: .user, text: question, question: CoachQuestion(typed: question)),
                    Message(role: .coach, text: record.summary + ".", note: QuestionTopic.hint, calls: HelpLine.allCases, change: record.id, isOwn: true)]
    }
    #endif

    func retry(_ model: AppModel) {
        guard !isAnswering, messages.last?.role == .user, let question = messages.last?.question else { return }
        deliver(question, model)
    }

    /// Der einzige Weg zu einer Antwort: Erst die Vorrang-Prüfung, dann die Wahl des Anbieters. Was das iPhone nicht verlassen darf, beantwortet der feste Coach.
    private func deliver(_ question: CoachQuestion, _ model: AppModel) {
        failure = nil; failureNote = nil
        RegelCoach.route(question.text, model: model) { priority, note in
            let text = RegelCoach.answer(priority).text
            messages.append(Message(role: .coach, text: text, note: note, calls: HelpLine.offered(note: note, ownAnswer: text), isOwn: true, isEmergency: priority == .suicide || priority == .symptoms))
        } coach: { note in
            let isRules = model.data.settings.coach == .rules
            if !isRules, let outgoing = question.outgoing { respond(outgoing, note: note, model); return }
            if isRules, let drink = DrinkSentence.arguments(question.text) { enter(drink, note: note, model); return }
            answerByRules(question.text, note: note, model)
        }
    }

    /// Meist ist alles eingerechnet, dann steht die Antwort sofort da. Gleich nach einem Eintrag wartet sie auf die neuen Werte.
    private func answerByRules(_ question: String, note: String?, _ model: AppModel) {
        let asked = RegelCoach.understand(question, model: model)
        var reply = Message(role: .coach, text: "", isOwn: true)
        func fill(_ message: inout Message, _ settled: Settled) {
            let answer = RegelCoach.answer(asked, model: model, settled)
            // Die Ausweichantwort nennt beide Nummern schon selbst.
            message.note = answer.text.contains("0800 111 0 111") ? nil : note
            message.text = QuestionTopic.shown(answer.text, note: note, fromModel: false); message.suggestions = answer.suggestions
            message.calls = HelpLine.offered(note: message.note, ownAnswer: answer.text); message.state = .done
        }
        if let settled = model.settledNow { fill(&reply, settled); messages.append(reply); return }
        // Die Hilfe wartet nicht mit.
        reply.state = .running; reply.note = note; reply.calls = HelpLine.offered(note: note, ownAnswer: nil)
        messages.append(reply)
        let id = reply.id
        task = Task { [weak self] in
            let settled = try? await model.settled()      // „Stopp“ bricht auch das Warten ab
            guard let self else { return }
            guard let settled, !Task.isCancelled else { finish(id, state: .stopped, failure: nil); return }
            if let index = messages.firstIndex(where: { $0.id == id }) { fill(&messages[index], settled) }
        }
    }

    func stop() { task?.cancel() }

    private func respond(_ question: OutgoingText, note: String?, _ model: AppModel) {
        let history = rounds()
        let settings = model.data.settings
        let reply = Message(role: .coach, text: "", state: .running, note: note, calls: HelpLine.offered(note: note, ownAnswer: nil))
        messages.append(reply)
        task = Task { [weak self] in
            do {
                let settled = try await model.settled()
                let values = self?.context ?? CoachKontext.text(model.coachValues(settled), size: settings.coach == .onDevice ? .short : .full)
                self?.context = values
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
        messages[index].text = QuestionTopic.shown(text, note: messages[index].note, fromModel: true)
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
    func rounds() -> [CoachRound] {
        var result: [CoachRound] = [], question: CoachQuestion?
        for message in messages {
            switch message.role {
            case .user: question = message.question
            case .coach:
                if let asked = question, !message.isOwn, !message.text.isEmpty, let round = CoachRound(asked, answer: message.text) { result.append(round) }
                question = nil
            }
        }
        return result
    }
}
