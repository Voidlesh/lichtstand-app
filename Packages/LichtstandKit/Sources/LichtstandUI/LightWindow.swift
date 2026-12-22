#if canImport(SwiftUI)
import SwiftUI

/// Bogenfenster: unten leicht gerundet, oben ein Halbkreis. Grundform der App.
public struct ArchShape: InsettableShape {
    var inset: CGFloat = 0
    public init() {}
    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard r.width > 0, r.height > 0 else { return Path() }
        let top = min(r.width / 2, r.height), foot = min(r.width * 0.09, r.height / 4)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + top))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + top), radius: r.width / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - foot))
        p.addArc(center: CGPoint(x: r.maxX - foot, y: r.maxY - foot), radius: foot, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + foot, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + foot, y: r.maxY - foot), radius: foot, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p
    }
    public func inset(by amount: CGFloat) -> ArchShape { var c = self; c.inset += amount; return c }
}

/// Zeigt einen Wert 0…100 als Lichtstand in einem Bogenfenster.
/// `target` zeichnet zwei Marken am Rahmen (z. B. Zielbereich der Belastung).
public struct LightWindow: View {
    let value: Double?, color: Color, target: ClosedRange<Double>?, showsNumber: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    public init(value: Double?, color: Color, target: ClosedRange<Double>? = nil, showsNumber: Bool = true) {
        self.value = value; self.color = color; self.target = target; self.showsNumber = showsNumber
    }

    public var body: some View {
        GeometryReader { geo in
            let h = geo.size.height, w = geo.size.width
            ZStack(alignment: .bottom) {
                ArchShape().fill(Theme.card)
                LinearGradient(colors: [color.opacity(0.95), color.opacity(0.42)], startPoint: .top, endPoint: .bottom)
                    .frame(height: h * shown / 100)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.white.opacity(shown > 0 ? 0.75 : 0)).frame(height: max(1, w * 0.012)).shadow(color: color, radius: w * 0.08)
                    }
                if let target {
                    let low = h * target.lowerBound / 100, high = h * target.upperBound / 100
                    Rectangle().fill(Color.white.opacity(0.10))
                        .overlay(alignment: .top) { mark }
                        .overlay(alignment: .bottom) { mark }
                        .frame(height: max(3, high - low)).offset(y: -low)
                }
                if showsNumber {
                    Text(value.map { "\(Int($0.rounded()))" } ?? "–")
                        .font(.figure(w * 0.42)).foregroundStyle(Theme.text)
                        .shadow(color: Theme.night.opacity(0.85), radius: w * 0.05)
                        .contentTransition(.numericText())
                        .frame(maxHeight: .infinity).minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            .clipShape(ArchShape())
            .overlay(ArchShape().strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
        .onAppear { update(animated: true) }
        .onChange(of: value) { update(animated: true) }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(value.map { "\(Int($0.rounded())) von 100" } ?? "keine Daten")
    }

    private var mark: some View { Rectangle().fill(Color.white.opacity(0.7)).frame(height: 1.5) }

    private func update(animated: Bool) {
        let goal = min(max(value ?? 0, 0), 100)
        if reduceMotion || !animated { shown = goal } else { withAnimation(.smooth(duration: 0.9)) { shown = goal } }
    }
}

/// Der Falter: Begleiter der App. Zwei Bogenflügel, von Licht angezogen.
public struct MothMark: View {
    let color: Color
    public init(color: Color = Theme.recovery) { self.color = color }
    public var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                wing(s).rotationEffect(.degrees(-38), anchor: .bottom).offset(x: -s * 0.05)
                wing(s).rotationEffect(.degrees(38), anchor: .bottom).offset(x: s * 0.05)
                Capsule().fill(color).frame(width: s * 0.10, height: s * 0.52).offset(y: s * 0.06)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
    private func wing(_ s: CGFloat) -> some View {
        ArchShape().fill(LinearGradient(colors: [color, color.opacity(0.45)], startPoint: .top, endPoint: .bottom)).frame(width: s * 0.36, height: s * 0.62)
    }
}
#endif
