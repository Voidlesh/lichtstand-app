import Foundation

/// Eine gelesene Stelle, wie sie im Gespräch steht: „Schlaf der letzten 14 Tage gelesen“, aufgeklappt mit den Werten.
public struct ReadActivity: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID, actionID: String, title: String
    /// Zeilen zum Aufklappen, genau das, was das Modell bekam.
    public let lines: [Line]
    public let isFailed: Bool
    public struct Line: Codable, Sendable, Equatable {
        public let title: String?, text: String
        public init(title: String?, text: String) { self.title = title; self.text = text }
    }
    public init(id: UUID = UUID(), actionID: String, title: String, lines: [Line], isFailed: Bool) {
        self.id = id; self.actionID = actionID; self.title = title; self.lines = lines; self.isFailed = isFailed
    }
}

/// Ein Stück einer Antwort. Text und Aktionen wechseln sich ab.
public enum ReplyPart: Codable, Sendable, Equatable { case text(String), read(ReadActivity), change(UUID), chart(ChartRequest) }

/// Der Verlauf für das Modell, wie er einen Neustart übersteht: ohne Bilder und ohne die Frage, auf die noch keine Antwort da ist.
public struct ChatRecord: Codable, Sendable, Equatable {
    public var wire: [JSONValue], revision: String?
    /// Ergebnisse von Aktionen, die das Modell noch nicht gesehen hat, und was die Person seitdem mit Vorschlägen gemacht hat.
    public var open: [JSONValue], hints: [String]
    /// Eine Frage mit fremdem Text ist noch nicht zu Ende beantwortet.
    public var asksFirst: Bool
    public init(wire: [JSONValue] = [], revision: String? = nil, open: [JSONValue] = [], hints: [String] = [], asksFirst: Bool = false) {
        self.wire = wire; self.revision = revision; self.open = open; self.hints = hints; self.asksFirst = asksFirst
    }
    var weight: Int { (wire + open).reduce(0) { $0 + $1.weight } }
}

private extension JSONValue {
    /// Ungefähre Größe in Bytes, ohne zu verschlüsseln.
    var weight: Int {
        switch self {
        case .null, .bool, .number: 8
        case .string(let text): text.utf8.count + 3
        case .array(let items): items.reduce(2) { $0 + $1.weight }
        case .object(let fields): fields.reduce(2) { $0 + $1.key.utf8.count + 4 + $1.value.weight }
        }
    }
}

/// Ein Gespräch mit dem Assistenten.
public struct Conversation: Codable, Sendable, Identifiable, Equatable {
    public enum Origin: Codable, Sendable, Equatable { case chat, checkIn(UUID), card(String) }

    /// So lange bleibt ein vertrauliches Gespräch, wenn niemand es benutzt.
    public enum Lifetime: Int, Codable, Sendable, CaseIterable {
        case halfHour = 30, hour = 60, sixHours = 360, day = 1440
        public var title: String { switch self { case .halfHour: "30 Minuten"; case .hour: "1 Stunde"; case .sixHours: "6 Stunden"; case .day: "24 Stunden" } }
        public var seconds: TimeInterval { Double(rawValue) * 60 }
    }

    /// Eine Frage oder eine Antwort, wie sie im Gespräch steht.
    public struct Item: Codable, Sendable, Identifiable, Equatable {
        public let id: UUID, isQuestion: Bool
        public var text: String
        /// Diese Frage darf an kein Sprachmodell, auch später nicht.
        public var staysHere = false
        /// Enthält Text aus einer anderen KI.
        public var isForeign = false
        /// Eine Antwort von Claude, `nil` bei allen anderen.
        public var parts: [ReplyPart]?
        /// Hinweis der App mit den Nummern dazu.
        public var note: String?, calls: [String] = []
        public var reason: String?, change: UUID?
        public var isOwn = false, isEmergency = false
        /// Abgebrochen, oder die App wurde beendet, bevor die Antwort fertig war.
        public var isCut = false
        public init(id: UUID = UUID(), isQuestion: Bool, text: String) { self.id = id; self.isQuestion = isQuestion; self.text = text }

        fileprivate var searched: String { ([text] + (parts ?? []).compactMap { if case .text(let text) = $0 { text } else { nil } }).joined(separator: "\n") }
    }

    /// Ob es weitergehen kann. Sonst lässt es sich nur lesen, und die nächste Frage beginnt ein neues.
    public enum Continuation: Sendable, Equatable {
        case possible, otherProvider, otherSharing, otherDay, tooOld
        public var text: String? {
            switch self {
            case .possible: nil
            case .otherProvider: "Hier hat ein anderer Assistent geantwortet als der, den du jetzt gewählt hast. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherSharing: "Seit diesem Gespräch hast du geändert, welche Einträge der Assistent kennen darf. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherDay: "Dieses Gespräch gehört zu einem anderen Tag. Deine nächste Frage beginnt ein neues Gespräch."
            case .tooOld: "Dieses Gespräch ist zu alt zum Weiterführen, lesen kannst du es weiter. Deine nächste Frage beginnt ein neues Gespräch."
            }
        }
    }

    public let id: UUID
    public private(set) var title: String
    public let created: Date, origin: Origin
    /// Letzte Frage oder Antwort.
    public var updated: Date
    public var isPinned = false, isUnread = false
    /// Nur bei einem vertraulichen Gespräch: wie lange es bleibt, gezählt ab `used`.
    public let lifetime: Lifetime?
    public private(set) var used: Date
    /// Ob es Gemerktes kennt.
    public let usesMemory: Bool
    public let provider: AppSettings.CoachProvider, isThorough: Bool, persona: Persona
    /// Fingerabdruck der Freigaben, mit denen es begann.
    public let sharing: String
    public var items: [Item] = []
    /// `nil`: Es war nie eins da, oder es ist dem Platz gewichen.
    public var chat: ChatRecord?

    public init(id: UUID = UUID(), at date: Date, origin: Origin = .chat, lifetime: Lifetime? = nil, usesMemory: Bool, provider: AppSettings.CoachProvider,
                isThorough: Bool, persona: Persona, sharing: String) {
        self.id = id; title = ""; created = date; updated = date; used = date; self.origin = origin; self.lifetime = lifetime; self.usesMemory = usesMemory
        self.provider = provider; self.isThorough = isThorough; self.persona = persona; self.sharing = sharing
    }

    public var isConfidential: Bool { lifetime != nil }
    public var expires: Date? { lifetime.map { used.addingTimeInterval($0.seconds) } }
    public func isExpired(at now: Date) -> Bool { expires.map { $0 <= now } ?? false }
    /// Benutzt, also geöffnet, gefragt oder beantwortet. Eine zurückgestellte Uhr verlängert nichts.
    public mutating func touch(_ now: Date) { used = max(used, now) }

    public static let longestTitle = 40
    /// Der eigene Name, sonst die erste Frage.
    public var shownTitle: String { title.isEmpty ? Self.shortened(items.first { $0.isQuestion }?.text ?? "Gespräch") : title }
    /// Leer heißt: wieder die erste Frage.
    public mutating func rename(_ typed: String) { title = String(Memory.tidied(typed).prefix(Self.longestTitle)) }

    /// Höchstens 40 Zeichen, möglichst am Ende eines Worts.
    static func shortened(_ typed: String) -> String {
        let text = Memory.tidied(typed)
        guard text.count > longestTitle else { return text }
        let cut = text.prefix(longestTitle - 1)
        // Endet es zufällig genau mit einem Wort, bleibt das stehen.
        let word = text[cut.endIndex] == " " ? cut : cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return (word.count > longestTitle / 2 ? word : cut).trimmingCharacters(in: .whitespaces) + "…"
    }

    public func continuation(provider: AppSettings.CoachProvider, sharing: String, now: Date, calendar: Calendar = .current) -> Continuation {
        guard provider == self.provider else { return .otherProvider }
        switch provider {
        case .rules: return .possible      // Der feste Coach schaut nie zurück.
        case .onDevice where !calendar.isDate(updated, inSameDayAs: now): return .otherDay
        case .onDevice: return sharing == self.sharing ? .possible : .otherSharing
        case .claude: return sharing != self.sharing ? .otherSharing : chat == nil ? .tooOld : .possible
        }
    }
}

/// Gespräche in einer Datei. `stamp` wechselt mit jeder Änderung: Unverändertes muss niemand noch einmal verschlüsseln.
public struct ConversationList: Codable, Sendable, Equatable {
    public private(set) var all: [Conversation] = [] { didSet { stamp = UUID() } }
    public private(set) var stamp = UUID()
    public init() {}
    public init(from decoder: Decoder) throws { all = try decoder.singleValueContainer().decode([Conversation].self) }
    public func encode(to encoder: Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(all) }
    public static func == (a: Self, b: Self) -> Bool { a.all == b.all }

    /// Mehr Gespräche bleiben nicht, und für so viele Bytes lassen sie sich weiterführen. Lesen kann man auch die übrigen.
    public static let most = 200, mostWeight = 5_000_000

    public subscript(id: UUID) -> Conversation? { all.first { $0.id == id } }

    fileprivate mutating func put(_ conversation: Conversation) {
        var list = all
        if let index = list.firstIndex(where: { $0.id == conversation.id }) { list[index] = conversation } else { list.append(conversation) }
        // Angeheftete bleiben immer.
        let old = list.filter { !$0.isPinned }.sorted { $0.updated > $1.updated }.dropFirst(max(0, Self.most - list.count(where: \.isPinned)))
        let gone = Set(old.map(\.id)).subtracting([conversation.id])
        if !gone.isEmpty { list.removeAll { gone.contains($0.id) } }
        // Die neuesten zuerst, das eben geführte immer.
        var weight = conversation.chat?.weight ?? 0
        for index in list.indices.sorted(by: { list[$0].updated > list[$1].updated }) where list[index].id != conversation.id {
            guard let chat = list[index].chat else { continue }
            weight += chat.weight
            if weight > Self.mostWeight { list[index].chat = nil }
        }
        all = list
    }
    fileprivate mutating func change(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[index])
    }
    fileprivate mutating func remove(where isGone: (Conversation) -> Bool) { if all.contains(where: isGone) { all.removeAll(where: isGone) } }

    /// Für die Exportdatei: was man lesen kann, ohne den technischen Verlauf.
    var readable: [Conversation] { all.map { var one = $0; one.chat = nil; return one } }
}

/// Alle Gespräche. Vertrauliche liegen in einer eigenen Sammlung, die weder exportiert noch in eine Sicherung kopiert wird.
public struct ConversationBook: Sendable, Equatable {
    public internal(set) var kept: ConversationList, confidential: ConversationList
    init(kept: ConversationList, confidential: ConversationList) { self.kept = kept; self.confidential = confidential }

    public var isEmpty: Bool { kept.all.isEmpty && confidential.all.isEmpty }
    public var hasUnread: Bool { (kept.all + confidential.all).contains(where: \.isUnread) }
    public subscript(id: UUID) -> Conversation? { kept[id] ?? confidential[id] }
    /// Angeheftete oben, danach die neuesten.
    public var sorted: [Conversation] { (kept.all + confidential.all).sorted { ($0.isPinned ? 1 : 0, $0.updated) > ($1.isPinned ? 1 : 0, $1.updated) } }

    /// Der einzige Weg hinein. Wohin es kommt, entscheidet das Gespräch selbst.
    public mutating func put(_ conversation: Conversation) { if conversation.isConfidential { confidential.put(conversation) } else { kept.put(conversation) } }
    public mutating func change(_ id: UUID, _ change: (inout Conversation) -> Void) { kept.change(id, change); confidential.change(id, change) }
    public mutating func remove(_ id: UUID) { kept.remove { $0.id == id }; confidential.remove { $0.id == id } }
    public mutating func removeAll() { kept = ConversationList(); confidential = ConversationList() }
    /// Entfernt abgelaufene vertrauliche Gespräche. Liefert, ob etwas wegfiel.
    @discardableResult
    public mutating func prune(at now: Date) -> Bool {
        let before = confidential.all.count
        confidential.remove { $0.isExpired(at: now) }
        return confidential.all.count < before
    }
    /// Wann das nächste abläuft.
    public var nextExpiry: Date? { confidential.all.compactMap(\.expires).min() }
}

/// Sucht in Titel und Text. Einmal vorbereitet, danach kostet jeder Buchstabe nur noch einen Vergleich.
public struct ConversationSearch: Sendable {
    public enum Filter: String, Sendable, CaseIterable {
        case all = "Alle", pinned = "Angeheftet", confidential = "Vertraulich", checkIns = "Check-ins"
        func holds(_ conversation: Conversation) -> Bool {
            switch self {
            case .all: true
            case .pinned: conversation.isPinned
            case .confidential: conversation.isConfidential
            case .checkIns: if case .checkIn = conversation.origin { true } else { false }
            }
        }
    }
    private let rows: [(conversation: Conversation, text: String)]
    /// Filter, bei denen es etwas zu sehen gibt.
    public let filters: [Filter]

    public init(_ book: ConversationBook) {
        let all = book.sorted
        rows = all.map { ($0, Self.folded(([$0.shownTitle] + $0.items.map(\.searched)).joined(separator: "\n"))) }
        filters = Filter.allCases.filter { filter in filter == .all || all.contains(where: filter.holds) }
    }

    /// Jedes Wort muss vorkommen, die Reihenfolge ist egal.
    public func find(_ typed: String, _ filter: Filter = .all) -> [Conversation] {
        let words = Self.folded(typed).split(whereSeparator: \.isWhitespace).map(String.init)
        return rows.filter { row in filter.holds(row.conversation) && words.allSatisfy { row.text.contains($0) } }.map(\.conversation)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
    }
}
