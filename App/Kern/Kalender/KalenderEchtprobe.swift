#if DEBUG
import EventKit
import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Prüft `EventKitDienst` am echten Kalender von iOS, nur in einem Simulator, den die CI danach wegwirft (`Scripts/uitests.sh`).
/// Alle übrigen Tests und Bilder benutzen `NachgestellterKalender`. Den Bericht liest `KalenderEchtTests`.
struct KalenderEchtprobe: View {
    @State private var lines = ["läuft"]
    var body: some View {
        Text.ganz(lines.joined(separator: "\n")).font(.caption2).padding().accessibilityIdentifier("echtprobe").task {
            #if targetEnvironment(simulator)
            lines = await Echtprobe().run() + ["fertig"]
            #else
            lines = ["Nur im Simulator"]
            #endif
        }
    }
}

#if targetEnvironment(simulator)
@MainActor
private final class Echtprobe {
    /// Zählt, wie oft wirklich geschrieben wird.
    private final class Counting: PlanCalendarStore {
        let inner: EventKitDienst
        var writes = 0
        /// Einträge, die angeblich im eigenen Kalender liegen. So kommt eine fremde Kennung bis zum Schreiben.
        var smuggled: [StoredEntry] = []
        init(_ inner: EventKitDienst) { self.inner = inner }
        var access: CalendarAccess { inner.access }
        func hasCalendar(_ id: String) -> Bool { inner.hasCalendar(id) }
        func reload() { inner.reload() }
        func createCalendar(_ remember: (String) throws -> Void) throws -> String { try inner.createCalendar(remember) }
        func entries(in id: String, from: Date) throws -> [StoredEntry] { try inner.entries(in: id, from: from) + smuggled }
        func apply(_ steps: CalendarSteps, in id: String) throws { writes += 1; try inner.apply(steps, in: id) }
        func contents(of id: String) -> CalendarContents { inner.contents(of: id) }
        func deleteCalendar(_ id: String) throws { try inner.deleteCalendar(id) }
    }
    private final class Memory: PlanCalendarMemory {
        var record: PlanCalendarRecord?, ids: [String] = []
        func load() throws -> PlanCalendarRecord? { record }
        func save(_ record: PlanCalendarRecord) throws { self.record = record; if let id = record.calendar, ids.last != id { ids.append(id) } }
    }
    private struct Missing: Error {}

    private var lines: [String] = []
    /// Wenige Zugänge für die ganze Probe: Mit einem neuen für jeden Blick sahen die späteren gar keine Kalender mehr.
    private let reader = EKEventStore(), hand = EKEventStore()
    private let memory = Memory()
    private let today = DayKey.today

    private func check(_ what: String, _ isRight: Bool, _ found: @autoclosure () -> String = "") { lines.append(isRight ? "ok \(what)" : "FALSCH \(what) \(found())") }

    /// Wie nach einem Neustart: neuer Ablauf, dasselbe Gedächtnis.
    private func start(_ dienst: EventKitDienst) -> (PlanCalendar, Counting) { let store = Counting(dienst); return (PlanCalendar(store: store, memory: memory), store) }
    /// Was ein anderer Zugang ändert, meldet iOS etwas später.
    private func arrive() async throws { try await Task.sleep(for: .seconds(1)) }

    // Gelesen wird immer mit einem eigenen Zugang, nie mit dem geprüften, und jedes Mal ohne Zwischenstand.
    private func look() -> EKEventStore {
        reader.reset()
        if reader.calendars(for: .event).isEmpty { lines.append("FALSCH Der lesende Zugang sieht keinen Kalender") }
        return reader
    }

    /// Alles, was außerhalb des eigenen Kalenders steht, mit jedem Feld.
    private func foreign() -> [String] {
        let store = look()
        // Ohne abonnierte: iOS lädt Feiertage nach, wann es will.
        let calendars = store.calendars(for: .event).filter { $0.type == .local && $0.calendarIdentifier != memory.record?.calendar }
        var found = calendars.map { "Kalender \($0.calendarIdentifier) \($0.title)" }
        if !calendars.isEmpty {
            found += store.events(matching: store.predicateForEvents(withStart: today.adding(-30).start(), end: today.adding(400).start(), calendars: calendars)).map { event in
                let times: [Date?] = [event.startDate, event.endDate, event.lastModifiedDate]
                let texts: [String?] = [event.calendar?.calendarIdentifier, event.eventIdentifier, event.title, event.url?.absoluteString, event.notes, event.location]
                return (texts.map { $0 ?? "-" } + times.map { $0?.description ?? "-" }).joined(separator: "|")
            }
        }
        return found.sorted()
    }
    /// Als Werte, denn mit dem nächsten `reset()` verfallen die Termine selbst.
    private struct Found {
        let id: String, title: String, unit: UUID?, first: DayKey, last: DayKey, isAllDay: Bool, isPlain: Bool, isBusy: Bool
        init(_ event: EKEvent) {
            id = event.eventIdentifier ?? "-"; title = event.title ?? "-"; unit = PlanEntry.unit(link: event.url?.absoluteString, note: event.notes)
            first = DayKey(event.startDate); last = DayKey(lastOf: event.startDate, event.endDate)
            isAllDay = event.isAllDay; isPlain = !event.hasAlarms && !event.hasRecurrenceRules
            isBusy = event.calendar?.supportedEventAvailabilities.contains(.free) == true && event.availability != .free
        }
    }
    private func own() -> [Found] {
        let store = look()
        guard let id = memory.record?.calendar, let calendar = store.calendar(withIdentifier: id) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: today.adding(-30).start(), end: today.adding(400).start(), calendars: [calendar])).map { Found($0) }
    }

    /// Jede Einheit genau einmal, ganztägig am richtigen Tag, ohne Erinnerung und ohne „beschäftigt“.
    private func compare(_ what: String, _ plan: TrainingPlan) {
        var wanted: [String] = []
        for (index, week) in plan.weeks.enumerated() {
            for unit in week {
                let day = plan.start.adding(index * 7 + unit.weekday - 1)
                if day >= today { wanted.append("\(unit.id) \(day) bis \(day) ganztägig \(unit.title), \(unit.targetMinutes) Minuten") }
            }
        }
        let events = own().filter { $0.unit != nil }
        let found = events.map { event in "\(event.unit?.uuidString ?? "-") \(event.first) bis \(event.last) \(event.isAllDay ? "ganztägig" : "mit Uhrzeit") \(event.title)" }
        let extra = Set(found).symmetricDifference(wanted).sorted()
        check("\(what): \(wanted.count) Einträge", found.count == wanted.count && extra.isEmpty, "\(found.count) gefunden, anders: \(extra.prefix(6))")
        check("\(what): keine Erinnerung", events.allSatisfy { $0.isPlain })
        let isBusy = events.filter { $0.isBusy }
        check("\(what): Tag bleibt frei", isBusy.isEmpty, "\(isBusy.count)")
    }

    /// Ein Kalender, der auch „Lichtstand“ heißt, mit einem Termin, der sogar das Zeichen der App trägt.
    private func addNamesake() throws -> String {
        let store = hand
        guard let source = store.sources.first(where: { $0.sourceType == .local }) ?? store.defaultCalendarForNewEvents?.source else { throw Missing() }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = KalenderZugang.name; calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        let dentist = EKEvent(eventStore: store), copy = EKEvent(eventStore: store)
        dentist.calendar = calendar; dentist.title = "Zahnarzt"; dentist.location = "Hauptstraße 5"; dentist.notes = "Karte mitnehmen"
        dentist.startDate = today.adding(2).start().addingTimeInterval(9 * 3600); dentist.endDate = dentist.startDate.addingTimeInterval(3600)
        copy.calendar = calendar; copy.title = "Lauf vom anderen iPhone"; copy.isAllDay = true; copy.startDate = today.adding(3).start(); copy.endDate = copy.startDate
        copy.url = URL(string: "lichtstand-plan:\(UUID().uuidString)")
        try store.save(dentist, span: .thisEvent, commit: false); try store.save(copy, span: .thisEvent, commit: false)
        try store.commit()
        return calendar.calendarIdentifier
    }

    /// Ein Plan über gut ein Jahr mit Einheiten vor, an und nach beiden Zeitumstellungen.
    private func plan() throws -> TrainingPlan {
        var days: Set<DayKey> = [today, today.adding(1), today.adding(8)], from = Date()
        for _ in 0..<2 {
            guard let change = TimeZone.current.nextDaylightSavingTimeTransition(after: from) else { throw Missing() }
            let day = DayKey(change)
            days.formUnion([day.adding(-1), day, day.adding(1)]); from = change
        }
        let start = today.adding(1 - today.weekday)
        var weeks: [[PlannedWorkout]] = Array(repeating: [], count: 56)
        for (number, day) in days.sorted().enumerated() {
            let ahead = day.days(since: start)
            weeks[ahead / 7].append(PlannedWorkout(weekday: ahead % 7 + 1, title: "Lauf \(number + 1)", kind: .running, targetMinutes: 30))
        }
        return TrainingPlan(name: "Probe", start: start, weeks: weeks, status: .active)
    }

    /// Eigene Pläne auf demselben Weg wie in der App: nur über eine gelesene Datei.
    private func read(_ plans: [TrainingPlan]) throws -> OwnPlans? {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("echtprobe-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        var files = FileStore(folder: home, confidentialFolder: home.appendingPathComponent("vertraulich", isDirectory: true)), all = UserCollections()
        all.plans = plans
        let data = UserData(own: all)
        try files.save(data); _ = try files.load()
        return data.ownPlans(files.plans)
    }

    func run() async -> [String] {
        let dienst = EventKitDienst()
        lines.append("Zeitzone \(TimeZone.current.identifier), Zugriff \(dienst.access)")
        if dienst.access != .granted { await dienst.requestAccess() }
        check("Zugriff", dienst.access == .granted, "\(dienst.access)")
        guard dienst.access == .granted else { return lines }
        do { try await steps(dienst) } catch { lines.append("FALSCH abgebrochen: \(error)") }
        do { try keychain() } catch { lines.append("FALSCH Schlüsselbund: \(error)") }
        return lines
    }

    private func steps(_ dienst: EventKitDienst) async throws {
        let namesake = try addNamesake(), before = foreign()
        check("Fremder Kalender steht da", before.count >= 3 && before.contains { $0.contains("Zahnarzt") }, "\(before)")
        var plan = try plan()

        // Anlegen und eintragen
        let (first, firstStore) = start(dienst)
        first.turnOn(try read([plan]))
        check("Eingeschaltet", first.state == .on && first.problem == nil && firstStore.writes == 1, "\(first.state) \(first.problem ?? "") \(firstStore.writes)")
        check("Eigener Kalender ist neu", memory.record?.calendar != nil && memory.record?.calendar != namesake)
        lines.append("Kennungen beim Anlegen: \(memory.ids.count)")
        compare("Eingetragen", plan)
        let restarted = EventKitDienst(), (again, againStore) = start(restarted)
        for _ in 0..<2 { again.sync(try read([plan])) }
        check("Neustart schreibt nichts", againStore.writes == 0 && again.problem == nil, "\(againStore.writes) \(again.problem ?? "")")

        // Ändern: umbenennen, verschieben, streichen, dazunehmen
        let ids = Dictionary(own().compactMap { event in event.unit.map { ($0, event.id) } }, uniquingKeysWith: { a, _ in a })
        let filled = plan.weeks.indices.filter { !plan.weeks[$0].isEmpty }
        guard let last = filled.last, let some = filled.dropFirst().first else { throw Missing() }
        plan.weeks[some][0].title = "Umbenannt"
        plan.weeks[last][0].weekday = plan.weeks[last][0].weekday % 7 + 1
        let removed = plan.weeks[filled[2]].removeFirst()
        plan.weeks[last + 1].append(PlannedWorkout(weekday: 3, title: "Dazu", kind: .running, targetMinutes: 45))
        again.sync(try read([plan]))
        compare("Geändert", plan)
        let changed = own()
        check("Geändertes behält seinen Eintrag", changed.allSatisfy { event in event.unit.flatMap { ids[$0] }.map { $0 == event.id } ?? true } && !changed.contains { $0.unit == removed.id })
        check("Einmal geschrieben", againStore.writes == 1, "\(againStore.writes)")
        again.sync(try read([plan]))
        check("Danach ist Ruhe", againStore.writes == 1 && again.problem == nil, "\(againStore.writes) \(again.problem ?? "")")

        // Eigener Eintrag des Nutzers im Kalender der App
        try await arrive()
        guard let id = memory.record?.calendar, let calendar = hand.calendar(withIdentifier: id) else { throw Missing() }
        let shoes = EKEvent(eventStore: hand)
        shoes.calendar = calendar; shoes.title = "Laufschuhe abholen"; shoes.startDate = today.adding(4).start().addingTimeInterval(36_000); shoes.endDate = shoes.startDate.addingTimeInterval(1800)
        try hand.save(shoes, span: .thisEvent, commit: true)
        try await arrive()
        let (third, thirdStore) = start(restarted)
        third.sync(try read([plan]))
        check("Eintrag des Nutzers bleibt", thirdStore.writes == 0 && own().contains { $0.title == "Laufschuhe abholen" && $0.unit == nil })
        check("Rückfrage zählt richtig", third.contents == CalendarContents(planned: own().count - 1, others: 1), "\(String(describing: third.contents))")

        // Lesen für den Assistenten
        let week = DateInterval(start: today.start(), end: today.adding(7).start())
        check("Gelesen wird nur Gewähltes", dienst.appointments(in: [namesake], during: week).count == 2 && dienst.appointments(in: [], during: week).isEmpty && dienst.appointments(in: ["gibt es nicht"], during: week).isEmpty)
        check("Fremdes nach dem Eintragen gleich", foreign() == before, "\(Set(foreign()).symmetricDifference(before))")

        // Scheitert das Sichern, bleibt nichts Halbes zurück, und derselbe Zugang schreibt danach richtig.
        plan.weeks[some][0].title = "Zweiter Name"; plan.weeks[last + 1].append(PlannedWorkout(weekday: 5, title: "Noch dazu", kind: .running, targetMinutes: 20))
        let steady = own().map { "\($0.id) \($0.title)" }.sorted()
        thirdStore.inner.failsToCommit = true
        third.sync(try read([plan]))
        check("Fehler beim Sichern ändert nichts", third.problem != nil && own().map { "\($0.id) \($0.title)" }.sorted() == steady, third.problem ?? "kein Hinweis")
        thirdStore.inner.failsToCommit = false
        third.sync(try read([plan]))
        check("Danach ohne Hinweis", third.problem == nil, third.problem ?? "")
        compare("Nach dem Fehler", plan)

        // Vom Nutzer in einen fremden Kalender verschoben: Dort rührt die App den Eintrag nicht mehr an, selbst wenn sie seine Kennung bekommt.
        try await arrive()
        let moving = own().first { $0.unit == plan.weeks[some][0].id }
        guard let moving, let event = hand.event(withIdentifier: moving.id), let target = hand.calendar(withIdentifier: namesake) else { throw Missing() }
        event.calendar = target
        try hand.save(event, span: .futureEvents, commit: true)
        try await arrive()
        let moved = foreign(), foreignID = event.eventIdentifier ?? ""
        check("Verschoben", moved.contains { $0.contains("Zweiter Name") } && !own().contains { $0.unit == plan.weeks[some][0].id })
        let (guarded, guardedStore) = start(restarted)
        guardedStore.smuggled = [StoredEntry(id: foreignID, unit: plan.weeks[some][0].id, day: today, title: "anders", isPlain: true)]
        guarded.sync(try read([plan]))
        check("Fremde Kennung wird nicht geändert", guardedStore.writes == 1 && foreign() == moved, "\(guardedStore.writes) \(Set(foreign()).symmetricDifference(moved))")
        guardedStore.smuggled = [StoredEntry(id: foreignID, unit: UUID(), day: today.adding(1), title: "anders", isPlain: true)]
        guarded.sync(try read([plan]))
        check("Fremde Kennung wird nicht gelöscht", guardedStore.writes == 2 && foreign() == moved, "\(guardedStore.writes) \(Set(foreign()).symmetricDifference(moved))")
        third.sync(try read([plan]))
        compare("Verschobenes neu eingetragen", plan)

        // Abschalten löscht nur den eigenen
        third.turnOff(deletes: true)
        check("Eigener Kalender gelöscht", third.state == .off && third.problem == nil && look().calendar(withIdentifier: id) == nil && memory.record?.calendar == nil, "\(third.state) \(third.problem ?? "")")
        check("Fremdes nach dem Löschen gleich", foreign() == moved, "\(Set(foreign()).symmetricDifference(moved))")

        // Von Hand gelöscht: Die App merkt es, legt nichts von selbst an und rührt nichts an.
        let (fourth, fourthStore) = start(dienst)
        fourth.turnOn(try read([plan]))
        try await arrive()
        guard let second = memory.record?.calendar, let gone = hand.calendar(withIdentifier: second) else { throw Missing() }
        try hand.removeCalendar(gone, commit: true)
        for _ in 0..<20 { fourth.sync(try read([plan])); if fourth.state == .missing { break }; try await Task.sleep(for: .milliseconds(500)) }
        check("Von Hand gelöscht", fourth.state == .missing && fourthStore.writes == 1 && memory.record?.calendar == second, "\(fourth.state) \(fourthStore.writes)")
        fourth.turnOff(deletes: true)
        check("Fremdes nach allem gleich", foreign() == moved, "\(Set(foreign()).symmetricDifference(moved))")
    }

    /// Die Kennung im echten Schlüsselbund, danach wieder leer.
    private func keychain() throws {
        let wanted = PlanCalendarRecord(calendar: "probe", isOn: true, waits: true)
        try KalenderMerker().save(wanted)
        check("Schlüsselbund merkt sich den Kalender", try KalenderMerker().load() == wanted)
        try KalenderMerker().save(PlanCalendarRecord())
        check("Schlüsselbund vergisst ihn", try KalenderMerker().load() == PlanCalendarRecord())
    }
}
#endif
#endif
