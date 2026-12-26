import LichtstandUI
import SwiftUI

/// Zeichen und Text. In den Bedienungshilfe-Größen steht das Zeichen über dem Text statt davor: Neben ihm passten auf einem kleinen iPhone nur acht
/// Buchstaben in eine Zeile, dann bricht jedes längere Wort mitten durch und ein Komma steht allein am Zeilenanfang.
struct ZeichenReihe<Zeichen: View, Inhalt: View>: View {
    var alignment: VerticalAlignment = .top, spacing: CGFloat = Theme.Space.m
    @ViewBuilder let icon: Zeichen
    @ViewBuilder let content: Inhalt
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { icon; content }
    }
}

/// Dasselbe für ein `Label` oder einen Knopf mit Zeichen. iOS setzte in den größten Schriften sonst nur die zweite Zeile unter das Zeichen.
struct ZeichenUeberText: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { Zeile(configuration: configuration) }

    private struct Zeile: View {
        let configuration: Configuration
        @Environment(\.dynamicTypeSize) private var typeSize
        var body: some View {
            if typeSize.isAccessibilitySize {
                ZeichenReihe { configuration.icon } content: { configuration.title.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
            } else { Label { configuration.title } icon: { configuration.icon } }
        }
    }
}
