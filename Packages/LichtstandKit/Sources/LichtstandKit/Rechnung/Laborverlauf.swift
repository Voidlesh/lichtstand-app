import Foundation

/// Verlauf je Laborwert. Umgerechnet wird nur zum Anzeigen, in die Einheit des letzten Eintrags.
public struct LabPoint: Sendable, Identifiable, Hashable {
    public var id: UUID, day: DayKey, value: Double
    public var low: Double?, high: Double?
    public var bound: LabBound, position: LabPosition?
}

public extension LabPoint {
    /// Mittag des Abnahmetags, so steht der Punkt im Diagramm.
    var date: Date { day.start().addingTimeInterval(43_200) }
}

/// Bereich eines Befunds im Diagramm, `nil` heißt offene Seite.
public struct LabBand: Sendable, Identifiable, Equatable {
    public var id: UUID, from: Date, to: Date, low: Double?, high: Double?
}

public extension LabMarker {
    /// Kürzel, wie es auf dem Befund steht, wenn es nicht schon im Namen steckt.
    var printedCode: String? {
        func parts(_ text: String) -> Set<Substring> { Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }) }
        return isOwn || name.localizedCaseInsensitiveContains(short) || parts(short).isSubset(of: parts(name)) ? nil : short
    }
}

public struct LabEntry: Sendable, Identifiable {
    public var id: String { marker.id }
    public var marker: LabMarker
    /// Neueste zuerst, nie leer.
    public var results: [LabResult]
    public var latest: LabResult
    /// Älteste zuerst, alles in der Einheit von `latest`.
    public var points: [LabPoint]
    /// Bereich von `latest` für die kleine Kurve. Eine offene Seite reicht bis an den Rand.
    public var band: ClosedRange<Double>?
    /// Die Grenzen, die wirklich im Befund stehen.
    public var limits: [Double]
}

public struct LabSummary: Sendable, Equatable {
    public var outside = 0, within = 0, unclear = 0, withoutRange = 0
    public init() {}
    /// Nur dann darf ein Haken stehen.
    public var allWithin: Bool { within > 0 && outside == 0 && unclear == 0 && withoutRange == 0 }
}

public enum LabHistory {
    /// Ein Eintrag je Wert mit mindestens einem Ergebnis, Reihenfolge wie in der Liste, eigene zuletzt nach Name.
    public static func entries(_ results: [LabResult], own: [LabMarker]) -> [LabEntry] {
        let grouped = Dictionary(grouping: results, by: \.markerID)
        var entries: [LabEntry] = []
        for marker in LabCatalog.all {
            if let list = grouped[marker.id] { entries.append(entry(marker, list)) }
        }
        let rest = grouped.filter { LabCatalog.find($0.key) == nil }.map { id, list -> LabEntry in
            let newest = list.max { $0.day < $1.day }!
            return entry(own.first { $0.id == id } ?? .unknown(id: id, unit: newest.unit), list)
        }
        return entries + rest.sorted {
            let order = $0.marker.name.localizedStandardCompare($1.marker.name)
            return order == .orderedSame ? $0.marker.id < $1.marker.id : order == .orderedAscending
        }
    }

    /// Die Bereiche wechseln in der Mitte zwischen zwei Abnahmen, der erste beginnt am linken, der letzte endet am rechten Rand.
    /// So steht jeder Punkt vor dem Bereich seines eigenen Befunds. Am selben Tag gilt der letzte Eintrag. Punkte älteste zuerst.
    public static func bands(_ points: [LabPoint], in period: ClosedRange<Date>) -> [LabBand] {
        let draws = points.indices.filter { $0 == points.count - 1 || points[$0].day != points[$0 + 1].day }.map { points[$0] }
        func middle(_ a: LabPoint, _ b: LabPoint) -> Date { a.date.addingTimeInterval(b.date.timeIntervalSince(a.date) / 2) }
        return draws.indices.compactMap { i in
            let point = draws[i]
            guard point.low != nil || point.high != nil else { return nil }
            return LabBand(id: point.id, from: i == 0 ? period.lowerBound : middle(draws[i - 1], point),
                           to: i == draws.count - 1 ? period.upperBound : middle(point, draws[i + 1]), low: point.low, high: point.high)
        }
    }

    /// Stand der letzten Werte. Ohne Bereich wird nichts verglichen, das darf nie nach Entwarnung aussehen.
    public static func summary(_ entries: [LabEntry]) -> LabSummary {
        var summary = LabSummary()
        for entry in entries {
            switch entry.latest.position {
            case .above, .below: summary.outside += 1
            case .within: summary.within += 1
            case nil: if entry.latest.hasRange { summary.unclear += 1 } else { summary.withoutRange += 1 }
            }
        }
        return summary
    }

    private static func entry(_ marker: LabMarker, _ list: [LabResult]) -> LabEntry {
        let newestFirst = list.sorted { $0.day > $1.day }
        let latest = newestFirst[0]
        let points: [LabPoint] = newestFirst.reversed().compactMap { result in
            func shown(_ v: Double) -> Double? { marker.convert(v, from: result.unit, to: latest.unit) }
            guard let value = shown(result.value) else { return nil }
            return LabPoint(id: result.id, day: result.day, value: value, low: result.rangeLow.flatMap(shown),
                            high: result.rangeHigh.flatMap(shown), bound: result.bound, position: result.position)
        }
        let limits = [latest.rangeLow, latest.rangeHigh].compactMap { $0 }
        var band: ClosedRange<Double>?
        if let low = latest.rangeLow, let high = latest.rangeHigh, low <= high { band = low...high }
        else if !limits.isEmpty {
            let all = points.map(\.value) + limits
            let room = max((all.max()! - all.min()!) * 0.25, abs(limits[0]) * 0.02)
            band = latest.rangeHigh.map { min(all.min()!, $0) - room...$0 } ?? limits[0]...max(all.max()!, limits[0]) + room
        }
        return LabEntry(marker: marker, results: newestFirst, latest: latest, points: points, band: band, limits: limits)
    }
}
