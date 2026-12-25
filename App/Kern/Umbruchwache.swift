import SwiftUI

extension View {
    /// Schaltet die Silbentrennung ab, an der Wurzel und über `umbruchwache()` auf jeder Seite mit viel Text: In Blättern kam die Einstellung
    /// der Wurzel nicht an. SwiftUI misst deutschen Text sonst mit Trennung
    /// („einge-/schlafen“), zeichnet ihn aber ohne. Dann fehlt manchmal eine Zeile, und der Text endet mit „…“.
    func ohneSilbentrennung() -> some View {
        #if DEBUG
        typesettingLanguage(Umbruchwache.language, isEnabled: !Pruefansicht.keepsHyphens)
        #else
        typesettingLanguage(Umbruchwache.language)
        #endif
    }

    /// Schaltet die Silbentrennung hier noch einmal ab und meldet im Bedientest (`-umbruch`), wenn auf dieser Seite wieder mit Silbentrennung gemessen wird. `Bediener.photograph` schlägt dann fehl.
    @ViewBuilder func umbruchwache() -> some View {
        #if DEBUG
        if Pruefansicht.watchesText { overlay(alignment: .topLeading) { Umbruchwache.Probe() }.ohneSilbentrennung() } else { ohneSilbentrennung() }
        #else
        ohneSilbentrennung()
        #endif
    }
}

enum Umbruchwache {
    /// Englisch trennt SwiftUI nicht. Betrifft nur den Umbruch, nicht Sprache oder Vorlesen.
    static let language = Locale.Language(identifier: "en")

    #if DEBUG
    /// Misst einen Beispieltext wie auf dieser Seite und einmal sicher ohne Trennung, in mehreren Breiten. Beides muss gleich hoch sein.
    /// Das gezeichnete Layout (`Text.LayoutKey`) taugt dafür nicht: Wer es liest, bekommt den Fehler nicht zu sehen.
    fileprivate struct Probe: View {
        @State private var here: [Int: CGFloat] = [:]
        @State private var plain: [Int: CGFloat] = [:]
        private static let widths = Array(stride(from: 240, through: 340, by: 10))
        private static let sample = "Schlafwert 77 · geschlafen 7 Std. 8 Min. · eingeschlafen 00:20 · aufgewacht 08:16 · 10 weitere"

        var body: some View {
            ZStack(alignment: .topLeading) {
                ForEach(Self.widths, id: \.self) { width in
                    text(width).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { here[width] = $0 }
                    text(width).typesettingLanguage(Umbruchwache.language).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { plain[width] = $0 }
                }
            }
            .hidden().frame(width: 1, height: 1, alignment: .topLeading).allowsHitTesting(false)
            .overlay {
                let wrong = Self.widths.filter { here[$0] != plain[$0] }
                if !wrong.isEmpty {
                    Color.clear.accessibilityElement().accessibilityIdentifier("umbruch")
                        .accessibilityLabel("Text wird mit Silbentrennung gemessen und endet sonst mit „…“, Breiten \(wrong)")
                }
            }
        }

        private func text(_ width: Int) -> some View { Text(Self.sample).font(.footnote).fixedSize(horizontal: false, vertical: true).frame(width: CGFloat(width)) }
    }
    #endif
}
