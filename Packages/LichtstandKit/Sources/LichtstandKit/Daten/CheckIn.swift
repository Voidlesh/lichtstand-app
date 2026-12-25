import Foundation

/// Eine Aufgabe, die sich die Person zu festen Zeiten stellen lässt. Zur Uhrzeit kommt eine örtliche Mitteilung, und erst beim Öffnen
/// fragt die App den Assistenten. Tage und Uhrzeit gelten immer dort, wo das iPhone gerade ist.
public struct CheckIn: Codable, Sendable, Identifiable, Equatable {
    /// `monthly`: Fehlt der Tag in einem Monat, zählt dessen letzter.
    public enum Rhythm: Codable, Sendable, Equatable { case once(DayKey), daily, weekly(weekdays: Set<Int>), monthly(day: Int) }

    public var id: UUID, title: String, task: String, rhythm: Rhythm, hour: Int, minute: Int
    /// Letzter Tag, er zählt noch mit.
    public var end: DayKey?
    public var isPaused: Bool
    /// Tag des letzten Termins, zu dem es schon einen Lauf gibt. Je Tag gibt es höchstens einen, auch wenn sich unterwegs die Zeitzone ändert.
    public var lastRun: DayKey?
    /// Ab wann er gilt. Frühere Termine sind nie fällig, etwa die Zeit einer Pause.
    public var since: Date

    public init(id: UUID = UUID(), title: String, task: String, rhythm: Rhythm, hour: Int, minute: Int, end: DayKey? = nil, isPaused: Bool = false, lastRun: DayKey? = nil, since: Date = Date()) {
        self.id = id; self.title = title; self.task = task; self.rhythm = rhythm; self.hour = hour; self.minute = minute
        self.end = end; self.isPaused = isPaused; self.lastRun = lastRun; self.since = since
    }

    /// `most`: so viele laufen gleichzeitig. `mostKept`: so viele stehen in der Liste, auch pausierte und beendete.
    public static let most = 5, mostKept = 20, longestTitle = 40, longestTask = 300, farthestDays = 366
    /// So lange nach seinem Termin steht ein nicht geöffneter Check-in noch als offen da. Danach entfällt er.
    public static let openHours = 24

    // MARK: Termine

    public struct Occurrence: Sendable, Equatable, Hashable {
        public let checkIn: UUID, day: DayKey, date: Date
        public init(checkIn: UUID, day: DayKey, date: Date) { self.checkIn = checkIn; self.day = day; self.date = date }
    }

    /// Wofür ein Lauf gedacht war, mit der Uhrzeit, die beim Öffnen galt. Steht am Gespräch, damit auch ein späterer Versuch ihn kennt.
    public struct Term: Codable, Sendable, Equatable {
        public let day: DayKey, hour: Int, minute: Int
        public init(day: DayKey, hour: Int, minute: Int) { self.day = day; self.hour = hour; self.minute = minute }
    }
    public func term(on day: DayKey) -> Term { Term(day: day, hour: hour, minute: minute) }

    /// Ob an diesem Kalendertag ein Termin liegt, unabhängig von Pause und Läufen.
    func falls(on day: DayKey) -> Bool {
        if let end, day > end { return false }
        return switch rhythm {
        case .once(let only): only == day
        case .daily: true
        case .weekly(let weekdays): weekdays.contains(day.weekday)
        case .monthly(let wanted): day.day == min(wanted, day.lengthOfMonth)
        }
    }

    /// Fällt die Uhrzeit in die Lücke der Zeitumstellung, gilt die erste Uhrzeit danach. Gibt es sie zweimal, zählt die erste.
    private func occurrence(on day: DayKey, _ calendar: Calendar) -> Occurrence {
        let start = day.start(calendar)
        let date = calendar.nextDate(after: start.addingTimeInterval(-1), matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        return Occurrence(checkIn: id, day: day, date: date ?? start)
    }

    /// Die Termine nach `now` bis zum Tag `last`, ohne Pause, Ende und Tage mit einem Lauf.
    public func upcoming(after now: Date, through last: DayKey, calendar: Calendar = .current) -> [Occurrence] {
        let today = DayKey(now, calendar: calendar)
        guard !isPaused, today <= last else { return [] }
        return (today.number...last.number).map(DayKey.init(number:)).filter { falls(on: $0) && $0 > lastRun ?? DayKey(number: 0) }
            .map { occurrence(on: $0, calendar) }.filter { $0.date > now }
    }
    public func next(after now: Date, calendar: Calendar = .current) -> Occurrence? {
        let today = DayKey(now, calendar: calendar)
        // Monatlich liegen höchstens 31 Tage dazwischen. Nur ein einmaliger Termin kann weiter weg sein.
        let last = if case .once(let day) = rhythm { day } else { DayKey(number: today.number + 62) }
        return upcoming(after: now, through: last, calendar: calendar).first
    }
    /// Der letzte Termin, wenn er noch nicht geöffnet ist und nicht länger als `openHours` zurückliegt.
    public func due(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard !isPaused, shareableTask != nil else { return nil }
        let today = DayKey(now, calendar: calendar)
        return [today, DayKey(number: today.number - 1)].filter { falls(on: $0) && $0 > lastRun ?? DayKey(number: 0) }.map { occurrence(on: $0, calendar) }
            .first { $0.date <= now && $0.date > since && now.timeIntervalSince($0.date) < Double(Self.openHours) * 3600 }
    }
    /// Es kommt nichts mehr: Der einmalige Termin oder das Enddatum ist vorbei.
    public func isOver(at now: Date, calendar: Calendar = .current) -> Bool {
        var running = self
        running.isPaused = false
        return running.next(after: now, calendar: calendar) == nil
    }
    /// Zählt zu den höchstens `most`. Mit einer geschützten Aufgabe kommt nichts, der belegt keinen Platz.
    public func isActive(at now: Date, calendar: Calendar = .current) -> Bool { !isPaused && shareableTask != nil && !isOver(at: now, calendar: calendar) }

    // MARK: Was hinausgeht

    /// Der selbst vergebene Titel, `nil`, wenn er etwas Geschütztes nennt. Mitteilungen stehen auch auf dem Sperrbildschirm.
    /// Hier zählt die strengste Lesart, auch „Regel stark“.
    public var shareableTitle: String? { PrivateWords.hide(sentence: title) || PrivateWords.hide(entryNamed: title) ? nil : title }
    /// Die Aufgabe, `nil`, wenn sie etwas Geschütztes nennt. Bei jedem Lauf neu gefragt: Sie kann vor einer strengeren Wortliste entstanden sein.
    public var shareableTask: String? { Self.isShareable(task: task) ? task : nil }
    public static func isShareable(task: String) -> Bool { !PrivateWords.hide(sentence: task) }

    /// Dieser Stand, noch einmal eingesetzt. Was inzwischen gelaufen ist, läuft nicht noch einmal, und Termine von dazwischen werden nicht nachgeholt.
    /// Laufen schon genug andere, kommt er pausiert zurück, statt gar nicht.
    func restored(over current: CheckIn?, among all: [CheckIn], at now: Date) -> CheckIn {
        var copy = self
        copy.lastRun = [lastRun, current?.lastRun].compactMap { $0 }.max(); copy.since = now
        if all.filter({ $0.id != id && $0.isActive(at: now) }).count >= Self.most { copy.isPaused = true }
        return copy
    }

    /// Alles außer dem Merkzettel der App. Ein Lauf ist keine Änderung der Person.
    public var settings: CheckIn { var copy = self; copy.lastRun = nil; copy.since = .distantPast; return copy }
}

private extension PrivateWords {
    /// Was als Name, als Gemerktes oder als eigener Messwert im Gespräch hierbleibt, bleibt auch als Aufgabe hier.
    static func hide(sentence: String) -> Bool { hide(text: sentence) || hide(memory: sentence) || QuestionTopic.staysHere(imported: sentence) }
}

public extension DayKey {
    var lengthOfMonth: Int {
        let next = month == 12 ? DayKey(year: year + 1, month: 1, day: 1) : DayKey(year: year, month: month + 1, day: 1)
        return next.number - DayKey(year: year, month: month, day: 1).number
    }
}

// MARK: Anlegen und Ändern

public extension CheckIn {
    enum Problem: Error, Equatable, Sendable {
        case noTitle, longTitle, noTask, longTask, hiddenTask, noWeekday, noTerm, tooFar, tooMany, full
        public var text: String {
            switch self {
            case .noTitle: "Gib dem Check-in einen Namen."
            case .longTitle: "Der Name hat höchstens \(CheckIn.longestTitle) Zeichen."
            case .noTask: "Schreib auf, was der Assistent tun soll."
            case .longTask: "Die Aufgabe hat höchstens \(CheckIn.longestTask) Zeichen."
            case .hiddenTask: "Zyklus, Blutwerte, Blutzucker, Blutdruck und Wecker kennt der Assistent nicht. Mit so einer Aufgabe lässt sich der Check-in nicht sichern."
            case .noWeekday: "Wähle mindestens einen Wochentag."
            case .noTerm: "So gibt es keinen Termin mehr. Prüfe Tag, Uhrzeit und Enddatum."
            case .tooFar: "Der Tag liegt mehr als ein Jahr in der Zukunft."
            case .tooMany: "Höchstens \(CheckIn.most) Check-ins laufen gleichzeitig. Pausiere oder lösche zuerst einen."
            case .full: "Mehr als \(CheckIn.mostKept) Check-ins gehen nicht. Lösche zuerst einen."
            }
        }
    }
}

public extension [CheckIn] {
    /// Prüft einen neuen oder geänderten Check-in, für Eingabe und Assistent gleich. Liefert ihn mit sauberem Text.
    func checked(_ draft: CheckIn, at now: Date, calendar: Calendar = .current) throws(CheckIn.Problem) -> CheckIn {
        var new = draft
        new.title = Memory.tidied(draft.title); new.task = Memory.tidied(draft.task)
        guard new.title.contains(where: { $0.isLetter || $0.isNumber }) else { throw .noTitle }
        guard new.title.unicodeScalars.count <= CheckIn.longestTitle else { throw .longTitle }
        guard new.task.contains(where: { $0.isLetter || $0.isNumber }) else { throw .noTask }
        guard new.task.unicodeScalars.count <= CheckIn.longestTask else { throw .longTask }
        guard new.shareableTask != nil else { throw .hiddenTask }
        if case .weekly(let weekdays) = new.rhythm, weekdays.isEmpty { throw .noWeekday }
        if case .once(let day) = new.rhythm, day.number - DayKey(now, calendar: calendar).number > CheckIn.farthestDays { throw .tooFar }
        let old = first { $0.id == new.id }, others = filter { $0.id != new.id }
        // Ein Lauf von heute gilt weiter, solange der Termin derselbe bleibt. Mit neuer Zeit darf er heute noch einmal kommen.
        let isSameTerm = old.map { $0.rhythm == new.rhythm && $0.hour == new.hour && $0.minute == new.minute } ?? false
        new.lastRun = isSameTerm ? old?.lastRun : nil
        new.since = isSameTerm && old?.isPaused == new.isPaused ? old?.since ?? now : now
        // Ohne kommenden Termin geht nur Pausieren.
        guard new.isPaused || !new.isOver(at: now, calendar: calendar) else { throw .noTerm }
        guard others.count < CheckIn.mostKept else { throw .full }
        if !new.isPaused, others.filter({ $0.isActive(at: now, calendar: calendar) }).count >= CheckIn.most { throw .tooMany }
        return new
    }

    /// Alle Termine, für die iOS jetzt eine Mitteilung bekommt: die nächsten sieben Tage, dazu je Check-in der erste danach, der früheste zuerst.
    func planned(after now: Date, limit: Int = CheckInPlan.most, calendar: Calendar = .current) -> [CheckIn.Occurrence] {
        let last = DayKey(number: DayKey(now, calendar: calendar).number + CheckInPlan.daysAhead - 1)
        let all = flatMap { checkIn -> [CheckIn.Occurrence] in
            // Beim Öffnen käme sonst nichts.
            guard checkIn.shareableTask != nil else { return [] }
            let near = checkIn.upcoming(after: now, through: last, calendar: calendar)
            return near.isEmpty ? checkIn.next(after: now, calendar: calendar).map { [$0] } ?? [] : near
        }
        return [CheckIn.Occurrence](all.sorted { ($0.date, $0.checkIn.uuidString) < ($1.date, $1.checkIn.uuidString) }.prefix(limit))
    }

    /// Hält fest, dass es zu diesem Termin einen Lauf gibt.
    mutating func ran(_ occurrence: CheckIn.Occurrence) {
        guard let i = firstIndex(where: { $0.id == occurrence.checkIn }) else { return }
        self[i].lastRun = Swift.max(self[i].lastRun ?? occurrence.day, occurrence.day)
    }
    subscript(id id: UUID) -> CheckIn? { first { $0.id == id } }
}

/// iOS behält höchstens 64 geplante Mitteilungen einer App und lässt den Rest still weg.
public enum CheckInPlan {
    public static let daysAhead = 7
    /// Morgenbericht und Schlafenszeit planen zusammen höchstens 6, der Rest bleibt Reserve.
    public static let most = 40, systemLimit = 64, reserve = 6
}
