import Foundation
import LichtstandKit

/// Der Korb eines Gesprächs: eine Mahlzeit, die erst mit „Eintragen“ gespeichert wird. Dahinter steht eine wartende Änderung, deshalb
/// übersteht er auch einen Neustart.
public struct Basket: Sendable, Equatable, Identifiable {
    public var id: UUID { record.id }
    public let record: ChangeRecord, foods: [MealEntry]
    /// `nil`, wenn sich nichts mehr daraus lesen lässt.
    init?(_ record: ChangeRecord, _ edits: [Edit]) {
        foods = edits.compactMap { if case .meal(before: nil, after: let meal?) = $0 { meal } else { nil } }
        guard !foods.isEmpty else { return nil }
        self.record = record
    }
    public var slot: MealSlot { foods[0].slot }
    /// Tag der Mahlzeit. Er bleibt auch dann, wenn der Korb über Mitternacht liegen bleibt.
    public func day(_ calendar: Calendar = .current) -> DayKey { DayKey(foods[0].date, calendar: calendar) }
    /// „3 Lebensmittel, 640 kcal“. Komma statt Punkt, der stünde sonst allein am Zeilenende.
    public var text: String { "\(foods.count)\u{A0}Lebensmittel, \(Format.number(foods.reduce(0) { $0 + $1.nutrients.kcal }.rounded()))\u{A0}kcal" }
}

/// Was „Eintragen“ auf einer offenen Prüfseite tut.
public enum BasketStanding: Sendable, Equatable {
    /// Diese Änderung wird bestätigt. Neue Mengen für dieselbe Mahlzeit fallen damit weg, eingetragen wird, was auf der Seite steht.
    case waiting(ChangeRecord)
    /// Der Korb ist weg oder gehört einer anderen Mahlzeit. Eingetragen wird wie von Hand.
    case gone
    /// Schon eingetragen oder verworfen.
    case decided
}

/// Zu welcher Mahlzeit etwas gehört.
struct BasketMeal: Equatable {
    let slot: MealSlot, day: DayKey
    init?(_ edits: [Edit], _ calendar: Calendar) {
        guard case .meal(before: nil, after: let meal?) = edits.first else { return nil }
        slot = meal.slot; day = DayKey(meal.date, calendar: calendar)
    }
}

/// Woher ein Aufruf kommt.
public struct ChatPlace: Sendable {
    let id: UUID, isConfidential: Bool
    /// Änderungen aus früheren Runden derselben Antwort und aus der laufenden.
    let answer: Set<UUID>, round: Set<UUID>

    static let otherMeal = ActionFailure.conflict(.init("Der Korb fasst eine Mahlzeit, und aus dieser Antwort liegt schon eine andere darin. Leg jetzt keine weitere vor. Sag der Person, dass sie zuerst diese prüft und einträgt, danach kommt die nächste.",
                                                        user: "Der Korb fasst nur eine Mahlzeit. Trag erst die ein, die schon darin liegt, und bitte dann um die nächste."))
    static let twoCalls = ActionFailure.conflict(.init("Der Korb fasst einen Aufruf. Ruf log_meal noch einmal auf, mit allen Lebensmitteln dieser Mahlzeit zusammen.",
                                                       user: "Für dieselbe Mahlzeit kam mehr als ein Vorschlag."))

    /// Neue Mengen ersetzen den Korb. Innerhalb einer Antwort ginge dabei aber still etwas verloren, das die Person nie gesehen hat.
    func conflict(_ new: BasketMeal?, with old: [(id: UUID, meal: BasketMeal?)]) -> ActionFailure? {
        for one in old where answer.contains(one.id) || round.contains(one.id) {
            if one.meal != new { return Self.otherMeal }
            if round.contains(one.id) { return Self.twoCalls }
        }
        return nil
    }
}

public extension ChangeRecord {
    /// Lag im Korb, bis neue Mengen kamen. Entschieden hat das nicht die Person.
    var isReplaced: Bool { chat != nil && state == .declined && note != nil }
}

extension ChangeRecord {
    /// Die Zeile im Gespräch sagt, warum sie nicht mehr im Korb liegt.
    func replaced(bySameMeal isSame: Bool) -> ChangeRecord {
        var old = self
        old.state = .declined; old.arguments = nil; old.edits = []
        old.note = isSame ? "Durch neue Mengen ersetzt." : "Durch eine andere Mahlzeit ersetzt und nicht eingetragen."
        return old
    }
}
