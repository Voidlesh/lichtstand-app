import LichtstandKit
import SwiftUI

extension View {
    /// Schaltet die Silbentrennung beim Ausmessen ab, an der Wurzel und über `umbruchwache()` auf jeder Seite mit viel Text. SwiftUI misst
    /// deutschen Text sonst mit Trennung („einge-/schlafen“). Dann fehlt manchmal eine Zeile, und der Text endet mit „…“.
    /// Gezeichnet wird trotzdem mit Trennung, das ändert nur `Text.ganz`.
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

extension Text {
    /// Text ohne Silbentrennung, gemessen und gezeichnet. Die Einstellung der umgebenden Ansicht gilt nur fürs Messen: Mit ihr allein stand
    /// „Herz-/frequenz“ da, oder ein Satz endete mit „Kalor…“, obwohl er passt. Wo Englisch falsch umbricht, helfen unsichtbare Zeichen
    /// (`LineBreaks`), vorgelesen und gefunden wird der Text selbst.
    static func ganz(_ text: String) -> Text {
        let shown = Umbruchwache.marked(text), drawn = Text(shown).typesettingLanguage(Umbruchwache.language)
        return shown == text ? drawn : drawn.accessibilityLabel(text)
    }
}

enum Umbruchwache {
    /// Englisch trennt SwiftUI nicht. Betrifft nur den Umbruch, nicht Sprache oder Vorlesen.
    static let language = Locale.Language(identifier: "en")

    static func marked(_ text: String) -> String {
        #if DEBUG
        if Pruefansicht.keepsHyphens { return text }
        #endif
        return LineBreaks.marked(text)
    }

    #if DEBUG
    /// Misst einen Beispieltext wie auf dieser Seite und einmal sicher ohne Trennung, in mehreren Breiten. Beides muss gleich hoch sein.
    /// Das gezeichnete Layout (`Text.LayoutKey`) taugt dafür nicht: Wer es liest, bekommt den Fehler nicht zu sehen.
    fileprivate struct Probe: View {
        @State private var here: [Int: CGFloat] = [:]
        @State private var plain: [Int: CGFloat] = [:]
        private static let widths = Array(stride(from: 240, through: 340, by: 10))
        /// „Hinzufügen“ zweimal, die Zeile ist genau so breit wie eins davon. Gilt der Abstand nach dem Schlusszeichen nicht als Umbruchstelle, werden es drei Zeilen.
        @State private var quoteWidth: CGFloat?
        @State private var quoteHeight: CGFloat?
        @State private var wantedHeight: CGFloat?
        private static let quote = "„Hinzufügen“"
        private static let sample = "Schlafwert 77 · geschlafen 7 Std. 8 Min. · eingeschlafen 00:20 · aufgewacht 08:16 · 10 weitere"

        var body: some View {
            ZStack(alignment: .topLeading) {
                Text.ganz(Self.quote).font(.footnote).fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { quoteWidth = $0.rounded(.up) + 1 }
                if let quoteWidth {
                    quotes("\(Self.quote) \(Self.quote)", quoteWidth).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { quoteHeight = $0 }
                    quotes("\(Self.quote)\n\(Self.quote)", quoteWidth).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wantedHeight = $0 }
                }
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
                if quoteHeight != wantedHeight {
                    Color.clear.accessibilityElement().accessibilityIdentifier("umbruch-zeichen").accessibilityLabel("Nach einem Schlusszeichen bricht der Text mitten im Wort um")
                }
            }
        }

        private func quotes(_ text: String, _ width: CGFloat) -> some View { Text.ganz(text).font(.footnote).fixedSize(horizontal: false, vertical: true).frame(width: width) }
        private func text(_ width: Int) -> some View { Text(Self.sample).font(.footnote).fixedSize(horizontal: false, vertical: true).frame(width: CGFloat(width)) }
    }
    #endif
}
