import Foundation

/// Verlauf je Laborwert. Umgerechnet wird nur zum Anzeigen, in die Einheit des letzten Eintrags.
public struct LabPoint: Sendable, Identifiable, Hashable {
    public var id: UUID, day: DayKey, value: Double
    public var low: Double?, high: Double?
    public var bound: LabBound, position: LabPosition?
}

public struct LabEntry: Sendable, Identifiable {
    public var id: String { marker.id }
    public var marker: LabMarker
    /// Neueste zuerst, nie leer.
    public var results: [LabResult]
    public var latest: LabResult
    /// Älteste zuerst, alles in der Einheit von `latest`.
    public var points: [LabPoint]
    /// Bereich von `latest`, nur wenn beide Grenzen da sind.
    public var band: ClosedRange<Double>?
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

    private static func entry(_ marker: LabMarker, _ list: [LabResult]) -> LabEntry {
        let newestFirst = list.sorted { $0.day > $1.day }
        let latest = newestFirst[0]
        let points: [LabPoint] = newestFirst.reversed().compactMap { result in
            func shown(_ v: Double) -> Double? { marker.convert(v, from: result.unit, to: latest.unit) }
            guard let value = shown(result.value) else { return nil }
            return LabPoint(id: result.id, day: result.day, value: value, low: result.rangeLow.flatMap(shown),
                            high: result.rangeHigh.flatMap(shown), bound: result.bound, position: result.position)
        }
        var band: ClosedRange<Double>?
        if let low = latest.rangeLow, let high = latest.rangeHigh, low <= high { band = low...high }
        return LabEntry(marker: marker, results: newestFirst, latest: latest, points: points, band: band)
    }
}
