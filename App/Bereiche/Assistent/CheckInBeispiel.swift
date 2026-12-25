#if DEBUG
import Foundation
import LichtstandKit

/// Füllt Check-ins und Karten für Tests im Simulator. Start: `-check-in-offen` (einer ist fällig), `-check-in-getippt` (seine Mitteilung
/// wurde angetippt), `-karten` (Karten vom Assistenten an), dazu die Ansicht `checkIns` mit einem Beispiel für jeden Zustand.
@MainActor enum CheckInBeispiel {
    static let task = "Fass meinen Tag kurz zusammen und sag mir, was heute noch guttut."

    static func prepare(_ model: AppModel) {
        let arguments = Pruefansicht.arguments, now = Gespraeche.now, isTapped = arguments.contains("-check-in-getippt")
        if arguments.contains("-karten") { model.update(\.settings, recompute: false) { $0.assistantCards = true } }
        if Pruefansicht.current == .checkIns { model.update(\.checkIns, recompute: false) { $0 = all(now) } }
        // Wird erst fällig, während das Gespräch schon offen ist.
        if arguments.contains("-check-in-gleich") { let soon = due(now.addingTimeInterval(3600 + 150), since: now); model.update(\.checkIns, recompute: false) { $0 = [soon] } }
        let isDouble = arguments.contains("-check-in-zwei")
        guard isTapped || isDouble || arguments.contains("-check-in-offen") else { return }
        var one = due(now)
        if isDouble { one.title = "Nach dem Umzug mit einem langen Titel" }
        let list = isDouble ? [one, due(now.addingTimeInterval(-1800))] : [one]
        model.update(\.checkIns, recompute: false) { $0 = list }
        if isTapped, let term = one.due(at: now) { Mitteilungsziel.shared.checkIn = CheckInNotice.Target(checkIn: term.checkIn, day: term.day) }
    }

    /// Vor einer Stunde fällig.
    private static func due(_ now: Date, since: Date? = nil) -> CheckIn {
        let term = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(-3600))
        return CheckIn(title: "Abend", task: task, rhythm: .daily, hour: term.hour ?? 0, minute: term.minute ?? 0, since: since ?? now.addingTimeInterval(-2 * 86_400))
    }

    private static func all(_ now: Date) -> [CheckIn] {
        var paused = CheckInTemplate.week.draft(at: now), over = CheckInTemplate.evening.draft(at: now), hidden = CheckInTemplate.month.draft(at: now)
        paused.isPaused = true
        over.title = "Vor dem Umzug mit einem ziemlich langen Titel"; over.end = DayKey(now).adding(-1)
        // Aus einer Fassung mit kürzerer Wortliste.
        hidden.title = "Blutwerte"; hidden.task = "Was sagen meine Blutwerte?"
        return [CheckInTemplate.morning.draft(at: now), paused, over, hidden]
    }
}
#endif
