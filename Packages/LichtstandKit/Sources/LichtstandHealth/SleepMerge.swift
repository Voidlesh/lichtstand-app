import Foundation
import LichtstandKit

/// Ein einzelner Schlafeintrag aus Apple Health, noch ungeordnet und mit Überlappungen.
struct RawSleep: Sendable {
    var start: Date, end: Date, stage: SleepStage
    var source: String, isWatch: Bool
}

/// Macht aus Einträgen verschiedener Quellen überlappungsfreie Schlafsitzungen. Reine Rechnung ohne HealthKit.
enum SleepMerge {
    static let maxGap: TimeInterval = 3600
    /// Ab dieser Dauer ist Schlaf zu jeder Tageszeit Hauptschlaf, darunter ein Nickerchen.
    static let napLimitMinutes = 180.0
    private static let shortestSessionMinutes = 10.0

    static func sessions(from raw: [RawSleep]) -> [SleepSession] {
        var result: [SleepSession] = []
        var open = clusters(raw.filter { $0.end > $0.start })
        while let cluster = open.popLast() {
            guard let best = bestSource(in: cluster) else { continue }
            let chosen = clusters(cluster.filter { $0.source == best }).compactMap(session)
            result += chosen
            // Was die gewählte Quelle nicht abdeckt (z. B. ein Nickerchen aus einer anderen App), bleibt im Rennen.
            let rest = cluster.filter { item in
                item.source != best && !chosen.contains { item.start < $0.end.addingTimeInterval(maxGap) && item.end > $0.start.addingTimeInterval(-maxGap) }
            }
            open += clusters(rest)
        }
        return result.sorted { $0.start < $1.start }
    }

    /// Ordnet Sitzungen dem Tag zu, an dem sie enden: die längste ist der Hauptschlaf, der Rest zählt daneben.
    static func byDay(_ sessions: [SleepSession], calendar: Calendar = .current) -> [DayKey: (main: SleepSession?, others: [SleepSession])] {
        var days: [DayKey: (main: SleepSession?, others: [SleepSession])] = [:]
        for (day, list) in Dictionary(grouping: sessions, by: { DayKey($0.end, calendar: calendar) }) {
            var main = list.max { $0.asleepMinutes < $1.asleepMinutes }
            if let candidate = main, !isMainSleep(candidate, calendar: calendar) { main = nil }
            let others: [SleepSession] = list.filter { $0.id != main?.id }.map { session in
                var other = session; other.isNap = session.asleepMinutes < napLimitMinutes; return other
            }
            days[day] = (main, others)
        }
        return days
    }

    /// Lange genug zu jeder Uhrzeit (Schichtarbeit); kürzer nur, wenn es mitten in der Nacht war.
    private static func isMainSleep(_ session: SleepSession, calendar: Calendar) -> Bool {
        if session.asleepMinutes >= napLimitMinutes { return true }
        let middle = session.start.addingTimeInterval(session.end.timeIntervalSince(session.start) / 2)
        let hour = calendar.component(.hour, from: middle)
        return session.asleepMinutes >= 90 && (hour >= 22 || hour < 8)
    }

    private static func clusters(_ raw: [RawSleep]) -> [[RawSleep]] {
        var result: [[RawSleep]] = [], end = Date.distantPast
        for item in raw.sorted(by: { $0.start < $1.start }) {
            if result.isEmpty || item.start.timeIntervalSince(end) > maxGap { result.append([item]); end = item.end }
            else { result[result.count - 1].append(item); end = max(end, item.end) }
        }
        return result
    }

    /// Phasen schlagen reine Schlafzeiten, die Uhr schlägt das iPhone. Quellen, die nur einen Bruchteil abdecken, zählen nicht mit.
    private static func bestSource(in cluster: [RawSleep]) -> String? {
        struct Rating { var source: String, stages: Bool, watch: Bool, minutes: Double }
        let ratings: [Rating] = Dictionary(grouping: cluster, by: \.source).map { source, items in
            let segments = flatten(items)
            return Rating(source: source, stages: items.contains { $0.stage == .deep || $0.stage == .rem }, watch: items.contains { $0.isWatch },
                          minutes: segments.filter(\.stage.isAsleep).reduce(0) { $0 + $1.minutes })
        }.filter { $0.minutes > 0 }
        guard let longest = ratings.map(\.minutes).max() else { return nil }
        return ratings.filter { $0.minutes >= longest / 2 }.max { a, b in
            if a.stages != b.stages { return b.stages }
            if a.watch != b.watch { return b.watch }
            if a.minutes != b.minutes { return a.minutes < b.minutes }
            return a.source > b.source
        }?.source
    }

    private static func session(_ items: [RawSleep]) -> SleepSession? {
        var segments = flatten(items)
        // Nach dem letzten Schlaf oder Wachwerden nur noch „im Bett“: gehört nicht mehr zur Nacht.
        while segments.last?.stage == .inBed { segments.removeLast() }
        guard let first = segments.first else { return nil }
        let session = SleepSession(id: stableID(first.start), segments: segments)
        return session.asleepMinutes >= shortestSessionMinutes ? session : nil
    }

    /// Löst Überlappungen einer Quelle auf: Phase oder „wach“ vor „schläft“ vor „im Bett“.
    private static func flatten(_ items: [RawSleep]) -> [SleepSegment] {
        func rank(_ stage: SleepStage) -> Int {
            switch stage { case .deep, .rem, .core, .awake: 2; case .asleep: 1; case .inBed: 0 }
        }
        let edges = Set(items.flatMap { [$0.start, $0.end] }).sorted()
        var result: [SleepSegment] = []
        for (from, to) in zip(edges, edges.dropFirst()) {
            let covering = items.filter { $0.start <= from && $0.end >= to }
            guard let winner = covering.max(by: { (rank($0.stage), $0.start) < (rank($1.stage), $1.start) }) else { continue }
            if let last = result.last, last.end == from, last.stage == winner.stage { result[result.count - 1].end = to }
            else { result.append(SleepSegment(start: from, end: to, stage: winner.stage)) }
        }
        return result
    }

    /// Gleiche Nacht, gleiche Kennung bei jedem Laden: Ansichten springen beim Aktualisieren nicht.
    private static func stableID(_ start: Date) -> UUID {
        let seconds = UInt64(max(0, start.timeIntervalSince1970))
        return UUID(uuidString: "4C530000-0000-4000-8000-" + String(format: "%012llX", seconds & 0xFFFF_FFFF_FFFF)) ?? UUID()
    }
}
