import Foundation

// Was zwischen Apple Health und dem Kalender passiert, ohne HealthKit: Uhrzeit, Lesefenster, Zusammenführen und Nachreichen.

/// Ein Tag aus einem Eintrag in Apple Health.
public struct CycleSample: Sendable {
    public var day: DayKey, mark: CycleMark, isOwn: Bool, startsPeriod: Bool?
    public init(day: DayKey, mark: CycleMark, isOwn: Bool, startsPeriod: Bool? = nil) {
        self.day = day; self.mark = mark; self.isOwn = isOwn; self.startsPeriod = startsPeriod
    }
}

/// Apple Health, soweit der Kalender es braucht. Tests setzen einen Ersatz ein.
public protocol CycleStore: Sendable {
    func loadCycle(days: Int) async throws -> CycleData
    func saveCycle(_ writes: [CycleWrite]) async throws
}

public extension CycleModel {
    static let history = 730
    /// Am Anfang des Ladefensters fehlt, was davor lag: Ein Folgetag sähe wie ein neuer Beginn aus.
    static let unsure = 60

    /// Ob für diesen Tag sicher genug ist, ob er eine Periode beginnt.
    static func isSettled(_ day: DayKey, today: DayKey) -> Bool { day >= today.adding(unsure - history) }

    /// Mittags, heute aber nie in der Zukunft: Sonst fehlte der Eintrag beim Lesen bis 12 Uhr.
    static func writeDate(for day: DayKey, now: Date, calendar: Calendar = .current) -> Date {
        let noon = day.start(calendar).addingTimeInterval(43_200)
        return day == DayKey(now, calendar: calendar) ? min(noon, now) : noon
    }

    /// Bis zum Ende des morgigen Tages: Andere Apps schreiben auch 12 Uhr oder ganze Tage.
    static func readEnd(now: Date, calendar: Calendar = .current) -> Date {
        DayKey(now, calendar: calendar).adding(2, calendar: calendar).start(calendar)
    }

    /// Je Tag und Herkunft der stärkste Wert. Tage nach heute bleiben draußen.
    static func data(_ samples: [CycleSample], pauses: [CyclePause], today: DayKey) -> CycleData {
        var data = CycleData(pauses: pauses.filter { $0.start <= today })
        for sample in samples where sample.day <= today {
            if sample.isOwn {
                data.own[sample.day] = stronger(sample.mark, data.own[sample.day])
                if let starts = sample.startsPeriod { data.ownStarts[sample.day] = starts || data.ownStarts[sample.day] == true }
            } else { data.other[sample.day] = stronger(sample.mark, data.other[sample.day]) }
        }
        return data
    }

    /// Stärkste Blutung vor „Stärke offen“ vor Zwischenblutung.
    private static func stronger(_ new: CycleMark, _ old: CycleMark?) -> CycleMark {
        let order: [CycleMark] = [.spotting, .unspecified, .light, .medium, .heavy]
        guard let old, (order.firstIndex(of: old) ?? 0) > (order.firstIndex(of: new) ?? 0) else { return new }
        return old
    }

    /// Eigene Tage, deren Merkmal in Apple Health nicht mehr stimmt, z. B. weil eine andere App einen früheren Tag ergänzt hat.
    static func corrections(_ data: CycleData, today: DayKey = .today) -> [CycleWrite] {
        let starts = Set(periodStarts(data.marks))
        return data.own.compactMap { day, mark in
            guard mark.isPeriod, isSettled(day, today: today), let stored = data.ownStarts[day], stored != starts.contains(day) else { return nil }
            return CycleWrite(day: day, mark: mark, startsPeriod: starts.contains(day))
        }
        .sorted { $0.day < $1.day }
    }
}

/// Reicht offene Einträge nach Apple Health weiter.
@MainActor
public enum CycleHandover {
    public enum Step {
        case unreadable(CycleEntry, any Error)
        case writing
        case saved(CycleEntry, before: CycleData)
        case failed(CycleEntry, any Error)
    }

    /// Vor jedem Eintrag wird frisch geladen; ohne gelesene Werte wird nichts geschrieben.
    /// `pending` liefert, was jetzt noch offen ist, und nichts mehr, sobald nicht geschrieben werden darf.
    /// Nach `saved` muss der Eintrag dort fehlen.
    public static func run(_ store: some CycleStore, today: DayKey = .today, pending: () -> [CycleEntry], report: (Step) -> Void) async {
        var failed: Set<CycleEntry> = []
        while let entry = pending().first(where: { !failed.contains($0) }) {
            let data: CycleData
            do { data = try await store.loadCycle(days: CycleModel.history) } catch { report(.unreadable(entry, error)); return }
            // Während des Ladens geändert, gelöscht oder ausgeschaltet: neu ansehen.
            guard pending().contains(entry) else { continue }
            report(.writing)
            do { try await store.saveCycle(CycleModel.writes(entry, in: data, today: today)) }
            catch { failed.insert(entry); report(.failed(entry, error)); continue }
            report(.saved(entry, before: data))
        }
    }

    /// Schreibt veraltete Merkmale neu. Gelungen heißt je Tag höchstens einmal je App-Lauf, sonst liefe es im Kreis,
    /// falls Apple Health das Merkmal nicht behält. Gescheitert folgt beim nächsten Laden ein neuer Versuch.
    public static func correct(_ store: some CycleStore, today: DayKey = .today, done: inout Set<DayKey>, allowed: () -> Bool) async {
        guard allowed(), let data = try? await store.loadCycle(days: CycleModel.history), allowed() else { return }
        let writes = CycleModel.corrections(data, today: today).filter { !done.contains($0.day) }
        guard !writes.isEmpty, (try? await store.saveCycle(writes)) != nil else { return }
        done.formUnion(writes.map(\.day))
    }
}
