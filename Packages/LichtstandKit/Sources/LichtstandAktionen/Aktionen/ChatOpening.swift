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
        if case .success(let overview) = ActionReader.run("get_overview", [:], channel: .assistant, in: context) {
            texts.append(String(decoding: overview.encoded(), as: UTF8.self))
        }
        return texts
    }

    /// „[Stand: Mittwoch, 17.06.2026, 14:38 Uhr. Werte von 14:20 Uhr.]“
    static func stamp(_ facts: ChatFacts, in context: ReadContext) -> String {
        let values = facts.valuesFrom.map { from in
            let day = DayKey(from, calendar: context.calendar)
            return " Werte von \(day == context.today ? "" : "\(date(day)), ")\(from.clock(context.calendar)) Uhr."
        }
        return "[Stand: \(Format.weekday(context.today.weekday)), \(date(context.today)), \(context.now.clock(context.calendar)) Uhr\(values.map { ".\($0)" } ?? "")]"
    }
    private static func date(_ day: DayKey) -> String { String(format: "%02d.%02d.%04d", day.day, day.month, day.year) }
}
