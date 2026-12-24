import SwiftUI

extension View {
    /// Meldet im Bedientest (`-umbruch`) jeden Text darin, der mit „…“ endet. `Bediener.photograph` schlägt dann fehl.
    @ViewBuilder func umbruchwache() -> some View {
        #if DEBUG
        if Pruefansicht.watchesText { modifier(Umbruchwache()) } else { self }
        #else
        self
        #endif
    }
}

#if DEBUG
private struct Umbruchwache: ViewModifier {
    func body(content: Content) -> some View {
        content.overlayPreferenceValue(Text.LayoutKey.self) { texts in
            GeometryReader { space in
                let cut = texts.filter(\.layout.isTruncated)
                if !cut.isEmpty {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityIdentifier("umbruch")
                        .accessibilityLabel("\(cut.count) Texte abgeschnitten: " + cut.map { "\($0.layout.count) Zeilen ab Höhe \(Int(space[$0.origin].y))" }.joined(separator: ", "))
                }
            }
            .allowsHitTesting(false)
        }
    }
}
#endif
