#if canImport(SwiftUI)
import SwiftUI

/// Zeichen und Text. In den Bedienungshilfe-Größen steht das Zeichen über dem Text statt davor: Neben ihm passten auf einem kleinen iPhone nur acht
/// Buchstaben in eine Zeile, dann bricht jedes längere Wort mitten durch und ein Komma steht allein am Zeilenanfang.
public struct ZeichenReihe<Zeichen: View, Inhalt: View>: View {
    private let alignment: VerticalAlignment, spacing: CGFloat, icon: Zeichen, content: Inhalt
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(alignment: VerticalAlignment = .top, spacing: CGFloat = Theme.Space.m, @ViewBuilder icon: () -> Zeichen, @ViewBuilder content: () -> Inhalt) {
        self.alignment = alignment; self.spacing = spacing; self.icon = icon(); self.content = content()
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.xs)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { icon; content }
    }
}

/// Dasselbe für ein `Label` oder einen Knopf mit Zeichen. iOS setzte in den größten Schriften sonst nur die zweite Zeile unter das Zeichen.
public struct ZeichenUeberText: LabelStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { Zeile(configuration: configuration) }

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

/// Zeichen und Titel eines Knopfs, `Button(ganz:systemImage:)` nimmt sie überall. Ein Menü zeichnet iOS selbst, dort steht `Button(…, systemImage:)`.
public struct Knopfzeichen: View {
    let title: String, systemImage: String
    public var body: some View { Label(ganz: title, systemImage: systemImage).labelStyle(ZeichenUeberText()) }
}
#endif
