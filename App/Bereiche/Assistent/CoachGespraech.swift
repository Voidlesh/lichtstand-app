import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// Ein Gespräch mit dem Assistenten. Welches gerade offen ist, weiß `Gespraeche`. Gesichert wird es beim Fragen, nach jeder Runde mit
/// Aktionen und am Ende einer Antwort.
@MainActor @Observable
final class CoachGespraech {
    struct Message: Identifiable, Equatable {
        enum Role { case user, coach }
        enum State { case done, running, stopped }
        var id = UUID()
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
        /// Welche davon groß dastehen, festgelegt mit der Antwort aus der Frage.
        var mainCalls: [HelpLine] = []
        /// Warum das iPhone statt des gewählten Sprachmodells geantwortet hat.
        var reason: String?
        /// Zeile im Verlauf, wenn die Antwort etwas eingetragen hat. Statt des Textes steht dann diese Zeile da, unter Hinweis und Nummern.
        var change: UUID?
        /// Antwort von Claude mit allem, was dafür gelesen und eingetragen wurde.
        var reply: ChatReply?
        /// Von der App beantwortet und nie Teil des Verlaufs für ein Sprachmodell.
        var isOwn = false
        /// Suizid oder Beschwerden: Darunter steht nichts, was ablenkt, auch keine Fragekarten und keine Zeile aus dem Verlauf.
        var isEmergency = false
        /// Die Beschreibung davor klingt nach einem Laborwert und ging nicht hinaus. Darunter stehen die Knöpfe dazu, nach einem Neustart nicht mehr.
        var isHeld = false
        /// Kennung des Satzes darin, damit das Gespräch dorthin rollen kann.
        let heldID = UUID()
        /// Karte „Im Netz suchen“ an der Stelle von `.research` in `reply`. Gefundenes steht nur hier und geht in keine Anfrage ein.
        var research: ResearchCard?

        /// Was VoiceOver nach der Antwort vorliest, in der Reihenfolge auf der Seite.
        var spoken: String { [note, AntwortText.spoken(reply?.text ?? text), reason].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// Was im Eingabefeld steht, Text und Foto der nächsten Frage. Nur das geht hinaus, eine zweite Fassung davon gibt es nirgends.
    /// Es gehört zum Gespräch und lebt nur im Arbeitsspeicher.
    struct Eingabe: Equatable {
        var text = "" { didSet { if trimmed.isEmpty { origin = nil } } }
        /// Die Frage, die die App zurückgelegt hat. Gilt, bis das Feld leer ist.
        private(set) var origin: CoachQuestion?
        var photo: Fotoanhang?
        /// Das Feld fragt nach dem Essen. Gilt bis zum Senden, auch wenn Text oder Foto sich ändern: Danach richtet sich die Notfallprüfung.
        var isDescribing = false

        var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var isEmpty: Bool { trimmed.isEmpty && photo == nil }

        mutating func put(_ question: CoachQuestion) { text = question.text; origin = question; photo = question.photo.flatMap(Fotoanhang.init); isDescribing = question.describesMeal }
        mutating func attach(_ new: Fotoanhang) { photo = new }
        /// Mit dem Foto geht auch der Satz, den die App dazu geschrieben hat. Eigene Worte bleiben.
        mutating func removePhoto() {
            guard photo != nil else { return }
            photo = nil; text = PhotoQuestion.own(text)
        }
        /// Was in ein anderes Gespräch mitdarf.
        func moved(_ move: EntryMove) -> Eingabe {
            guard move != .everything else { return self }
            var copy = self
            copy.removePhoto()
            return move == .nothing || copy.isEmpty ? Eingabe() : copy
        }
    }

    private(set) var messages: [Message] = []
    var entry = Eingabe()
    private(set) var failure: CoachFehler?
    /// Notrufhinweis zu einer Frage, die ins Feld zurückging. Steht bei der Fehlerkarte und bleibt auch ohne sie.
    private(set) var failureNote: String?
    /// Die gescheiterte Frage ging nicht hinaus und wurde ins Eingabefeld zurückgelegt. Was „Nochmal versuchen“ dann fragt, steht in `QuestionAgain`.
    private(set) var returned: CoachQuestion?
    /// Ende der letzten Antwort aus einem zu langen Gespräch. Geht mit der nächsten Frage an Claude, steht aber nie in ihrem Text.
    private var carry: ChatCarry?
    /// Aus einem vertraulichen Gespräch geht es nur mit, solange auch dieses vertraulich ist, und nur mit Gemerktem, das dieses kennt.
    func hasCarry(_ model: AppModel) -> Bool { carry?.isAllowed(in: stage.plan, sharing: model.data.sharedMemories, calendars: KalenderZugang.shared.sharedCalendars) ?? false }
    func dropCarry() { carry = nil }
    /// Nach „Neues Gespräch“: was von der offenen Frage schon erledigt ist.
    private(set) var restartNote: String?
    var isAnswering: Bool { messages.last?.state == .running }

    /// Geplant oder begonnen. Frist, Gedächtnis, Anbieter und Persönlichkeit stehen nur hier.
    private(set) var stage: ConversationStage
    /// Vertraulich mit dieser Frist, und ob es Gemerktes kennt. Setzen wirkt nur vor der ersten Frage.
    var lifetime: Conversation.Lifetime? { get { stage.plan.lifetime } set { stage.plan.lifetime = newValue } }
    var usesMemory: Bool { get { stage.plan.usesMemory } set { stage.plan.usesMemory = newValue } }

    let id: UUID
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Laufende Suchen im Netz, je Antwort höchstens eine.
    @ObservationIgnored var searches: [UUID: Task<Void, Never>] = [:]
    /// Antwort, auf deren Karte gerade die Frage für die Suche geändert wird.
    var editedResearch: UUID?
    /// Verbindung zu Claude, eine je Gespräch.
    @ObservationIgnored private var line: ClaudeLeitung?
    @ObservationIgnored private var hints = HintMemory()
    /// Verlauf für Claude aus einem gespeicherten Gespräch, bis die erste neue Frage ihn übernimmt.
    @ObservationIgnored private var chat: ChatRecord?
    @ObservationIgnored private var isSaved: Bool
    /// Aus der Ablage geholt.
    @ObservationIgnored private var isLoaded: Bool
    /// Beispieldaten und eigene Daten haben getrennte Gespräche.
    @ObservationIgnored private var isDemo: Bool?
    /// Womit es beginnt. Das nächste Gespräch ist wieder ein gewöhnliches, deshalb steht es nicht im Plan.
    @ObservationIgnored private var origin = Conversation.Origin.chat
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var term: CheckIn.Term?

    /// `isSaved`: Die Kanarienprobe hinterlässt nichts.
    init(_ plan: ConversationStage.Plan, isSaved: Bool = true) { id = UUID(); stage = .planned(plan); isLoaded = false; self.isSaved = isSaved }

    /// Der Lauf eines Check-ins. Er heißt wie dieser, auch wenn es ihn später nicht mehr gibt.
    convenience init(run checkIn: CheckIn, term: CheckIn.Term, isSaved: Bool = true) { self.init(.normal, isSaved: isSaved); self.term = term; origin = .checkIn(checkIn.id); title = checkIn.title }
    /// „Dazu nachfragen“ an einer Karte vom Assistenten.
    convenience init(about card: AssistantCard) { self.init(.normal); origin = .card(card.title) }

    /// Ein gespeichertes Gespräch. Eine Antwort, die beim Beenden der App noch lief, gilt als abgebrochen: Von selbst fragt niemand noch einmal.
    init(_ stored: Conversation, isDemo: Bool) {
        id = stored.id; isLoaded = true; isSaved = true; self.isDemo = isDemo; stage = .begun(stored); chat = stored.chat
        messages = stored.items.map(Message.init)
        // Die Aufgabe bleibt eine Aufgabe, auch bei einem neuen Versuch nach dem Neustart.
        // Entscheidend ist die Herkunft: Fehlt der Termin, gilt der Beginn des Gesprächs, und die Sperre für Änderungen bleibt.
        if stored.checkIn != nil, let first = messages.first, first.question?.outgoing != nil {
            let start = Calendar.current.dateComponents([.hour, .minute], from: stored.created)
            messages[0].question = CoachQuestion(checkIn: first.text, term: stored.term ?? CheckIn.Term(day: DayKey(stored.created), hour: start.hour ?? 0, minute: start.minute ?? 0))
        }
    }

    /// Beginnt mit dem, was vom vorigen Gespräch bleibt.
    func begin(after next: ChatRestart) { carry = next.carry; restartNote = next.note }
    func begin(note: String) { restartNote = note }

    /// Bricht ab und sichert nichts mehr, zum Beispiel weil das Gespräch gelöscht ist.
    func forget() { isSaved = false; task?.cancel(); task = nil; searches.values.forEach { $0.cancel() }; searches = [:] }

    /// Der Verlauf für Claude, wie er gerade ist.
    private var record: ChatRecord? { line?.engine.record ?? chat }

    /// Ob es hierher sichern darf.
    private func belongs(to model: AppModel) -> Bool { isSaved && isDemo ?? model.data.settings.demoMode == model.data.settings.demoMode }

    func save(_ model: AppModel) {
        guard stage.begun != nil, belongs(to: model) else { return }
        let items = messages.map(\.item), chat = record
        model.update(\.talks, recompute: false) { [stage, isLoaded] in $0.keep(stage, items, chat, isLoaded: isLoaded, at: Gespraeche.now) }
    }

    /// Mit der ersten Frage steht fest, wie das Gespräch geführt wird.
    private func begin(_ model: AppModel) {
        guard stage.begun == nil else { return }
        let settings = model.data.settings
        isDemo = settings.demoMode
        stage.begin(id: id, at: Gespraeche.now, provider: model.coach, isThorough: settings.thoroughModel, persona: settings.persona, sharing: Gespraeche.sharing(model), origin: origin, term: term, title: title)
    }

    /// Die einzige Frage steht wieder im Eingabefeld. Das Gespräch ist dann wieder geplant wie vor ihr, mit denselben Einstellungen, und in
    /// der Liste steht nichts Leeres.
    private func reopen(_ model: AppModel) {
        if belongs(to: model) { model.update(\.talks, recompute: false) { [id] in $0.remove(id) } }
        stage.reopen()
        line = nil; chat = nil; isDemo = nil; isLoaded = false; hints = HintMemory()
    }

    func ask(_ question: CoachFrage, model: AppModel) { ask(CoachQuestion(fixed: question.title(model)), model: model) }
    /// Eine Anschlussfrage aus der festen Tabelle.
    func ask(following question: String, model: AppModel) { ask(CoachQuestion(fixed: question), model: model) }

    /// `withoutClaude`: Die Frage stand nach einem Fehler im Eingabefeld, und dort fiel die Wahl auf „Antwort ohne Claude“.
    func ask(_ question: CoachQuestion, model: AppModel, withoutClaude: Bool = false) {
        guard !isAnswering, !question.text.isEmpty else { return }
        begin(model)
        messages.append(Message(role: .user, text: question.text, question: question))
        if withoutClaude { return answerWithoutClaude(model) }
        deliver(question, model)
        save(model)
    }

    /// Fotos, die schon in diesem Gespräch stecken. Gezählt wird der Verlauf für Claude wie in `ChatEngine`, nicht die Fragen auf dem Schirm:
    /// Eine gescheiterte, die eine neue ersetzt hat, steht dort nicht mehr.
    var photos: Int { line?.engine.photos(isAnswering: isAnswering) ?? chat?.photos ?? 0 }

    /// Aus dem Foto ist nichts geworden, was man eintragen könnte. Bei Karte, Vorrat und Plan war das auch nicht gefragt.
    func needsWayOut(_ changes: [ChangeRecord]) -> Bool {
        guard let last = messages.last, let reply = last.reply, reply.state == .done, let asked = messages.last(where: { $0.role == .user })?.question, asked.hasPhoto else { return false }
        return ![PhotoQuestion.menu, .fridge, .plan].contains { asked.text.hasPrefix($0.text) } && reply.effects(in: changes).isEmpty
    }

    /// Unter der letzten Antwort liegt eine Karte, die noch auf die Person wartet: eine Suche, ein Vorschlag oder eine Mahlzeit.
    func waitsForDecision(_ changes: [ChangeRecord]) -> Bool {
        guard let last = messages.last else { return false }
        if last.research?.isEditable == true { return true }
        return last.reply?.effects(in: changes).contains { $0.state == .waiting } ?? false
    }

    /// Anschlussfragen zur letzten Antwort von Claude.
    func followUps(_ changes: [ChangeRecord]) -> [String] {
        guard let last = messages.last, !last.isEmergency, let reply = last.reply else { return [] }
        return FollowUp.questions(after: reply, changes: changes, asked: messages.filter { $0.role == .user }.map(\.text))
    }

    /// Trägt „300 ml Wasser“ ein. Der Satz enthält dann nachweislich nur Menge und Getränk, darum steht der Hinweis nur bei einer Ablehnung.
    private func enter(_ drink: JSONValue, note: String?, reason: String?, _ model: AppModel) {
        let reply = Message(role: .coach, text: "", state: .running, reason: reason, isOwn: true)
        appendOwn(reply)
        Task { [weak self] in
            let answer = await model.actions.run("log_drink", drink, from: .rules)
            guard let self else { return }
            // Auch hier das Ende melden: Wer inzwischen ein neues Gespräch begonnen hat, hielte dieses sonst für immer am Leben.
            defer { Gespraeche.shared.ended(self, model) }
            guard let index = messages.firstIndex(where: { $0.id == reply.id }) else { return }
            switch answer {
            case .done(let record), .waiting(let record): messages[index].text = record.summary + "."; messages[index].change = record.id
            case .failed(let text, _): messages[index].text = text; messages[index].note = note; messages[index].calls = HelpLine.offered(note: note, ownAnswer: nil)
            case .changedSince: messages.remove(at: index); return
            }
            messages[index].state = .done
            save(model)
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

    /// Nach dem Laden: Wurde die letzte Antwort nicht fertig, zum Beispiel weil iOS die App beendet hat, lässt sie sich noch einmal holen.
    /// Nur, wenn dabei nichts doppelt eingetragen werden kann.
    func offerRetry(_ model: AppModel) {
        guard failure == nil, let last = messages.last, let asked = messages.last(where: { $0.role == .user }), asked.question != nil else { return }
        if last.role == .coach {
            let isEntry = last.isOwn && DrinkSentence.arguments(asked.text) != nil
            // Ohne den Verlauf begänne die Antwort neu, und mit ihr fiele die Karte zur Suche weg.
            guard last.state == .stopped, !isEntry, isMidway(asked) || last.research == nil && (last.reply?.effects(in: model.data.changes) ?? []).isEmpty else { return }
        }
        // Ohne das Bild wäre es eine andere Frage.
        if asked.question?.hasPhoto == true, !isMidway(asked) {
            failure = CoachFehler(message: "Diese Antwort wurde nicht fertig, und das Foto ist nicht mehr da. Häng es noch einmal an.", remedies: [.describe, .byHand])
            return
        }
        let isWithoutPhoto = asked.question?.hasPhoto == true
        failure = CoachFehler(message: isWithoutPhoto ? "Diese Antwort wurde nicht fertig. Das Foto ist nicht mehr da, Claude macht ohne es weiter." : "Diese Antwort wurde nicht fertig.", remedies: stage.begun?.provider == .claude ? isWithoutPhoto ? [.retry, .byHand] : [.retry, .withoutClaude] : [.retry])
    }

    /// Claude hat für diese Frage schon etwas gelesen oder eingetragen und weiß es noch.
    private func isMidway(_ asked: Message) -> Bool { chat?.midway == asked.id && messages.last?.reply != nil }

    func retry(_ model: AppModel) {
        guard !isAnswering, let last = messages.last else { return }
        if isLoaded, line == nil, last.role == .coach, let index = messages.lastIndex(where: { $0.role == .user }), let question = messages[index].question {
            if isMidway(messages[index]), let session = ServerZugang.shared.session {
                failure = nil; failureNote = nil
                messages[messages.count - 1].state = .running
                listen(last.id, nil, after: last.reply?.parts ?? [], on: connect(session, model), model)
            } else {
                messages.removeSubrange((index + 1)...)
                deliver(question, model)
            }
            return
        }
        let asked = messages.last { $0.role == .user }
        if last.role == .coach, last.reply != nil, let line, line.engine.openQuestion == asked?.id {
            failure = nil; failureNote = nil
            messages[messages.count - 1].state = .running
            listen(last.id, nil, on: line, model)
        } else if last.role == .user, let question = last.question {
            deliver(question, model)
        }
    }

    /// Der einzige Weg zu einer Antwort: Erst die Vorrang-Prüfung, dann die Wahl des Anbieters. Was das iPhone nicht verlassen darf, beantwortet der feste Coach.
    private func deliver(_ question: CoachQuestion, _ model: AppModel) {
        failure = nil; failureNote = nil; returned = nil; restartNote = nil
        let coach = model.coach
        RegelCoach.route(question, model: model) { priority, note in
            hints.clearCase()
            if priority == .report, question.meal != nil, coach != .rules, question.outgoing != nil {
                appendOwn(Message(role: .coach, text: RegelCoach.held(coach), note: note, calls: HelpLine.offered(note: note, ownAnswer: nil), isOwn: true, isHeld: true))
                return
            }
            answerFirst(priority, to: question, note: note, reason: coach == .rules ? nil : question.hasPhoto ? Self.measured + " Auch dein Foto ging nicht hinaus." : Self.measured, model)
        } coach: { note in
            guard coach != .rules, let outgoing = question.outgoing else {
                answerHere(question, note: note, reason: coach == .rules ? nil : Self.unshared, model)
                return
            }
            switch coach {
            // Mit Claude kommen viele Fragen. Der allgemeine Hinweis steht dort nur beim ersten Anlass im Gespräch, am nächsten Tag und nach einem klaren Fall wieder.
            // Der Satz zu Beschwerden und der bei eingenommenen Mitteln steht jedes Mal da, siehe `HintMemory`.
            // Lehnt Claude ab, setzt ihn `finish` auf jeden Fall.
            case .claude: askClaude(outgoing, note: hints.next(note, for: question.text, meal: question.meal, on: model.day), model)
            default: askDevice(outgoing, note: note, model)
            }
        }
    }

    /// Die Frage, die wegen eines Laborworts hier geblieben ist, mit Text und Foto.
    var held: CoachQuestion? { messages.last?.isHeld == true ? messages.last { $0.role == .user }?.question : nil }

    /// „Trotzdem schätzen“: Dieselbe Frage geht jetzt hinaus. Notfälle, Zyklus, Blutzucker und Blutdruck prüft `deliver` weiter.
    func askAnyway(_ model: AppModel) {
        guard let question = held?.cleared(), let index = messages.lastIndex(where: { $0.role == .user }) else { return }
        messages.removeSubrange((index + 1)...)
        messages[index].question = question
        deliver(question, model)
        save(model)
    }

    /// Jede Antwort, die das iPhone selbst gibt. Danach geht vom alten Gespräch nichts mehr mit: Stehen Anrufknöpfe dabei, ist die Zeile dazu
    /// im Notfall und in sehr großer Schrift ausgeblendet, und ungesehen geht nichts hinaus.
    private func appendOwn(_ message: Message) {
        carry = nil
        messages.append(message)
    }

    /// Vorrangfall: Die feste Antwort der App, nie die eines Sprachmodells. Zu Blutzucker und Blutdruck gibt es eine aus den eigenen Werten.
    private func answerFirst(_ priority: Priority, to question: CoachQuestion, note: String?, reason: String?, _ model: AppModel) {
        if case .reading(let topics) = priority {
            answerHere(question, as: .topics(topics, on: DayKey.today.adding(-QuestionTopic.daysBack(in: question.text))), note: note, reason: reason, mayEnter: false, model)
            return
        }
        let text = RegelCoach.answer(priority).text
        appendOwn(Message(role: .coach, text: text, note: note, calls: HelpLine.offered(note: note, ownAnswer: text), mainCalls: RegelCoach.mainLines(priority, for: question.text, model: model), isOwn: true, isEmergency: priority.isEmergency))
    }

    private static let measured = "Das hat dein iPhone selbst beantwortet, weil Werte zu Blutzucker und Blutdruck an keine KI gehen."
    private static let unshared = "Das hat dein iPhone selbst beantwortet, weil dieser Hinweis auf Einträgen beruht, die du nicht für KI freigegeben hast."

    /// Der feste Coach. `mayEnter`: ob „300 ml Wasser“ auch eingetragen wird.
    /// Meist ist alles eingerechnet, dann steht die Antwort sofort da. Gleich nach einem Eintrag wartet sie auf die neuen Werte.
    private func answerHere(_ question: CoachQuestion, as known: RegelFrage? = nil, note: String?, reason: String?, mayEnter: Bool = true, _ model: AppModel) {
        if mayEnter, !question.isCheckIn, question.outgoing != nil, !question.hasPhoto, let drink = DrinkSentence.arguments(question.text) { enter(drink, note: note, reason: reason, model); return }
        let asked = known ?? RegelCoach.understand(question.hasPhoto ? PhotoQuestion.own(question.text) : question.text, model: model)
        var reply = Message(role: .coach, text: "", reason: reason, isOwn: true)
        func fill(_ message: inout Message, _ settled: Settled) {
            let answer = RegelCoach.answer(asked, model: model, settled)
            message.note = QuestionTopic.helpNote(note, above: answer.text)
            message.text = QuestionTopic.shown(answer.text, note: note, fromModel: false); message.suggestions = answer.suggestions
            // Mit einem Wert zu Blutzucker oder Blutdruck blieb auch das Foto hier, obwohl Claude es sehen könnte. Das sagt dann `reason`.
            if known == nil { message.text = PhotoQuestion.unseen(message.text, to: question) }
            message.calls = HelpLine.offered(note: message.note, ownAnswer: answer.text); message.state = .done
        }
        if let settled = model.settledNow { fill(&reply, settled); appendOwn(reply); return }
        // Die Hilfe wartet nicht mit.
        reply.state = .running; reply.note = note; reply.calls = HelpLine.offered(note: note, ownAnswer: nil)
        appendOwn(reply)
        let id = reply.id
        task = Task { [weak self] in
            let settled = try? await model.settled()      // „Stopp“ bricht auch das Warten ab
            guard let self else { return }
            guard let settled else { finish(id, state: .stopped, failure: nil, model); return }
            if let index = messages.firstIndex(where: { $0.id == id }) { fill(&messages[index], settled) }
            save(model)
            Gespraeche.shared.ended(self, model)
        }
    }

    func stop() { task?.cancel() }

    // MARK: Claude

    private func askClaude(_ question: OutgoingText, note: String?, _ model: AppModel) {
        guard let session = ServerZugang.shared.session else { return }
        let line = connect(session, model), asked = messages.last?.id
        let reply = Message(role: .coach, text: "", state: .running, note: note, calls: HelpLine.offered(note: note, ownAnswer: nil))
        messages.append(reply)
        listen(reply.id, question.following(carry, in: stage.plan, sharing: model.data.sharedMemories, calendars: KalenderZugang.shared.sharedCalendars), asked: asked, on: line, model)
    }

    private func connect(_ session: ServerSession, _ model: AppModel) -> ClaudeLeitung {
        if let line { return line }
        let new = ClaudeLeitung(model, session, stage.begun, chat ?? ChatRecord())
        new.engine.onStep = { [weak self, weak model] in if let model { self?.save(model) } }
        line = new; chat = nil
        return new
    }

    /// `question` ist `nil`, wenn die letzte Frage noch offen ist und nur weitergehen soll.
    /// `asked`: Kennung der Frage. `after`: nach einem Neustart, was von der Antwort schon dasteht.
    private func listen(_ id: UUID, _ question: OutgoingText?, asked: UUID? = nil, after parts: [ChatReply.Part]? = nil, on line: ClaudeLeitung, _ model: AppModel) {
        let depth: AssistantModel = stage.begun?.isThorough == true ? .thorough : .standard
        task = Task { [weak self] in
            let show: (ChatReply) -> Void = { self?.show($0, in: id) }
            let reply = await ClaudeLeitung.finishing {
                if let question { await line.engine.ask(question, id: asked, model: depth, onChange: show) } else { await line.engine.retry(model: depth, after: parts, onChange: show) }
            }
            ServerZugang.shared.note(line.engine.quota)
            self?.finish(id, with: reply, model)
        }
    }

    private func show(_ reply: ChatReply, in id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].reply = reply; messages[index].research = ResearchCard.shown(messages[index].research, in: reply)
    }

    func change(research id: UUID, _ edit: (inout ResearchCard) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }), var card = messages[index].research else { return }
        edit(&card); messages[index].research = card
    }

    private func finish(_ id: UUID, with reply: ChatReply, _ model: AppModel) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].reply = reply; messages[index].research = ResearchCard.shown(messages[index].research, in: reply)
        defer { save(model); Gespraeche.shared.ended(self, model) }
        let effects = reply.effects(in: model.data.changes)
        guard case .failed(let problem, _) = reply.state else { carry = nil; messages[index].state = reply.state == .stopped ? .stopped : .done; return }
        messages[index].state = .done
        failure = CoachFehler(problem, effects: effects, hasPhoto: messages[..<index].last { $0.role == .user }?.question?.hasPhoto ?? false)
        // Eine Ablehnung ist selten und kann gerade bei etwas Ernstem kommen, das die App nicht erkennt: Beide Nummern stehen dann immer da, auch wenn der Hinweis heute schon stand.
        if problem.code == .refused {
            let note = QuestionTopic.helpNote(afterRefusal: messages[index].note)
            messages[index].note = note; messages[index].calls = HelpLine.offered(note: note, ownAnswer: nil)
        }
        if problem.code == .unauthorized { Task { await ServerZugang.shared.refreshAccess() } }
        // Ohne Netz oder ohne Werte ging nichts hinaus. Dann steht die Frage wieder im Feld statt unbeantwortet im Gespräch. Ist das Feld
        // nicht zu sehen oder schon benutzt, bleibt sie mit dem Fehler im Gespräch. Auch die Aufgabe eines Check-ins: Die hat hier niemand getippt.
        if Gespraeche.shared.takesBack(self), [.offline, .notLoaded, .photosFull].contains(problem.code), reply.parts.isEmpty, index > 0, let question = messages[index - 1].question, !question.isCheckIn {
            if let note = messages[index].note { failureNote = note; hints.clearCase() }
            messages.removeSubrange((index - 1)...index)
            line?.engine.withdraw()
            if messages.isEmpty { reopen(model) }
            entry.put(question); returned = question
        } else { carry = nil }
    }

    /// „Antwort ohne Claude“: Die letzte Frage im Gespräch beantwortet der feste Coach.
    func answerWithoutClaude(_ model: AppModel) {
        guard !isAnswering, let question = messages.last(where: { $0.role == .user })?.question else { return }
        failure = nil; failureNote = nil; returned = nil
        // Hat Claude schon etwas eingetragen, stünde das Getränk sonst doppelt da.
        let hasEffect = !(messages.last?.reply?.effects(in: model.data.changes).isEmpty ?? true)
        // Von einer Antwort ohne Inhalt bliebe nur eine Lücke.
        if let last = messages.last, last.role == .coach, !last.isOwn, last.reply?.parts.isEmpty ?? last.text.isEmpty { messages.removeLast() }
        // Der Hinweis muss auch hier mit, selbst wenn er bei Claude heute schon stand: Er entscheidet mit, was die Regeln sagen dürfen.
        RegelCoach.route(question, model: model) { priority, note in
            answerFirst(priority, to: question, note: note, reason: nil, model)
        } coach: { note in answerHere(question, note: note, reason: nil, mayEnter: !hasEffect, model) }
        save(model)
    }

    nonisolated static func stored(_ item: Conversation.Item) -> CoachQuestion { CoachQuestion(stored: item.text, staysHere: item.staysHere, isForeign: item.isForeign, hasPhoto: item.hasPhoto) }

    /// Was in ein neues Gespräch mitgeht: die offene Frage, wenn sie noch nichts bewirkt hat, und das Ende der letzten Antwort.
    /// Ist Gemerktes daraus inzwischen gelöscht oder ein gelesener Kalender nicht mehr freigegeben, bleibt das Ende hier: Es könnte darin stehen.
    func rest(_ model: AppModel) -> ChatRestart {
        let isLast = messages.last?.role == .coach, isOutdated = (record?.memories.isOutdated(by: usesMemory ? model.data.sharedMemories : []) ?? false)
            || !(record?.calendars ?? []).isSubset(of: KalenderZugang.shared.sharedCalendars)
        return ChatRestart(question: messages.last { $0.role == .user }?.question?.text ?? "", reply: isLast ? messages.last?.reply : nil,
                               earlier: (isLast ? messages.dropLast() : messages[...]).compactMap(\.reply), changes: model.data.changes, isTooLong: failure?.code == .conversationTooLong && !isOutdated, chat: record, plan: stage.plan)
    }

    /// Die Person beschreibt ihr Essen lieber. „Nochmal versuchen“ schickte sonst die alte Frage samt Foto.
    /// Der Notrufhinweis dazu bleibt bis zur nächsten Frage stehen.
    func dismissFailure() { failure = nil; returned = nil }

    /// Nach einer neuen Anmeldung geht es mit derselben Frage weiter.
    func allowRetry() { if let old = failure, old.remedies.contains(.signIn) { failure = CoachFehler(message: "Du bist wieder angemeldet.", remedy: .retry) } }

    /// Der Nutzer hat einen Vorschlag übernommen, verworfen oder zurückgenommen. `false`: Er stammt nicht aus diesem Gespräch.
    func noted(_ hint: AppHint?, for change: UUID, _ model: AppModel) -> Bool {
        guard messages.contains(where: { $0.reply?.parts.contains(.change(change)) ?? false }) else { return false }
        note(hint)
        save(model)
        return true
    }

    func note(_ hint: AppHint?) { if let line { line.engine.note(hint) } else { chat?.note(hint) } }

    /// Gesichert ist es schon in den gespeicherten Gesprächen, hier gilt es für das offene.
    func know(_ lines: [Memory]) {
        guard usesMemory else { return }
        if let line { line.engine.know(lines) } else { _ = chat?.know(lines) }
    }

    // MARK: Auf dem iPhone

    private func askDevice(_ question: OutgoingText, note: String?, _ model: AppModel) {
        let history = rounds()
        let reply = Message(role: .coach, text: "", state: .running, note: note, calls: HelpLine.offered(note: note, ownAnswer: nil))
        messages.append(reply)
        task = Task { [weak self] in
            do {
                let settled = try await model.settled()
                // Bei jeder Frage neu: Seit der letzten kann etwas eingetragen worden sein.
                try await GeraeteCoach.answer(question, context: CoachKontext.text(model.coachValues(settled)), history: history) { text in self?.show(text, in: reply.id) }
                self?.finish(reply.id, state: .done, failure: nil, model)
            } catch is CancellationError {
                self?.finish(reply.id, state: .stopped, failure: nil, model)
            } catch {
                self?.finish(reply.id, state: .stopped, failure: error as? CoachFehler ?? CoachFehler(message: error.localizedDescription, remedy: .retry), model)
            }
        }
    }

    private func show(_ text: String, in id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text = QuestionTopic.shown(text, note: messages[index].note, fromModel: true)
    }

    /// Schließt eine Antwort ab. Nach einem Fehler verschwindet das Bruchstück, damit „Nochmal versuchen“ sauber neu fragt.
    private func finish(_ id: UUID, state: Message.State, failure: CoachFehler?, _ model: AppModel) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        defer { save(model); Gespraeche.shared.ended(self, model) }
        self.failure = failure
        failureNote = failure == nil ? nil : messages[index].note
        // Ohne Text bleibt nur ein Hinweis stehen.
        if failure != nil || (messages[index].text.isEmpty && messages[index].note == nil) { messages.remove(at: index) } else { messages[index].state = state }
    }

    /// Bisherige Fragen mit Antwort für das Modell auf dem iPhone, ohne die offene letzte Frage. Claude hat einen eigenen Verlauf.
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
