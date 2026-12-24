import Foundation
import LichtstandKit

/// Was vor der ersten Frage eines Gesprächs steht. Jeder Teil ist ein eigener `text`-Block: der Stand, die Übersicht als JSON, zuletzt immer die Frage.
enum ChatOpening {
    static func texts(_ facts: ChatFacts, in context: ReadContext) -> [String] {
        var person: [String] = []
        if let age = facts.ageYears { person.append("\(age) Jahre") }
        if let sex = facts.sex { person.append(sex) }
        var texts = [stamp(facts, in: context)]
        let about = [person.isEmpty ? nil : "Person: \(person.joined(separator: ", "))", facts.page.map { "Zuletzt geöffnete Seite: \($0.rawValue)" }].compactMap { $0 }
        if !about.isEmpty { texts.append("[\(about.joined(separator: ". "))]") }
        if let overview = overview(context) { texts.append(String(decoding: overview.encoded(), as: UTF8.self)) }
        return texts
    }

    /// Die Werte der Übersicht ohne ihre Uhrzeit. Ändert sich nur etwas, das Claude nicht lesen darf, bleiben sie gleich.
    static func values(_ context: ReadContext) -> JSONValue? { overview(context)?["areas"] }
    private static func overview(_ context: ReadContext) -> JSONValue? {
        if case .success(let value) = ActionReader.run("get_overview", [:], channel: .assistant, in: context) { value } else { nil }
    }

    /// „[Stand: Mittwoch, 17.06.2026, 14:38 Uhr. Werte von 14:20 Uhr.]“
    /// `hasChanged`: „… 14:38 Uhr. Werte von heute haben sich seit dem vorigen Stand geändert, lies sie neu nach.]“
    static func stamp(_ facts: ChatFacts, in context: ReadContext, hasChanged: Bool = false) -> String {
        let values = hasChanged ? " Werte von heute haben sich seit dem vorigen Stand geändert, lies sie neu nach." : facts.valuesFrom.map { from in
            let day = DayKey(from, calendar: context.calendar)
            return " Werte von \(day == context.today ? "" : "\(date(day)), ")\(from.clock(context.calendar)) Uhr."
        }
        return "[Stand: \(Format.weekday(context.today.weekday)), \(date(context.today)), \(context.now.clock(context.calendar)) Uhr\(values.map { ".\($0)" } ?? "")]"
    }
    private static func date(_ day: DayKey) -> String { String(format: "%02d.%02d.%04d", day.day, day.month, day.year) }
}
