#if canImport(SwiftUI)
import LichtstandKit
import Observation
import SwiftUI
import Synchronization

/// Ab welcher Länge ein Wort seine Trennstellen bekommt, je nach Schriftgröße. `Text.ganz` liefert `Text` und kennt die Umgebung nicht, deshalb steht der Wert hier.
/// Jede Ansicht, die ihn beim Zeichnen liest, zeichnet sich nach einem Wechsel der Schriftgröße von selbst neu.
public final class Schriftgrad: Observable, Sendable {
    public static let shared = Schriftgrad()
    private let registrar = ObservationRegistrar()
    /// Solange niemand die Schriftgröße meldet, etwa in Widgets, bekommt jedes Wort seine Trennstellen. So bricht auch in schmalen Flächen keines mitten durch.
    private let stored = Mutex(LineBreaks.longest)

    public var letters: Int {
        registrar.access(self, keyPath: \.letters)
        return stored.withLock { $0 }
    }

    func change(to size: DynamicTypeSize) {
        let new = Self.letters(size)
        guard stored.withLock({ $0 }) != new else { return }
        registrar.withMutation(of: self, keyPath: \.letters) { stored.withLock { $0 = new } }
    }

    /// So viele Buchstaben passen auf dem kleinen iPhone in eine halbe Karte und auf der kleinen Uhr in eine Zeile, erst längere Wörter brauchen dort eine Trennstelle.
    /// Schmaler ist es nur, wo `isNarrow` steht. In den Bedienungshilfe-Größen reicht schon die ganze Breite nicht.
    /// Bewusst so: In normaler Schrift darf ein Wort ab 17 Buchstaben an einer Stelle aus der Liste brechen, auch wenn es ganz in die nächste Zeile passte.
    static func letters(_ size: DynamicTypeSize) -> Int {
        switch size {
        case .xSmall, .small, .medium, .large: 17
        case .xLarge: 15
        case .xxLarge: 13
        default: LineBreaks.longest
        }
    }
}

public extension View {
    /// Einmal um die ganze App, `Scripts/pruefe.sh` prüft es.
    func schriftgradMelden() -> some View { modifier(Schriftgradmelder()) }
}

private struct Schriftgradmelder: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View { content.onChange(of: typeSize, initial: true) { Schriftgrad.shared.change(to: typeSize) } }
}
#endif
