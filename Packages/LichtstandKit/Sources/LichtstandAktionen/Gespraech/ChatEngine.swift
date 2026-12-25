import Foundation
import LichtstandKit

/// Was das Gespräch von der App braucht.
@MainActor
public protocol ChatHost: AnyObject {
    /// Kennung des Gesprächs. Daraus und aus der Kennung des Aufrufs entsteht die der Änderung, ein Aufruf wirkt also nie zweimal.
    var chatID: UUID { get }
    /// Dann hinterlässt auch der Korb nichts.
    var isConfidential: Bool { get }
    var chatFacts: ChatFacts { get }
    /// Die Werte von jetzt. Wartet, bis eine laufende Berechnung fertig ist.
    func readContext() async throws -> ReadContext
    /// Termine im Zeitraum. Der einzige Anlass, für den die App den Kalender zum Lesen öffnet.
    func appointments(in period: CalendarPeriod) async -> CalendarAnswer
    /// Kalender, die der Assistent gerade lesen darf. Leer ohne Zustimmung, ohne Recht und mit Beispieldaten.
    var sharedCalendars: Set<String> { get }
}

/// Werte für eine Antwort, oder warum es keine gibt.
enum FreshValues { case ready(ReadContext), notLoaded, stopped }

extension ChatHost {
    /// Wartet höchstens `patience`: Antwortet Apple Health gar nicht, endet das Laden nie.
    func freshValues(within patience: Duration) async -> FreshValues {
        let reading = Task { try await self.readContext() }
        let limit = Task { try await Task.sleep(for: patience); reading.cancel() }
        defer { limit.cancel() }
        let context = await withTaskCancellationHandler { try? await reading.value } onCancel: { reading.cancel() }
        guard !Task.isCancelled else { return .stopped }
        return context.map { .ready($0) } ?? .notLoaded
    }
}

/// Nimmt eine Anfrage an und liefert den Strom der Antwort.
public protocol ChatServer: Sendable {
    func open(_ call: ServerCall) async throws -> AsyncThrowingStream<Data, any Error>
}

/// Eine Antwort, wie sie im Gespräch steht. Text und Aktionen wechseln sich ab.
public struct ChatReply: Sendable, Equatable {
    public typealias Part = ReplyPart
    public enum State: Sendable, Equatable {
        case thinking, writing
        case done
        /// Der Nutzer hat abgebrochen.
        case stopped
        /// `isTorn`: Der letzte Text ist ein Bruchstück und nicht Teil des Verlaufs.
        case failed(ServerProblem, isTorn: Bool)
    }
    public internal(set) var parts: [Part] = []
    public internal(set) var state: State = .thinking
    /// Aus einem gespeicherten Gespräch zurück kommt nur `done` oder `stopped`.
    public init(parts: [Part] = [], state: State = .thinking) { self.parts = parts; self.state = state }
    public var isRunning: Bool { state == .thinking || state == .writing }
    /// Was daraus eingetragen ist oder als Vorschlag wartet. Nur wenn das leer ist, darf dieselbe Frage noch einmal gestellt werden.
    public func effects(in changes: [ChangeRecord]) -> [ChangeRecord] {
        parts.compactMap { part in if case .change(let id) = part { changes.first { $0.id == id } } else { nil } }.filter { [.applied, .waiting, .running].contains($0.state) }
    }
    public var text: String { parts.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n\n") }
}

public extension ChangeRecord {
    /// Erst nach dem Antippen von „Übernehmen“ oder „Eintragen“ wirksam.
    /// Alle anderen nur, wenn die App sie vorgelegt hat, zum Beispiel mehrere Zeilen fürs Gedächtnis.
    var isProposal: Bool { ["log_meal", "create_plan", "change_plan", "set_plan_status"].contains(actionID) || reply?["state"] == "shown_to_user" }
}

public extension ChatReply {
    /// Warum ein Text nicht mehr zu dem passt, was davor steht.
    enum Outdated: Sendable { case undone, undoneByAssistant, decided, replaced }

    /// `index`: Stelle des Textes in der Antwort. Hat das Modell seinen Eintrag schon vor dem Text selbst zurückgenommen, ist der Text auf dem neuesten Stand.
    static func outdated(_ parts: [Part], at index: Int, changes: [ChangeRecord]) -> Outdated? {
        let ids: [UUID] = parts[..<index].compactMap { if case .change(let id) = $0 { id } else { nil } }
        let before = ids.compactMap { id in changes.first { $0.id == id } }
        var isByAssistant = false
        for entry in before where !entry.isProposal && entry.state == .undone {
            let undo = changes.first { $0.target == entry.id && $0.state == .applied }
            guard let undo, undo.isByUser != true else { return .undone }
            if !ids.contains(undo.id) { isByAssistant = true }
        }
        if before.contains(where: { $0.isProposal && $0.state != .waiting && !$0.isReplaced }) { return .decided }
        if before.contains(where: \.isReplaced) { return .replaced }
        return isByAssistant ? .undoneByAssistant : nil
    }
}

/// Führt ein Gespräch mit dem Modell: Strom lesen, Aktionen ausführen, Ergebnisse zurückgeben, bis eine Antwort fertig ist.
@MainActor
public final class ChatEngine {
    /// So oft darf das Modell für eine Frage nachlesen.
    static let mostRounds = 8

    private let server: any ChatServer, tools: ChatTools, patience: Duration
    private unowned let host: any ChatHost
    private(set) var log: ChatLog
    /// Nach jeder Änderung und nach jeder Runde mit Aktionen. Dann steht in `record`, was eben eingetragen wurde.
    public var onStep: () -> Void = {}
    /// Der Verlauf zum Aufheben. Aus ihm entsteht nach einem Neustart dasselbe Gespräch.
    public var record: ChatRecord { (interim ?? log).record }
    /// Mitten in einer Runde: der Verlauf, wie er wäre, wenn die App jetzt endet. Was noch aussteht, gilt darin als abgebrochen.
    private var interim: ChatLog?
    /// Teile der letzten Antwort, die schon im Verlauf stehen. Ein neuer Versuch setzt dahinter an.
    private var settled: [ChatReply.Part] = [], rounds = 0
    /// Gestellt, aber noch nicht im Entwurf, weil die Werte fehlten. Ein neuer Versuch stellt immer diese Frage, nie eine frühere.
    private var unsent: (question: OutgoingText, id: UUID?)?
    /// Im Entwurf oder Verlauf steht eine Frage, deren Antwort nicht fertig ist.
    private var isOpen = false
    /// Kennung der Frage, die `retry` fortsetzt.
    public var openQuestion: UUID? { unsent.map(\.id) ?? log.question }
    /// Fotos, die in diesem Gespräch stecken. Eine gescheiterte Frage zählt nicht, die nächste ersetzt sie. `isAnswering`: Sie läuft noch, dann zählt sie mit.
    public func photos(isAnswering: Bool) -> Int { log.photos + (isAnswering && unsent.map { $0.question.photo != nil } ?? log.hasOpenPhoto ? 1 : 0) }
    public private(set) var quota: Quota?

    /// `persona` gilt für das ganze Gespräch, `record` führt ein gespeichertes weiter.
    public init(server: any ChatServer, host: any ChatHost, runner: ActionRunner, persona: Persona = .calm, record: ChatRecord = ChatRecord(), patience: Duration = .seconds(10)) {
        log = ChatLog(record, persona: persona)
        self.server = server; self.host = host; self.patience = patience; tools = ChatTools(host: host, runner: runner, patience: patience)
    }

    /// Die Person hat einen Vorschlag übernommen, verworfen oder zurückgenommen. Das Modell erfährt es mit der nächsten Frage.
    /// In der ersten Runde ist der Verlauf noch leer, der Vorschlag steht dann schon in `interim`.
    public func note(_ hint: AppHint?) { if let hint, !log.wire.isEmpty || interim != nil { log.note(hint); interim?.note(hint) } }

    /// Diese Zeilen stehen seit eben im Gedächtnis, siehe `ChatRecord.know`.
    public func know(_ lines: [Memory]) {
        let found = (interim ?? log).proposed(lines)
        log.know(found); interim?.know(found)
    }

    /// `id`: Kennung der Frage im Gespräch. Damit weiß ein Neustart, zu welcher Frage offene Ergebnisse gehören.
    public func ask(_ question: OutgoingText, id: UUID? = nil, model: AssistantModel, onChange: (ChatReply) -> Void) async -> ChatReply {
        settled = []; rounds = 0; unsent = (question, id)
        return await answer(model, onChange)
    }

    /// Die letzte Frage steht wieder im Eingabefeld. Hier bleibt nichts von ihr, sonst ginge sie mit einem späteren Versuch doch hinaus.
    public func withdraw() {
        if unsent == nil, isOpen { log.refuse(); isOpen = false }
        unsent = nil; settled = []
    }

    /// Setzt die offene Frage dort fort, wo es nicht weiterging. Schon Eingetragenes läuft kein zweites Mal.
    /// `shown`: nach einem Neustart, was davon schon im Gespräch steht.
    public func retry(model: AssistantModel, after shown: [ChatReply.Part]? = nil, onChange: (ChatReply) -> Void) async -> ChatReply {
        if let shown { settled = shown }
        return await answer(model, onChange)
    }

    /// Erst die Werte von jetzt, dann die Anfrage. Ohne Werte geht nichts hinaus: Claude hielte alles für nicht eingetragen.
    private func answer(_ model: AssistantModel, _ onChange: (ChatReply) -> Void) async -> ChatReply {
        let state: ChatReply.State
        // Die Oberfläche bietet ein viertes Foto gar nicht erst an. Hier gilt es auf jedem Weg, auch bei einem neuen Versuch.
        if let next = unsent, next.question.photo != nil, log.photos >= CoachQuestion.mostPhotos {
            let reply = ChatReply(parts: [], state: .failed(ServerProblem(.photosFull), isTorn: false))
            onChange(reply)
            return reply
        }
        switch await host.freshValues(within: patience) {
        case .ready(let context):
            if let next = unsent { log.ask(next.question, id: next.id, facts: host.chatFacts, in: context) } else { log.renew(facts: host.chatFacts, in: context) }
            unsent = nil; isOpen = true
            let reply = await run(model, onChange)
            if reply.state == .done || reply.state == .failed(ServerProblem(.refused), isTorn: false) { isOpen = false }
            return reply
        case .notLoaded: state = .failed(ServerProblem(.notLoaded), isTorn: false)
        case .stopped: state = .stopped
        }
        let reply = ChatReply(parts: settled, state: state)
        onChange(reply)
        return reply
    }

    private func run(_ model: AssistantModel, _ onChange: (ChatReply) -> Void) async -> ChatReply {
        var reply = ChatReply(parts: settled), mayRevise = true, mayRepeat = true, gone: [Memory] = []
        func finish(_ state: ChatReply.State) -> ChatReply {
            reply.state = state; onChange(reply); return reply
        }
        func fail(_ code: ServerProblem.Code) -> ChatReply { finish(.failed(ServerProblem(code), isTorn: false)) }
        onChange(reply)

        while true {
            // Die letzte Sperre direkt vor dem Senden: Gelöschtes oder Geändertes steht noch im Verlauf, auch wenn es eben erst geschah.
            guard !log.isOutdated(by: host.chatFacts.memories, except: gone) else { reply.parts = settled; return fail(.memoryChanged) }
            guard !log.isRevoked(by: host.sharedCalendars) else { reply.parts = settled; return fail(.calendarChanged) }
            let answer: ServerAnswer
            do {
                answer = try await listen(ServerCall.chat(log, model: model), &reply, onChange)
            } catch let problem as ServerProblem {
                guard !Task.isCancelled else { return finish(.stopped) }
                if problem.code == .revisionChanged, mayRevise {
                    mayRevise = false; log.revise(to: problem.revision); reply.parts = settled
                    continue
                }
                return finish(.failed(problem, isTorn: reply.parts.count > settled.count))
            } catch {
                return finish(Task.isCancelled || error is CancellationError ? .stopped : .failed(ServerProblem(.interrupted), isTorn: reply.parts.count > settled.count))
            }
            quota = answer.quota ?? quota

            // Einen Namen, den der Katalog nicht kennt, lehnt der Server im Verlauf ab, und das Gespräch wäre zu Ende.
            let isKnown = answer.calls.allSatisfy { ActionCatalog.find($0.name)?.channels.contains(.assistant) ?? false }
            switch answer.stop == .tools && !isKnown ? .schemaFailed : answer.stop {
            case .schemaFailed:
                reply.parts = settled
                guard mayRepeat else { return fail(.schemaFailed) }
                mayRepeat = false
            case .refused:
                reply.parts = settled; log.refuse()
                return fail(.refused)
            case .cut:
                // Ein abgeschnittener Text ist trotzdem eine gültige Antwort, ein abgeschnittener Aufruf nicht.
                if answer.calls.isEmpty, !answer.text.isEmpty { log.take(answer); settled = reply.parts }
                return fail(.cut)
            case .finished:
                guard !answer.text.isEmpty else {
                    // Nach einem Eintrag sagt die Zeile darüber schon alles. Die Ergebnisse gehen mit der nächsten Frage mit.
                    return reply.parts.isEmpty ? fail(.empty) : finish(.done)
                }
                log.take(answer); settled = reply.parts
                return finish(.done)
            case .tools:
                guard rounds < Self.mostRounds else { reply.parts = settled; return fail(.tooManySteps) }
                rounds += 1
                reply.state = .thinking; onChange(reply)
                let before = reply.parts, hasResearch = before.contains { if case .research = $0 { true } else { false } }
                let results = await tools.run(answer.calls, asksFirst: log.asksFirst, onlyReads: log.onlyReads, after: before, hasResearch: hasResearch) { soFar in
                    var copy = log
                    copy.take(answer, results: soFar.map(\.reply), remembered: soFar.flatMap(\.memories), read: Self.calendars(soFar), isForeign: soFar.contains(where: \.isForeign))
                    interim = copy
                    reply.parts = before + soFar.compactMap(\.part); onChange(reply); onStep()
                }
                log.take(answer, results: results.map(\.reply), remembered: results.flatMap(\.memories), read: Self.calendars(results), isForeign: results.contains(where: \.isForeign))
                interim = nil
                know(host.chatFacts.memories)      // auch, was eben während des Sicherns dazukam
                gone += results.compactMap(\.change).flatMap(\.goneMemories)
                reply.parts = before + results.compactMap(\.part)
                settled = reply.parts; onChange(reply); onStep()
                if Task.isCancelled { return finish(.stopped) }
            }
        }
    }

    private static func calendars(_ results: [ChatTools.Result]) -> Set<String> { results.reduce(into: []) { $0.formUnion($1.calendars) } }

    private func listen(_ call: ServerCall, _ reply: inout ChatReply, _ onChange: (ChatReply) -> Void) async throws -> ServerAnswer {
        reply.state = .thinking
        var reader = AnswerReader(), block: Int?
        for try await chunk in try await server.open(call) {
            try Task.checkCancellation()
            let pieces = reader.take(chunk)
            for piece in pieces {
                switch piece {
                case .thinking, .tool: reply.state = .thinking
                case .text(let index, let text):
                    reply.state = .writing
                    if block == index, case .text(let old) = reply.parts.last { reply.parts[reply.parts.count - 1] = .text(old + text) } else { reply.parts.append(.text(text)); block = index }
                }
            }
            if !pieces.isEmpty { onChange(reply) }
        }
        try Task.checkCancellation()
        return try reader.finish()
    }
}

/// Schätzt eine Mahlzeit über den Server.
public enum MealServer {
    public static func estimate(_ call: ServerCall, on server: any ChatServer) async throws -> (estimate: MealEstimate, quota: Quota?) {
        var reader = AnswerReader()
        for try await chunk in try await server.open(call) { try Task.checkCancellation(); _ = reader.take(chunk) }
        try Task.checkCancellation()
        let answer = try reader.finish()
        switch answer.stop {
        case .refused: throw ServerProblem(.refused)
        case .finished:
            guard let estimate = try? JSONDecoder().decode(MealEstimate.self, from: Data(answer.text.utf8)) else { throw ServerProblem(.unusable) }
            return (estimate, answer.quota)
        case .cut, .schemaFailed, .tools: throw ServerProblem(.unusable)
        }
    }
}
