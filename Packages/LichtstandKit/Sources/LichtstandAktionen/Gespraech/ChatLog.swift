import Foundation
import LichtstandKit

public enum AssistantModel: String, Codable, Sendable, CaseIterable { case standard, thorough }

/// Seiten, die der Assistent als „zuletzt geöffnet“ kennen darf. Für andere Seiten gibt es keinen Fall.
public enum ShownPage: String, Sendable, CaseIterable {
    case today = "Heute", sleep = "Schlaf", recovery = "Erholung", load = "Belastung", stress = "Stress", energy = "Energie", vitals = "Vitalwerte"
    case nutrition = "Ernährung", diary = "Tagebuch", training = "Training", body = "Körper"
}

/// Was neben der Übersicht am Anfang eines Gesprächs steht. Gefüllt in `Fuellung.swift`.
public struct ChatFacts: Sendable, Equatable {
    /// Ganze Jahre. Ein genaueres Alter verriete das Geburtsdatum.
    let ageYears: Int?, sex: String?
    var page: ShownPage?
    /// Wann die Werte zuletzt aus Apple Health kamen.
    var valuesFrom: Date?
    /// Warum Messwerte aus Apple Health fehlen. `nil`: Sie sind geladen.
    var gap: HealthGap?
    /// Was der Assistent sich gemerkt hat, und ob er sich in diesem Gespräch etwas merken darf.
    var memories: [Memory] = [], remembers = true
    /// „So sollst du mit mir reden“, gilt nur für den Ton.
    var wish = ""

    public enum HealthGap: Sendable {
        case notLoaded, noAccess
        var sentence: String {
            let reason = self == .notLoaded ? "Die Messwerte aus Apple Health ließen sich nicht laden." : "Für Messwerte aus Apple Health fehlt noch der Zugriff."
            return reason + " Fehlende Werte heißen nicht, dass nichts gemessen oder eingetragen wurde. Nenne diesen Grund."
        }
    }

    init(ageYears: Int?, sex: String?, page: ShownPage?, valuesFrom: Date?, gap: HealthGap? = nil) {
        self.ageYears = ageYears; self.sex = sex; self.page = page; self.valuesFrom = valuesFrom; self.gap = gap
    }
}

/// Was die Person mit einem Vorschlag gemacht hat. Fester Text je Aktion, nie der Inhalt.
public struct AppHint: Sendable, Equatable {
    public enum Event: Sendable { case accepted, savedAsDraft, declined, undone }
    let text: String
    /// `nil` bei Änderungen, die nicht aus dem Gespräch stammen: Davon erfährt das Modell nichts.
    public init?(_ event: Event, _ record: ChangeRecord) {
        guard record.source.isSame(as: .assistant) else { return nil }
        let subject = switch record.actionID {
        case "create_plan", "change_plan", "set_plan_status": "Plan"
        case "save_routine": "Routine"
        case "log_meal": "Mahlzeit"
        case "undo_change": "Rücknahme"
        case "remember", "forget": "Änderung am Gedächtnis"
        default: "Eintrag"
        }
        // Unter welchen Kennungen es jetzt im Gedächtnis steht, erfährt das Modell sonst erst im nächsten Gespräch.
        let codes: [String] = event == .accepted ? record.edits.compactMap { if case .memory(_, let after?) = $0 { after.code } else { nil } } : []
        let verb = switch event { case .accepted: "übernommen"; case .savedAsDraft: "als Entwurf gesichert"; case .declined: "verworfen"; case .undone: "rückgängig gemacht" }
        text = "[Hinweis der App: \(subject) \(verb)\(codes.isEmpty ? "" : ", Kennungen " + codes.joined(separator: ", "))]"
    }
    fileprivate init(saved text: String) { self.text = text }
}

public extension ChatRecord {
    /// Das Gespräch ist gerade nicht offen. Das Modell erfährt davon, wenn es weitergeht.
    mutating func note(_ hint: AppHint?) { if let hint, !wire.isEmpty { hints.append(hint.text) } }
}

/// Der Verlauf für das Modell. `wire` wird nur verlängert, sonst wären die unterschriebenen Denkblöcke ungültig. Was noch nicht
/// beantwortet ist, liegt getrennt davon und kommt erst mit der Antwort dazu.
struct ChatLog: Sendable {
    private struct Draft: Sendable {
        var question: OutgoingText?
        var results: [JSONValue] = [], texts: [JSONValue] = [], stand: Stand?, hints = 0
        var content: [JSONValue] { results + texts }
    }
    /// Was das Modell zuletzt erfahren hat: wann, und was es da lesen konnte.
    private struct Stand: Sendable { let at: Date, reading: ChatReading }
    private(set) var wire: [JSONValue] = []
    private(set) var revision: String?
    let persona: Persona
    private var draft = Draft(), hints: [AppHint] = []
    /// Letzter Stand im Verlauf und Länge des Verlaufs vor der laufenden Frage.
    private var stand: Stand?, start = 0
    /// Ergebnisse, die schon vor der laufenden Frage offen waren.
    private var openBefore: [JSONValue] = []
    /// Die Frage enthält fremden Text: Bis zur fertigen Antwort merkt sich der Assistent nichts ohne Zustimmung, auch nicht nach einem
    /// Abbruch, einem neuen Versuch, einer Nachfrage wie „Mach weiter“ oder einem Neustart.
    private(set) var asksFirst = false

    static let longestPause: TimeInterval = 3600
    static let lostPhoto = "[Foto nicht mehr vorhanden]"

    /// Führt ein gespeichertes Gespräch weiter. Ohne `stand` geht vor der nächsten Frage immer ein neuer Stand mit.
    init(_ record: ChatRecord = ChatRecord(), persona: Persona = .calm) {
        wire = record.wire; revision = record.revision; hints = record.hints.map(AppHint.init(saved:)); self.persona = persona
        draft = Draft(results: record.open); asksFirst = record.asksFirst
    }

    /// Bilder bleiben nicht. Fehlt eins, passen die Unterschriften nicht mehr, dann müssen auch alle Denkblöcke weg.
    var record: ChatRecord {
        var copy = self
        let hasPhoto = wire.contains { $0["content"]?.items?.contains { $0["type"]?.text == "image" } ?? false }
        if hasPhoto {
            copy.revise(to: revision)
            copy.wire = copy.wire.map { message in
                guard let blocks = message["content"]?.items, var fields = message.fields else { return message }
                fields["content"] = .array(blocks.map { $0["type"]?.text == "image" ? ["type": "text", "text": .string(Self.lostPhoto)] : $0 })
                return .object(fields)
            }
        }
        return ChatRecord(wire: copy.wire, revision: revision, open: draft.results, hints: hints.map(\.text), asksFirst: asksFirst)
    }

    var messages: [JSONValue] { draft.content.isEmpty ? wire : wire + [["role": "user", "content": .array(draft.content)]] }

    /// Eine neue Frage. Ergebnisse, die das Modell noch nicht gesehen hat, bleiben davor stehen.
    mutating func ask(_ question: OutgoingText, facts: ChatFacts, in context: ReadContext) {
        start = wire.count
        asksFirst = asksFirst || question.isForeign
        openBefore = wire.isEmpty ? [] : draft.results
        var texts: [String] = []
        if wire.isEmpty {
            draft = Draft()
            texts = ChatOpening.texts(facts, in: context)
            draft.stand = Stand(at: context.now, reading: ChatReading(facts, context))
        } else {
            draft.stand = nil
            texts = newStand(facts, context)
        }
        draft.question = question
        // Am Anfang gibt es nichts, worauf sich ein Hinweis beziehen könnte.
        if wire.isEmpty { hints = [] }
        draft.hints = hints.count
        draft.texts = (hints.map(\.text) + texts + [question.text]).map { ["type": "text", "text": .string($0)] }
    }

    /// Vor einem neuen Versuch: Hat sich seit der offenen Frage etwas geändert, gehen die neuen Werte mit. Sonst bleibt alles gleich.
    mutating func renew(facts: ChatFacts, in context: ReadContext) {
        guard !draft.content.isEmpty, hasChanged(since: draft.stand ?? stand, facts, context) else { return }
        if let question = draft.question { ask(question, facts: facts, in: context) }
        else { draft.texts = newStand(facts, context).map { ["type": "text", "text": .string($0)] } }
    }

    /// Ein Satz zum Stand, wenn der letzte zu alt ist oder jemand inzwischen etwas eingetragen hat. Die Übersicht vom Anfang gilt dann nicht mehr.
    private mutating func newStand(_ facts: ChatFacts, _ context: ReadContext) -> [String] {
        let isLongAgo = stand.map { context.now.timeIntervalSince($0.at) > Self.longestPause } ?? true
        guard isLongAgo || hasChanged(since: stand, facts, context) else { return [] }
        let reading = ChatReading(facts, context)
        draft.stand = Stand(at: context.now, reading: reading)
        // Ohne vorigen Stand (nach einer abgelehnten Frage) weiß niemand, was noch gilt.
        return [ChatOpening.stamp(facts, in: context, hasChanged: stand?.reading.isOutdated(by: reading) ?? true)]
    }
    private func hasChanged(since old: Stand?, _ facts: ChatFacts, _ context: ReadContext) -> Bool { old?.reading != ChatReading(facts, context) }

    mutating func note(_ hint: AppHint) { hints.append(hint) }

    /// Die Antwort ist fertig.
    mutating func finish() { asksFirst = false }

    /// Übernimmt Frage und Antwort. `results`: was die aufgerufenen Aktionen lieferten, sie warten auf die nächste Anfrage.
    mutating func take(_ answer: ServerAnswer, results: [JSONValue] = []) {
        wire = messages + [["role": "assistant", "content": .array(answer.content)]]
        if let new = draft.stand { stand = new }
        hints.removeFirst(draft.hints)
        draft = Draft(results: results)
        revision = answer.revision ?? revision
    }

    /// Eine abgelehnte Frage fällt ganz weg, sonst lehnt das Modell auch jede weitere ab. Davor bleibt alles gleich.
    mutating func refuse() {
        // Der Stand oder ein Hinweis kann mit wegfallen. Ein neuer Stand vor der nächsten Frage schadet nie.
        if wire.count > start { stand = nil }
        wire.removeSubrange(start...)
        draft = Draft(results: openBefore)
        asksFirst = false
    }

    /// Neue Regeln auf dem Server: Alle Denkblöcke müssen weg, der Rest bleibt.
    mutating func revise(to new: String?) {
        revision = new
        wire = wire.map { message in
            guard message["role"]?.text == "assistant", let blocks = message["content"]?.items else { return message }
            return ["role": "assistant", "content": .array(blocks.filter { !["thinking", "redacted_thinking"].contains($0["type"]?.text) })]
        }
    }
}
