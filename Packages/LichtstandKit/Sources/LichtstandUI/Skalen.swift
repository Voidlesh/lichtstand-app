#if canImport(SwiftUI)
import SwiftUI

/// Runde Skala aus feinen Strichen mit Zahl und Wort, z. B. für Stress.
public struct TickGauge: View {
    let value: Double?, word: String, ramp: Ramp
    public init(value: Double?, word: String, ramp: Ramp = .stress) { self.value = value; self.word = word; self.ramp = ramp }

    private var place: Double { min(max((value ?? 0) / 100, 0), 1) }

    public var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Theme.cardStrong)
                TickCircle(place: value == nil ? -1 : place, ramp: ramp).padding(size * 0.045)
                VStack(spacing: 0) {
                    Text.ganz(value.map { "\(Int($0.rounded()))" } ?? "–").font(.figure(size * 0.23)).foregroundStyle(Theme.text)
                    Text(word).font(.system(size: size * 0.13, weight: .medium)).foregroundStyle(value == nil ? Theme.textSoft : ramp.textColor(at: place))
                        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, size * 0.16)
                }
            }
            .frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(value.map { "\(Int($0.rounded())), \(word)" } ?? "keine Daten")
    }
}

private struct TickCircle: View {
    let place: Double, ramp: Ramp
    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2, count = 44
            for index in 0...count {
                let t = Double(index) / Double(count), angle = (-130 + 260 * t) * .pi / 180
                let direction = CGPoint(x: sin(angle), y: -cos(angle))
                var tick = Path()
                tick.move(to: CGPoint(x: size.width / 2 + direction.x * radius * 0.84, y: size.height / 2 + direction.y * radius * 0.84))
                tick.addLine(to: CGPoint(x: size.width / 2 + direction.x * radius, y: size.height / 2 + direction.y * radius))
                context.stroke(tick, with: .color(ramp.color(at: t).opacity(t <= place ? 1 : 0.28)), lineWidth: max(radius * 0.05, 1))
            }
        }
    }
}

/// Waagerechter Balken aus senkrechten Strichen, z. B. für Energie.
public struct TickBar: View {
    let fraction: Double, ramp: Ramp, height: CGFloat
    public init(_ fraction: Double, ramp: Ramp = .energy, height: CGFloat = 20) { self.fraction = min(max(fraction, 0), 1); self.ramp = ramp; self.height = height }
    public var body: some View {
        Canvas { context, size in
            let step: CGFloat = 6.2, count = max(Int((size.width + 2.6) / step), 1)
            for index in 0..<count {
                let t = (Double(index) + 0.5) / Double(count)
                let bar = Path(roundedRect: CGRect(x: CGFloat(index) * step, y: 0, width: 3.6, height: size.height), cornerRadius: 1.6)
                context.fill(bar, with: .color(t <= fraction ? ramp.color(at: t) : Theme.cardStrong))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

/// Verlaufsbalken mit einer Marke, z. B. für die Energiebilanz. `place` 0…1.
public struct RampBar: View {
    let place: Double, ramp: Ramp, height: CGFloat
    public init(place: Double, ramp: Ramp, height: CGFloat = 8) { self.place = min(max(place, 0), 1); self.ramp = ramp; self.height = height }
    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: ramp.colors, startPoint: .leading, endPoint: .trailing)).frame(height: height)
                Capsule().fill(Theme.text).overlay { Capsule().strokeBorder(Theme.page, lineWidth: 2) }
                    .frame(width: 9, height: height + 9).offset(x: (geo.size.width - 9) * place)
            }.frame(maxHeight: .infinity)
        }.frame(height: height + 9).accessibilityHidden(true)
    }
}

/// Gerader Balken in einer Farbe.
public struct LevelBar: View {
    let value: Double, color: Color, height: CGFloat
    public init(value: Double, color: Color, height: CGFloat = 5) { self.value = value; self.color = color; self.height = height }
    public var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(color).frame(width: g.size.width * min(max(value, 0), 1))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

/// Kleine Verlaufslinie mit persönlichem Bereich dahinter und Punkt am letzten Wert. Lücken (`nil`) werden überbrückt.
public struct Sparkline: View {
    let values: [Double?], band: ClosedRange<Double>?, limits: [Double], color: Color
    /// `limits`: Grenzen, die als feine Linie gezeichnet werden.
    public init(_ values: [Double?], band: ClosedRange<Double>? = nil, limits: [Double] = [], color: Color) {
        self.values = values; self.band = band; self.limits = limits; self.color = color
    }

    public var body: some View {
        Canvas { context, size in
            let known = values.enumerated().compactMap { (item) -> (Int, Double)? in item.element.map { (item.offset, $0) } }
            guard let last = known.last else { return }
            let all = known.map(\.1) + (band.map { [$0.lowerBound, $0.upperBound] } ?? [])
            let low = all.min() ?? 0, high = max(all.max() ?? 1, low + 0.001), inset: CGFloat = 5
            func point(_ item: (Int, Double)) -> CGPoint {
                let x = values.count > 1 ? CGFloat(item.0) / CGFloat(values.count - 1) : 1
                return CGPoint(x: inset + x * (size.width - inset * 2), y: height(item.1))
            }
            func height(_ value: Double) -> CGFloat { inset + CGFloat(1 - (value - low) / (high - low)) * (size.height - inset * 2) }
            if let band {
                let top = height(band.upperBound), bottom = height(band.lowerBound)
                context.fill(Path(roundedRect: CGRect(x: 0, y: top, width: size.width, height: max(bottom - top, 2)), cornerRadius: 4), with: .color(color.opacity(0.13)))
            }
            for limit in limits {
                var edge = Path(); edge.move(to: CGPoint(x: 0, y: height(limit))); edge.addLine(to: CGPoint(x: size.width, y: height(limit)))
                context.stroke(edge, with: .color(color.opacity(0.75)), lineWidth: 1)
            }
            var line = Path(); line.addLines(known.map(point))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            let end = point(last)
            context.fill(Path(ellipseIn: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9)), with: .color(Theme.text))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(color))
        }.accessibilityHidden(true)
    }
}
#endif
