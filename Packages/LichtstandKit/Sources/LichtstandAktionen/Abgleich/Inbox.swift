import Foundation
import LichtstandKit

/// Eine Änderung, die eine verbundene KI beim Server abgegeben hat. Alles daran ist fremder Text, bis `Inbox` und `ActionEngine` es geprüft haben.
public struct IncomingChange: Sendable, Equatable {
    let id: UUID, connection: UUID, actionID: String, arguments: JSONValue
    /// `as_of` der Übertragung, die die KI zuletzt aus dem Bereich gelesen hat, Zeichen für Zeichen. `nil`: Sie hat nichts gelesen.
    let base: String?
    let created: Date

    init?(_ value: JSONValue) {
        guard let id = value["id"]?.text.flatMap(UUID.init(uuidString:)), let connection = value["connection_id"]?.text.flatMap(UUID.init(uuidString:)),
              let action = value["action"]?.text, let created = value["created_at"]?.text.flatMap(Date.init(serverText:)) else { return nil }
        self.id = id; self.connection = connection; actionID = action; arguments = value["args"] ?? .null; self.created = created
        base = value["base"]?.text
    }
}

/// Was eine verbundene KI jetzt gerade ändern darf.
public struct ConnectionRights: Sendable, Equatable {
    public let areas: Set<ShareArea>
    /// Der Nutzer hat „Planänderungen ohne Nachfrage“ eingeschaltet.
    public let skipsAsking: Bool
    let seen: SentCopies
    init(areas: Set<ShareArea>, skipsAsking: Bool = false, seen: SentCopies = SentCopies()) { self.areas = areas; self.skipsAsking = skipsAsking; self.seen = seen }
    /// Für die Beispieldaten. Dort kommt nichts vom Server.
    public static let forDemo = ConnectionRights(areas: Set(ShareArea.changeable))
}

public extension ShareArea {
    /// Bereiche, in denen eine verbundene KI etwas ändern kann, wenn der Nutzer es erlaubt.
    static let changeable: [ShareArea] = allCases.filter { area in ActionCatalog.all.contains { $0.kind == .write && $0.channels.contains(.mcp) && $0.access == .area(area) } }
}

/// Was der Server über eine Änderung erfährt: ein Zustand und höchstens ein fester Grund, nie ein Inhalt.
public struct ChangeReport: Sendable, Equatable {
    public enum State: String, Sendable, CaseIterable { case applied, needsConfirmation = "needs_confirmation", rejected, undone }
    public enum Reason: String, Sendable, CaseIterable {
        case overlap, conflict, unknown, invalid, notShared = "not_shared", notFound = "not_found", tooOld = "too_old", `internal`, notAllowed = "not_allowed", expired, declined
        init(_ failure: ActionFailure) { self = Reason(rawValue: failure.code) ?? .internal }
    }
    let state: State, reason: Reason?

    init(_ state: State, _ reason: Reason? = nil) {
        self.state = state
        self.reason = switch state {
        case .applied: reason == .overlap ? reason : nil
        case .needsConfirmation: reason == .conflict ? reason : nil
        case .rejected: reason == .overlap ? nil : reason
        case .undone: nil
        }
    }
    /// `nil`: Die Zeile kam nicht vom Server, oder es steht noch nichts fest.
    init?(_ record: ChangeRecord) {
        guard let outside = record.outside, record.isByUser != true else { return nil }
        let reason = outside.reason.flatMap(Reason.init(rawValue:))
        switch record.state {
        case .running: return nil
        case .waiting: self.init(.needsConfirmation, reason)
        case .applied: self.init(.applied, reason)
        case .declined: self.init(.rejected, reason == .notAllowed ? reason : .declined)
        case .expired: self.init(.rejected, .expired)
        case .failed: self.init(.rejected, .internal)
        case .undone, .withdrawn: self.init(.undone)
        }
    }
}

/// Entscheidet, was mit einer Änderung von außen geschieht. Reine Funktion, ausgeführt wird in `ActionRunner`.
public enum Inbox {
    /// Nur dafür gilt „Planänderungen ohne Nachfrage“. Mahlzeiten und Rücknahmen fragen trotzdem.
    static let silent: Set<String> = ["create_plan", "change_plan", "save_routine", "set_plan_status"]

    public enum Decision: Sendable, Equatable {
        /// Steht schon im Verlauf: nichts tun, das Ergebnis noch einmal melden.
        case known
        case reject(ChangeReport.Reason)
        /// Die KI zieht ihren eigenen Vorschlag zurück, bevor jemand entschieden hat.
        case withdraw(UUID)
        /// Rücknahme von etwas, das hier nicht oder nicht mehr gilt. Das Gewünschte ist erreicht.
        case done
        /// Wartet auf den Nutzer. `isConflict`: Er hat daran inzwischen selbst etwas geändert.
        case ask(isConflict: Bool)
        case execute
        /// Das Ziel wird gerade erst fertig. Beim nächsten Abholen kommt es wieder.
        case later
    }

    static func decide(_ change: IncomingChange, rights: ConnectionRights?, log: [ChangeRecord], in context: EditContext) -> Decision {
        if log.contains(where: { $0.id == change.id }) { return .known }
        guard let rights, !rights.areas.isEmpty else { return .reject(.notAllowed) }
        let target = change.actionID == "undo_change" ? target(of: change, in: log) : nil
        if let area = area(of: change.actionID, target: target), !rights.areas.contains(area) { return .reject(.notAllowed) }
        guard context.now.timeIntervalSince(change.created) <= Double(ChangeRecord.waitingDays) * 86_400 else { return .reject(.expired) }
        if let target {
            switch target.state {
            case .waiting: return .withdraw(target.id)
            case .running: return .later
            case .declined, .failed, .expired, .undone, .withdrawn: return .done
            case .applied: break
            }
        }
        switch ActionEngine.plan(change.actionID, arguments(of: change, context), channel: .mcp, in: context) {
        case .failure(.conflict): return .ask(isConflict: true)
        case .failure(let failure): return .reject(ChangeReport.Reason(failure))
        case .success(let outcome):
            // Bei einer Rücknahme weiß schon `ActionEngine`, ob sie fragen muss. Den Grund erfährt die KI nicht: Er verriete etwas über Einträge, die sie nicht mehr sieht.
            let state = target == nil ? freshness(outcome, of: change, rights.seen, log, context) : .fresh
            let mayRun = !outcome.needsConfirmation || (rights.skipsAsking && silent.contains(change.actionID))
            return mayRun && state == .fresh ? .execute : .ask(isConflict: state == .changed)
        }
    }

    /// Der Bereich, dessen Recht eine Änderung braucht. Eine Rücknahme braucht das der ursprünglichen. `nil`: unbekannt.
    static func area(of actionID: String, target: ChangeRecord?) -> ShareArea? {
        switch ActionCatalog.find(actionID)?.access {
        case .area(let area): area
        case .originalChange: target.flatMap { $0.actionID == actionID ? nil : area(of: $0.actionID, target: nil) }
        default: nil
        }
    }

    /// Bereich, in dem eine Zeile aus dem Verlauf ihre Karte hat.
    public static func area(of record: ChangeRecord, in log: [ChangeRecord]) -> ShareArea? { area(of: record.actionID, target: record.target.flatMap { id in log.first { $0.id == id } }) }

    /// Nur eigene Änderungen derselben Verbindung.
    static func target(of change: IncomingChange, in log: [ChangeRecord]) -> ChangeRecord? {
        let own = log.filter { $0.source.isSame(as: .connection(id: change.connection, name: "")) }
        guard let text = change.arguments["change_id"]?.text, let id = try? ShortID.find(text, among: own.map(\.id), what: .change) else { return nil }
        return own.first { $0.id == id }
    }

    /// Fehlen Tag oder Uhrzeit, gilt der Zeitpunkt des Aufrufs: Das iPhone holt ihn vielleicht erst Tage später.
    static func arguments(of change: IncomingChange, _ context: EditContext) -> JSONValue {
        guard ["log_drink", "log_meal"].contains(change.actionID), var fields = change.arguments.fields else { return change.arguments }
        let created = min(change.created, context.now), day = DayKey(created, calendar: context.calendar).description
        if fields["date"] == nil { fields["date"] = .string(day) }
        // Nennt die KI einen früheren Tag ohne Uhrzeit, bleibt es beim Mittag wie sonst auch.
        if fields["time"] == nil, fields["date"]?.text == day { fields["time"] = .string(created.clock(context.calendar)) }
        return .object(fields)
    }

    // MARK: Hat der Nutzer es inzwischen geändert?

    /// `unknown`: Es würde etwas überschrieben, und niemand weiß, ob die KI den jetzigen Stand kannte.
    enum Freshness: Sendable, Equatable { case fresh, unknown, changed }

    private static func freshness(_ outcome: ActionOutcome, of change: IncomingChange, _ seen: SentCopies, _ log: [ChangeRecord], _ context: EditContext) -> Freshness {
        let source = ChangeRecord.Source.connection(id: change.connection, name: "")
        func read(_ area: ShareArea) -> SentCopies.Copy? { change.base.flatMap { seen.copy(area, asOf: $0) } }
        /// Wer an diesem Objekt zuletzt entschieden hat. `nil`: Daraus folgt nichts, dann zählt der Inhalt.
        func verdict(_ area: ShareArea, _ matches: (Edit) -> Bool) -> Freshness? {
            guard let last = log.filter({ $0.state == .applied && $0.edits.contains(where: matches) }).max(by: { $0.date < $1.date }) else { return nil }
            // „Rückgängig“ trägt die Herkunft der KI, ist aber die Entscheidung des Nutzers. Danach sieht alles aus wie vorher, also hilft kein Vergleich.
            if last.isByUser == true {
                guard change.base != nil else { return .changed }
                guard let copy = read(area) else { return .unknown }
                return last.date > copy.taken ? .changed : nil
            }
            // Der jetzige Stand stammt von derselben KI, sie kennt ihn also.
            return last.source.isSame(as: source) && last.edits.filter(matches).allSatisfy(context.data.isApplied) ? .fresh : nil
        }
        /// Hat der Nutzer etwas zurückgenommen, das diese KI neu angelegt hatte? Dasselbe noch einmal hätte eine neue Kennung, `verdict` fände es nicht.
        func verdictOnNew() -> Freshness {
            let undone = log.filter { record in
                record.isByUser == true && record.state == .applied && record.source.isSame(as: source)
                    && record.edits.contains { switch $0 { case .plan(_, nil), .routine(_, nil): true; default: false } }
            }
            guard let last = undone.map(\.date).max() else { return .fresh }
            guard change.base != nil else { return .changed }
            guard let copy = read(.training) else { return .unknown }
            return last > copy.taken ? .changed : .fresh
        }
        let states = outcome.edits.map { edit -> Freshness in
            switch edit {
            case .journal(let day, let tag, let before, let after):
                if let before, before.value == after?.value { return .fresh }
                if let decided = verdict(.journal, { if case .journal(let d, let t, _, _) = $0 { d == day && t == tag } else { false } }) { return decided }
                guard let before else { return .fresh }
                guard let copy = read(.journal) else { return .unknown }
                return before.updated > copy.taken ? .changed : .fresh
            case .routine(let before?, _):
                if let decided = verdict(.training, { if case .routine(_, let after?) = $0 { after.id == before.id } else { false } }) { return decided }
                return read(.training)?.freshness(before.id, SentCopies.mark(before)) ?? .unknown
            case .plan(let before?, _):
                let decided = verdict(.training, { if case .plan(_, let after?) = $0 { after.id == before.id } else { false } })
                // Einheiten tragen ihre eigene `revision`, und dass ein anderer Plan pausiert, steht im Vorschlag. Nach einem „Rückgängig“ passt die alte wieder.
                guard changesWhole(change, before) else { return decided ?? .fresh }
                return decided ?? read(.training)?.freshness(before.id, SentCopies.mark(before)) ?? .unknown
            case .plan(nil, _), .routine(nil, _): return verdictOnNew()
            default: return .fresh
            }
        }
        return states.contains(.changed) ? .changed : states.contains(.unknown) ? .unknown : .fresh
    }

    private static func changesWhole(_ change: IncomingChange, _ plan: TrainingPlan) -> Bool {
        switch change.actionID {
        case "set_plan_status": change.arguments["plan_id"]?.text.map { plan.id.uuidString.lowercased().hasPrefix($0.lowercased()) } ?? false
        case "change_plan": (change.arguments["edits"]?.items ?? []).contains { ["rename", "remove_week"].contains($0["type"]?.text) }
        default: false
        }
    }
}

/// Die letzten Übertragungen, an denen sich ablesen lässt, was eine KI gelesen haben kann. Nur für den Vergleich hier.
///
/// `as_of` nennt den Zeitpunkt der Messwerte und bleibt gleich, wenn der Nutzer nur selbst etwas einträgt. Deshalb steht hier dazu, wann die
/// eigenen Daten dieser Übertragung aufgenommen wurden. Zwei Übertragungen mit demselben Zeitpunkt unterscheidet ein Bruchteil einer Sekunde.
struct SentCopies: Codable, Sendable, Equatable {
    struct Copy: Codable, Sendable, Equatable {
        let asOf: String, taken: Date
        /// Kennzeichen der Pläne und Routinen darin.
        let marks: [String: String]
        /// Zeitpunkt der Messwerte und die wievielte Übertragung damit.
        fileprivate let values: String, number: Int
        fileprivate(set) var isConfirmed = false

        func freshness(_ id: UUID, _ mark: String) -> Inbox.Freshness { marks[id.uuidString].map { $0 == mark ? .fresh : .changed } ?? .unknown }
    }
    /// Nur hier hängt eine Entscheidung am gelesenen Stand.
    static let areas: Set<ShareArea> = [.training, .journal]
    static let limit = 30
    private(set) var copies: [String: [Copy]] = [:]

    func copy(_ area: ShareArea, asOf: String) -> Copy? { copies[area.rawValue]?.last { $0.asOf == asOf } }
    /// Was gerade auf dem Server liegt.
    func current(_ area: ShareArea) -> Copy? { copies[area.rawValue]?.last(where: \.isConfirmed) }

    /// Vor dem Senden, denn auch ohne Antwort kann es angekommen sein. Liefert den Zeitpunkt, der hinausgeht.
    mutating func add(_ area: ShareArea, values: String, taken: Date, marks: [UUID: String] = [:]) -> String {
        var list = copies[area.rawValue] ?? []
        let number = (list.filter { $0.values == values }.map(\.number).max() ?? -1) + 1
        var asOf = values
        // „2026-06-17T16:00:00+02:00“: Der Bruchteil steht hinter den Sekunden.
        if number > 0 { asOf.insert(contentsOf: String(format: ".%06d", number), at: asOf.index(asOf.startIndex, offsetBy: min(19, asOf.count))) }
        list.append(Copy(asOf: asOf, taken: taken, marks: Dictionary(uniqueKeysWithValues: marks.map { ($0.key.uuidString, $0.value) }), values: values, number: number))
        // Was auf dem Server liegt, bleibt bekannt, auch wenn danach vieles nicht ankam.
        while list.count > Self.limit, let oldest = list.indices.first(where: { $0 != list.lastIndex(where: \.isConfirmed) }) { list.remove(at: oldest) }
        copies[area.rawValue] = list
        return asOf
    }
    mutating func confirm(_ area: ShareArea, asOf: String) {
        if let i = copies[area.rawValue]?.lastIndex(where: { $0.asOf == asOf }) { copies[area.rawValue]?[i].isConfirmed = true }
    }

    static func marks(plans: [TrainingPlan], routines: [Routine]) -> [UUID: String] {
        Dictionary(plans.map { ($0.id, mark($0)) } + routines.map { ($0.id, mark($0)) }, uniquingKeysWith: { $1 })
    }
    /// Abgehakte Einheiten zählen nicht als Änderung am Plan.
    static func mark(_ plan: TrainingPlan) -> String { mark(encoding: plan.shareable.undoing(doneUnits: plan.doneUnits)) }
    static func mark(_ routine: Routine) -> String { mark(encoding: routine.shareable) }
    private static func mark(encoding value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)).map { String(Stable.hash(String(decoding: $0, as: UTF8.self)), radix: 16) } ?? ""
    }
}
