import EventKit
import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Der Kalender des iPhones, wie die App ihn braucht. Bedientests bekommen `NachgestellterKalender`, nur `KalenderEchtprobe` prüft den echten im Simulator.
@MainActor
protocol KalenderDienst: PlanCalendarStore {
    /// Fragt iOS um Zugriff, falls das noch nie geschah.
    func requestAccess() async
    var calendars: [DeviceCalendar] { get }
    /// Termine aus genau diesen Kalendern.
    func appointments(in calendars: Set<String>, during interval: DateInterval) -> [Appointment]
    /// Wenn sich außerhalb der App etwas geändert hat.
    func observe(_ change: @escaping @MainActor () -> Void)
}

/// Die einzige Datei, die EventKit kennt (`Scripts/pruefe.sh`). Von fremden Terminen liest sie nur Beginn, Ende, ganztägig und Titel.
@MainActor
final class EventKitDienst: KalenderDienst {
    private let store = EKEventStore()
    private var observer: (any NSObjectProtocol)?
    /// Weiter reicht eine Suche in EventKit nicht.
    private static let longestSearch = 4
    #if DEBUG
    /// Für `KalenderEchtprobe`: Das Sichern scheitert, nachdem alles vorgemerkt ist.
    var failsToCommit = false
    #endif

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async {
        // Wie die Antwort ausfiel, sagt danach `access`.
        _ = try? await store.requestFullAccessToEvents()
        store.reset()
    }

    func observe(_ change: @escaping @MainActor () -> Void) {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { change() } }
    }

    // MARK: Lesen für den Assistenten

    var calendars: [DeviceCalendar] {
        guard access == .granted else { return [] }
        return store.calendars(for: .event).map { DeviceCalendar(id: $0.calendarIdentifier, title: $0.title, account: Self.account($0)) }
            .sorted { ($0.account, $0.title, $0.id) < ($1.account, $1.title, $1.id) }
    }

    private static func account(_ calendar: EKCalendar) -> String {
        switch calendar.type {
        case .subscription: "Abonniert"
        case .birthday: "Geburtstage aus den Kontakten"
        default: calendar.source?.sourceType == .local ? "Auf diesem iPhone" : calendar.source?.title ?? ""
        }
    }

    func appointments(in calendars: Set<String>, during interval: DateInterval) -> [Appointment] {
        let chosen = store.calendars(for: .event).filter { calendars.contains($0.calendarIdentifier) }
        // Ohne Auswahl durchsuchte EventKit alle Kalender.
        guard access == .granted, !chosen.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: chosen))
            .filter { $0.status != .canceled }
            .map { Appointment(start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, title: $0.title) }
    }

    // MARK: Der eigene Kalender

    func hasCalendar(_ id: String) -> Bool { store.calendar(withIdentifier: id) != nil }
    func reload() { store.reset() }

    /// Am liebsten in iCloud, sonst auf dem iPhone. Manche Konten lassen keinen neuen Kalender zu, dann kommt das nächste.
    func createCalendar(_ remember: (String) throws -> Void) throws -> String {
        var sources: [EKSource] = store.sources.filter { $0.sourceType == .calDAV && $0.title == "iCloud" }
        sources += store.sources.filter { $0.sourceType == .local }
        if let usual = store.defaultCalendarForNewEvents?.source { sources.append(usual) }
        var problem: any Error = EKError(.noCalendar)
        for source in sources {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = KalenderZugang.name; calendar.cgColor = UIColor(Theme.strength).cgColor; calendar.source = source
            try remember(calendar.calendarIdentifier)
            do { try store.saveCalendar(calendar, commit: true); return calendar.calendarIdentifier } catch { problem = error; calendar.rollback() }
        }
        throw problem
    }

    func entries(in id: String, from: Date) throws -> [StoredEntry] {
        guard let end = Calendar.current.date(byAdding: .year, value: Self.longestSearch, to: from) else { return [] }
        return events(of: id, DateInterval(start: from, end: end)).map { event in
            let day = DayKey(event.startDate)
            return StoredEntry(id: event.eventIdentifier ?? event.calendarItemIdentifier, unit: Self.unit(event), day: day, title: event.title ?? "",
                               isPlain: event.isAllDay && !event.hasRecurrenceRules && DayKey(lastOf: event.startDate, event.endDate) == day)
        }
    }

    /// Nur im eigenen Kalender: woran die App ihren Eintrag wiedererkennt.
    private static func unit(_ event: EKEvent) -> UUID? { PlanEntry.unit(link: event.url?.absoluteString, note: event.notes) }

    private func events(of id: String, _ interval: DateInterval) -> [EKEvent] {
        guard let calendar = store.calendar(withIdentifier: id) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: [calendar]))
    }

    func apply(_ steps: CalendarSteps, in id: String) throws {
        guard let calendar = store.calendar(withIdentifier: id) else { throw EKError(.noCalendar) }
        /// Nur, was wirklich im eigenen Kalender liegt und das Zeichen der App trägt.
        func own(_ event: String) -> EKEvent? {
            guard let found = store.event(withIdentifier: event), found.calendar?.calendarIdentifier == id, Self.unit(found) != nil else { return nil }
            return found
        }
        do {
            for entry in steps.new {
                let event = EKEvent(eventStore: store)
                event.calendar = calendar; Self.write(entry, to: event)
                try store.save(event, span: .futureEvents, commit: false)
            }
            for change in steps.changed {
                guard let event = own(change.id) else { continue }
                Self.write(change.entry, to: event)
                try store.save(event, span: .futureEvents, commit: false)
            }
            for gone in steps.gone {
                guard let event = own(gone) else { continue }
                try store.remove(event, span: .futureEvents, commit: false)
            }
            #if DEBUG
            if failsToCommit { throw EKError(.internalFailure) }
            #endif
            try store.commit()
        } catch { store.reset(); throw error }
    }

    private static func write(_ entry: PlanEntry, to event: EKEvent) {
        let day = entry.day.start()
        event.title = entry.title; event.isAllDay = true; event.startDate = day; event.endDate = day
        event.recurrenceRules = nil; event.alarms = nil
        // Ein geplantes Training macht den Tag für andere nicht „beschäftigt“.
        if event.calendar?.supportedEventAvailabilities.contains(.free) == true { event.availability = .free }
        event.url = URL(string: entry.link); event.notes = entry.note
    }

    func contents(of id: String) -> CalendarContents {
        let now = Date(), calendar = Calendar.current
        var planned: Set<String> = [], others: Set<String> = []
        for years in stride(from: -2 * Self.longestSearch, to: 2 * Self.longestSearch, by: Self.longestSearch) {
            guard let start = calendar.date(byAdding: .year, value: years, to: now), let end = calendar.date(byAdding: .year, value: years + Self.longestSearch, to: now) else { continue }
            for event in events(of: id, DateInterval(start: start, end: end)) {
                let key = event.eventIdentifier ?? event.calendarItemIdentifier
                if Self.unit(event) == nil { others.insert(key) } else { planned.insert(key) }
            }
        }
        return CalendarContents(planned: planned.count, others: others.count)
    }

    func deleteCalendar(_ id: String) throws {
        guard let calendar = store.calendar(withIdentifier: id) else { return }
        do { try store.removeCalendar(calendar, commit: true) } catch { store.reset(); throw error }
    }
}
