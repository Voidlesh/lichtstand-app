#if canImport(SwiftUI)
import LichtstandKit
import SwiftUI

public extension View {
    /// Schaltet die Silbentrennung beim Ausmessen ab, an der Wurzel und über `umbruchwache()` auf jeder Seite mit viel Text. SwiftUI misst
    /// deutschen Text sonst mit Trennung („einge-/schlafen“). Dann fehlt manchmal eine Zeile, und der Text endet mit „…“.
    /// Gezeichnet wird trotzdem mit Trennung, das ändert nur `Text.ganz`.
    func ohneSilbentrennung() -> some View {
        #if DEBUG
        typesettingLanguage(Umbruchwache.language, isEnabled: !Umbruchwache.keepsHyphens)
        #else
        typesettingLanguage(Umbruchwache.language)
        #endif
    }

    /// Hängt an jedem Seitengrund (`pageBackground`), damit auch an jedem Blatt.
    /// Schaltet die Silbentrennung hier noch einmal ab und meldet im Bedientest (`-umbruch`), wenn auf dieser Seite wieder mit Silbentrennung gemessen wird. `Bediener.photograph` schlägt dann fehl.
    @ViewBuilder func umbruchwache() -> some View {
        #if DEBUG
        if Umbruchwache.watchesText { overlay(alignment: .topLeading) { Umbruchwache.Probe() }.ohneSilbentrennung() } else { ohneSilbentrennung() }
        #else
        ohneSilbentrennung()
        #endif
    }
}

public extension View {
    /// Um eine Zeile mit mehreren langen Texten: Meldet im Bedientest (`-umbruch`), wenn einer davon gekürzt gezeichnet ist. Die Umbruchwache der Seite misst nur Beispieltext und sieht das nicht.
    /// Kürzt ein Stapel, obwohl Platz ist, hilft `fixedSize(horizontal: false, vertical: true)` am Text.
    @ViewBuilder func kuerzungswache() -> some View {
        #if DEBUG
        if Umbruchwache.watchesText {
            overlayPreferenceValue(Text.LayoutKey.self, alignment: .topLeading) { texts in
                if texts.contains(where: { $0.layout.isTruncated }) {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityIdentifier("umbruch-gekuerzt").accessibilityLabel("Ein Text dieser Zeile endet mit „…“")
                }
            }
        } else { self }
        #else
        self
        #endif
    }
}

public extension Text {
    /// Der Weg zu jedem Text, der nicht sicher einzeilig ist, `Scripts/pruefe.sh` verlangt ihn. Gilt auch auf der Uhr und in Widgets. Ohne Silbentrennung, gemessen und gezeichnet.
    /// Die Einstellung der umgebenden Ansicht gilt nur fürs Messen: Mit ihr allein stand „Herz-/frequenz“ da, oder ein Satz endete mit „Kalor…“, obwohl er passt. Lange Wörter bekommen unsichtbare Trennstellen
    /// (`LineBreaks`), vorgelesen und gefunden wird der Text selbst oder `spoken`.
    /// Nie `accessibilityLabel` dahinter: Welcher von zwei Namen gilt, sagt SwiftUI nicht. `Scripts/pruefe.sh` meldet es.
    /// `isNarrow`: in schmalen Spalten. Dort passt ein langes Wort auch in normaler Schrift nicht in die Zeile und braucht seine Trennstelle.
    static func ganz(_ text: String, spoken: String? = nil, isNarrow: Bool = false) -> Text {
        let shown = Umbruchwache.marked(text, isNarrow: isNarrow), name = spoken ?? text, drawn = Text(shown).typesettingLanguage(Umbruchwache.language)
        return shown == name ? drawn : drawn.accessibilityLabel(name)
    }
}

public extension Label where Title == Text, Icon == Image {
    /// Zeichen und mehrzeiliger Text, siehe `Text.ganz`.
    init(ganz text: String, systemImage: String) { self.init { Text.ganz(text) } icon: { Image(systemName: systemImage) } }
}

// Dieselben Bausteine wie bei SwiftUI, nur mit `Text.ganz` als Titel.
public extension Button where Label == Text {
    init(ganz title: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) { self.init(role: role, action: action) { Text.ganz(title) } }
}

public extension Button where Label == Knopfzeichen {
    init(ganz title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { Knopfzeichen(title: title, systemImage: systemImage) }
    }
}

public extension Toggle where Label == Text {
    init(ganz title: String, isOn: Binding<Bool>) { self.init(isOn: isOn) { Text.ganz(title) } }
}

public extension Section where Parent == Text, Content: View, Footer == EmptyView {
    init(ganz title: String, @ViewBuilder content: () -> Content) { self.init(content: content, header: { Text.ganz(title) }) }
}

public extension ProgressView where Label == Text, CurrentValueLabel == EmptyView {
    init(ganz title: String) { self.init { Text.ganz(title) } }
}

public enum Umbruchwache {
    /// Slowenisch: Dafür hat iOS kein Trennwörterbuch, und „…“ ist dort dasselbe Zeichenpaar wie im Deutschen. Betrifft nur den Umbruch, nicht Sprache oder Vorlesen.
    /// Mit Englisch trennte iOS jedes Wort, das eine Trennstelle hat, zusätzlich nach englischen Regeln („Gesundheitsw-/erte“) und brach nach „“ mitten im nächsten Wort um.
    public static let language: Locale.Language = {
        #if DEBUG
        if marksAlways || keepsHyphens { return Locale.Language(identifier: "en") }
        #endif
        return Locale.Language(identifier: "sl")
    }()

    static func marked(_ text: String, isNarrow: Bool) -> String {
        #if DEBUG
        if keepsHyphens { return text }
        if marksAlways { return LineBreaks.marked(text) }
        #endif
        return LineBreaks.marked(text, from: isNarrow ? LineBreaks.longest : Schriftgrad.shared.letters)
    }

    #if DEBUG
    /// `-umbruch`: meldet Seiten, auf denen Texte mit „…“ enden könnten.
    fileprivate static let watchesText = ProcessInfo.processInfo.arguments.contains("-umbruch")
    /// `-trennzeichen`: der alte Stand als Gegenprobe, Englisch und Trennstellen in jeder Schriftgröße („Gesundheitsw-/erte“, „umgerech-/net“).
    fileprivate static let marksAlways = ProcessInfo.processInfo.arguments.contains("-trennzeichen")
    /// `-silbentrennung`: lässt den Schutz dagegen weg, als Gegenprobe.
    fileprivate static let keepsHyphens = ProcessInfo.processInfo.arguments.contains("-silbentrennung")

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
        /// Wo ein Wort bricht, verrät die Breite des Textes: Sie ist so groß wie seine längste Zeile. `tempting` passt gerade noch, dort trennte iOS falsch.
        private struct Word { let text: String, tempting: String, widest: String, isNarrow: Bool }
        private static var words: [Word] {
            // Nach englischen Regeln standen hier „Gesundheitsw-/erte“, „Wiederhol-/ung“ und „Herzfrequenzvariabil-/ität“.
            [Word(text: "Gesundheitswerte", tempting: "Gesundheitsw-", widest: "Gesundheits-", isNarrow: true),
             Word(text: "Wiederholung", tempting: "Wiederhol-", widest: "Wieder-", isNarrow: true),
             Word(text: "Herzfrequenzvariabilität", tempting: "Herzfrequenzvariabil-", widest: "Herzfrequenzvaria-", isNarrow: true)]
            // In normaler Schrift geht das ganze Wort in die nächste Zeile, in den großen darf es brechen.
            + (Schriftgrad.shared.letters > 11 ? [Word(text: "Wert umgerechnet", tempting: "Wert umgerech-", widest: "umgerechnet", isNarrow: false)] : [])
        }
        @State private var natural: [String: CGFloat] = [:]
        @State private var widest: [String: CGFloat] = [:]
        private static let sample = "Schlafwert 77 · geschlafen 7 Std. 8 Min. · eingeschlafen 00:20 · aufgewacht 08:16 · 10 weitere"

        var body: some View {
            ZStack(alignment: .topLeading) {
                Text.ganz(Self.quote).font(.footnote).fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { quoteWidth = $0.rounded(.up) + 1 }
                if let quoteWidth {
                    quotes("\(Self.quote) \(Self.quote)", quoteWidth).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { quoteHeight = $0 }
                    quotes("\(Self.quote)\n\(Self.quote)", quoteWidth).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wantedHeight = $0 }
                }
                ForEach(Self.words, id: \.text) { word in
                    plain(word.tempting); plain(word.widest)
                    if let width = natural[word.tempting] {
                        Text.ganz(word.text, isNarrow: word.isNarrow).font(.footnote).fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widest[word.text] = $0 }.frame(width: width + 1)
                    }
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
                let broken = Self.words.filter { word in widest[word.text].map { abs($0 - (natural[word.widest] ?? $0)) > 2 } ?? false }.map(\.text)
                if !broken.isEmpty {
                    Color.clear.accessibilityElement().accessibilityIdentifier("umbruch-woerter").accessibilityLabel("Falsch oder unnötig getrennt: \(broken.joined(separator: ", "))")
                }
                if quoteHeight != wantedHeight {
                    Color.clear.accessibilityElement().accessibilityIdentifier("umbruch-zeichen").accessibilityLabel("Nach einem Schlusszeichen bricht der Text mitten im Wort um")
                }
            }
        }

        private func plain(_ text: String) -> some View {
            Text(verbatim: text).font(.footnote).fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural[text] = $0 }
        }
        private func quotes(_ text: String, _ width: CGFloat) -> some View { Text.ganz(text).font(.footnote).fixedSize(horizontal: false, vertical: true).frame(width: width) }
        private func text(_ width: Int) -> some View { Text(Self.sample).font(.footnote).fixedSize(horizontal: false, vertical: true).frame(width: CGFloat(width)) }
    }
    #endif
}
#endif
