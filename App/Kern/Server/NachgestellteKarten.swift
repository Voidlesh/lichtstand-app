#if DEBUG
import Foundation
import LichtstandKit

extension NachgestellterServer {
    /// Karten, wie sie das Sprachmodell schriebe. Die dritte nennt eine erfundene Zahl und darf nie erscheinen.
    static func cards(_ body: JSONValue) -> JSONValue {
        let text = body["messages"]?.items?.first?["content"]?.items?.first?["text"]?.text ?? "", brief = try? JSONValue(data: Data(text.utf8))
        let score = brief?["areas"]?["sleep"]?["score"]?.int.map { "Dein Schlafwert liegt heute bei \($0) Punkten." } ?? "Deine Nacht ist ausgewertet."
        func card(_ page: String, _ topic: String, _ title: String, _ text: String, _ question: String) -> JSONValue {
            ["page": .string(page), "topic": .string(topic), "title": .string(title), "text": .string(text), "question": .string(question)]
        }
        let cards = [
            card("overview", "sleep", "Deine Nacht im Blick", "\(score) Geh heute Abend in Ruhe schlafen.", "Was hilft mir heute Abend beim Einschlafen?"),
            card("fitness", "training", "Heute lieber locker", "Du hast zuletzt fleißig trainiert. Ein lockerer Tag passt gut.", "Welches lockere Training passt heute?"),
            card("overview", "recovery", "Erfundene Karte", "Deine Erholung stieg auf 987 Punkte.", "Warum ist meine Erholung so hoch?"),
        ]
        return ["cards": .array(cards)]
    }

    /// Aufrufe und Antworten rund um Check-ins.
    static let checkInCall: [(String, JSONValue)] = {
        let daily: JSONValue = ["type": "daily"]
        let input: JSONValue = ["title": "Abend", "task": "Wie war mein Tag?", "rhythm": daily, "time": "20:00"]
        return [("save_check_in", input)]
    }()
}
#endif
