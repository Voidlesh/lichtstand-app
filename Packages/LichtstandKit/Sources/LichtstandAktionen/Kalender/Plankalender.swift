import Foundation
import LichtstandKit

// Geplante Trainings im Kalender „Lichtstand“, nur in diese Richtung. Er landet je nach Einstellung in iCloud und auf anderen Geräten,
// deshalb stehen hier nur Tag, Titel und Dauer. Welchen Kalender die App anfassen darf, sagt allein die gespeicherte Kennung.

/// Ein geplantes Training, wie es im Kalender steht: ganztägig, denn ein Plan kennt keine Uhrzeit.
public struct PlanEntry: Sendable, Equatable {
    public let unit: UUID, day: DayKey, title: String
    var isDone = false
    /// So weit voraus wird eingetragen. Weiter reicht kein Plan.
    static let daysAhead = 3 * 365
    /// So weit zurück sucht die App den Eintrag einer verpassten Einheit, die auf einen späteren Tag gerückt ist.
    static let daysBack = 28

    /// Der laufende Plan ab heute. Vergangenes bleibt stehen, wie es war.
    static func all(_ plans: [TrainingPlan], from today: DayKey) -> [PlanEntry] {
        guard let plan = plans.first(where: { $0.status == .active }) else { return [] }
        var seen: Set<UUID> = [], found: [PlanEntry] = []
        for (index, week) in plan.weeks.enumerated() {
            for unit in week where (1...7).contains(unit.weekday) {
                let day = plan.start.adding(index * 7 + unit.weekday - 1), ahead = day.number - today.number
                guard ahead >= 0, ahead <= daysAhead, seen.insert(unit.id).inserted else { continue }
                found.append(PlanEntry(unit: unit.id, day: day, title: name(unit), isDone: unit.isDone))
            }
        }
        return found
    }

    /// Nennt der eigene Name etwas Geschütztes, steht nur die Art da.
    private static func name(_ unit: PlannedWorkout) -> String {
        let isHidden = PrivateWords.hide(text: unit.title) || PrivateWords.hide(memory: unit.title)
        let title = isHidden ? unit.kind.name : Format.outgoing(unit.title) ?? unit.kind.name
        return unit.targetMinutes > 0 ? "\(title), \(unit.targetMinutes) Minuten" : title
    }

    /// Woran die App ihren Eintrag wiedererkennt. Steht zweimal da, weil manche Kalenderdienste das Linkfeld nicht behalten.
    public var link: String { Self.scheme + unit.uuidString }
    public var note: String { "Aus deinem Trainingsplan in Lichtstand. Was du hier änderst, überschreibt die App.\n\(Self.label)\(unit.uuidString)" }
    private static let scheme = "lichtstand-plan:", label = "Kennung: "

    public static func unit(link: String?, note: String?) -> UUID? {
        if let link, link.hasPrefix(scheme), let unit = UUID(uuidString: String(link.dropFirst(scheme.count))) { return unit }
        guard let note, let place = note.range(of: label, options: .backwards) else { return nil }
        return UUID(uuidString: String(note[place.upperBound...].prefix(36)))
    }
}

public extension DayKey {
    /// Letzter Tag eines ganztägigen Eintrags. Der endet je nach Kalenderdienst um 23:59 Uhr, um Mitternacht danach oder an seinem Beginn.
    init(lastOf start: Date, _ end: Date, calendar: Calendar = .current) { self.init(end > start ? end.addingTimeInterval(-1) : end, calendar: calendar) }
}

/// Was im eigenen Kalender steht.
public struct StoredEntry: Sendable, Equatable {
    /// `unit` fehlt bei allem, was nicht von der App stammt. Das fasst sie nie an.
    let id: String, unit: UUID?, day: DayKey, title: String
    /// Genau ein ganzer Tag, ohne Wiederholung.
    let isPlain: Bool
    public init(id: String, unit: UUID?, day: DayKey, title: String, isPlain: Bool) { self.id = id; self.unit = unit; self.day = day; self.title = title; self.isPlain = isPlain }
}

/// Was zu tun ist, damit der Kalender dem Plan gleicht. Zweimal hintereinander gerechnet, ist es beim zweiten Mal leer.
public struct CalendarSteps: Sendable, Equatable {
    public struct Change: Sendable, Equatable { public let id: String, entry: PlanEntry }
    public private(set) var new: [PlanEntry] = [], changed: [Change] = [], gone: [String] = []
    public var isEmpty: Bool { new.isEmpty && changed.isEmpty && gone.isEmpty }

    init(_ wanted: [PlanEntry], stored: [StoredEntry]) {
        var seen: Set<String> = []
        // Eine Wiederholung erscheint mehrfach unter derselben Kennung.
        let once = stored.filter { seen.insert($0.id).inserted }
        var own: [UUID: [StoredEntry]] = [:]
        for entry in once { if let unit = entry.unit { own[unit, default: []].append(entry) } }
        let others = once.filter { $0.unit == nil }
        for entry in wanted {
            let found = (own.removeValue(forKey: entry.unit) ?? []).sorted { $0.id < $1.id }
            guard let kept = found.first(where: { $0.shows(entry) }) ?? found.first else {
                // Hat ein Kalenderdienst beide Kennungen entfernt, steht der Eintrag trotzdem schon da.
                if !others.contains(where: { $0.shows(entry) }) { new.append(entry) }
                continue
            }
            if !kept.shows(entry) { changed.append(Change(id: kept.id, entry: entry)) }
            // Doppelt nach einem Abbruch.
            gone += found.filter { $0.id != kept.id }.map(\.id)
        }
        gone += own.values.flatMap { $0 }.map(\.id)
        gone.sort()
    }
}
private extension StoredEntry {
    func shows(_ entry: PlanEntry) -> Bool { isPlain && day == entry.day && title == entry.title }
}

/// Was beim Löschen des Kalenders verschwindet.
public struct CalendarContents: Sendable, Equatable {
    public let planned: Int, others: Int
    public init(planned: Int, others: Int) { self.planned = planned; self.others = others }

    /// Steht in der Rückfrage.
    public var text: String {
        if planned == 0, others == 0 { return "Im Kalender „Lichtstand“ steht gerade nichts. Dein Plan in Lichtstand bleibt." }
        let own = planned == 0 ? nil : planned == 1 ? "ein Training" : "\(planned)\u{A0}Trainings"
        let foreign = others == 0 ? nil : others == 1 ? "ein Eintrag, der nicht von Lichtstand stammt" : "\(others)\u{A0}Einträge, die nicht von Lichtstand stammen"
        let gone = [own, foreign].compactMap { $0 }.joined(separator: " und ")
        return "Löschst du den Kalender, \(planned + others == 1 ? "verschwindet" : "verschwinden") \(gone). Das gilt auch für andere Geräte, auf denen du ihn siehst, und lässt sich nicht rückgängig machen. Dein Plan in Lichtstand bleibt."
    }
}

// MARK: Ablauf

/// Zugang zum Kalender des iPhones für geplante Trainings. Führt nur aus, entschieden wird in `PlanCalendar`.
@MainActor
public protocol PlanCalendarStore: AnyObject {
    var access: CalendarAccess { get }
    func hasCalendar(_ id: String) -> Bool
    /// Vergisst alles Zwischengespeicherte. Danach zeigt jeder Blick, was wirklich da ist.
    func reload()
    /// Legt den Kalender „Lichtstand“ an und liefert seine Kennung. `remember` bekommt sie, bevor etwas gesichert wird. Wirft das, entsteht keiner.
    func createCalendar(_ remember: (String) throws -> Void) throws -> String
    /// Alles darin ab `from`, auch Fremdes.
    func entries(in id: String, from: Date) throws -> [StoredEntry]
    /// Alles oder nichts.
    func apply(_ steps: CalendarSteps, in id: String) throws
    func contents(of id: String) -> CalendarContents
    func deleteCalendar(_ id: String) throws
}

/// Kennung des Kalenders, den diese App angelegt hat, und ob sie dort einträgt.
public struct PlanCalendarRecord: Codable, Sendable, Equatable {
    /// `waits`: Was im Kalender steht, stammt aus Plänen, die der App fehlen. Es bleibt, bis wieder ein Plan läuft.
    public var calendar: String?, isOn = false, waits = false
    public init(calendar: String? = nil, isOn: Bool = false, waits: Bool = false) { self.calendar = calendar; self.isOn = isOn; self.waits = waits }
}

@MainActor
public protocol PlanCalendarMemory: AnyObject {
    /// `nil`: noch nie gesichert. Wirft, wenn es gerade nicht lesbar ist.
    func load() throws -> PlanCalendarRecord?
    func save(_ record: PlanCalendarRecord) throws
}

/// Hält den Kalender „Lichtstand“ gleich mit dem laufenden Plan. Löscht und ändert nur in dem Kalender, dessen Kennung gespeichert ist.
@MainActor
public final class PlanCalendar {
    public enum State: Sendable, Equatable {
        /// Der Stand ist gerade nicht lesbar, zum Beispiel vor dem ersten Entsperren.
        case unknown
        case off
        /// Aus, aber der Kalender steht noch da.
        case left
        case on
        /// An, aber iOS erlaubt den Zugriff nicht mehr.
        case noPermission
        /// An, aber iOS hat (wieder) noch nicht gefragt, zum Beispiel nach dem Zurücksetzen der Datenschutzeinstellungen.
        case notAsked
        /// An, aber den Kalender gibt es auf dem iPhone nicht mehr.
        case missing
    }
    public private(set) var state = State.unknown
    /// Warum das Letzte nicht ging.
    public private(set) var problem: String?
    /// Nach jedem Schritt.
    public var onChange: @MainActor () -> Void = {}

    private let store: any PlanCalendarStore, memory: any PlanCalendarMemory
    private let clock: @MainActor () -> Date, calendar: @MainActor () -> Calendar
    private var record: PlanCalendarRecord?
    /// Dieselben Schritte wie eben: Der Kalenderdienst behält etwas nicht so, wie es eingetragen wurde.
    private var last: (steps: CalendarSteps, count: Int)?
    private static let mostRepeats = 3
    /// Was zuletzt nicht zu sichern war. Meldet iOS danach nur die eigene Arbeit, bleibt es dabei.
    private var refused: CalendarSteps?
    /// Unvollständig Gelesenes zählt einmal je Start. Danach stammt jede Änderung am Plan vom Nutzer.
    private var hasSeenLoss = false
    /// Alles gelöscht: Eingetragen wird erst wieder nach dem Einschalten, auch wenn sich das nicht sichern ließ.
    private var isForgotten = false

    public init(store: any PlanCalendarStore, memory: any PlanCalendarMemory, clock: @escaping @MainActor () -> Date = { Date() }, calendar: @escaping @MainActor () -> Calendar = { .current }) {
        self.store = store; self.memory = memory; self.clock = clock; self.calendar = calendar
    }

    /// Kennung des eigenen Kalenders, auch wenn gerade nichts eingetragen wird.
    public var ownCalendar: String? { record?.calendar }
    /// Die Einträge stammen aus Plänen, die der App fehlen, und bleiben deshalb stehen.
    public var isWaiting: Bool { state == .on && record?.waits == true }

    /// Liest den Stand neu, trägt aber nichts ein.
    public func check() {
        if record == nil { record = try? memory.load() ?? PlanCalendarRecord() }
        if isForgotten { record?.isOn = false; record?.waits = false }
        guard let record else { state = .unknown; onChange(); return }
        let exists = store.access == .granted && record.calendar.map(store.hasCalendar) == true
        state = switch (record.isOn, store.access, exists) {
        case (true, .notAsked, _): .notAsked
        case (true, .denied, _): .noPermission
        case (true, .granted, false): .missing
        case (true, .granted, true): .on
        case (false, _, true): .left
        case (false, _, false): .off
        }
        onChange()
    }

    /// Trägt ein, was fehlt oder anders ist. `plans` ist `nil`, solange die eigenen Pläne nicht zu sehen sind, zum Beispiel mit Beispieldaten.
    /// `isReport`: Der Anlass ist nur eine Meldung des Kalenders. Die kann auch von `reload()` oder dem eigenen Schreiben kommen, sonst liefe der
    /// Abgleich im Kreis. Fehlt noch genau dasselbe wie beim letzten Fehler, geschieht deshalb nichts.
    public func sync(_ plans: OwnPlans?, isReport: Bool = false) {
        check()
        guard let plans, mayWrite(plans), state == .on, let id = record?.calendar else { return }
        let calendar = calendar(), today = DayKey(clock(), calendar: calendar)
        let wanted = PlanEntry.all(plans.all, from: today), missed = Set(wanted.filter { !$0.isDone }.map(\.unit))
        func missing() throws -> CalendarSteps {
            // Vergangenes bleibt, außer eine verpasste Einheit steht jetzt an einem späteren Tag.
            let stored = try store.entries(in: id, from: today.adding(-PlanEntry.daysBack).start(calendar)).filter { entry in entry.day >= today || entry.unit.map(missed.contains) == true }
            return CalendarSteps(wanted, stored: stored)
        }
        /// Der Kalender hat genau das schon mehrmals nicht behalten.
        func isHopeless(_ steps: CalendarSteps) -> Bool {
            guard let last, last.steps == steps, last.count >= Self.mostRepeats else { return false }
            problem = "Dein Kalender behält die Trainings nicht so, wie Lichtstand sie einträgt."; onChange()
            return true
        }
        do {
            var steps = try missing()
            if !steps.isEmpty {
                // Vor dem frischen Blick, denn schon der kann die nächste Meldung auslösen.
                if isHopeless(steps) || isReport && refused == steps { return }
                // Hat jemand den Kalender eben in einer anderen App gelöscht, zeigt iOS ihn hier noch kurz, aber schon leer. Ohne den frischen
                // Blick trüge die App alles noch einmal ein, in einen Kalender, den es nicht mehr geben soll.
                store.reload(); check()
                guard state == .on else { last = nil; return }
                steps = try missing()
            }
            guard !steps.isEmpty else { last = nil; refused = nil; problem = nil; onChange(); return }
            if isHopeless(steps) { return }
            do { try store.apply(steps, in: id) } catch { refused = steps; throw error }
            // Erst danach: Ein Fehler ist kein Versuch, den der Kalender nicht behalten hat.
            last = (steps, last?.steps == steps ? (last?.count ?? 0) + 1 : 1); refused = nil
            problem = nil
        } catch { problem = "Die Trainings ließen sich nicht eintragen. Lichtstand versucht es beim nächsten Öffnen noch einmal." }
        onChange()
    }

    /// „Erneut versuchen“: Frühere Versuche zählen nicht mehr, sonst täte der Knopf nach dem letzten nichts.
    public func retry(_ plans: OwnPlans?) {
        last = nil; refused = nil
        sync(plans)
    }

    /// Fehlen Pläne, weil ihre Datei beschädigt war, bleibt alles stehen, bis wieder ein Plan läuft. Das merkt sich die App auch über den nächsten
    /// Start hinaus: Dann liegt die leere Liste längst als heile Datei da.
    private func mayWrite(_ plans: OwnPlans) -> Bool {
        guard var next = record, next.isOn else { return false }
        let hasPlan = plans.all.contains { $0.status == .active }
        if plans.isPartial, !hasSeenLoss { next.waits = true }
        if hasPlan { next.waits = false }
        if next != record {
            // Ohne gesicherten Vermerk geschieht nichts, der nächste Abgleich versucht es wieder.
            do { try memory.save(next) } catch { return false }
            record = next; onChange()
        }
        hasSeenLoss = true
        return !next.waits
    }

    /// Benutzt den Kalender von früher, wenn es ihn noch gibt, und legt sonst genau einen an.
    public func turnOn(_ plans: OwnPlans?) {
        problem = nil; last = nil
        check()
        guard var next = record else { problem = "Entsperre dein iPhone und versuche es noch einmal."; onChange(); return }
        guard store.access == .granted else { problem = "Dafür braucht Lichtstand Zugriff auf deinen Kalender."; onChange(); return }
        do {
            if next.calendar.map(store.hasCalendar) != true {
                // Die Kennung liegt schon da, bevor es den Kalender gibt. Bricht iOS die App dazwischen ab, bleibt keiner übrig, den niemand mehr kennt.
                let id = try store.createCalendar { id in
                    next.calendar = id; next.isOn = false
                    try memory.save(next); record = next
                }
                if id != next.calendar {
                    next.calendar = id
                    do { try memory.save(next) } catch { try? store.deleteCalendar(id); throw error }
                    record = next
                }
            }
            next.isOn = true
            // Nach einer Neuinstallation stehen im Kalender noch Trainings, deren Plan die App nicht mehr hat. Einschalten allein löscht sie nicht.
            let hasPlan = plans?.all.contains { $0.status == .active } == true
            next.waits = try !hasPlan && next.calendar.map(hasTrainings) == true
            try memory.save(next)
            record = next; isForgotten = false
        } catch { problem = "Der Kalender „Lichtstand“ ließ sich nicht anlegen."; check(); return }
        sync(plans)
    }

    private func hasTrainings(_ id: String) throws -> Bool {
        let calendar = calendar(), today = DayKey(clock(), calendar: calendar)
        return try store.entries(in: id, from: today.start(calendar)).contains { $0.unit != nil && $0.day >= today }
    }

    /// `deletes`: auch den Kalender mit allem darin. Ohne gespeicherte Kennung oder ohne den Kalender dazu wird nichts gelöscht.
    public func turnOff(deletes: Bool) {
        problem = nil; last = nil
        check()
        guard var next = record else { problem = "Entsperre dein iPhone und versuche es noch einmal."; onChange(); return }
        do {
            next.isOn = false; next.waits = false
            try memory.save(next)
            record = next
        } catch { problem = "Das ließ sich nicht sichern. Lichtstand trägt weiter ein."; check(); return }
        if deletes, let id = next.calendar, store.access == .granted, store.hasCalendar(id) {
            do {
                try store.deleteCalendar(id)
                next.calendar = nil
                // Gelingt das nicht, zeigt die Kennung ins Leere und schadet nicht.
                record = next; try? memory.save(next)
            } catch { problem = "Der Kalender „Lichtstand“ ließ sich nicht löschen. Er steht noch da." }
        }
        check()
    }

    /// Bevor die App alle eigenen Daten löscht: Danach gibt es keinen Plan mehr, und nichts davon darf den Kalender leeren.
    public func forget() {
        turnOff(deletes: false)
        isForgotten = true; problem = nil
        check()
    }

    /// Für die Rückfrage vor dem Löschen. `nil`: Es gibt nichts zu löschen.
    public var contents: CalendarContents? {
        guard let id = record?.calendar, store.access == .granted, store.hasCalendar(id) else { return nil }
        return store.contents(of: id)
    }
}
