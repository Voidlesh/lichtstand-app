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

    /// Termine sind fremder Text aus einem anderen Programm. Sie stehen nur da, solange das Gespräch offen ist, und kommen in keine Datei.
    static let unkept: Set<String> = ["get_calendar"]
    public static let unkeptNote = "Was im Kalender stand, ist nicht gespeichert."
    /// So kommt es in die Ablage.
    public var kept: ReadActivity {
        guard Self.unkept.contains(actionID), !isFailed else { return self }
        return ReadActivity(id: id, actionID: actionID, title: title, lines: [Line(title: nil, text: Self.unkeptNote)], isFailed: false)
    }
}

public extension [ReplyPart] {
    /// Reihenfolge der Anzeige: Die Karte „Im Netz suchen“ steht hinter dem letzten Text. Schreibt der Assistent nach dem Vorschlag weiter,
    /// stünde sonst „Du kannst nachsehen lassen“ unter dem fertigen Ergebnis. Die Teile selbst bleiben, wie sie entstanden.
    var shownOrder: [Int] {
        let cards = indices.filter { if case .research = self[$0] { true } else { false } }
        guard let text = lastIndex(where: { if case .text = $0 { true } else { false } }) else { return Array<Int>(indices) }
        let early = cards.filter { $0 < text }
        return indices.filter { !early.contains($0) }.flatMap { $0 == text ? [$0] + early : [$0] }
    }

    /// Ob der Assistent Termine gelesen hat, bevor er diese Änderung vorschlug. Bleibt auch nach einem Neustart bekannt.
    func readCalendar(before change: UUID) -> Bool {
        for part in self {
            switch part {
            case .read(let activity) where activity.actionID == "get_calendar" && !activity.isFailed: return true
            case .change(let id) where id == change: return false
            default: continue
            }
        }
        return false
    }
}

/// Ein Stück einer Antwort. Text und Aktionen wechseln sich ab.
public enum ReplyPart: Codable, Sendable, Equatable {
    case text(String), read(ReadActivity), change(UUID), chart(ChartRequest)
    /// Vorschlag, im Netz zu suchen: die vorgeschlagene Frage. Was daraus wurde, steht in `Conversation.Item.research`.
    case research(String)
    var kept: ReplyPart { if case .read(let activity) = self { .read(activity.kept) } else { self } }
}

/// Zählt beim Lesen einer Datei, was diese Fassung nicht kennt und deshalb beim nächsten Sichern fehlte. Die Ablage gibt den Zähler mit.
final class ReadingLosses: @unchecked Sendable {      // lebt nur während eines einzigen `decode`
    var count = 0
    static let key = CodingUserInfoKey(rawValue: "verluste")!
}
private struct AnyKey: CodingKey {
    let stringValue: String, intValue: Int? = nil
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
private extension Decoder {
    var losses: ReadingLosses? { userInfo[ReadingLosses.key] as? ReadingLosses }
    /// Zählt Felder, für die es hier keinen Namen gibt.
    func countUnknown<Key>(_ known: KeyedDecodingContainer<Key>) throws {
        guard let losses else { return }
        losses.count += try container(keyedBy: AnyKey.self).allKeys.count - known.allKeys.count
    }
}

private extension KeyedDecodingContainer {
    /// Zählt Felder, die tiefer in `value` stehen und beim nächsten Sichern fehlten, etwa an einem Diagramm. `value` ist, was von `key` gelesen wurde.
    func countLost(_ value: some Encodable, _ key: Key, _ losses: ReadingLosses?) {
        guard let losses, let raw = try? decodeIfPresent(JSONValue.self, forKey: key), let again = try? JSONValue(data: JSONEncoder().encode([value])).items?.first else { return }
        losses.count += raw.fieldsMissing(in: again)
    }
}
private extension JSONValue {
    func fieldsMissing(in other: JSONValue) -> Int {
        switch (self, other) {
        case (.object(let old), .object(let new)): old.reduce(0) { sum, field in field.value == .null ? sum : sum + (new[field.key].map { field.value.fieldsMissing(in: $0) } ?? 1) }
        case (.array(let old), .array(let new)): zip(old, new).reduce(0) { $0 + $1.0.fieldsMissing(in: $1.1) }
        default: 0
        }
    }
}

/// Liest einen Wert, wenn es geht. Ein unbekannter Eintrag in einer Liste kostet so nicht die ganze Liste.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
        if value == nil { decoder.losses?.count += 1 }
    }
}
private extension KeyedDecodingContainer {
    func lenient<Value: Decodable>(_ key: Key, _ losses: ReadingLosses?) -> Value? {
        do { return try decodeIfPresent(Value.self, forKey: key) } catch { losses?.count += 1; return nil }
    }
}

/// Der Verlauf für das Modell, wie er einen Neustart übersteht: ohne Bilder und ohne die Frage, auf die noch keine Antwort da ist.
public struct ChatRecord: Codable, Sendable, Equatable {
    public var wire: [JSONValue], revision: String?
    /// Ergebnisse von Aktionen, die das Modell noch nicht gesehen hat, und was die Person seitdem mit Vorschlägen gemacht hat.
    public var open: [JSONValue], hints: [String]
    /// Im Verlauf steht Text aus einer anderen KI. Gilt bis zum Ende des Gesprächs.
    public var asksFirst: Bool
    /// Gemerktes, das im Verlauf steht. Gibt es eine Zeile so nicht mehr, geht der Verlauf nie wieder hinaus.
    public var memories: [Memory]
    /// Die Frage, zu der `open` gehört. Ihre Antwort war noch nicht fertig.
    public var midway: UUID?
    /// Nur mit `midway`: An dieser Stelle in `wire` steht die Frage.
    public var asked: Int?
    /// Kalender des iPhones, aus denen etwas im Verlauf steht. Darf der Assistent einen davon nicht mehr lesen, geht der Verlauf nie wieder hinaus.
    public var calendars: Set<String>
    public init(wire: [JSONValue] = [], revision: String? = nil, open: [JSONValue] = [], hints: [String] = [], asksFirst: Bool = false, memories: [Memory] = [], midway: UUID? = nil, asked: Int? = nil, calendars: Set<String> = []) {
        self.wire = wire; self.revision = revision; self.open = open; self.hints = hints; self.asksFirst = asksFirst; self.memories = memories; self.midway = midway; self.asked = asked; self.calendars = calendars
    }
    /// Ohne den Verlauf selbst ist nichts zu retten, und fehlt eine Schutzangabe, gilt das Strengere.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wire = try c.decode([JSONValue].self, forKey: .wire); asksFirst = try c.decode(Bool.self, forKey: .asksFirst); memories = try c.decode([Memory].self, forKey: .memories)
        calendars = try c.decodeIfPresent(Set<String>.self, forKey: .calendars) ?? []      // Ältere Verläufe kennen keinen Kalender.
        let losses = decoder.losses
        revision = c.lenient(.revision, losses); open = c.lenient(.open, losses) ?? []; hints = c.lenient(.hints, losses) ?? []
        midway = c.lenient(.midway, losses); asked = c.lenient(.asked, losses)
        c.countLost(memories, .memories, losses)
        try decoder.countUnknown(c)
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
        /// An der Frage hing ein Foto. Das Bild selbst wird nie gespeichert.
        public var hasPhoto = false
        /// Eine Antwort von Claude, `nil` bei allen anderen.
        public var parts: [ReplyPart]?
        /// Hinweis der App mit den Nummern dazu.
        public var note: String?, calls: [String] = []
        /// Nummern, die groß dastehen. Fehlt in älteren Antworten, die bleiben, wie sie sind.
        public var mainCalls: [String] = []
        public var reason: String?, change: UUID?
        public var isOwn = false, isEmergency = false
        /// Karte „Im Netz suchen“ zu dieser Antwort. Gefundenes steht nur hier, nie in `parts` oder im Verlauf für ein Sprachmodell.
        public var research: ResearchCard?
        /// Abgebrochen, oder die App wurde beendet, bevor die Antwort fertig war.
        public var isCut = false
        public init(id: UUID = UUID(), isQuestion: Bool, text: String) { self.id = id; self.isQuestion = isQuestion; self.text = text }
        /// Was eine andere Fassung nicht kennt, fehlt nur. Ob eine Frage hinausdarf und fremd ist, muss dastehen.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let losses = decoder.losses
            id = try c.decode(UUID.self, forKey: .id); isQuestion = try c.decode(Bool.self, forKey: .isQuestion); text = c.lenient(.text, losses) ?? ""
            staysHere = c.lenient(.staysHere, losses) ?? true; isForeign = c.lenient(.isForeign, losses) ?? true; hasPhoto = c.lenient(.hasPhoto, losses) ?? false
            parts = (c.lenient(.parts, losses) as [Lenient<ReplyPart>]?)?.compactMap(\.value)
            c.countLost(parts, .parts, losses)
            note = c.lenient(.note, losses); calls = c.lenient(.calls, losses) ?? []; mainCalls = c.lenient(.mainCalls, losses) ?? []; reason = c.lenient(.reason, losses); change = c.lenient(.change, losses)
            isOwn = c.lenient(.isOwn, losses) ?? false; isEmergency = c.lenient(.isEmergency, losses) ?? false; isCut = c.lenient(.isCut, losses) ?? false
            research = c.lenient(.research, losses)
            c.countLost(research, .research, losses)
            try decoder.countUnknown(c)
        }

        fileprivate var searched: String { ([text] + (parts ?? []).compactMap { if case .text(let text) = $0 { text } else { nil } }).joined(separator: "\n") }
    }

    /// Ob es weitergehen kann. Sonst lässt es sich nur lesen, und die nächste Frage beginnt ein neues.
    public enum Continuation: Sendable, Equatable {
        case possible, otherProvider, otherSharing, otherMemory, otherDay, tooOld, otherCalendar
        public var text: String? {
            switch self {
            case .possible: nil
            case .otherProvider: "Hier hat ein anderer Assistent geantwortet als der, den du jetzt gewählt hast. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherSharing: "Seit diesem Gespräch hast du geändert, welche Einträge der Assistent kennen darf. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherMemory: "Dieses Gespräch kennt Gemerktes, das du inzwischen gelöscht, geändert oder ausgeschaltet hast. Deshalb geht davon nichts mehr an Claude. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherDay: "Dieses Gespräch gehört zu einem anderen Tag. Deine nächste Frage beginnt ein neues Gespräch."
            case .tooOld: "Dieses Gespräch ist zu alt zum Weiterführen, lesen kannst du es weiter. Deine nächste Frage beginnt ein neues Gespräch."
            case .otherCalendar: "Für dieses Gespräch hat der Assistent in einem Kalender gelesen, den er jetzt nicht mehr lesen darf. Deshalb geht davon nichts mehr an Claude. Deine nächste Frage beginnt ein neues Gespräch."
            }
        }
    }

    public let id: UUID
    public private(set) var title: String
    public let created: Date, origin: Origin
    /// Nur beim Lauf eines Check-ins.
    public internal(set) var term: CheckIn.Term?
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

    /// Ein Feld, das eine andere Fassung nicht kennt oder anders schreibt, kostet nie das ganze Gespräch. Ohne die Frist eines vertraulichen
    /// liefe es nie ab, deshalb muss sie lesbar sein.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); created = try c.decode(Date.self, forKey: .created); lifetime = try c.decodeIfPresent(Lifetime.self, forKey: .lifetime)
        let losses = decoder.losses
        title = c.lenient(.title, losses) ?? ""; origin = c.lenient(.origin, losses) ?? .chat; term = c.lenient(.term, losses); updated = c.lenient(.updated, losses) ?? created; used = c.lenient(.used, losses) ?? created
        isPinned = c.lenient(.isPinned, losses) ?? false; isUnread = c.lenient(.isUnread, losses) ?? false; usesMemory = c.lenient(.usesMemory, losses) ?? false
        let known: AppSettings.CoachProvider? = c.lenient(.provider, losses)
        provider = known ?? .rules; isThorough = c.lenient(.isThorough, losses) ?? false; persona = c.lenient(.persona, losses) ?? .calm; sharing = c.lenient(.sharing, losses) ?? ""
        items = (try c.decode([Lenient<Item>].self, forKey: .items)).compactMap(\.value)
        chat = known == nil ? nil : c.lenient(.chat, losses)
        try decoder.countUnknown(c)
    }

    /// Übernimmt den Verlauf, wie er gerade ist. Fehlt er in einem geladenen Gespräch, bleibt das so: Mit einem leeren ginge es weiter,
    /// ohne dass Claude das Sichtbare kennt.
    public mutating func keep(_ record: ChatRecord?, isLoaded: Bool) { chat = record ?? (provider == .claude && !isLoaded ? ChatRecord() : nil) }

    public var isConfidential: Bool { lifetime != nil }
    /// Zu welchem Check-in es gehört.
    public var checkIn: UUID? { if case .checkIn(let id) = origin { id } else { nil } }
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

    /// `memories`: was gerade hinausdarf, leer bei ausgeschaltetem Gedächtnis. `calendars`: was der Assistent gerade lesen darf.
    public func continuation(provider: AppSettings.CoachProvider, sharing: String, memories: [Memory], calendars: Set<String> = [], now: Date, calendar: Calendar = .current) -> Continuation {
        guard provider == self.provider else { return .otherProvider }
        switch provider {
        case .rules: return .possible      // Der feste Coach schaut nie zurück.
        case .onDevice where !calendar.isDate(updated, inSameDayAs: now): return .otherDay
        case .onDevice: return sharing == self.sharing ? .possible : .otherSharing
        case .claude:
            guard sharing == self.sharing else { return .otherSharing }
            guard let chat else { return .tooOld }
            guard chat.calendars.isSubset(of: calendars) else { return .otherCalendar }
            return chat.memories.isOutdated(by: usesMemory ? memories : []) ? .otherMemory : .possible
        }
    }
}

/// Gespräche in einer Datei. `stamp` wechselt mit jeder Änderung: Unverändertes muss niemand noch einmal verschlüsseln.
public struct ConversationList: Codable, Sendable, Equatable {
    public private(set) var all: [Conversation] = [] { didSet { stamp = UUID() } }
    public private(set) var stamp = UUID()
    /// Gespräche, die sich nicht lesen lassen, im Wortlaut. Sie gehen beim Sichern unverändert zurück in die Datei, eine neuere Fassung kennt sie vielleicht.
    private(set) var unreadable: [JSONValue] = []
    public init() {}
    public init(from decoder: Decoder) throws {
        for entry in try decoder.singleValueContainer().decode([Entry].self) { if let one = entry.conversation { all.append(one) } else { unreadable.append(entry.raw) } }
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for one in all { try container.encode(one) }
        for raw in unreadable { try container.encode(raw) }
    }
    private struct Entry: Decodable {
        let conversation: Conversation?, raw: JSONValue
        init(from decoder: Decoder) throws {
            let before = decoder.losses?.count ?? 0
            if let one = try? Conversation(from: decoder) { conversation = one; raw = .null } else {
                conversation = nil; raw = try JSONValue(from: decoder)
                decoder.losses?.count = before      // bleibt im Wortlaut, dabei geht nichts verloren
            }
        }
    }
    /// Auf Wunsch, und immer bei vertraulichen: Was unlesbar ist, liefe nie ab.
    mutating func dropUnreadable() { if !unreadable.isEmpty { unreadable = []; stamp = UUID() } }
    public static func == (a: Self, b: Self) -> Bool { a.all == b.all && a.unreadable == b.unreadable }

    /// Mehr Gespräche bleiben nicht, und für so viele Bytes lassen sie sich weiterführen. Lesen kann man auch die übrigen.
    public static let most = 200, mostWeight = 5_000_000
    /// Läufe von Check-ins entstehen von selbst und verdrängen deshalb nie ein anderes Gespräch: Je Check-in bleiben die letzten zehn, und sie
    /// haben ihren eigenen Platz.
    public static let mostRuns = 10, mostRunWeight = 2_000_000

    public subscript(id: UUID) -> Conversation? { all.first { $0.id == id } }

    fileprivate mutating func put(_ conversation: Conversation) {
        var list = all
        if let index = list.firstIndex(where: { $0.id == conversation.id }) { list[index] = conversation } else { list.append(conversation) }
        // Angeheftete bleiben immer.
        let loose = list.filter { !$0.isPinned }.sorted { $0.updated > $1.updated }, runs = loose.filter { $0.checkIn != nil }
        let old = loose.filter { $0.checkIn == nil }.dropFirst(max(0, Self.most - list.count { $0.isPinned && $0.checkIn == nil }))
        // Auch von gelöschten Check-ins bleiben zehn, zusammen aber nie mehr als von allen anderen Gesprächen.
        let oldRuns = Dictionary(grouping: runs, by: \.checkIn).values.flatMap { $0.dropFirst(Self.mostRuns) } + runs.dropFirst(Self.most)
        let gone = Set((old + oldRuns).map(\.id)).subtracting([conversation.id])
        if !gone.isEmpty { list.removeAll { gone.contains($0.id) } }
        // Die neuesten zuerst, das eben geführte immer.
        for (isRun, limit) in [(false, Self.mostWeight), (true, Self.mostRunWeight)] {
            var weight = (conversation.checkIn != nil) == isRun ? conversation.chat?.weight ?? 0 : 0
            for index in list.indices.sorted(by: { list[$0].updated > list[$1].updated }) where list[index].id != conversation.id && (list[index].checkIn != nil) == isRun {
                guard let chat = list[index].chat else { continue }
                weight += chat.weight
                if weight > limit { list[index].chat = nil }
            }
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
    /// So viele Gespräche liegen in der Datei, die diese Fassung nicht lesen kann.
    public var unreadable: Int { kept.unreadable.count }
    public mutating func removeUnreadable() { kept.dropUnreadable() }
    public var hasUnread: Bool { (kept.all + confidential.all).contains(where: \.isUnread) }
    public subscript(id: UUID) -> Conversation? { kept[id] ?? confidential[id] }
    /// Angeheftete oben, danach die neuesten.
    public var sorted: [Conversation] { (kept.all + confidential.all).sorted { ($0.isPinned ? 1 : 0, $0.updated) > ($1.isPinned ? 1 : 0, $1.updated) } }

    /// Der einzige Weg hinein. Wohin es kommt, entscheidet das Gespräch selbst, und es steht nie in beiden Listen.
    public mutating func put(_ new: Conversation) {
        var conversation = new
        for index in conversation.items.indices { conversation.items[index].parts = conversation.items[index].parts?.map(\.kept) }
        if conversation.isConfidential { kept.remove { $0.id == conversation.id }; confidential.put(conversation) }
        else { confidential.remove { $0.id == conversation.id }; kept.put(conversation) }
    }
    public mutating func change(_ id: UUID, _ change: (inout Conversation) -> Void) { kept.change(id, change); confidential.change(id, change) }
    public mutating func remove(_ id: UUID) { kept.remove { $0.id == id }; confidential.remove { $0.id == id } }
    public mutating func removeAll() { kept = ConversationList(); confidential = ConversationList() }
    /// Der neueste Lauf eines Check-ins.
    public func latestRun(of checkIn: UUID) -> Conversation? { kept.all.filter { $0.checkIn == checkIn }.max { $0.created < $1.created } }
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
            case .checkIns: conversation.checkIn != nil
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

    /// Eine Zeile der Liste ohne Suche. Die Läufe eines Check-ins stehen zusammen an der Stelle des neuesten, angeheftete für sich.
    public enum Row: Identifiable, Sendable {
        case talk(Conversation), runs([Conversation])
        public var id: UUID { switch self { case .talk(let talk): talk.id; case .runs(let runs): runs[0].checkIn ?? runs[0].id } }
        public var newest: Conversation { switch self { case .talk(let talk): talk; case .runs(let runs): runs[0] } }
    }
    public var grouped: [Row] {
        let all = rows.map(\.conversation), runs = Dictionary(grouping: all.filter { !$0.isPinned && $0.checkIn != nil }, by: \.checkIn)
        return all.compactMap { talk in
            guard !talk.isPinned, talk.checkIn != nil, let group = runs[talk.checkIn], group.count > 1 else { return .talk(talk) }
            return group[0].id == talk.id ? .runs(group) : nil
        }
    }

    /// Die Fundstelle, wenn eins der Wörter nicht schon im Titel steht: „… ein Brötchen mit Honig reicht.“
    public func excerpt(_ conversation: Conversation, _ typed: String) -> String? {
        let title = Self.folded(conversation.shownTitle)
        guard let word = typed.split(whereSeparator: \.isWhitespace).map(String.init).first(where: { !title.contains(Self.folded($0)) }) else { return nil }
        for item in conversation.items {
            let text = Memory.tidied(item.searched.replacingOccurrences(of: "**", with: ""))
            guard let place = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")) else { continue }
            // Höchstens 30 Zeichen davor und 60 danach, beides an einer Wortgrenze.
            let from = text.index(place.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
            let to = text.index(place.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
            let start = from == text.startIndex ? from : text[from..<place.lowerBound].firstIndex(of: " ").map { text.index(after: $0) } ?? place.lowerBound
            let end = to == text.endIndex ? to : text[place.upperBound..<to].lastIndex(of: " ") ?? to
            return (start == text.startIndex ? "" : "… ") + String(text[start..<end]) + (end == text.endIndex ? "" : " …")
        }
        return nil
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
    }
}
