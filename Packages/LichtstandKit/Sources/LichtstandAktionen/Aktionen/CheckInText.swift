import Foundation
import LichtstandKit

public extension CheckIn {
    /// „Jeden Mo, Do um 08:00 Uhr“
    var rhythmText: String {
        let days = switch rhythm {
        case .once(let day): "Einmal am \(day.day).\(day.month).\(day.year)"
        case .daily: "Täglich"
        case .weekly(let weekdays) where weekdays.count == 7: "Täglich"
        case .weekly(let weekdays) where weekdays == [1, 2, 3, 4, 5]: "Montag bis Freitag"
        case .weekly(let weekdays) where weekdays.count == 1: "Jeden \(Format.weekday(weekdays.first ?? 1))"
        case .weekly(let weekdays): "Jeden " + weekdays.sorted().map { String(Format.weekday($0).prefix(2)) }.joined(separator: ", ")
        case .monthly(let day) where day == 31: "Am letzten Tag im Monat"
        case .monthly(let day) where day > 28: "Monatlich am \(day)., sonst am letzten Tag"
        case .monthly(let day): "Monatlich am \(day)."
        }
        return "\(days) um \(String(format: "%02d:%02d", hour, minute)) Uhr"
    }
}
