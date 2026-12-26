#if canImport(SwiftUI)
import SwiftUI

/// Helle Kante, an der Glas das Licht fängt: oben und unten kräftig, an den Seiten schwach.
public enum GlassEdge {
    public static let gradient = LinearGradient(stops: [.init(color: .white.opacity(0.38), location: 0), .init(color: .white.opacity(0.10), location: 0.3),
                                                        .init(color: .white.opacity(0.08), location: 0.7), .init(color: .white.opacity(0.32), location: 1)], startPoint: .top, endPoint: .bottom)
}

/// Farbwelt der Karten. Die Schlafseite stellt mit `.environment(\.cardSurface, .night)` auf Nachtblau um.
public enum CardSurface: Sendable {
    case graphite, night
    public var fill: Color { self == .night ? Theme.nightCard : Theme.card }
    public var edge: Color { self == .night ? Theme.nightLine : Theme.line }
    public var track: Color { self == .night ? Theme.nightTrack : Theme.track }
}
private struct CardSurfaceKey: EnvironmentKey { static let defaultValue = CardSurface.graphite }
public extension EnvironmentValues {
    var cardSurface: CardSurface { get { self[CardSurfaceKey.self] } set { self[CardSurfaceKey.self] = newValue } }
}

private struct Card: ViewModifier {
    let padding: CGFloat, radius: CGFloat, featured: Bool
    @Environment(\.cardSurface) private var surface
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { shape.fill(surface.fill).shadow(color: .black.opacity(featured ? 0.28 : 0.14), radius: featured ? 14 : 6, y: featured ? 6 : 2) }
            .overlay { if featured { shape.strokeBorder(GlassEdge.gradient, lineWidth: 1) } else { shape.strokeBorder(surface.edge, lineWidth: 1) } }
            .contentShape(shape)
    }
}

public extension View {
    /// Standardkarte aus Graphit. `featured` gibt ihr die helle Glaskante, z. B. für Hinweise.
    func glassCard(padding: CGFloat = Theme.Space.l, radius: CGFloat = Theme.Radius.card, featured: Bool = false) -> some View {
        modifier(Card(padding: padding, radius: radius, featured: featured))
    }

    /// Flache Zeile für lange Listen, mindestens 50 Punkt hoch.
    func rowCard() -> some View {
        padding(.leading, Theme.Space.l).padding(.trailing, Theme.Space.m).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(Theme.cardFlat, in: .rect(cornerRadius: Theme.Radius.row, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
            .contentShape(.rect(cornerRadius: Theme.Radius.row))
    }

    /// Hintergrund jeder Seite: Graphit, oben ein Schein in der Farbe des Themas, rechts auf Wunsch in einem zweiten Ton.
    func pageBackground(_ glow: Color? = nil, trailing: Color? = nil, strength: Double = 0.20) -> some View {
        background {
            ZStack(alignment: .top) {
                Theme.page
                if let glow {
                    LinearGradient(colors: [glow.opacity(strength), (trailing ?? glow).opacity(strength)], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 300).mask { LinearGradient(colors: [.black, .black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom) }
                }
            }.ignoresSafeArea()
        }
        .umbruchwache()
    }

    /// Nachthimmel der Schlafseite samt nachtblauer Karten.
    func nightSkyBackground() -> some View {
        environment(\.cardSurface, .night).background {
            ZStack(alignment: .top) {
                LinearGradient(stops: [.init(color: Theme.nightTop, location: 0), .init(color: Theme.nightPage, location: 0.45)], startPoint: .top, endPoint: .bottom)
                StarField().frame(height: 420)
            }.ignoresSafeArea()
        }
        .umbruchwache()
    }
}

/// Ruhige Sterne, bei jedem Öffnen gleich verteilt und nach unten auslaufend. Die Mitte bleibt für Titel und Zahlen frei.
public struct StarField: View {
    let count: Int
    public init(count: Int = 74) { self.count = count }
    public var body: some View {
        Canvas { context, size in
            var seed: UInt64 = 7
            func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) }
            for _ in 0..<count {
                let across = next(), x = across * size.width, y = next(), radius = 0.5 + next() * 1.5, light = 0.12 + next() * 0.4
                if abs(across - 0.5) < 0.32, y > 0.08 { continue }
                context.fill(Path(ellipseIn: CGRect(x: x, y: y * size.height, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(light * (1 - y * 0.8))))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
#endif
