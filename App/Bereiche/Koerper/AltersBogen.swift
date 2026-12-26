import LichtstandKit
import LichtstandUI
import SwiftUI

/// Nach unten gewölbte Jahresskala. Unten in der Mitte steht das Kalenderalter, links davon jünger, rechts älter.
/// Der farbige Abschnitt reicht vom biologischen Alter (Ring) bis zum Kalenderalter (Punkt).
struct AltersBogen: View {
    let chronological: Double, biological: Double

    static let height: CGFloat = 188
    /// Abstand der Bandmitte vom unteren Rand. Darunter steht das Kalenderalter.
    static let foot: CGFloat = 44
    /// Weiter weicht das Ergebnis nie ab: 10 Jahre jünger, 15 Jahre älter (`docs/BERECHNUNG.md`).
    private static let youngerReach = 10.0, olderReach = 15.0
    /// Halbe Breite des Bands im Bogenmaß und der Teil davon, auf dem Werte liegen.
    private static let bandReach = 1.15, valueReach = 1.1

    private var shown: Double { min(max(biological, chronological - Self.youngerReach), chronological + Self.olderReach) }
    /// Jahre zwischen Mitte und Rand. Bei großen Unterschieden rückt die Skala zusammen.
    private var span: Double { max(7, abs(shown - chronological) * 1.15) }
    private func angle(_ year: Double) -> Double { (year - chronological) / span * Self.valueReach }

    var body: some View {
        Canvas { context, size in
            let dial = Dial(size: size)
            // Das Band läuft wie die Striche zu beiden Enden hin aus.
            let band = Theme.track.opacity(0.92), clear = Theme.track.opacity(0)
            context.stroke(dial.arc(from: -Self.bandReach, to: Self.bandReach), with: .linearGradient(
                Gradient(stops: [.init(color: clear, location: 0), .init(color: band, location: 0.24), .init(color: band, location: 0.76), .init(color: clear, location: 1)]),
                startPoint: dial.point(-Self.bandReach), endPoint: dial.point(Self.bandReach)), lineWidth: 17)
            drawTicks(context, dial)
            drawYears(context, dial)
            drawDifference(context, dial)
        }
        .frame(height: Self.height).allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Altersskala")
        .accessibilityValue("Kalenderalter \(Format.number(chronological, digits: 1)), biologisches Alter \(Format.number(biological, digits: 1))")
    }

    /// Kreis, dessen unterster Punkt in der Mitte der Fläche liegt. Winkel 0 zeigt nach unten, positive nach rechts.
    private struct Dial {
        let center: CGPoint, radius: CGFloat
        init(size: CGSize) {
            radius = min(size.width, 440) * 0.517
            center = CGPoint(x: size.width / 2, y: size.height - AltersBogen.foot - radius)
        }
        func point(_ angle: Double, _ offset: CGFloat = 0) -> CGPoint {
            CGPoint(x: center.x + (radius + offset) * CGFloat(sin(angle)), y: center.y + (radius + offset) * CGFloat(cos(angle)))
        }
        func arc(from start: Double, to end: Double) -> Path {
            var path = Path()
            path.addLines((0...60).map { step in point(start + (end - start) * Double(step) / 60) })
            return path
        }
    }

    /// Feine Striche alle 0,2 Jahre, volle Jahre kräftiger. Zum Rand hin laufen sie aus.
    private func drawTicks(_ context: GraphicsContext, _ dial: Dial) {
        let step = span <= 10 ? 0.2 : 0.5
        let first = Int(((chronological - span) / step).rounded(.up)), last = Int(((chronological + span) / step).rounded(.down))
        for index in first...last {
            let year = Double(index) * step, place = angle(year)
            let isWhole = abs(year - year.rounded()) < 0.001
            var tick = Path()
            tick.move(to: dial.point(place, -6)); tick.addLine(to: dial.point(place, 6))
            let light = (isWhole ? 0.9 : 0.42) * (1 - abs(place) / 1.2)
            context.stroke(tick, with: .color(Theme.textFaint.opacity(light)), lineWidth: 1.3)
        }
    }

    /// Wenige graue Jahreszahlen entlang des Bogens. Um das Kalenderalter herum bleibt Platz.
    private func drawYears(_ context: GraphicsContext, _ dial: Dial) {
        let step = span <= 8 ? 3 : 5
        let years = Int(chronological - span)...Int(chronological + span)
        for year in years where year % step == 0 {
            let place = angle(Double(year))
            guard (0.24...0.86).contains(abs(place)) else { continue }
            var turned = context
            let spot = dial.point(place, 23)
            turned.translateBy(x: spot.x, y: spot.y)
            turned.rotate(by: .radians(-place))
            turned.draw(Text.ganz(Format.number(Double(year), digits: 1)).font(.system(size: 13.5)).foregroundStyle(Theme.textFaint), at: .zero)
        }
    }

    private func drawDifference(_ context: GraphicsContext, _ dial: Dial) {
        let place = angle(shown), color = KoerperText.color(biological - chronological)
        context.stroke(dial.arc(from: place, to: 0), with: .color(color.mix(with: Theme.textSoft, by: 0.2)), style: StrokeStyle(lineWidth: 14, lineCap: .round, lineJoin: .round))
        dot(context, dial.point(place), radius: 9, color: Theme.text)
        dot(context, dial.point(place), radius: 6, color: color)
        let calendar = dial.point(0)
        dot(context, calendar, radius: 3.8, color: Theme.text)
        context.draw(Text.ganz(Format.number(chronological, digits: 1)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text), at: CGPoint(x: calendar.x, y: calendar.y + 29))
    }

    private func dot(_ context: GraphicsContext, _ center: CGPoint, radius: CGFloat, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }
}

/// Graugrüner Schein mit Sternen hinter dem biologischen Alter. Heller verlören graue Zeilen und Grün den Kontrast von 4,5 zu 1.
struct BioHimmel: View {
    var body: some View {
        let mist = Theme.accent.mix(with: Theme.textSoft, by: 0.55)
        ZStack(alignment: .top) {
            Theme.page
            RadialGradient(stops: [.init(color: mist.opacity(0.27), location: 0), .init(color: mist.opacity(0.13), location: 0.55), .init(color: mist.opacity(0), location: 1)],
                           center: UnitPoint(x: 0.5, y: 0.14), startRadius: 0, endRadius: 380)
            StarField().frame(height: 440)
        }
        .accessibilityHidden(true)
    }
}
