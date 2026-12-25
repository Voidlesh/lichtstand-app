import Foundation
import LichtstandKit

/// Ein Check-in, wie ihn das Modell liest und schreibt. Beide Richtungen benutzen dieselbe Form des Rhythmus.
enum CheckInForm {
    private typealias Field = ActionSchema.Field
    private static let weekday = ActionSchema.integer(min: 1, max: 7)
    static let rhythm: ActionSchema = .oneOf(key: "type", [
        .init("once", [Field("date", .date, note: "JJJJ-MM-TT, höchstens \(CheckIn.farthestDays) Tage voraus")]),
        .init("daily", []),
        .init("weekly", [Field("weekdays", .list(weekday, min: 1, max: 7), note: "1 = Montag bis 7 = Sonntag")]),
        .init("monthly", [Field("day", .integer(min: 1, max: 31), note: "Tag im Monat. Fehlt er in einem Monat, zählt dessen letzter Tag")]),
    ])

    static let table = Table<CheckInRow>([
        .id("check_in_id") { $0.id },
        .text("title", max: CheckIn.longestTitle) { $0.checkIn.shareableTitle },
        .text("task", max: CheckIn.longestTask) { $0.checkIn.shareableTask },
        Column("rhythm", rhythm, required: true) { json($0.checkIn.rhythm) },
        Column("time", .time, required: true) { .string(String(format: "%02d:%02d", $0.checkIn.hour, $0.checkIn.minute)) },
        Column("end", .date, note: "letzter Tag") { row in row.checkIn.end.map { .string($0.description) } },
        .flag("paused") { $0.checkIn.isPaused },
        Column("next_date", .date, note: "nächster Termin. Fehlt er, kommt keiner mehr oder der Check-in ist pausiert") { row in row.next.map { .string($0.description) } },
    ])

    static func json(_ rhythm: CheckIn.Rhythm) -> JSONValue {
        switch rhythm {
        case .once(let day): ["type": "once", "date": .string(day.description)]
        case .daily: ["type": "daily"]
        case .weekly(let weekdays): ["type": "weekly", "weekdays": .array(weekdays.sorted().map { .number(Double($0)) })]
        case .monthly(let day): ["type": "monthly", "day": .number(Double(day))]
        }
    }
    /// Nur für Angaben, die das Schema schon bestanden haben.
    static func read(rhythm value: JSONValue?) -> CheckIn.Rhythm? {
        switch value?["type"]?.text {
        case "once": value?["date"]?.text.flatMap(DayKey.init(isoText:)).map(CheckIn.Rhythm.once)
        case "daily": .daily
        case "weekly": .weekly(weekdays: Set((value?["weekdays"]?.items ?? []).compactMap(\.int)))
        case "monthly": value?["day"]?.int.map { .monthly(day: $0) }
        default: nil
        }
    }
}

struct CheckInRow: Sendable {
    let checkIn: CheckIn, id: String, next: DayKey?
    init(_ checkIn: CheckIn, id: String, now: Date, calendar: Calendar) {
        self.checkIn = checkIn; self.id = id; next = checkIn.next(after: now, calendar: calendar)?.day
    }
}
