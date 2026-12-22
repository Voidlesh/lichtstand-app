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

/// Bogenfenster ohne eigene Bewegung, für Werte, die sich beim Drehen der Krone sofort ändern.
struct ArchMeter<Label: View>: View {
    let fraction: Double, color: Color, label: Label
    @Environment(\.isLuminanceReduced) private var isDimmed
    init(fraction: Double, color: Color, @ViewBuilder label: () -> Label) { self.fraction = fraction; self.color = color; self.label = label() }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ArchShape().fill(Theme.card)
                LinearGradient(colors: [color.opacity(0.9), color.opacity(0.4)], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.size.height * min(max(fraction, 0), 1))
                    .opacity(isDimmed ? 0.4 : 1)
                label.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipShape(ArchShape())
            .overlay(ArchShape().strokeBorder(Theme.text.opacity(0.25), lineWidth: 1))
        }
    }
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

enum WatchText {
    private static let german = Locale(identifier: "de_DE")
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
