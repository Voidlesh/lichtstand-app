#if canImport(SwiftUI)
import LichtstandKit
import SwiftUI

/// Einzige Quelle für Farben, Abstände und Schrift. Literale Farben außerhalb dieser Datei stoppt die CI.
public enum Theme {
    // Flächen: neutrales Graphit, von hinten nach vorn
    public static let page = hex(0x1F2023)
    /// Kopfbereich, der sich von der Seite abhebt (Journal, Leisten).
    public static let raised = hex(0x292B30)
    public static let card = hex(0x33353C)
    /// Ruhige Zeile in langen Listen.
    public static let cardFlat = hex(0x2E3037)
    /// Fläche auf einer Karte: Kapseln, Auswahl, runde Knöpfe.
    public static let cardStrong = hex(0x43454D)
    /// Vertiefung: leere Ringe und Balken.
    public static let track = hex(0x222429)
    public static let line = hex(0x41434A)
    // Text
    public static let text = hex(0xF7F7F9)
    public static let textSoft = hex(0xB2B3BB)
    public static let textFaint = hex(0x9E9FA8)
    // Die drei Hauptwerte als einzelner Ton. Für Ringe und Balken gibt es die Verläufe in `Ramp`.
    public static let load = hex(0xF7B04E)
    public static let recovery = hex(0xA9DB45)
    public static let sleep = hex(0x8C9FF0)
    public static let energy = hex(0x86C540)
    // Bedeutung
    public static let good = hex(0x7BC98F)
    public static let attention = hex(0xF4A049)
    public static let alert = hex(0xF0705A)
    public static let neutral = hex(0xE8DC57)
    // Bereiche
    /// Knöpfe, Auswahl, Bewegung.
    public static let accent = hex(0x59BBA4)
    public static let today = hex(0x90B4FF)
    public static let strength = hex(0xF2A842)
    public static let food = hex(0xF278A8)
    public static let water = hex(0x6CB6F5)
    public static let carbs = hex(0xF7AE45), protein = hex(0xF278A8), fat = hex(0x86A2F8)
    /// Haken an erledigten Tagen.
    public static let gold = hex(0xA18742), goldEdge = hex(0xCDB061)
    /// Text und Zeichen auf hellen, kräftigen Flächen.
    public static let onAccent = hex(0x17181B)
    /// Helle Kapsel der gewählten Auswahl.
    public static let selected = hex(0xF4F4F6)
    /// Schraffur des Zielbereichs.
    public static let hatch = hex(0x8A6732), hatchLight = hex(0xA8926A)
    // Nachtflächen der Schlafseite
    public static let nightTop = hex(0x2A3152), nightPage = hex(0x151929), nightCard = hex(0x23283E), nightLine = hex(0x333A58), nightTrack = hex(0x181C2E)
    // Glaskugel des Begleiters
    public static let orbTop = hex(0x646778), orbBottom = hex(0x26272D)

    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    public static func color(_ s: Standing) -> Color {
        switch s { case .good: good; case .okay: text; case .attention: attention; case .unknown: textFaint }
    }
    public static func color(_ s: SleepStage) -> Color {
        switch s {
        case .deep: hex(0x9A7BF5)
        case .core, .asleep: hex(0x5B97F7)
        case .rem: hex(0xA9CBFB)
        case .awake, .inBed: hex(0xF5A26B)
        }
    }
    /// Zone 1…5
    public static func zone(_ index: Int) -> Color {
        [hex(0x7FA6F8), accent, recovery, load, alert][min(max(index, 0), 4)]
    }

    public enum Space { public static let xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0 }
    public enum Radius { public static let card = 26.0, row = 15.0, small = 12.0 }
}

/// Farbverlauf eines Werts vom Anfang bis zum Ende seiner Skala.
public struct Ramp: Sendable {
    public let start: Color, middle: Color, end: Color
    init(_ start: UInt32, _ middle: UInt32, _ end: UInt32) { self.start = Theme.hex(start); self.middle = Theme.hex(middle); self.end = Theme.hex(end) }
    /// Ton an der Stelle 0…1.
    public func color(at place: Double) -> Color {
        let t = min(max(place, 0), 1)
        return t < 0.5 ? start.mix(with: middle, by: t * 2) : middle.mix(with: end, by: t * 2 - 1)
    }
    /// Derselbe Ton für kleine Schrift. Das dunkle Ende wird heller, damit er auch auf `cardStrong` lesbar bleibt.
    public func textColor(at place: Double) -> Color { color(at: place).mix(with: .white, by: max(0, min(place, 1) * 2 - 1) * 0.45) }
    public var colors: [Color] { [start, middle, end] }

    public static let load = Ramp(0xFCE998, 0xF7B955, 0xEE7A35)
    public static let recovery = Ramp(0xF0F268, 0xB6E048, 0x469A2A)
    public static let sleep = Ramp(0xBAD2FB, 0x8794E2, 0x5C52CE)
    public static let energy = Ramp(0x4F9E2B, 0x82C23A, 0xB5E04A)
    /// Niedrig, mittel, hoch.
    public static let stress = Ramp(0x6FCB7F, 0xE8DC57, 0xE86049)
    public static let accent = Ramp(0x8FDCC8, 0x59BBA4, 0x3E9C86)
    public static let food = Ramp(0xFFC2DA, 0xF278A8, 0xD94C86)
    public static let water = Ramp(0xBFE2FF, 0x6CB6F5, 0x3D82D8)
    /// Energiebilanz: Defizit, ausgeglichen, Überschuss.
    public static let balance = Ramp(0xF07A3A, 0xE9E7DC, 0x6A64DC)
    static let orb = Ramp(0xFFE9A6, 0xF9BE68, 0xF08B3A)
}

public extension Font {
    /// Große Werte. Feste Größe für Rahmen, die nicht mitwachsen. In Karten und Listen `scaledFigure` benutzen.
    static func figure(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold).monospacedDigit() }
    static let pageTitle = Font.system(.title2, weight: .semibold)
    static let sectionTitle = Font.headline
}

/// Zahl, die mit der Schriftgröße des Systems wächst.
private struct ScaledFigure: ViewModifier {
    @ScaledMetric private var size: CGFloat
    init(size: CGFloat, relativeTo style: Font.TextStyle) { _size = ScaledMetric(wrappedValue: size, relativeTo: style) }
    func body(content: Content) -> some View { content.font(.figure(size)) }
}

public extension DynamicTypeSize {
    /// Wachstum für Ringe, Skalen und Kapseln, deren Rahmen die Schrift begrenzt.
    var frameScale: CGFloat { isAccessibilitySize ? 1.5 : self > .xLarge ? 1.2 : 1 }
}

public extension View {
    func scaledFigure(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> some View { modifier(ScaledFigure(size: size, relativeTo: style)) }
}
#endif
