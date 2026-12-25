import Foundation

/// Ein offenes Gespräch ist entweder erst geplant oder hat begonnen. Anzeige, Umschalten, Sichern und Aufräumen lesen alle hier, damit
/// nie „vertraulich“ dasteht und trotzdem ein normales Gespräch gespeichert wird.
public enum ConversationStage: Sendable, Equatable {
    /// Was sich vor der ersten Frage einstellen lässt.
    public struct Plan: Sendable, Equatable {
        public var lifetime: Conversation.Lifetime?, usesMemory: Bool
        /// Nicht vertraulich, mit Gemerktem.
        public static let normal = Plan()
        public init(lifetime: Conversation.Lifetime? = nil, usesMemory: Bool = true) { self.lifetime = lifetime; self.usesMemory = usesMemory }
    }
    case planned(Plan), begun(Conversation)

    public var begun: Conversation? { if case .begun(let talk) = self { talk } else { nil } }

    /// Die Einstellungen, auch für ein neues Gespräch danach. Nach dem Beginn ändert Setzen nichts mehr.
    public var plan: Plan {
        get { switch self { case .planned(let plan): plan; case .begun(let talk): Plan(lifetime: talk.lifetime, usesMemory: talk.usesMemory) } }
        set { if case .planned = self { self = .planned(newValue) } }
    }

    /// Mit der ersten Frage steht alles fest. Hat es schon begonnen, bleibt es dabei.
    public mutating func begin(id: UUID, at date: Date, provider: AppSettings.CoachProvider, isThorough: Bool, persona: Persona, sharing: String, origin: Conversation.Origin = .chat, term: CheckIn.Term? = nil, title: String = "") {
        guard case .planned(let plan) = self else { return }
        var talk = Conversation(id: id, at: date, origin: origin, lifetime: plan.lifetime, usesMemory: plan.usesMemory, provider: provider, isThorough: isThorough, persona: persona, sharing: sharing)
        talk.rename(title); talk.term = term
        self = .begun(talk)
    }

    /// Die einzige Frage ging nicht hinaus und steht wieder im Eingabefeld: Mit denselben Einstellungen ist alles wieder offen.
    public mutating func reopen() { self = .planned(plan) }

    /// Ein begonnenes vertrauliches Gespräch, das nicht mehr gespeichert ist: Seine Frist ist um.
    public func hasExpired(in book: ConversationBook) -> Bool { begun.map { $0.isConfidential && book[$0.id] == nil } ?? false }
}

/// Was aus dem Eingabefeld in ein anderes Gespräch mitgeht.
public enum EntryMove: Sendable, Equatable {
    /// `text`: Getipptes, aber nie ein Foto.
    case everything, text, nothing

    /// `continues`: Die App setzt das Gespräch in einem neuen mit denselben Einstellungen fort, die Person hat nicht gewechselt.
    /// `readsPhotos`: Der Anbieter versteht Fotos.
    public init(continues: Bool, isConfidential: Bool, readsPhotos: Bool) {
        self = continues ? readsPhotos ? .everything : .text : isConfidential ? .nothing : .text
    }
}

public extension ConversationBook {
    /// Sichert das offene Gespräch, wie es gerade ist. Name, Haken und Ähnliches kann die Liste inzwischen geändert haben, das bleibt.
    /// Ein geplantes oder leeres kommt nie in die Liste.
    mutating func keep(_ stage: ConversationStage, _ items: [Conversation.Item], _ record: ChatRecord?, isLoaded: Bool, at now: Date) {
        guard let begun = stage.begun, !items.isEmpty else { return }
        var stored = self[begun.id] ?? begun
        stored.items = items
        stored.keep(record, isLoaded: isLoaded)
        stored.updated = now; stored.touch(now)
        put(stored)
    }
}
