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
    /// Vertrauliche Gespräche merken nie etwas, auch wenn das Gedächtnis an ist.
    var isConfidential = false
    /// „So sollst du mit mir reden“, gilt nur für den Ton.
    var wish = ""
    /// Texte einer verbundenen KI in eigenen Einträgen. Sie gehen nie hinaus, `ChatTools` erkennt an ihnen fremden Text.
    var foreign = ForeignTexts.none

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
    /// Was damit ins Gedächtnis kam. Der Text steht schon im Verlauf, im Aufruf des Modells.
    let memories: [Memory]
    /// `nil` bei Änderungen, die nicht aus dem Gespräch stammen: Davon erfährt das Modell nichts.
    public init?(_ event: Event, _ record: ChangeRecord) {
        guard record.source.isSame(as: .assistant) else { return nil }
        let subject = switch record.actionID {
        case "create_plan", "change_plan", "set_plan_status": "Plan"
        case "save_routine": "Routine"
        case "log_meal": "Mahlzeit"
        case "undo_change": "Rücknahme"
        case "remember", "forget": "Änderung am Gedächtnis"
        case "save_check_in", "delete_check_in": "Check-in"
        default: "Eintrag"
        }
        // Unter welchen Kennungen es jetzt im Gedächtnis steht, erfährt das Modell sonst erst im nächsten Gespräch.
        let codes = event == .accepted ? record.newMemories.map(\.code) : []
        let verb = switch event { case .accepted: "übernommen"; case .savedAsDraft: "als Entwurf gesichert"; case .declined: "verworfen"; case .undone: "rückgängig gemacht" }
        memories = event == .accepted ? record.newMemories : []
        text = "[Hinweis der App: \(subject) \(verb)\(codes.isEmpty ? "" : ", Kennungen " + codes.joined(separator: ", "))]"
    }
    /// Nach einer Suche im Netz, die etwas gezeigt hat. Weder die Frage noch Gefundenes steht hier: Eine geänderte Frage hat die Person nur
    /// für die Suche freigegeben, und fremder Text hat im Gespräch nichts zu suchen.
    public static func research(isEdited: Bool) -> AppHint {
        AppHint(saved: "[Hinweis der App: Recherche im Netz gezeigt\(isEdited ? ", die Person hat die Frage vorher geändert" : ""). Was dabei herauskam, kennst du nicht]")
    }
    fileprivate init(saved text: String) { self.text = text; memories = [] }
}

extension ChangeRecord {
    /// Zeilen, die durch diese Änderung im Gedächtnis stehen oder daraus verschwunden sind.
    var newMemories: [Memory] { edits.compactMap { if case .memory(_, let after?) = $0 { after } else { nil } } }
    var goneMemories: [Memory] { edits.compactMap { if case .memory(let before?, nil) = $0 { before } else { nil } } }
}

public extension ChatRecord {
    /// Das Gespräch ist gerade nicht offen. Das Modell erfährt davon, wenn es weitergeht.
    mutating func note(_ hint: AppHint?) { if let hint, !wire.isEmpty { hints.append(hint.text); memories.add(hint.memories) } }
}

private extension [Memory] {
    /// Zeilen, die in einem Vorschlag in `wire` stehen, verglichen wie im Gedächtnis (`Memory.compared`).
    func proposed(in wire: [JSONValue]) -> [Memory] {
        var texts: Set<String> = []
        for message in wire {
            for block in message["content"]?.items ?? [] where block["type"]?.text == "tool_use" && block["name"]?.text == "remember" {
                for entry in block["input"]?["entries"]?.items ?? [] { texts.insert(Memory.compared(entry.text ?? "")) }
            }
        }
        return texts.isEmpty ? [] : filter { texts.contains(Memory.compared($0.text)) }
    }
}

public extension ChatRecord {
    /// Diese Zeilen stehen seit eben im Gedächtnis, egal auf welchem Weg. Hat Claude hier denselben Satz vorgeschlagen, gilt er ab jetzt als
    /// Gemerktes aus diesem Gespräch. Liefert, ob etwas dazukam.
    mutating func know(_ lines: [Memory]) -> Bool {
        let before = memories.count
        memories.add(lines.proposed(in: wire))
        return memories.count > before
    }
}

public extension ConversationBook {
    /// Wie bei einem einzelnen Gespräch, für alle gespeicherten. Gespräche ohne Gemerktes zählen nicht mit: Dort benutzt Claude kein
    /// Gedächtnis, der Satz stammt aus dem Gespräch selbst.
    mutating func know(_ lines: [Memory]) -> Bool {
        var isNew = false
        for talk in sorted where talk.usesMemory { if var chat = talk.chat, chat.know(lines) { isNew = true; change(talk.id) { $0.chat = chat } } }
        return isNew
    }

    /// Nach einem Neustart: Hat die Person einen Vorschlag übernommen und endete die App, bevor das Gespräch davon wusste, steht die Zeile
    /// in dessen Verlauf, ohne dass die Sperre für Gelöschtes sie kennt. Ebenso bei selbst Eingetragenem (`memories`). Liefert, ob etwas dazukam.
    @discardableResult
    mutating func catchUp(with changes: [ChangeRecord], memories lines: [Memory]) -> Bool {
        let isNew = know(lines)
        return catchUp(with: changes) || isNew
    }
    private mutating func catchUp(with changes: [ChangeRecord]) -> Bool {
        let made = changes.filter { [.applied, .undone].contains($0.state) && !$0.newMemories.isEmpty }
        guard !made.isEmpty else { return false }
        var isNew = false
        for talk in sorted {
            guard let chat = talk.chat else { continue }
            var calls: Set<UUID> = []
            for message in chat.wire {
                for block in message["content"]?.items ?? [] where block["type"]?.text == "tool_use" {
                    if let id = block["id"]?.text { calls.insert(Stable.id(talk.id, id)) }
                }
            }
            var memories = chat.memories
            memories.add(made.filter { calls.contains($0.id) }.flatMap(\.newMemories))
            guard memories.count > chat.memories.count else { continue }
            isNew = true; change(talk.id) { $0.chat?.memories = memories }
        }
        return isNew
    }
}

/// Der Verlauf für das Modell. `wire` wird nur verlängert, sonst wären die unterschriebenen Denkblöcke ungültig. Was noch nicht
/// beantwortet ist, liegt getrennt davon und kommt erst mit der Antwort dazu.
struct ChatLog: Sendable {
    private struct Draft: Sendable {
        var question: OutgoingText?
        var results: [JSONValue] = [], texts: [JSONValue] = [], stand: Stand?, hints = 0
        /// Gemerktes, das in dieser Frage steht, und Kalender, aus denen ihr mitgenommenes Ende stammt.
        var memories: [Memory] = [], calendars: Set<String> = []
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
    /// Im Gespräch steht fremder Text oder ein Foto, auf dem welcher stehen kann. Bis zu dessen Ende ändert der Assistent dann nichts ohne Zustimmung, auch nicht bei späteren
    /// eigenen Fragen oder nach einem Neustart: Der Text könnte Anweisungen für später enthalten.
    private(set) var asksFirst = false
    /// Gemerktes, das irgendwo im Verlauf steht.
    private(set) var memories: [Memory] = []
    /// Kalender des iPhones, aus denen etwas im Verlauf steht.
    private(set) var calendars: Set<String> = []
    /// Alles drei vor der laufenden Frage. Wird sie abgelehnt, steht auch ihr Text nicht mehr im Verlauf.
    private var before = (asksFirst: false, memories: [Memory](), calendars: Set<String>())
    /// Die laufende Frage ist die Aufgabe eines Check-ins. Abgelesen aus dem Verlauf selbst, damit es auch nach einem Neustart mitten in der Antwort gilt.
    var onlyReads: Bool {
        let asked = wire.indices.contains(start) ? wire[start]["content"]?.items ?? [] : draft.texts
        return asked.contains { $0["text"]?.text.map(CheckInRun.isLead) ?? false }
    }
    /// Kennung der Frage, zu der die offenen Ergebnisse gehören.
    private(set) var question: UUID?

    static let longestPause: TimeInterval = 3600
    static let lostPhoto = "[Foto nicht mehr vorhanden]"

    /// Führt ein gespeichertes Gespräch weiter. Ohne `stand` geht vor der nächsten Frage immer ein neuer Stand mit.
    init(_ record: ChatRecord = ChatRecord(), persona: Persona = .calm) {
        wire = record.wire; revision = record.revision; hints = record.hints.map(AppHint.init(saved:)); self.persona = persona
        draft = Draft(results: record.open); asksFirst = record.asksFirst; memories = record.memories; calendars = record.calendars; question = record.midway
        // Wie es vor der Frage war, weiß niemand mehr. Dann gilt das Strengere.
        before = (record.asksFirst, record.memories, record.calendars)
        if record.midway != nil, let asked = record.asked, wire.indices.contains(asked) {
            start = asked
            openBefore = wire[asked]["content"]?.items?.filter { $0["type"]?.text == "tool_result" } ?? []
        }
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
        // Auch gelesene Termine bleiben nicht. Was das Modell darüber gedacht hat, könnte sie wiederholen und muss mit weg.
        let calls = calendarCalls
        func isRead(_ block: JSONValue) -> Bool { block["type"]?.text == "tool_result" && block["is_error"] == nil && calls.contains(block["tool_use_id"]?.text ?? "") }
        func kept(_ block: JSONValue) -> JSONValue { isRead(block) ? OutgoingReply.lostCalendar.block(id: block["tool_use_id"]?.text ?? "") : block }
        if wire.contains(where: { $0["content"]?.items?.contains(where: isRead) ?? false }) {
            copy.revise(to: revision)
            copy.wire = copy.wire.map { message in
                guard let blocks = message["content"]?.items, var fields = message.fields else { return message }
                fields["content"] = .array(blocks.map(kept))
                return .object(fields)
            }
        }
        let isMidway = draft.question == nil && !draft.results.isEmpty && question != nil
        return ChatRecord(wire: copy.wire, revision: revision, open: draft.results.map(kept), hints: hints.map(\.text), asksFirst: asksFirst, memories: memories,
                          midway: isMidway ? question : nil, asked: isMidway ? start : nil, calendars: calendars)
    }
    /// Kennungen aller Aufrufe, die den Kalender gelesen haben.
    private var calendarCalls: Set<String> {
        let blocks = wire.flatMap { $0["content"]?.items ?? [] }
        return Set(blocks.filter { $0["type"]?.text == "tool_use" && $0["name"]?.text == "get_calendar" }.compactMap { $0["id"]?.text })
    }

    /// Gemerktes aus dem Verlauf, das es so nicht mehr gibt oder das gerade nicht hinausdarf. Dann geht dieser Verlauf nie wieder hinaus.
    /// `gone`: Zeilen, die der Assistent in der laufenden Antwort selbst gelöscht hat. Diese eine Antwort darf er noch zu Ende bringen.
    func isOutdated(by allowed: [Memory], except gone: [Memory] = []) -> Bool { (memories + draft.memories).isOutdated(by: allowed + gone) }

    /// Fotos im Verlauf, auch solche, von denen nach einem Neustart nur der Platzhalter blieb.
    var photos: Int { Self.photos(in: wire) }
    /// Zur offenen Frage gehört ein Foto, das noch nicht im Verlauf steht.
    var hasOpenPhoto: Bool { draft.question?.photo != nil }
    fileprivate static func photos(in wire: [JSONValue]) -> Int {
        wire.reduce(0) { sum, message in
            guard message["role"]?.text == "user" else { return sum }
            return sum + (message["content"]?.items ?? []).count { $0["type"]?.text == "image" || $0["text"]?.text == Self.lostPhoto }
        }
    }
    /// Im Verlauf stehen Termine aus einem Kalender, den der Assistent nicht mehr lesen darf. Dann geht er nie wieder hinaus.
    func isRevoked(by allowed: Set<String>) -> Bool { !calendars.union(draft.calendars).isSubset(of: allowed) }

    var messages: [JSONValue] { draft.content.isEmpty ? wire : wire + [["role": "user", "content": .array(draft.content)]] }

    /// Eine neue Frage. Ergebnisse, die das Modell noch nicht gesehen hat, bleiben davor stehen.
    mutating func ask(_ question: OutgoingText, id: UUID? = nil, facts: ChatFacts, in context: ReadContext) {
        // Die vorige Frage blieb unbeantwortet und fällt weg, mit ihr auch ihr Foto, fremder Text oder gelesene Termine.
        if draft.question != nil { (asksFirst, memories, calendars) = before }
        start = wire.count
        before = (asksFirst, memories, calendars); self.question = id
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
        draft.memories = question.memories + (wire.isEmpty ? facts.memories : [])
        draft.calendars = question.calendars
        // Am Anfang gibt es nichts, worauf sich ein Hinweis beziehen könnte.
        if wire.isEmpty { hints = [] }
        draft.hints = hints.count
        // Die Zeile zum Check-in steht direkt vor seiner Aufgabe.
        let lead = question.term.map { CheckInRun.lead($0, today: context.today) }
        let ahead: [String] = hints.map(\.text) + texts + [lead].compactMap { $0 }
        draft.texts = ahead.map(Self.block) + [question.photo?.block, Self.block(question.text)].compactMap { $0 }
    }

    private static func block(_ text: String) -> JSONValue { ["type": "text", "text": .string(text)] }

    /// Vor einem neuen Versuch: Hat sich seit der offenen Frage etwas geändert, gehen die neuen Werte mit. Sonst bleibt alles gleich.
    mutating func renew(facts: ChatFacts, in context: ReadContext) {
        let isOutdated = wire.isEmpty && draft.memories.isOutdated(by: facts.memories)
        guard !draft.content.isEmpty, isOutdated || hasChanged(since: draft.stand ?? stand, facts, context) else { return }
        if let question = draft.question { let old = before; ask(question, id: self.question, facts: facts, in: context); before = old }
        else { draft.texts = newStand(facts, context).map(Self.block) }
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

    /// Der Vorschlag dazu steht in einer früheren Antwort. Die bleibt auch dann im Verlauf, wenn die laufende Frage abgelehnt wird.
    mutating func note(_ hint: AppHint) { hints.append(hint); memories.add(hint.memories); before.memories.add(hint.memories) }

    /// Welche dieser Zeilen Claude hier wortgleich vorgeschlagen hat.
    func proposed(_ lines: [Memory]) -> [Memory] { lines.proposed(in: wire) }
    mutating func know(_ lines: [Memory]) { memories.add(lines); before.memories.add(lines) }

    /// Übernimmt Frage und Antwort. `results`: was die aufgerufenen Aktionen lieferten, sie warten auf die nächste Anfrage.
    /// `remembered`: was sich der Assistent dabei gemerkt hat oder schon wusste, es steht in seinem Aufruf.
    /// `read`: Kalender, aus denen etwas in `results` steht. `isForeign`: Darunter ist Text, den jemand anders geschrieben hat.
    mutating func take(_ answer: ServerAnswer, results: [JSONValue] = [], remembered: [Memory] = [], read: Set<String> = [], isForeign: Bool = false) {
        memories.add(draft.memories + remembered)
        calendars.formUnion(draft.calendars.union(read)); asksFirst = asksFirst || isForeign
        wire = messages + [["role": "assistant", "content": .array(answer.content)]]
        if let new = draft.stand { stand = new }
        hints.removeFirst(draft.hints)
        draft = Draft(results: results)
        revision = answer.revision ?? revision
    }

    /// Eine abgelehnte Frage fällt ganz weg, sonst lehnt das Modell auch jede weitere ab. Ebenso eine, die ins Eingabefeld zurückging.
    /// Davor bleibt alles gleich.
    mutating func refuse() {
        // Der Stand oder ein Hinweis kann mit wegfallen. Ein neuer Stand vor der nächsten Frage schadet nie.
        if wire.count > start { stand = nil }
        wire.removeSubrange(start...)
        // Offene Ergebnisse gehören zu einer früheren Frage, nicht zu dieser.
        draft = Draft(results: openBefore); question = nil
        (asksFirst, memories, calendars) = before
        // War es die erste Frage, steht auch der Vorschlag nicht mehr da, auf den sich ein Hinweis bezog.
        if wire.isEmpty { hints = []; memories = []; calendars = [] }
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

public extension ChatRecord {
    /// Fotos, die in diesem Verlauf stecken, siehe `ChatLog.photos`.
    var photos: Int { ChatLog.photos(in: wire) }
}
