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
    fileprivate init(_ text: String, isForeign: Bool = false, memories: [Memory] = [], photo: OutgoingPhoto? = nil) {
        self.text = text; self.isForeign = isForeign || photo != nil; self.memories = memories; self.photo = photo
    }
}

/// Das Ende der letzten Antwort von Claude, das ein neues Gespräch mitbekommt. Es steht nie im Text der Frage: Die Notfallprüfung
/// liest nur, was der Nutzer geschrieben hat.
public struct ChatCarry: Sendable, Equatable {
    public let text: String
    /// Stammt aus einem Gespräch mit fremdem Text. Der Schutz geht dann mit.
    let isForeign: Bool, memories: [Memory]
    init?(_ reply: ChatReply?, from chat: ChatRecord? = nil) {
        isForeign = chat?.asksFirst ?? false; memories = chat?.memories ?? []
        guard let reply, reply.state == .done, !reply.text.isEmpty else { return nil }
        let plain = reply.text.replacingOccurrences(of: "**", with: "")
        text = plain.count > 300 ? plain.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines) + " …" : plain
    }
}
extension OutgoingText {
    public func following(_ carry: ChatCarry?) -> OutgoingText { carry.map { OutgoingText("Zuletzt hast du geschrieben: „\($0.text)“\n\(text)", isForeign: isForeign || $0.isForeign, memories: $0.memories, photo: photo) } ?? self }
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

    /// Was im Eingabefeld steht, nachdem die App `old` dorthin zurückgelegt hat. Unverändert bleibt es dieselbe Frage, überarbeitet bleibt es fremder Text.
    /// `photo`: was jetzt daran hängt. Was auf dem iPhone bleiben muss, bleibt es auch mit Foto.
    /// `describesMeal`: Das Feld hat nach dem Essen gefragt. „Essen schätzen“ fragt immer danach, auch wenn ihr Satz später wegfällt.
    public init(typed text: String, over old: CoachQuestion?, photo: OutgoingPhoto? = nil, describesMeal: Bool = false) {
        let describesMeal = describesMeal || PhotoQuestion.typedMeal(in: text) != nil
        if let old, old.text == text, old.outgoing == nil || old.photo == photo && old.hasPhoto == (photo != nil) { self = old; self.describesMeal = describesMeal; return }
        self.text = text; self.describesMeal = describesMeal; hasPhoto = photo != nil; hasForeignText = old?.hasForeignText ?? false
        outgoing = hasForeignText ? Self.sent(foreign: text, photo) : OutgoingText(text, photo: photo)
    }

    /// Von einer anderen KI geschrieben, nur für `MemoryImport`.
    init(foreign text: String) { self.text = text; hasForeignText = true; outgoing = Self.sent(foreign: text) }
    /// Im Gespräch steht nur die Überschrift und der Text. Den Auftrag dazu schreibt die App erst beim Senden davor.
    private static func sent(foreign text: String, _ photo: OutgoingPhoto? = nil) -> OutgoingText {
        OutgoingText(text.hasPrefix(MemoryImport.heading) ? MemoryImport.request + text.dropFirst(MemoryImport.heading.count) : text, isForeign: true, photo: photo)
    }
    public var isForeign: Bool { outgoing?.isForeign ?? false }

    /// Feste Frage der App, ohne Namen und Werte aus eigenen Einträgen.
    public init(fixed text: String) { self.text = text; outgoing = OutgoingText(text) }

    /// Rückfrage zu einem Hinweis, mit seinem ganzen Text, damit die Antwort genau zu ihm passt. `tags`: der Stand der Freigaben von jetzt.
    public init(about briefing: Briefing, dated day: String? = nil, tags: [JournalTag]) {
        text = "Was bedeutet der Hinweis „\(briefing.title)“\(day.map { " vom \($0)" } ?? "") für mich? \(briefing.text)"
        outgoing = Self.isShareable(briefing, tags) ? OutgoingText(text) : nil
    }

    /// Derselbe Filter wie für `CoachValues`. Ein Journal-Hinweis ohne bekannte Herkunft bleibt hier.
    private static func isShareable(_ briefing: Briefing, _ tags: [JournalTag]) -> Bool {
        guard let insight = briefing.insight else { return briefing.topic != .journal }
        return !ShareableJournal(tags: tags, entries: [], insights: [insight]).readable(in: .assistant).insights.isEmpty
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
