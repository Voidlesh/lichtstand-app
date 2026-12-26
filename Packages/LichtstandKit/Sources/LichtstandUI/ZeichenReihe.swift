#if canImport(SwiftUI)
import SwiftUI

/// Zeichen und Text. In den Bedienungshilfe-Größen steht das Zeichen über dem Text statt davor: Neben ihm passten auf einem kleinen iPhone nur acht
/// Buchstaben in eine Zeile, dann bricht jedes längere Wort mitten durch und ein Komma steht allein am Zeilenanfang.
public struct ZeichenReihe<Zeichen: View, Inhalt: View>: View {
    private let alignment: VerticalAlignment, side: HorizontalAlignment, spacing: CGFloat, icon: Zeichen, content: Inhalt
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `side`: wo das Zeichen steht, wenn es über dem Text ist.
    public init(alignment: VerticalAlignment = .top, side: HorizontalAlignment = .leading, spacing: CGFloat = Theme.Space.m, @ViewBuilder icon: () -> Zeichen, @ViewBuilder content: () -> Inhalt) {
        self.alignment = alignment; self.side = side; self.spacing = spacing; self.icon = icon(); self.content = content()
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: side, spacing: Theme.Space.xs)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { icon; content }
    }
}

/// Dasselbe für ein `Label` oder einen Knopf mit Zeichen. iOS setzte in den größten Schriften sonst nur die zweite Zeile unter das Zeichen.
/// Die Ausrichtung kommt von außen, etwa vom Knopfstil: In einem mittigen Knopf stehen Zeichen und Text mittig.
public struct ZeichenUeberText: LabelStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { Zeile(configuration: configuration) }

    private struct Zeile: View {
        let configuration: Configuration
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.multilineTextAlignment) private var textAlignment
        var body: some View {
            if typeSize.isAccessibilitySize {
                ZeichenReihe(side: side) { configuration.icon } content: { configuration.title.fixedSize(horizontal: false, vertical: true) }
            } else { Label { configuration.title } icon: { configuration.icon } }
        }
        private var side: HorizontalAlignment {
            switch textAlignment {
            case .leading: .leading
            case .center: .center
            case .trailing: .trailing
            }
        }
    }
}

/// Zeichen und Titel eines Knopfs, `Button(ganz:systemImage:)` nimmt sie überall. Ein Menü zeichnet iOS selbst, dort steht `Button(…, systemImage:)`.
public struct Knopfzeichen: View {
    let title: String, systemImage: String
    public var body: some View { Label(ganz: title, systemImage: systemImage).labelStyle(ZeichenUeberText()) }
}
#endif
