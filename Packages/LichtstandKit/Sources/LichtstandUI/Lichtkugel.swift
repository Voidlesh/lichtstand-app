#if canImport(SwiftUI)
import SwiftUI

/// Begleiter der App: eine Glaskugel, in der warmes Licht steht. Mit `isMoving` schwappt es leicht.
public struct LightOrb: View {
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(isMoving: Bool = false) { self.isMoving = isMoving }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isMoving || reduceMotion)) { time in
            let phase = isMoving && !reduceMotion ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) * 1.6 : 0
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                ZStack {
                    Circle().fill(RadialGradient(colors: [Theme.orbTop, Theme.orbBottom], center: .init(x: 0.35, y: 0.25), startRadius: 0, endRadius: size * 0.85))
                    ZStack {
                        Liquid(phase: phase + 1.6, level: 0.45).fill(Ramp.orb.end.opacity(0.55))
                        Liquid(phase: phase, level: 0.49).fill(LinearGradient(colors: Ramp.orb.colors, startPoint: .init(x: 0.5, y: 0.42), endPoint: .bottom))
                    }.clipShape(Circle()).padding(size * 0.075)
                    Ellipse().fill(.white.opacity(0.35)).frame(width: size * 0.3, height: size * 0.12).blur(radius: size * 0.012)
                        .rotationEffect(.degrees(-24)).offset(x: -size * 0.15, y: -size * 0.27)
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.15)], startPoint: .top, endPoint: .bottom), lineWidth: max(size * 0.02, 0.75))
                }
                .frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

/// Fläche mit einer sanften Welle als Oberkante. `level` ist ihr Abstand von oben, 0…1.
private struct Liquid: Shape {
    let phase: Double, level: Double
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for step in 0...24 {
            let t = Double(step) / 24
            path.addLine(to: CGPoint(x: rect.minX + rect.width * t, y: rect.minY + rect.height * (level + 0.055 * sin(t * 2 * .pi + phase))))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.closeSubpath()
        return path
    }
}
#endif
