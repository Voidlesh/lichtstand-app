import Foundation
import LichtstandKit

// `get_calendar`: was der Assistent aus dem Kalender des iPhones lesen darf. Nur Beginn, Ende, ganztägig und Titel. Für Ort, Notizen,
// Teilnehmer, Adresse und Link hat kein Typ hier ein Feld. Eine verbundene KI kennt die Aktion nicht.

/// Ein Termin, so wie er höchstens hinausgeht.
public struct Appointment: Sendable, Equatable {
    public let start: Date, end: Date, isAllDay: Bool
    /// Fremder Text. Hinaus geht er nur durch `shareableTitle`.
    let title: String?
    public init(start: Date, end: Date, isAllDay: Bool, title: String?) {
        self.start = start; self.end = max(start, end); self.isAllDay = isAllDay; self.title = title
    }

    /// Höchstens 80 Zeichen, ohne Adressen und Links. `nil`: Es gibt keinen Titel, oder er klingt nach etwas Geschütztem.
    /// Warum er fehlt, erfährt niemand.
    var shareableTitle: String? {
        // Was weit hinten in einem überlangen Titel steht, ginge ohnehin nicht hinaus. Kurz bleibt auch die Suche nach Links schnell.
        guard var text = title.map({ HiddenText.blanked(String($0.prefix(400))) }), !PrivateWords.hide(text: text), !PrivateWords.hide(memory: text) else { return nil }
        for pattern in Self.addresses { text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive]) }
        return Format.outgoing(text.split(whereSeparator: \.isWhitespace).joined(separator: " "), max: CalendarLimits.title)
    }
    /// Links mit und ohne „https“, Mailadressen und Seiten mit Pfad wie „example.org/raum“.
    private static let addresses = [#"\b[a-z][a-z0-9+.-]*://\S+"#, #"\b(mailto|tel):\S+"#, #"\bwww\.\S+"#, #"\S+@\S+\.\S+"#, #"\b([a-z0-9-]+\.)+[a-z]{2,}/\S*"#]
}

/// Was beim Lesen des Kalenders herauskam.
public enum CalendarAnswer: Sendable, Equatable {
    /// Der Assistent darf den Kalender nicht lesen. Ohne Zustimmung und bei Beispieldaten immer dieser Fall.
    case off
    /// iOS erlaubt der App den Zugriff nicht oder nicht mehr.
    case noPermission
    case noneChosen
    /// Es sind Kalender ausgewählt, aber keinen davon gibt es noch.
    case gone
    /// `calendars`: Kennungen der gelesenen Kalender. Sie bleiben auf dem iPhone.
    case read([Appointment], calendars: Set<String>)

    var failure: ActionFailure? {
        let hint = " In den Einstellungen des Assistenten unter „Kalender“ kann die Person das ändern. Sag das einmal und frag nicht weiter nach."
        switch self {
        case .off: return .closed(Reason("Der Kalender ist für den Assistenten nicht eingeschaltet." + hint, user: "Der Kalender ist für den Assistenten nicht eingeschaltet."))
        case .noPermission: return .closed(Reason("Lichtstand darf den Kalender des iPhones nicht lesen." + hint, user: "Lichtstand darf deinen Kalender nicht lesen."))
        case .noneChosen: return .closed(Reason("Für den Assistenten ist kein Kalender ausgewählt." + hint, user: "Für den Assistenten ist kein Kalender ausgewählt."))
        case .gone: return .closed(Reason("Die ausgewählten Kalender gibt es auf dem iPhone nicht mehr." + hint, user: "Die ausgewählten Kalender gibt es auf dem iPhone nicht mehr."))
        case .read: return nil
        }
    }
}

enum CalendarLimits {
    static let days = 14, daysBack = 14, daysAhead = 120, events = 60, title = 80
}

/// Zeitraum eines Aufrufs. Geprüft wird er, bevor die App den Kalender überhaupt öffnet.
public struct CalendarPeriod: Sendable, Equatable {
    public let from: DayKey, to: DayKey
    /// Von Mitternacht bis Mitternacht.
    public let interval: DateInterval

    init(_ arguments: JSONValue, now: Date, calendar: Calendar) throws {
        try ActionCatalog.find("get_calendar")?.schema.check(arguments)
        guard let from = arguments["from"]?.text.flatMap(DayKey.init(isoText:)), let to = arguments["to"]?.text.flatMap(DayKey.init(isoText:)) else {
            throw ActionFailure.invalid(.init("Felder from und to: erwartet ein Datum als JJJJ-MM-TT.", user: "Der Zeitraum lässt sich nicht lesen."))
        }
        let today = DayKey(now, calendar: calendar), count = to.number - from.number + 1
        guard count > 0 else { throw ActionFailure.invalid(.init("Feld from liegt nach to.", user: "Der Zeitraum endet vor seinem Anfang.")) }
        guard count <= CalendarLimits.days else { throw ActionFailure.invalid(.both("Höchstens \(CalendarLimits.days) Tage auf einmal, das sind \(count).")) }
        guard today.number - from.number <= CalendarLimits.daysBack else {
            throw ActionFailure.invalid(.init("Feld from liegt mehr als \(CalendarLimits.daysBack) Tage zurück, heute ist \(today).", user: "Termine liest der Assistent höchstens \(CalendarLimits.daysBack) Tage zurück."))
        }
        guard to.number - today.number <= CalendarLimits.daysAhead else {
            throw ActionFailure.invalid(.init("Feld to liegt mehr als \(CalendarLimits.daysAhead) Tage voraus, heute ist \(today).", user: "Termine liest der Assistent höchstens \(CalendarLimits.daysAhead) Tage voraus."))
        }
        self.from = from; self.to = to
        interval = DateInterval(start: from.start(calendar), end: max(from.start(calendar), to.adding(1).start(calendar)))
    }
}

extension ActionReader {
    /// Termine im Zeitraum, der früheste zuerst. Mehr als `CalendarLimits.events` gehen nicht hinaus, `omitted` nennt den Rest.
    static func appointments(_ arguments: JSONValue, _ context: ReadContext) throws -> JSONValue {
        let period = try CalendarPeriod(arguments, now: context.now, calendar: context.calendar)
        guard case .read(let all, _) = context.appointments else { throw context.appointments.failure ?? .broken }
        let found = all.filter { $0.overlaps(period.interval) }
            .sorted { $0.rank < $1.rank }
        return ["from": .string(period.from.description), "to": .string(period.to.description), "today": .string(context.today.description),
                "events": .array(found.prefix(CalendarLimits.events).map { $0.reply(context.calendar) }), "omitted": .number(Double(max(0, found.count - CalendarLimits.events)))]
    }
}

private extension Appointment {
    /// Je Beginn erst die ganztägigen.
    var rank: (Date, Int, Date, String) { (start, isAllDay ? 0 : 1, end, title ?? "") }
    /// Ein Termin, der genau um Mitternacht endet, gehört nicht mehr zum nächsten Tag.
    func overlaps(_ interval: DateInterval) -> Bool { start < interval.end && (end > interval.start || start >= interval.start) }

    func reply(_ calendar: Calendar) -> JSONValue {
        let first = DayKey(start, calendar: calendar)
        // Ein ganztägiger Termin endet je nach Quelle um 23:59 Uhr oder um Mitternacht danach.
        let last = isAllDay && end > start ? DayKey(end.addingTimeInterval(-1), calendar: calendar) : DayKey(end, calendar: calendar)
        var fields: [String: JSONValue] = ["date": .string(first.description), "all_day": .bool(isAllDay)]
        if last != first { fields["end_date"] = .string(last.description) }
        if !isAllDay { fields["start"] = .string(start.clock(calendar)); fields["end"] = .string(end.clock(calendar)) }
        if let title = shareableTitle { fields["title"] = .string(title) }
        return .object(fields)
    }
}
