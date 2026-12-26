import Foundation
import LichtstandKit

/// Text einer Frage, der an ein Sprachmodell gehen darf. Entsteht nur in `CoachQuestion`, die Anbieter nehmen nichts anderes.
public struct OutgoingText: Sendable, Equatable {
    public let text: String
    /// Enthält Text, den die Person nicht selbst geschrieben hat, auch auf einem Foto. Was der Assistent daraus ändern will, legt die App immer erst vor.
    public let isForeign: Bool
    let photo: OutgoingPhoto?
    /// Gemerktes, das im mitgenommenen Ende eines früheren Gesprächs stehen kann.
    let memories: [Memory]
    /// Kalender, aus denen etwas in diesem Ende stehen kann.
    let calendars: Set<String>
    /// Die Aufgabe eines Check-ins. Davor steht `CheckInRun.lead`, und in der Antwort darauf ändert die App nichts.
    var isCheckIn: Bool { term != nil }
    let term: CheckIn.Term?
    fileprivate init(_ text: String, isForeign: Bool = false, memories: [Memory] = [], calendars: Set<String> = [], photo: OutgoingPhoto? = nil, term: CheckIn.Term? = nil) {
        self.text = text; self.isForeign = isForeign || photo != nil; self.memories = memories; self.calendars = calendars; self.photo = photo; self.term = term
    }
}

/// Das Ende der letzten Antwort von Claude, das ein neues Gespräch mitbekommt. Es steht nie im Text der Frage: Die Notfallprüfung
/// liest nur, was der Nutzer geschrieben hat.
public struct ChatCarry: Sendable, Equatable {
    public let text: String
    /// Stammt aus einem Gespräch mit fremdem Text. Der Schutz geht dann mit.
    let isForeign: Bool, memories: [Memory], calendars: Set<String>
    /// Stammt aus einem vertraulichen Gespräch und darf nur in ein vertrauliches.
    let isConfidential: Bool
    init?(_ reply: ChatReply?, from chat: ChatRecord? = nil, plan: ConversationStage.Plan) {
        isConfidential = plan.lifetime != nil
        isForeign = chat?.asksFirst ?? false; memories = chat?.memories ?? []; calendars = chat?.calendars ?? []
        guard let reply, reply.state == .done, !reply.text.isEmpty else { return nil }
        let plain = reply.text.replacingOccurrences(of: "**", with: "")
        text = plain.count > 300 ? plain.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines) + " …" : plain
    }
    /// Ob ein Gespräch mit diesen Einstellungen es mitnehmen darf. Ein normales bliebe dauerhaft. `shared`: das Gemerkte, das gerade
    /// hinausdarf. Kann eine andere Zeile darin stehen, oder kennt das Gespräch kein Gemerktes, bleibt es weg. `allowed`: die Kalender, die der Assistent gerade lesen darf.
    public func isAllowed(in plan: ConversationStage.Plan, sharing shared: [Memory], calendars allowed: Set<String> = []) -> Bool {
        (!isConfidential || plan.lifetime != nil) && !memories.isOutdated(by: plan.usesMemory ? shared : []) && calendars.isSubset(of: allowed)
    }
}
extension OutgoingText {
    /// `plan`: die Einstellungen des Gesprächs, in dem die Frage gestellt wird.
    public func following(_ carry: ChatCarry?, in plan: ConversationStage.Plan, sharing shared: [Memory], calendars allowed: Set<String> = []) -> OutgoingText {
        guard let carry, carry.isAllowed(in: plan, sharing: shared, calendars: allowed) else { return self }
        return OutgoingText("Zuletzt hast du geschrieben: „\(carry.text)“\n\(text)", isForeign: isForeign || carry.isForeign, memories: carry.memories, calendars: carry.calendars, photo: photo, term: term)
    }
}

/// Eine Frage an den Assistenten. Sie weiß, ob sie das iPhone verlassen darf.
public struct CoachQuestion: Sendable, Equatable {
    public let text: String
    /// `nil`: Der Text stammt aus nicht freigegebenen Einträgen. Dann antwortet der feste Coach, und kein Sprachmodell sieht die Frage, auch später im Verlauf nicht.
    public let outgoing: OutgoingText?
    /// Es gehört ein Foto dazu. Nach einem Neustart ist nur noch das bekannt, das Bild ist weg.
    public private(set) var hasPhoto = false
    public var photo: OutgoingPhoto? { outgoing?.photo }
    /// Der Text selbst stammt aus einer anderen KI, nicht nur das Foto.
    private var hasForeignText = false

    /// Die Antwort auf „Beschreib dein Essen“ oder die Angabe zu „Essen schätzen“. Bleibt an der Frage, auch wenn die App sie ins Feld zurücklegt.
    public private(set) var describesMeal = false
    /// Was davon beschreibt, was jemand gegessen oder genommen hat. Das ist dieselbe Angabe wie auf der Schätzseite, also gilt dieselbe strenge
    /// Notfallprüfung. `nil` im freien Gespräch.
    public var meal: String? { describesMeal ? PhotoQuestion.own(text) : PhotoQuestion.typedMeal(in: text) }

    /// Unverändert aus „Dazu nachfragen“ an einer Karte. Wer etwas dazuschreibt, stellt eine eigene Frage, und nach einem Neustart gilt sie
    /// auch wieder als eigene: Im Zweifel steht der Notfallhinweis da.
    public private(set) var isFromCard = false

    /// Die Person hat bei „Das klingt nach einem Laborwert“ „Trotzdem schätzen“ gewählt. Gilt nur für genau diesen Text und nur für eine Mahlzeit.
    public private(set) var isCleared = false
    public func cleared() -> CoachQuestion { var copy = self; copy.isCleared = meal != nil; return copy }

    /// So viele Fotos nimmt der Server je Gespräch an.
    public static let mostPhotos = 3
    /// Steht da, wenn jemand nur ein Foto schickt.
    public static let onlyPhoto = "Was siehst du auf diesem Foto?"

    /// Vom Nutzer selbst geschrieben. Bereitet die App den Text vor, ist es nie dieser Weg.
    public init(typed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Aus einem gespeicherten Gespräch. Was damals auf dem iPhone blieb, bleibt es auch jetzt.
    public init(stored text: String, staysHere: Bool, isForeign: Bool, hasPhoto: Bool = false) {
        self.hasPhoto = hasPhoto; hasForeignText = isForeign && (!hasPhoto || text.hasPrefix(MemoryImport.heading))
        self.text = text; outgoing = staysHere ? nil : isForeign ? Self.sent(foreign: text) : OutgoingText(text)
    }

    /// Was im Eingabefeld steht, nachdem die App `old` dorthin zurückgelegt hat. Unverändert bleibt es dieselbe Frage. Überarbeitet bleibt
    /// fremder Text fremd, und was das iPhone nicht verlassen darf, bleibt hier, auch mit Foto.
    /// `photo`: was jetzt daran hängt.
    /// `describesMeal`: Das Feld hat nach dem Essen gefragt. „Essen schätzen“ fragt immer danach, auch wenn ihr Satz später wegfällt.
    public init(typed text: String, over old: CoachQuestion?, photo: OutgoingPhoto? = nil, describesMeal: Bool = false) {
        let describesMeal = describesMeal || PhotoQuestion.typedMeal(in: text) != nil
        if let old, old.text == text, old.outgoing == nil || old.photo == photo && old.hasPhoto == (photo != nil) { self = old; self.describesMeal = describesMeal; return }
        self.text = text; self.describesMeal = describesMeal; hasPhoto = photo != nil; hasForeignText = old?.hasForeignText ?? false
        let staysHere = old.map { $0.outgoing == nil } ?? false
        outgoing = staysHere ? nil : hasForeignText ? Self.sent(foreign: text, photo) : OutgoingText(text, photo: photo)
    }

    /// Von einer anderen KI geschrieben, nur für `MemoryImport`.
    init(foreign text: String) { self.text = text; hasForeignText = true; outgoing = Self.sent(foreign: text) }
    /// Im Gespräch steht nur die Überschrift und der Text. Den Auftrag dazu schreibt die App erst beim Senden davor.
    private static func sent(foreign text: String, _ photo: OutgoingPhoto? = nil) -> OutgoingText {
        OutgoingText(text.hasPrefix(MemoryImport.heading) ? MemoryImport.request + text.dropFirst(MemoryImport.heading.count) : text, isForeign: true, photo: photo)
    }
    /// Text aus einer anderen KI, wie ihn `MemoryImport` vorbereitet hat.
    public var isImport: Bool { hasForeignText && text.hasPrefix(MemoryImport.heading) }
    public var isForeign: Bool { outgoing?.isForeign ?? false }
    /// Die Aufgabe eines Check-ins. Darauf trägt auch die App selbst nichts ein.
    public var isCheckIn: Bool { outgoing?.isCheckIn ?? false }

    /// Die Aufgabe eines Check-ins, wie sie sichtbar im Gespräch steht. Nennt sie etwas Geschütztes, bleibt sie hier, auch wenn sie vor
    /// einer strengeren Wortliste entstanden ist.
    public init(checkIn task: String, term: CheckIn.Term) {
        text = task; outgoing = CheckIn.isShareable(task: task) ? OutgoingText(task, term: term) : nil
    }

    /// „Dazu nachfragen“ an einer Karte: ihr Text und ihre Frage, beides steht vorher sichtbar da.
    public init(about card: AssistantCard) {
        isFromCard = true
        text = "\(card.question)\n\nZur Karte „\(card.title)“: \(card.text)"
        // Gespeicherte Karten können aus einer Fassung mit kürzerer Wortliste stammen.
        outgoing = PrivateWords.hide(text: text) || PrivateWords.hide(memory: text) || QuestionTopic.staysHere(imported: text) ? nil : OutgoingText(text)
    }

    /// Feste Frage der App, ohne Namen und Werte aus eigenen Einträgen.
    public init(fixed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Rückfrage zu einem Hinweis, mit seinem ganzen Text, damit die Antwort genau zu ihm passt. `tags`: der Stand der Freigaben von jetzt.
    /// `foreign`: Namen einer verbundenen KI stehen auch hier nicht, sonst müsste danach jede Änderung warten.
    public init(about original: Briefing, dated day: String? = nil, tags: [JournalTag], foreign: ForeignTexts) {
        let briefing = foreign.neutral(original)
        text = "Was bedeutet der Hinweis „\(briefing.title)“\(day.map { " vom \($0)" } ?? "") für mich? \(briefing.text)"
        outgoing = Self.isShareable(briefing, tags) ? OutgoingText(text) : nil
    }

    /// Derselbe Filter wie für `CoachValues`. Ein Journal-Hinweis ohne bekannte Herkunft bleibt hier.
    private static func isShareable(_ briefing: Briefing, _ tags: [JournalTag]) -> Bool {
        // Ein Hinweis zum Training kann den Namen einer Einheit oder eines Plans tragen.
        guard !PrivateWords.hide(text: "\(briefing.title) \(briefing.text)") else { return false }
        guard let insight = briefing.insight else { return briefing.topic != .journal }
        return !ShareableJournal(tags: tags, entries: [], insights: [insight]).readable(in: .assistant).insights.isEmpty
    }
}

/// Was „Nochmal versuchen“ und „Antwort ohne Claude“ fragen. Für beide gilt dasselbe: Steht die Frage wieder im Eingabefeld, zählt, was
/// dort jetzt steht, Text und Foto. Ein leeres Feld füllt sich nur wieder, gefragt wird nur, was zu sehen ist.
public enum QuestionAgain: Sendable, Equatable {
    /// Sie steht im Gespräch, dort geht es weiter.
    case inConversation
    case refill(CoachQuestion), ask(CoachQuestion)
    /// Von der alten Frage bleibt nichts zum Zeigen, sie war nur ein Foto.
    case nothing

    /// `returned`: die zurückgekommene Frage. `origin`: was die App ins Feld gelegt hat, `nil` sobald es leer war.
    /// Ein Foto, das nicht mehr im Feld hängt, kommt nicht zurück, und mit ihm fehlt auch der Satz, den die App dazu geschrieben hat.
    /// `describesMeal`: siehe `CoachQuestion(typed:over:)`.
    public init(returned: CoachQuestion?, field: String, photo: OutgoingPhoto? = nil, describesMeal: Bool = false, over origin: CoachQuestion?) {
        guard let returned else { self = .inConversation; return }
        if !field.isEmpty || photo != nil {
            self = .ask(CoachQuestion(typed: field.isEmpty ? CoachQuestion.onlyPhoto : field, over: origin, photo: photo, describesMeal: describesMeal)); return
        }
        guard returned.hasPhoto else { self = .refill(returned); return }
        let own = PhotoQuestion.own(returned.text)
        self = own.isEmpty ? .nothing : .refill(CoachQuestion(typed: own, over: returned, describesMeal: returned.describesMeal))
    }
}

/// Eine frühere Frage samt Antwort, wie sie ein Sprachmodell bekommt.
public struct CoachRound: Sendable {
    public let question: OutgoingText, answer: String
    /// `nil`, wenn die Frage das iPhone nicht verlassen darf.
    public init?(_ question: CoachQuestion, answer: String) {
        guard let outgoing = question.outgoing else { return nil }
        self.question = outgoing; self.answer = answer
    }
}
