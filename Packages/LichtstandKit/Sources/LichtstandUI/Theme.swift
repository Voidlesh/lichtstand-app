#if canImport(SwiftUI)
import LichtstandKit
import SwiftUI

/// Einzige Quelle für Farben, Abstände und Schrift. Literale Farben außerhalb dieser Datei stoppt die CI.
public enum Theme {
    // Flächen: tiefes Nachtviolett
    public static let night = Color(red: 0.071, green: 0.059, blue: 0.102)
    public static let nightRaised = Color(red: 0.110, green: 0.094, blue: 0.153)
    public static let card = Color.white.opacity(0.065)
    public static let cardStrong = Color.white.opacity(0.11)
    public static let line = Color.white.opacity(0.10)
    // Text
    public static let text = Color(red: 0.965, green: 0.949, blue: 0.980)
    public static let textSoft = Color(red: 0.745, green: 0.714, blue: 0.796)
    public static let textFaint = Color(red: 0.604, green: 0.573, blue: 0.663)
    // Die drei Hauptwerte
    public static let load = Color(red: 0.878, green: 0.549, blue: 0.886)      // Orchidee
    public static let recovery = Color(red: 0.969, green: 0.776, blue: 0.357)  // Sonne
    public static let sleep = Color(red: 0.424, green: 0.780, blue: 0.851)     // Mondwasser
    // Bedeutung
    public static let good = Color(red: 0.498, green: 0.839, blue: 0.627)
    public static let attention = Color(red: 0.965, green: 0.494, blue: 0.451)
    public static let onAccent = Color(red: 0.071, green: 0.059, blue: 0.102)

    public static func color(_ s: Standing) -> Color {
        switch s { case .good: good; case .okay: text; case .attention: attention; case .unknown: textFaint }
    }
    public static func color(_ s: SleepStage) -> Color {
        switch s {
        case .deep: sleep.opacity(0.55)
        case .core, .asleep: sleep
        case .rem: load
        case .awake, .inBed: recovery
        }
    }
    /// Zone 1…5
    public static func zone(_ index: Int) -> Color {
        [sleep.opacity(0.6), sleep, recovery, load, attention][min(max(index, 0), 4)]
    }

    public enum Space { public static let xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0 }
    public enum Radius { public static let card = 26.0, small = 14.0 }
}

public extension Font {
    /// Große Werte und Seitentitel: Serifen geben der App ihren eigenen Ton.
    static func figure(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .system(size: size, weight: .medium, design: .serif).monospacedDigit()
    }
    static let pageTitle = Font.system(.largeTitle, design: .serif, weight: .medium)
    static let sectionTitle = Font.system(.title3, design: .serif, weight: .medium)
}
#endif
