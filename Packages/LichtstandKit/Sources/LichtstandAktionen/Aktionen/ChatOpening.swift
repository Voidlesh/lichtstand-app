import Foundation
import LichtstandKit

/// Die erste Nachricht eines Gesprächs. Jeder Teil ist ein eigener `text`-Block: der Stand, die Übersicht als JSON, zuletzt immer die Frage.
public enum ChatOpening {
    public static func blocks(_ question: OutgoingText, in context: ReadContext) -> [JSONValue] {
        var texts = [stamp(context)]
        if case .success(let overview) = ActionReader.run("get_overview", [:], channel: .assistant, in: context) {
            texts.append(String(decoding: overview.encoded(), as: UTF8.self))
        }
        return (texts + [question.text]).map { ["type": "text", "text": .string($0)] }
    }

    /// „[Stand: Mittwoch, 17.06.2026, 14:38 Uhr]“
    static func stamp(_ context: ReadContext) -> String {
        let day = context.today, date = String(format: "%02d.%02d.%04d", day.day, day.month, day.year)
        return "[Stand: \(Format.weekday(day.weekday)), \(date), \(context.now.clock(context.calendar)) Uhr]"
    }
}
