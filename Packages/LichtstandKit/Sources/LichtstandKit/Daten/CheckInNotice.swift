import Foundation

/// Die Mitteilung zu einem Termin. Sie steht auch auf dem Sperrbildschirm und nennt deshalb weder Werte noch die Aufgabe.
public struct CheckInNotice: Sendable, Equatable {
    /// Wohin ein Antippen führt.
    public struct Target: Sendable, Equatable, Hashable {
        public let checkIn: UUID, day: DayKey
        public init(checkIn: UUID, day: DayKey) { self.checkIn = checkIn; self.day = day }
        public var id: String { "\(CheckInNotice.prefix)\(checkIn.uuidString)-\(day)" }
        /// `nil` bei jeder anderen Mitteilung der App.
        public init?(id: String) {
            guard id.hasPrefix(CheckInNotice.prefix) else { return nil }
            let rest = id.dropFirst(CheckInNotice.prefix.count)
            guard let checkIn = UUID(uuidString: String(rest.prefix(36))), rest.dropFirst(36).first == "-" else { return nil }
            let text = String(rest.dropFirst(37)), parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            let day = DayKey(year: parts[0], month: parts[1], day: parts[2])
            guard day.description == text else { return nil }
            self.init(checkIn: checkIn, day: day)
        }
    }
    public let target: Target, date: Date, title: String
    /// Kein „Dein Rückblick ist fertig“: Gefragt wird erst beim Öffnen.
    public static let body = "Tippe hier, dann antwortet der Assistent."
    static let prefix = "checkin-"

    init(_ occurrence: CheckIn.Occurrence, _ checkIn: CheckIn) {
        target = Target(checkIn: occurrence.checkIn, day: occurrence.day); date = occurrence.date
        title = checkIn.shareableTitle.map { "Dein Check-in „\($0)“ ist da." } ?? "Ein Check-in ist da."
    }

    /// Alle Mitteilungen, die iOS jetzt bekommen soll. `others`: so viele andere hat die App schon geplant.
    public static func planned(_ checkIns: [CheckIn], after now: Date, others: Int, calendar: Calendar = .current) -> [CheckInNotice] {
        let room = max(0, min(CheckInPlan.most, CheckInPlan.systemLimit - CheckInPlan.reserve - others))
        return checkIns.planned(after: now, limit: room, calendar: calendar).compactMap { one in checkIns[id: one.checkIn].map { CheckInNotice(one, $0) } }
    }
    /// Zugestellte Mitteilungen, deren Termin nicht mehr offen ist.
    public static func outdated(_ delivered: [String], _ checkIns: [CheckIn], at now: Date, calendar: Calendar = .current) -> [String] {
        let open = Set(checkIns.compactMap { $0.due(at: now, calendar: calendar) }.map { Target(checkIn: $0.checkIn, day: $0.day) })
        return delivered.filter { id in Target(id: id).map { !open.contains($0) } ?? false }
    }
}

/// Vorlagen zum Anpassen. Bewusst ohne Aussage über Gesundheit, die Aufgabe steht vor dem Sichern lesbar da.
public enum CheckInTemplate: String, CaseIterable, Sendable, Identifiable {
    case morning, evening, week, month, trainingDay
    public var id: String { rawValue }

    public var title: String {
        switch self { case .morning: "Morgen"; case .evening: "Abend"; case .week: "Woche"; case .month: "Monat"; case .trainingDay: "Trainingstag" }
    }
    public var task: String {
        switch self {
        case .morning: "Sag mir kurz, wie ich geschlafen habe, wie erholt ich bin und worauf ich heute achten kann."
        case .evening: "Fass meinen Tag kurz zusammen: Bewegung, Essen und Trinken. Was kann ich heute Abend noch tun?"
        case .week: "Fass meine Woche zusammen: Schlaf, Erholung und Training. Was lief gut, und was nehme ich mir für die nächste Woche vor?"
        case .month: "Vergleiche diesen Monat mit dem Monat davor: Schlaf, Erholung und Training. Was hat sich am meisten verändert?"
        case .trainingDay: "Heute ist Trainingstag. Was steht an, und passt es zu meiner Erholung?"
        }
    }
    /// Wort für Wort die Aufgabe einer Vorlage.
    static func isUnchanged(_ task: String) -> Bool { allCases.contains { $0.task == task } }
    public func draft(at now: Date) -> CheckIn {
        let (rhythm, hour): (CheckIn.Rhythm, Int) = switch self {
        case .morning: (.daily, 8)
        case .evening: (.daily, 20)
        case .week: (.weekly(weekdays: [7]), 18)
        // Fehlt der 31., zählt der letzte Tag des Monats.
        case .month: (.monthly(day: 31), 18)
        case .trainingDay: (.weekly(weekdays: [1, 3, 5]), 9)
        }
        return CheckIn(title: title, task: task, rhythm: rhythm, hour: hour, minute: 0, since: now)
    }
}
