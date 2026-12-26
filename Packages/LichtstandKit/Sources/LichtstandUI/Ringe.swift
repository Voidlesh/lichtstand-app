#if canImport(SwiftUI)
import SwiftUI

/// Ring ohne Mitte: Rille, schraffierter Zielbereich, Verlauf. Zeichnet genau den Stand `fraction`, ohne eigene Bewegung.
/// Auch für Widgets und Komplikationen.
public struct RingArc: View {
    private let fraction: Double
    private let span: Double, ramp: Ramp, lineWidth: CGFloat, target: ClosedRange<Double>?, track: Color

    /// `goal`: Endstand, über den sich der Verlauf legt. Ohne Angabe ist es der Stand selbst.
    public init(_ fraction: Double, goal: Double? = nil, ramp: Ramp, lineWidth: CGFloat, target: ClosedRange<Double>? = nil, track: Color = Theme.track) {
        self.fraction = min(max(fraction, 0), 1); self.ramp = ramp; self.lineWidth = lineWidth; self.target = target; self.track = track
        // Kleine Werte zeigen nur den Anfang des Verlaufs, sonst wäre schon ein Zehntel voll durchgefärbt.
        self.span = min(max(goal ?? fraction, 0.4), 0.97)
    }

    public var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(track, lineWidth: lineWidth)
            if let target { TargetArc(low: target.lowerBound / 100, high: target.upperBound / 100, lineWidth: lineWidth) }
            Circle().inset(by: lineWidth / 2).trim(from: 0, to: fraction)
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90)).opacity(fraction > 0 ? 1 : 0)
        }
    }

    private var gradient: AngularGradient {
        AngularGradient(colors: ramp.colors, center: .center, startAngle: .zero, endAngle: .degrees(360 * span))
    }
}

/// Schraffierter Bereich mit zwei hellen Marken. Beginnt er bei null, gibt es nur die obere Marke.
private struct TargetArc: View {
    let low: Double, high: Double, lineWidth: CGFloat

    var body: some View {
        ZStack {
            ZStack { Rectangle().fill(Theme.hatch); Hatching(gap: max(lineWidth * 0.55, 3)).stroke(Theme.hatchLight, lineWidth: max(lineWidth * 0.2, 1)) }
                .mask {
                    Circle().inset(by: lineWidth / 2).trim(from: low, to: high).stroke(style: StrokeStyle(lineWidth: lineWidth)).rotationEffect(.degrees(-90))
                }
            if low > 0 { mark(low) }
            mark(high)
        }
    }
    private func mark(_ place: Double) -> some View {
        VStack { Capsule().fill(Theme.text).frame(width: max(lineWidth * 0.2, 1.5), height: lineWidth * 1.25); Spacer(minLength: 0) }
            .padding(.top, -lineWidth * 0.125).rotationEffect(.degrees(360 * place))
    }
}

/// Schräge Linien in gleichem Abstand.
struct Hatching: Shape {
    let gap: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: gap * 1.4) {
            path.move(to: CGPoint(x: x, y: rect.maxY)); path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
        }
        return path
    }
}

/// Glasring mit einem Wert 0…100 in der Mitte. `target` schraffiert den Zielbereich.
public struct ScoreRing: View {
    let value: Double?, ramp: Ramp, target: ClosedRange<Double>?, showsNumber: Bool, showsBezel: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    /// `showsBezel: false` lässt die Glasfassung weg, z. B. auf der Uhr.
    public init(value: Double?, ramp: Ramp, target: ClosedRange<Double>? = nil, showsNumber: Bool = true, showsBezel: Bool = true) {
        self.value = value; self.ramp = ramp; self.target = target; self.showsNumber = showsNumber; self.showsBezel = showsBezel
    }

    private var goal: Double { min(max((value ?? 0) / 100, 0), 1) }

    public var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                if showsBezel { GlassDisc() }
                RingArc(shown, goal: goal, ramp: ramp, lineWidth: size * (showsBezel ? 0.08 : 0.11), target: target).padding(showsBezel ? size * 0.076 : 0)
                if showsNumber { number(size) }
            }
            .frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear(perform: update)
        .onChange(of: value) { update() }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(value.map { "\(Int($0.rounded())) Prozent" } ?? "keine Daten")
    }

    private func number(_ size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.02) {
            Text.ganz(value.map { "\(Int($0.rounded()))" } ?? "–").font(.figure(size * 0.21)).contentTransition(.numericText())
            if value != nil { Text("%").font(.system(size: size * 0.13, weight: .semibold)) }
        }
        .foregroundStyle(Theme.text).lineLimit(1)
    }

    private func update() {
        if reduceMotion { shown = goal } else { withAnimation(.smooth(duration: 0.9)) { shown = goal } }
    }
}

/// Runde Graphitscheibe mit heller Glaskante.
public struct GlassDisc: View {
    public init() {}
    public var body: some View {
        Circle().fill(Theme.card).overlay { Circle().strokeBorder(GlassEdge.gradient, lineWidth: 1) }.shadow(color: .black.opacity(0.25), radius: 8, y: 3)
    }
}

/// Einfarbiger kleiner Fortschrittsring, z. B. in Kacheln und Zeilen.
public struct MiniRing: View {
    let fraction: Double, color: Color, lineWidth: CGFloat, track: Color
    public init(_ fraction: Double, color: Color, lineWidth: CGFloat = 5, track: Color = Theme.track) {
        self.fraction = min(max(fraction, 0), 1); self.color = color; self.lineWidth = lineWidth; self.track = track
    }
    public var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(track, lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2).trim(from: 0, to: fraction).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90)).opacity(fraction > 0 ? 1 : 0)
        }.accessibilityHidden(true)
    }
}

/// Ring aus gleich langen Teilstücken, `done` davon farbig. In der Mitte ein Zeichen.
public struct SegmentRing: View {
    let done: Int, total: Int, symbol: String, color: Color, lineWidth: CGFloat
    public init(done: Int, total: Int, symbol: String, color: Color = Theme.accent, lineWidth: CGFloat = 4) {
        self.done = done; self.total = max(total, 1); self.symbol = symbol; self.color = color; self.lineWidth = lineWidth
    }
    public var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height), gap = total > 1 ? min(0.045, 0.3 / Double(total)) : 0
            ZStack {
                ForEach(0..<total, id: \.self) { index in
                    Circle().inset(by: lineWidth / 2)
                        .trim(from: Double(index) / Double(total) + gap, to: Double(index + 1) / Double(total) - gap)
                        .stroke(index < done ? color : Theme.cardStrong, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(color)
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

/// Zeichen in einem leuchtenden Ring: links an Zeilen für Bereiche und Biomarker.
public struct IconRing: View {
    /// Farbiges Stück des Rings.
    public struct Part: Sendable {
        let color: Color, fraction: Double
        public init(_ color: Color, _ fraction: Double) { self.color = color; self.fraction = fraction }
    }
    let symbol: String, color: Color, parts: [Part]
    public init(_ symbol: String, color: Color, fraction: Double = 1) { self.init(symbol, color: color, parts: [Part(color, fraction)]) }
    /// Mehrere Stücke hintereinander, was fehlt, bleibt grau.
    public init(_ symbol: String, color: Color, parts: [Part]) { self.symbol = symbol; self.color = color; self.parts = parts }
    public var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                ring(size * 0.075).shadow(color: color.opacity(0.35), radius: size * 0.08)
                Circle().fill(color.opacity(0.10)).overlay { Circle().strokeBorder(color.opacity(0.18), lineWidth: 1) }.padding(size * 0.17)
                Image(systemName: symbol).font(.system(size: size * 0.32, weight: .semibold)).foregroundStyle(color)
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }

    @ViewBuilder private func ring(_ width: CGFloat) -> some View {
        if parts.count < 2 {
            MiniRing(parts.first?.fraction ?? 0, color: parts.first?.color ?? color, lineWidth: width, track: Theme.cardStrong)
        } else {
            ZStack {
                Circle().inset(by: width / 2).stroke(Theme.cardStrong, lineWidth: width)
                ForEach(parts.indices, id: \.self) { index in
                    let start = parts[..<index].reduce(0) { $0 + $1.fraction }
                    Circle().inset(by: width / 2).trim(from: start + 0.022, to: start + max(parts[index].fraction - 0.022, 0.023))
                        .stroke(parts[index].color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
                }
            }
        }
    }
}
#endif
