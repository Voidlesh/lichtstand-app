import Foundation

public enum CalendarAccess: Sendable, Equatable { case notAsked, denied, granted }

/// Ein Kalender auf dem iPhone. `account`: wo er liegt, zum Beispiel „iCloud“.
public struct DeviceCalendar: Sendable, Identifiable, Equatable {
    public let id: String, title: String, account: String
    public init(id: String, title: String, account: String) { self.id = id; self.title = title; self.account = account }
}

/// Was der Assistent im Kalender lesen darf. Am Anfang nichts, und jeder Kalender wird einzeln gewählt.
public struct CalendarConsent: Sendable, Equatable {
    public var isGiven: Bool, chosen: Set<String>
    public init(isGiven: Bool = false, chosen: Set<String> = []) { self.isGiven = isGiven; self.chosen = chosen }

    public enum Scope: Sendable, Equatable { case closed(CalendarAnswer), open(Set<String>) }
    /// `own`: der Kalender „Lichtstand“. Geplante Trainings kennt der Assistent schon aus den Plänen.
    public func scope(_ access: CalendarAccess, existing: [DeviceCalendar], own: String?) -> Scope {
        guard isGiven else { return .closed(.off) }
        guard access == .granted else { return .closed(.noPermission) }
        let wanted = chosen.filter { $0 != own }
        guard !wanted.isEmpty else { return .closed(.noneChosen) }
        let found = wanted.intersection(existing.map(\.id))
        return found.isEmpty ? .closed(.gone) : .open(found)
    }

    /// Gewählte Kalender, die es auf dem iPhone nicht mehr gibt.
    public func missing(in existing: [DeviceCalendar]) -> Int { chosen.subtracting(existing.map(\.id)).count }
}

/// Was aus dem Kalender an Claude geht, in den Worten der eigenen Zustimmung. Ein Test ordnet jedes Feld einem dieser Fälle zu.
/// Kommt etwas dazu, braucht es hier einen Satz und in `KalenderZugang` eine neue Nummer für die Zustimmung.
public enum SharedFromCalendar: Sendable, CaseIterable {
    case time, title
    public var text: String {
        switch self {
        case .time: "Tag, Beginn und Ende von Terminen aus den Kalendern, die du auswählst, und wie viele es sind"
        case .title: "die Titel dieser Termine, auch von Terminen, die andere geschrieben haben. Was im Titel steht, geht mit hinaus, auch Namen, Orte und Telefonnummern"
        }
    }
}
