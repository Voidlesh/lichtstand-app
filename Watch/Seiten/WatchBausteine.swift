import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Weicher Lichtschein hinter einer Seite; im Always-On-Zustand aus.
struct NightGlow: View {
    let color: Color
    @Environment(\.isLuminanceReduced) private var isDimmed
    var body: some View {
        ZStack {
            Theme.night
            if !isDimmed {
                RadialGradient(colors: [color.opacity(0.28), .clear], center: .init(x: 0.5, y: -0.05), startRadius: 0, endRadius: 210)
            }
        }.ignoresSafeArea()
    }
}

extension View {
    /// Einheitlicher Rand der Hauptseiten. Rechts liegen die Seitenpunkte der senkrechten TabView, dort bleibt mehr frei.
    func pageInset() -> some View { padding(.leading, 4).padding(.trailing, 12) }
}

/// Bogenfenster ohne eigene Bewegung, für Werte, die sich beim Drehen der Krone sofort ändern.
struct ArchMeter<Label: View>: View {
    let fraction: Double, color: Color, label: (Color) -> Label
    @Environment(\.isLuminanceReduced) private var isDimmed
    init(fraction: Double, color: Color, @ViewBuilder label: @escaping (Color) -> Label) { self.fraction = fraction; self.color = color; self.label = label }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ArchShape().fill(Theme.card)
                Theme.light(color)
                    .frame(height: geo.size.height * level)
                    .opacity(isDimmed ? 0.4 : 1)
                if isDimmed { label(Theme.text).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { TwoTone(level: level, content: label) }
            }
            .clipShape(ArchShape())
            .overlay(ArchShape().strokeBorder(Theme.text.opacity(0.25), lineWidth: 1))
        }
    }
    private var level: Double { min(max(fraction, 0), 1) }
}

/// Kurve 0…100 über den Tag, mit Uhrzeiten am Rand.
struct DayCurve: View {
    let name: String, samples: [Sample], color: Color
    var body: some View {
        Chart(samples, id: \.date) { sample in
            AreaMark(x: .value("Zeit", sample.date), y: .value(name, sample.value))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.03)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Zeit", sample.date), y: .value(name, sample.value))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) im Tagesverlauf")
        .accessibilityValue(summary)
    }
    private var summary: String {
        let values = samples.map(\.value)
        guard let low = values.min(), let high = values.max() else { return "keine Daten" }
        return "zwischen \(Int(low.rounded())) und \(Int(high.rounded()))"
    }
}

/// Hinweis mit Grund und nächstem Schritt.
struct WatchNote: View {
    let symbol: String, title: String, text: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.recovery).accessibilityHidden(true)
            Text(title).font(.system(.headline, design: .serif)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            Text(text).font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct PageTitle: View {
    let title: String, detail: String?
    init(_ title: String, detail: String? = nil) { self.title = title; self.detail = detail }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(.title3, design: .serif, weight: .medium)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if let detail { Text(detail).font(.caption2).foregroundStyle(Theme.textFaint) }
        }.lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// Kurzer Satz in einer Zeile. Passt er auch etwas kleiner nicht hinein, bricht er in zwei ähnlich lange Zeilen um.
struct BalancedLine: View {
    let text: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).font(.caption2).lineLimit(1)
            Text(text).font(.system(size: 12)).lineLimit(1)
            Text(WatchText.balanced(text)).font(.caption2).lineLimit(2).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Theme.textSoft)
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum WatchText {
    private static let german = Locale(identifier: "de_DE")
    /// Zeilenumbruch an der Wortgrenze, die der Mitte am nächsten liegt.
    static func balanced(_ text: String) -> String {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return text }
        var best = text, shortest = Int.max
        for i in 1..<words.count {
            let first = words[..<i].joined(separator: " "), second = words[i...].joined(separator: " ")
            let longer = max(first.count, second.count)
            if longer < shortest { shortest = longer; best = first + "\n" + second }
        }
        return best
    }
    static func score(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))" } ?? "–" }
    static func weight(_ kg: Double) -> String { kg.formatted(.number.precision(.fractionLength(0...2)).locale(german)) }
    static func liters(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(german)) }
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    static func day(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: german).weekday(.abbreviated).day().month(.abbreviated)) }
    static func effort(_ value: Int) -> String {
        switch value {
        case ...2: "sehr leicht"
        case 3...4: "leicht"
        case 5...6: "mittel"
        case 7...8: "hart"
        default: "sehr hart"
        }
    }
    static func set(_ kind: SetKind) -> String {
        switch kind { case .warmup: "Aufwärmen"; case .work: "Arbeitssatz"; case .drop: "Reduktion"; case .failure: "Bis zum Ende" }
    }
}
