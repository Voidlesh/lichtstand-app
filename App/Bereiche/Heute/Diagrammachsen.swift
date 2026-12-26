import Charts
import LichtstandUI
import SwiftUI

// Zeitachsen aller Diagramme. Die Marken wählt die App selbst, damit keine Beschriftung abgeschnitten wird:
// am Rand nach innen verankert, bei Bedienungshilfen-Schriftgrößen höchstens zwei.

struct Achsenmarke: Hashable {
    let date: Date, text: String
}

enum Achsenmarken {
    private static let german = Locale(identifier: "de_DE")

    /// Volle Stunden eines Tages oder einer Nacht.
    static func hours(_ domain: ClosedRange<Date>, isLarge: Bool) -> [Achsenmarke] {
        let calendar = Calendar.current
        let isDay = domain.upperBound.timeIntervalSince(domain.lowerBound) > 14 * 3600
        let steps: [Int] = isDay ? [isLarge ? 12 : 6] : (isLarge ? [6, 3, 1] : [2, 1])
        let all = fullHours(domain, calendar: calendar)
        for step in steps {
            let marks = all.filter { calendar.component(.hour, from: $0) % step == 0 }
            if marks.count >= (isLarge ? 1 : 2) || step == steps.last {
                return marks.prefix(isLarge ? 2 : 8).map { Achsenmarke(date: $0, text: "\(calendar.component(.hour, from: $0))\u{A0}Uhr") }
            }
        }
        return []
    }

    private static func fullHours(_ domain: ClosedRange<Date>, calendar: Calendar) -> [Date] {
        guard var hour = calendar.dateInterval(of: .hour, for: domain.lowerBound)?.start else { return [] }
        var result: [Date] = []
        while hour < domain.upperBound, result.count < 48 {
            if hour >= domain.lowerBound { result.append(hour) }
            hour = hour.addingTimeInterval(3600)
        }
        return result
    }

    /// Uhrzeiten eines kurzen Zeitraums in glatten Schritten, z. B. während eines Trainings.
    static func clock(_ domain: ClosedRange<Date>, isLarge: Bool) -> [Achsenmarke] {
        let limit = isLarge ? 2 : 5
        for minutes in [1, 5, 10, 15, 30, 60, 120, 240, 720] {
            let step = Double(minutes) * 60
            let first = (domain.lowerBound.timeIntervalSinceReferenceDate / step).rounded(.up) * step
            let last = domain.upperBound.timeIntervalSinceReferenceDate
            let marks = first > last ? [] : Array(stride(from: first, through: last, by: step).prefix(limit + 1))
            if marks.count <= limit {
                return marks.map { (seconds: Double) -> Achsenmarke in
                    let date = Date(timeIntervalSinceReferenceDate: seconds)
                    return Achsenmarke(date: date, text: Format.time(date))
                }
            }
        }
        return []
    }

    /// Einzelne Tage, vom letzten aus zurückgezählt. `atNoon` setzt die Marke unter die Mitte des Tagesbalkens.
    static func days(_ domain: ClosedRange<Date>, every step: Int, atNoon: Bool, isLarge: Bool) -> [Achsenmarke] {
        let calendar = Calendar.current
        let count = max(1, calendar.dateComponents([.day], from: domain.lowerBound, to: domain.upperBound).day ?? 1)
        let back: [Int] = isLarge ? (count > 1 ? [0, count - 1] : [0]) : Array(stride(from: 0, to: count, by: step))
        return back.reversed().compactMap { (offset: Int) -> Achsenmarke? in
            guard let day = calendar.date(byAdding: .day, value: count - 1 - offset, to: domain.lowerBound) else { return nil }
            let text = day.formatted(Date.FormatStyle(locale: german).day().month(.defaultDigits))
            return Achsenmarke(date: atNoon ? day.addingTimeInterval(43_200) : day, text: text)
        }
    }

    /// Gleichmäßig über Wochen oder Monate verteilte Daten, erste und letzte Marke an den Rändern. Bis fünf Wochen liegt jede Marke genau auf
    /// einem Tag, sonst läse man den Punkt daneben als den falschen.
    static func dates(_ domain: ClosedRange<Date>, isLarge: Bool) -> [Achsenmarke] {
        let length = domain.upperBound.timeIntervalSince(domain.lowerBound), days = length / 86_400
        let whole = Int(days.rounded()), parts = max(1, min(isLarge ? 1 : 3, whole))
        let base = Date.FormatStyle(locale: german)
        let format = days > 200 ? base.month(.abbreviated).year(.twoDigits) : base.day().month(.abbreviated)
        return (0...parts).map { (part: Int) -> Achsenmarke in
            let share = Double(part) / Double(parts)
            let day = days <= 35 && part < parts ? Calendar.current.date(byAdding: .day, value: Int((Double(whole) * share).rounded()), to: domain.lowerBound) : nil
            let date = day ?? domain.lowerBound.addingTimeInterval(length * share)
            return Achsenmarke(date: date, text: date.formatted(format))
        }
    }
}

private struct Zeitachse: ViewModifier {
    let domain: ClosedRange<Date>, showsGrid: Bool
    /// Zeichenbereich, wenn er über die Marken hinausreicht.
    var scale: ClosedRange<Date>? = nil
    let marks: (Bool) -> [Achsenmarke]
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let list = marks(typeSize.isAccessibilitySize)
        content
            .chartXScale(domain: scale ?? domain)
            .chartXAxis {
                AxisMarks(values: list.map(\.date)) { value in
                    AxisGridLine().foregroundStyle(showsGrid ? Theme.line : Color.clear)
                    AxisValueLabel(anchor: anchor(value.as(Date.self)), collisionResolution: .disabled) {
                        Text(text(value.as(Date.self), in: list)).font(.caption2).foregroundStyle(Theme.textFaint).fixedSize()
                    }
                }
            }
    }

    private func text(_ date: Date?, in list: [Achsenmarke]) -> String {
        guard let date else { return "" }
        return list.first { abs($0.date.timeIntervalSince(date)) < 1 }?.text ?? ""
    }

    /// Am linken Rand beginnt die Beschriftung an der Marke, am rechten endet sie dort, sonst steht sie mittig.
    private func anchor(_ date: Date?) -> UnitPoint {
        let shown = scale ?? domain
        let length = shown.upperBound.timeIntervalSince(shown.lowerBound)
        guard let date, length > 0 else { return .top }
        let place = date.timeIntervalSince(shown.lowerBound) / length, edge = typeSize.isAccessibilitySize ? 0.2 : 0.1
        return place < edge ? .topLeading : place > 1 - edge ? .topTrailing : .top
    }
}

extension View {
    /// Volle Stunden für einen Tag oder eine Nacht. Setzt auch den Zeitraum des Diagramms.
    func hourAxis(_ domain: ClosedRange<Date>) -> some View {
        modifier(Zeitachse(domain: domain, showsGrid: true) { Achsenmarken.hours(domain, isLarge: $0) })
    }
    func clockAxis(_ domain: ClosedRange<Date>) -> some View {
        modifier(Zeitachse(domain: domain, showsGrid: false) { Achsenmarken.clock(domain, isLarge: $0) })
    }
    func dayAxis(_ domain: ClosedRange<Date>, every days: Int, atNoon: Bool = true) -> some View {
        modifier(Zeitachse(domain: domain, showsGrid: false) { Achsenmarken.days(domain, every: days, atNoon: atNoon, isLarge: $0) })
    }
    /// Die Marken reichen über `domain`, `scale` gibt dem Diagramm nur Platz.
    func dateAxis(_ domain: ClosedRange<Date>, scale: ClosedRange<Date>? = nil) -> some View {
        modifier(Zeitachse(domain: domain, showsGrid: true, scale: scale) { Achsenmarken.dates(domain, isLarge: $0) })
    }
    func markAxis(_ domain: ClosedRange<Date>, _ marks: @escaping (Bool) -> [Achsenmarke]) -> some View {
        modifier(Zeitachse(domain: domain, showsGrid: false, marks: marks))
    }

    func valueAxis(_ values: [Double], label: @escaping (Double) -> String = { Format.number($0) }) -> some View {
        chartYAxis {
            AxisMarks(position: .trailing, values: values) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text.ganz(label(number)).font(.caption2).foregroundStyle(Theme.textFaint) }
                }
            }
        }
    }
}
