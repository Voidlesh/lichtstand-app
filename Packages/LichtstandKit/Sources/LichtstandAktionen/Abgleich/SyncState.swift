import Foundation
import LichtstandKit

/// Was dieses iPhone über die Kopie auf dem Server weiß: Zustimmung, Freigaben und Verbindungen. Gilt nur zusammen mit der Anmeldung,
/// für die es gegeben wurde. Verlangte Löschungen stehen nicht hier, sondern in `Removals`.
/// Enthält keine Werte. `Area.sent` ist ein Kennzeichen nur für den Vergleich hier und geht nie hinaus.
public struct SyncState: Codable, Sendable, Equatable {
    public struct Area: Codable, Sendable, Equatable {
        /// `ended`: Der Server hat die Freigabe beendet. Erst der Nutzer schaltet sie wieder ein.
        public enum Phase: String, Codable, Sendable { case on, ended }
        public var phase = Phase.on
        /// Nummer dieser Freigabe vom Server. Sie wird einmal am Anfang geholt und nie still erneuert.
        var sharing: Int?
        var sent: String?, sentAt: Date?
        /// Inhalt, den der Server nicht genommen hat, und warum. Derselbe geht nicht noch einmal hinaus.
        var refused: String?, refusal: String?
        public var problem: ServerProblem? { refusal.flatMap(ServerProblem.Code.init(rawValue:)).map { ServerProblem($0) } }
        init() {}
    }
    /// Die Anmeldung, zu der alles hier gehört. `nil`: noch keiner zugeordnet, dann ist auch nichts erlaubt.
    var signIn: String?
    /// Zustimmung zur Kopie auf dem Server. Unabhängig von der für den Assistenten mit Claude.
    public internal(set) var hasConsent = false
    public private(set) var areas: [String: Area] = [:]
    /// Letzter bekannter Stand, auch ohne Netz sichtbar. `nil`: noch nie geladen.
    public internal(set) var connections: [AIConnection]?
    /// Diese Anmeldung gab es schon, bevor es diesen Stand gab, etwa nach dem Löschen und Neuladen der App. Dann liegt dort vielleicht noch
    /// eine Kopie, von der dieses iPhone nichts mehr weiß.
    public internal(set) var mayHoldOldCopy = false
    /// Mit dieser Anmeldung war schon einmal eine eigene KI eingerichtet (`ServerToken.hadCopy`). Ohne das kann dort nichts liegen, und die App warnt nicht davor.
    var wasSetUp = true
    /// Ein Erlauben ging hinaus, und seitdem nannte der Server die Verbindungen nicht. Bis dahin sagt niemand „nicht verbunden“, auch nach einem Neustart.
    var isApprovalOpen = false
    /// Was eine KI gelesen haben kann.
    var seen = SentCopies()

    public init() {}
    init(signIn: String, connections: [AIConnection]? = nil, mayHoldOldCopy: Bool = false) { self.signIn = signIn; self.connections = connections; self.mayHoldOldCopy = mayHoldOldCopy }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        signIn = try c.decodeIfPresent(String.self, forKey: .signIn)
        hasConsent = try c.decodeIfPresent(Bool.self, forKey: .hasConsent) ?? false
        areas = try c.decodeIfPresent([String: Area].self, forKey: .areas) ?? [:]
        connections = try? c.decodeIfPresent([AIConnection].self, forKey: .connections)
        mayHoldOldCopy = try c.decodeIfPresent(Bool.self, forKey: .mayHoldOldCopy) ?? false
        wasSetUp = try c.decodeIfPresent(Bool.self, forKey: .wasSetUp) ?? true
        isApprovalOpen = try c.decodeIfPresent(Bool.self, forKey: .isApprovalOpen) ?? false
        seen = (try? c.decodeIfPresent(SentCopies.self, forKey: .seen)) ?? SentCopies()
    }

    public internal(set) subscript(area: ShareArea) -> Area? { get { areas[area.rawValue] } set { areas[area.rawValue] = newValue } }
    /// Freigegeben, in der Reihenfolge der Oberfläche.
    public var shared: [ShareArea] { ShareArea.allCases.filter { self[$0]?.phase == .on } }
    /// Letzte vom Server bestätigte Übertragung.
    public var lastSent: Date? { ShareArea.allCases.compactMap { self[$0]?.sentAt }.max() }
    /// Bereiche, die freigegeben sind, aber noch nie angekommen.
    public var isWaitingForFirst: Bool { shared.contains { self[$0]?.sentAt == nil } }
    /// Es liegt etwas auf dem Server oder könnte dort liegen.
    var hasCopy: Bool { !shared.isEmpty || connections?.isEmpty == false }

    /// Kennzeichen des Inhalts ohne den Zeitpunkt der Rechnung.
    static func mark(_ data: JSONValue) -> String {
        guard var fields = data.fields else { return "" }
        fields["as_of"] = nil
        let text = String(decoding: JSONValue.object(fields).encoded(), as: UTF8.self)
        return String(format: "%016llx", Stable.hash(text))
    }
    /// So alt darf der Zeitpunkt auf dem Server ohne neue Werte höchstens werden.
    static let longestSilence: TimeInterval = 6 * 3600

    /// `undone`: Was der Nutzer dort zurückgenommen hat. Der Inhalt ist dann vielleicht wieder der alte, doch erst an einer neuen Übertragung
    /// lässt sich erkennen, dass eine KI danach gelesen hat.
    func needsUpload(_ area: ShareArea, _ mark: String, now: Date, undone: Set<UUID> = []) -> Bool {
        guard let entry = self[area], entry.phase == .on, entry.refused != mark else { return false }
        guard entry.sent == mark, let at = entry.sentAt else { return true }
        if !undone.isSubset(of: seen.current(area)?.undone ?? []) { return true }
        return now.timeIntervalSince(at) >= Self.longestSilence || at > now
    }
}

public extension ShareArea {
    /// Name in der App.
    var title: String {
        switch self {
        case .sleep: "Schlaf"
        case .recovery: "Erholung"
        case .load: "Belastung"
        case .stress: "Stress und Energie"
        case .vitals: "Vitalwerte"
        case .training: "Training und Pläne"
        case .nutrition: "Ernährung"
        case .journal: "Journal"
        case .body: "Biologisches Alter"
        }
    }
    /// Was darin steht, in einer Zeile.
    var content: String {
        switch self {
        case .sleep: "Schlafwert, Dauer, Phasen, Zeiten im Bett und Nickerchen"
        case .recovery: "Erholungswert, Herzfrequenzvariabilität und Ruhepuls"
        case .load: "Tagesbelastung, Ziel, Herzzonen, Schritte und aktive Kalorien"
        case .stress: "Stress im Tagesverlauf und deine Energie"
        case .vitals: "Atemfrequenz, Sauerstoff, Temperatur, VO₂max, Gewicht und Körperfett"
        case .training: "Trainings, Pläne, Routinen und Kraftwerte"
        case .nutrition: "Mahlzeiten, Nährwerte, Wasser, Koffein und deine Ziele"
        case .journal: "Einträge und ihre Wirkung auf Schlaf und Herzfrequenzvariabilität"
        case .body: "Biologisches Alter, dein Alter in Jahren und die Werte dahinter"
        }
    }
    /// Beispielfrage, die sich allein mit diesem Bereich beantworten lässt.
    var question: String {
        switch self {
        case .sleep: "Wie habe ich diese Woche geschlafen?"
        case .recovery: "Wie gut bin ich heute erholt?"
        case .load: "Wie hoch war meine Belastung diese Woche?"
        case .stress: "Wie gestresst war ich heute?"
        case .vitals: "Wie haben sich meine Vitalwerte entwickelt?"
        case .training: "Was habe ich zuletzt trainiert?"
        case .nutrition: "Was habe ich heute gegessen?"
        case .journal: "Was habe ich diese Woche ins Journal eingetragen?"
        case .body: "Wie hoch ist mein biologisches Alter?"
        }
    }
    /// Was man vor dem Einschalten wissen muss.
    var caution: String? {
        switch self {
        case .journal: "Enthält auch Einträge wie Schmerzen oder Alkohol. Eigene Einträge nur, wenn du sie einzeln freigibst."
        case .body: "Daraus lässt sich grob ablesen, ob du rauchst und wie viel Alkohol du trinkst."
        default: nil
        }
    }
}

/// Eine verbundene KI, wie der Server sie nennt.
public struct AIConnection: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    let clientID: String
    public var areas: [ShareArea]
    /// Wo sie laut Server ändern darf.
    var writeAreas: [ShareArea]
    /// Hier schon entzogen, der Server hat es noch nicht bestätigt.
    var withdrawn: [ShareArea] = []
    /// „Planänderungen ohne Nachfrage“. Weiß nur dieses iPhone, und es endet mit der Verbindung.
    public internal(set) var skipsAsking = false
    public let created: Date, lastUsed: Date?
    public let who: AIService

    /// Wo sie jetzt ändern darf.
    public var mayChange: [ShareArea] { writeAreas.filter { !withdrawn.contains($0) } }
    /// Ein Recht ist hier schon weg, und der Server weiß es noch nicht.
    public var isWaitingForServer: Bool { withdrawn.contains(where: writeAreas.contains) }

    init?(_ value: JSONValue) {
        guard let id = value["id"]?.text?.lowercased(), UUID(uuidString: id) != nil, let client = value["client_id"]?.text, UUID(uuidString: client) != nil,
              let created = value["created_at"]?.text.flatMap(Date.init(serverText:)) else { return nil }
        self.id = id; clientID = client.lowercased(); self.created = created; lastUsed = value["last_used"]?.text.flatMap(Date.init(serverText:))
        let names = Set((value["areas"]?.items ?? []).compactMap(\.text))
        areas = ShareArea.allCases.filter { names.contains($0.rawValue) }
        let writable = Set((value["write_areas"]?.items ?? []).compactMap(\.text))
        writeAreas = ShareArea.changeable.filter { writable.contains($0.rawValue) && names.contains($0.rawValue) }
        who = AIService(value)
    }

    /// Ein Stand aus der Zeit vor dem Ändern kennt die neuen Felder nicht.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); clientID = try c.decode(String.self, forKey: .clientID)
        areas = try c.decode([ShareArea].self, forKey: .areas)
        writeAreas = try c.decodeIfPresent([ShareArea].self, forKey: .writeAreas) ?? []
        withdrawn = try c.decodeIfPresent([ShareArea].self, forKey: .withdrawn) ?? []
        skipsAsking = try c.decodeIfPresent(Bool.self, forKey: .skipsAsking) ?? false
        created = try c.decode(Date.self, forKey: .created); lastUsed = try c.decodeIfPresent(Date.self, forKey: .lastUsed)
        who = try c.decode(AIService.self, forKey: .who)
    }

    /// Was nur dieses iPhone weiß, übersteht eine neue Liste vom Server.
    mutating func keep(from old: AIConnection?) {
        guard let old, old.created == created else { return }
        skipsAsking = old.skipsAsking; withdrawn = old.withdrawn.filter(writeAreas.contains)
    }
}

/// Wer zugreifen möchte. Der Dienst folgt aus der geprüften Adresse, den Namen hat sich die KI selbst gegeben.
public struct AIService: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case claude, chatgpt, computer }
    public let kind: Kind
    /// „claude.ai“, ohne Pfad.
    public let host: String
    /// Selbst gewählter Name, höchstens 40 sichtbare Zeichen. `nil`, wenn er fehlt.
    public let calledItself: String?

    init(_ value: JSONValue) {
        let address = value["address"]?.text.flatMap(URLComponents.init(string:))
        host = String((address?.host ?? "").prefix(60))
        // Nur Name und Adresse zusammen. Passt etwas nicht, ist es ein unbekanntes Programm.
        kind = switch (value["label"]?.text, address?.scheme, host) {
        case ("Claude", "https", "claude.ai"): .claude
        case ("ChatGPT", "https", "chatgpt.com"): .chatgpt
        default: .computer
        }
        let hidden = CharacterSet.controlCharacters.union(.illegalCharacters).union(.newlines)
        let visible = (value["client_name"]?.text ?? "").unicodeScalars.filter { !hidden.contains($0) && $0.properties.generalCategory != .format }
        let name = String(String.UnicodeScalarView(visible))
            .trimmingCharacters(in: .whitespaces)
        calledItself = name.isEmpty ? nil : String(name.prefix(40))
    }

    public var title: String { switch kind { case .claude: "Claude"; case .chatgpt: "ChatGPT"; case .computer: "Programm auf einem Computer" } }
    /// Für eine Verbindung, die es nicht mehr gibt.
    static let unknownName = "Eigene KI"
    public var request: String { kind == .computer ? "Ein Programm auf einem Computer möchte zugreifen" : "\(title) möchte zugreifen" }
}

/// Sätze zum Alter der Kopie. Nie mehr versprechen, als iOS hergibt.
public enum SyncText {
    public static let schedule = "Deine KI sieht den Stand der letzten Übertragung. Übertragen wird, wenn Lichtstand offen ist, und ab und zu im Hintergrund. Wann genau, entscheidet iOS."
    public static let neverShared = "Laborwerte, Zyklus, Blutdruck und Blutzucker gibt Lichtstand nie frei."
    public static let expiry = "Die Werte dort verschwinden, wenn 30\u{A0}Tage lang nichts übertragen wurde."
    /// Nach einem Satz, der das Löschen ankündigt.
    public static let expiryOtherwise = "Gelingt das nicht, verschwinden die Werte dort, wenn 30\u{A0}Tage lang nichts übertragen wurde."

    /// So lange behält der Server Werte nach der letzten Übertragung höchstens: 30 Tage, gelöscht wird im Nachtlauf danach.
    static let keepingTime: TimeInterval = 31 * 86_400

    /// Was nach dem Verlust der Anmeldung gilt. Verbundene Programme hängen auf dem Server nicht an ihr, sie lesen weiter.
    public static func leftover(_ leftover: Removals.Leftover, calendar: Calendar = .current) -> String {
        guard let until = leftover.until else {
            return "Dein Zugang auf dem Server ließ sich nicht mehr löschen: Dieses iPhone ist dort nicht mehr angemeldet. Er verschwindet, wenn er 180\u{A0}Tage nicht benutzt wurde."
        }
        if leftover.isUnsure {
            return "Ob von früher noch eine Kopie deiner Werte auf dem Server liegt, kann Lichtstand nicht mehr prüfen: Dieses iPhone ist dort nicht mehr angemeldet. Falls ja, kann eine verbundene KI sie weiter lesen, bis sie verschwindet, spätestens am \(date(until, calendar)). Entferne Lichtstand deshalb auch in deiner KI."
        }
        return "\(leftover.wasPromised ? "Das Löschen auf dem Server ging nicht mehr" : "Deine frühere Kopie auf dem Server lässt sich von hier nicht mehr löschen"): Dieses iPhone ist dort nicht mehr angemeldet. \(reading(until: until, calendar: calendar))"
    }
    /// Vorher, solange die Anmeldung nur abgelaufen ist.
    public static func expired(_ state: SyncState, now: Date, calendar: Calendar = .current) -> String {
        "Trennen und Löschen gehen von hier nicht mehr. \(reading(until: (state.lastSent ?? now).addingTimeInterval(keepingTime), calendar: calendar))"
    }
    private static func reading(until: Date, calendar: Calendar) -> String {
        "Eine verbundene KI kann die Werte dort weiter lesen, bis sie verschwinden, spätestens am \(date(until, calendar)). Entferne Lichtstand deshalb auch in deiner KI."
    }
    static func date(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d.%02d.%d", c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }

    public struct Freshness: Equatable, Sendable { public let text: String, hint: String?, isOld: Bool }

    /// `nil` ohne freigegebenen Bereich: Mit einem Bereich geht hier auch seine Zeit, „Noch nichts übertragen“ wäre dann falsch.
    public static func freshness(of state: SyncState, now: Date, today: DayKey, calendar: Calendar = .current) -> Freshness? {
        state.shared.isEmpty ? nil : freshness(state.lastSent, now: now, today: today, calendar: calendar)
    }
    /// `today`: der Tag, den die App gerade zeigt, damit alle Seiten gleichzeitig wechseln.
    static func freshness(_ last: Date?, now: Date, today: DayKey, calendar: Calendar = .current) -> Freshness {
        guard let last else { return Freshness(text: "Noch nichts übertragen", hint: nil, isOld: false) }
        let hours = now.timeIntervalSince(last) / 3600
        guard hours >= 24 else { return Freshness(text: moment(last, today: today, calendar: calendar), hint: nil, isOld: false) }
        let days = Int(hours / 24)
        return Freshness(text: days == 1 ? "vor 1\u{A0}Tag" : "vor \(days)\u{A0}Tagen", hint: "Öffne Lichtstand öfter, damit deine KI neue Werte bekommt.", isOld: true)
    }

    /// „heute, 14:38 Uhr“, „gestern, 09:05 Uhr“ oder „12.06.2026“.
    public static func moment(_ date: Date, today: DayKey, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let time = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) + "\u{A0}Uhr"
        switch today.number - DayKey(date, calendar: calendar).number {
        case ...0: return "heute, \(time)"
        case 1: return "gestern, \(time)"
        default: return self.date(date, calendar)
        }
    }
}
