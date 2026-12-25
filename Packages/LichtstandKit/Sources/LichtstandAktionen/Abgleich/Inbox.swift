import Foundation
import LichtstandKit

/// Eine Änderung, die eine verbundene KI beim Server abgegeben hat. Alles daran ist fremder Text, bis `Inbox` und `ActionEngine` es geprüft haben.
public struct IncomingChange: Sendable, Equatable {
    let id: UUID, connection: UUID, actionID: String, arguments: JSONValue
    /// Stand der Werte, die die KI zuletzt aus dem Bereich gelesen hat. `nil`: Sie hat nichts gelesen.
    let base: Date?
    let created: Date

    init?(_ value: JSONValue) {
        guard let id = value["id"]?.text.flatMap(UUID.init(uuidString:)), let connection = value["connection_id"]?.text.flatMap(UUID.init(uuidString:)),
              let action = value["action"]?.text, let created = value["created_at"]?.text.flatMap(Date.init(serverText:)) else { return nil }
        self.id = id; self.connection = connection; actionID = action; arguments = value["args"] ?? .null; self.created = created
        base = value["base"]?.text.flatMap(Date.init(serverText:))
    }
}

/// Was eine verbundene KI jetzt gerade ändern darf.
public struct ConnectionRights: Sendable, Equatable {
    public let areas: Set<ShareArea>
    /// Der Nutzer hat „Planänderungen ohne Nachfrage“ eingeschaltet.
    public let skipsAsking: Bool
    let seen: SeenObjects
    init(areas: Set<ShareArea>, skipsAsking: Bool = false, seen: SeenObjects = SeenObjects()) { self.areas = areas; self.skipsAsking = skipsAsking; self.seen = seen }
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

    private static func freshness(_ outcome: ActionOutcome, of change: IncomingChange, _ seen: SeenObjects, _ log: [ChangeRecord], _ context: EditContext) -> Freshness {
        let source = ChangeRecord.Source.connection(id: change.connection, name: "")
        /// Der jetzige Stand stammt von derselben KI, sie kennt ihn also.
        func isOwn(_ matches: (Edit) -> Bool) -> Bool {
            guard let last = log.filter({ $0.state == .applied && $0.edits.contains(where: matches) }).max(by: { $0.date < $1.date }), last.source.isSame(as: source) else { return false }
            return last.edits.filter(matches).allSatisfy(context.data.isApplied)
        }
        let states = outcome.edits.map { edit -> Freshness in
            switch edit {
            case .journal(let day, let tag, let before?, let after):
                if before.value == after?.value || isOwn({ if case .journal(let d, let t, _, _) = $0 { d == day && t == tag } else { false } }) { return .fresh }
                guard let base = change.base else { return .unknown }
                return before.updated > base ? .changed : .fresh
            case .routine(let before?, _):
                if isOwn({ if case .routine(_, let after?) = $0 { after.id == before.id } else { false } }) { return .fresh }
                return seen.freshness(before.id, SeenObjects.mark(before), base: change.base)
            case .plan(let before?, _):
                // Einheiten tragen ihre eigene `revision`, und dass ein anderer Plan pausiert, steht im Vorschlag.
                guard changesWhole(change, before) else { return .fresh }
                if isOwn({ if case .plan(_, let after?) = $0 { after.id == before.id } else { false } }) { return .fresh }
                return seen.freshness(before.id, SeenObjects.mark(before), base: change.base)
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

/// Welche Fassung jedes Plans und jeder Routine zuletzt auf dem Server lag und seit wann. Nur Kennzeichen für den Vergleich hier, sie gehen nie hinaus.
struct SeenObjects: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        var mark: String, since: Date
        /// Davor lag dort eine andere Fassung. Dann reicht derselbe Zeitpunkt nicht als Beweis, dass die KI diese kennt.
        var isReplacement: Bool
    }
    private(set) var entries: [String: Entry] = [:]

    /// Nach jeder gelungenen Übertragung von Training und Plänen. `asOf`: der Zeitpunkt, der dabei stand.
    mutating func note(_ marks: [UUID: String], asOf: Date) {
        var next: [String: Entry] = [:]
        for (id, mark) in marks {
            let key = id.uuidString, old = entries[key]
            if let old, old.mark == mark { next[key] = old } else { next[key] = Entry(mark: mark, since: asOf, isReplacement: old != nil) }
        }
        entries = next
    }

    func freshness(_ id: UUID, _ mark: String, base: Date?) -> Inbox.Freshness {
        guard let entry = entries[id.uuidString], let base else { return .unknown }
        // Der Server nennt den Zeitpunkt ohne Bruchteile, hier kann er welche haben.
        let read = base.timeIntervalSince1970.rounded(.down), since = entry.since.timeIntervalSince1970.rounded(.down)
        return entry.mark == mark && (entry.isReplacement ? read > since : read >= since) ? .fresh : .changed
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
