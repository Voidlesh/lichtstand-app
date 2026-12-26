import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hinweis und Nummern zum Antippen, immer vor der Antwort.
struct Notrufblock: View {
    let note: String?, calls: [HelpLine]
    /// Diese Nummern stehen als auffällige Knöpfe da, gleich groß. Für einen klaren Notfall, siehe `Priority.mainLines`.
    var main: [HelpLine] = []
    var measured: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let note { Text.ganz(note.withGluedNumbers, spoken: note).font(.footnote).foregroundStyle(Theme.textSoft) }
            if !main.isEmpty { sideBySide { loud } }
            if main.count < calls.count { sideBySide { quiet } }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
    }

    private func sideBySide(@ViewBuilder _ buttons: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s) { buttons() }
            // Untereinander darf die Schrift eher kleiner werden als abgeschnitten.
            VStack(alignment: .leading, spacing: Theme.Space.s) { buttons() }.minimumScaleFactor(0.6)
        }
    }

    /// Hörer und Name sind ein Text: Muss er schrumpfen, werden beide zusammen kleiner.
    private static func title(_ line: HelpLine) -> Text { Text("\(Image(systemName: "phone.fill"))\u{A0}\u{A0}\(line.title)").typesettingLanguage(Umbruchwache.language) }

    private var loud: some View {
        ForEach(main, id: \.self) { line in
            Link(destination: line.url) {
                Self.title(line).lineLimit(1)
            }
            .buttonStyle(.main).accessibilityLabel(line.spoken)
        }
    }

    private var quiet: some View {
        ForEach(calls.filter { !main.contains($0) }, id: \.self) { line in
            Link(destination: line.url) {
                Self.title(line).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1).padding(.horizontal, Theme.Space.m).tapArea().background(Theme.cardStrong, in: .capsule)
            }
            // In einer Formularzeile löste sonst ein Tipp irgendwo alle Knöpfe aus.
            .buttonStyle(.borderless).accessibilityLabel(line.spoken)
        }
    }
}

/// Die 112, fest in der Ansicht. Sie hängt an keinem Zustand und an keiner Erkennung: Wer etwas schreibt, das die App nicht versteht, sieht sie trotzdem.
struct Notrufzeile: View {
    /// `lead` gehört zum Knopf und steht mit der Nummer immer in einer Zeile, sonst läse man „Im 112 Notfall“.
    let text: String, lead: String, action: String
    static let talk = Notrufzeile(text: "Kein Ersatz für ärztlichen Rat.", lead: "Im\u{A0}Notfall", action: "112")
    static let meal = Notrufzeile(text: "Giftiges oder zu viele Tabletten geschluckt?", lead: "", action: "Ruf\u{A0}die\u{A0}112")

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.xs) { sentence.lineLimit(1); call }
            // Die Nummer als eigene Zeile darunter. Beim Essen beginnt der Satz erst, wo der Grund ganz deckt, sonst stößt „Schätzen“ an ihn. Ihre Tippfläche ist höher als ihre Schrift und darf unter den Satz ragen.
            VStack(spacing: -Theme.Space.m) { sentence.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, lead.isEmpty ? Theme.Space.m + Theme.Space.xs : Theme.Space.xs); call }
        }
        .font(.caption).frame(maxWidth: .infinity).padding(.horizontal, Theme.Space.l)
        // Größer nähme die Zeile auf kleinen iPhones dem Eingabefeld und den Antworten den Platz.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var sentence: some View { Text.ganz(text).foregroundStyle(Theme.textSoft) }

    private var call: some View {
        Link(destination: HelpLine.emergency.url) {
            HStack(spacing: Theme.Space.xs) {
                if !lead.isEmpty { Text.ganz(lead).foregroundStyle(Theme.textSoft) }
                Text.ganz(action).fontWeight(.semibold).underline().foregroundStyle(Theme.text)
            }
            .fixedSize().tapArea(isWide: true)
        }
        .buttonStyle(.borderless).accessibilityLabel(lead.isEmpty ? "112 anrufen" : "Im Notfall 112 anrufen").accessibilityInputLabels(["112", "Ruf die 112", "112 anrufen"]).accessibilityIdentifier("notruf-fest")
        .accessibilityShowsLargeContentViewer { Label("Notruf 112", systemImage: "phone.fill") }
    }
}

extension View {
    /// Lässt den Inhalt enden, bevor er unter Uhrzeit und Kopfleiste rollt. Ausgeblendet statt zugedeckt: So bleibt der farbige Seitengrund, wie er ist.
    /// Der Übergang liegt in der Lücke unter den Knöpfen und nimmt der Seite keine Höhe. `isBelowPills`: Dort liegen Filter, dann beginnt er erst
    /// in der Seite selbst, die oben so viel Abstand braucht.
    func unterLeisteAusblenden(isBelowPills: Bool = false) -> some View {
        mask {
            VStack(spacing: 0) {
                // Ganz oben schon ganz weg, sonst bleiben unter den runden Knöpfen Reste von Buchstaben stehen.
                LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: Theme.Space.m)
                Color.black
            }
            // Unten reicht die Maske weit über den Rand: Hinter der Eingabe blendet deren eigener Grund aus.
            .padding(.top, isBelowPills ? 0 : -Theme.Space.m).padding(.bottom, -1000).padding(.horizontal, -100)
        }
    }

    /// Eine Leiste, die unten fest steht, immer mit Grund. Einziger Weg dafür: Ohne Grund läge ein Knopf mitten auf dem Text, der dahinter rollt.
    /// Der Grund beginnt schon `Theme.Space.xl` über der Leiste und deckt an ihrem Rand ganz, so viel Abstand braucht der Inhalt an seinem Ende. `distance`: noch mehr davon.
    func untenFest(distance: CGFloat = 0, @ViewBuilder _ bar: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { bar().leistenGrund().padding(.top, distance) }
    }

    /// Dasselbe für die Handlungen eines Blatts, die auch fehlen dürfen: Ohne Handlung steht hier nichts, auch kein Grund und kein Abstand. Den Rand setzt deshalb diese
    /// Leiste und nicht der Aufrufer, sonst bliebe von einer leeren Leiste ein dunkler Block mitten auf der Karte. `height` ist dann 0.
    func untenFest(_ actions: some View, margins: EdgeInsets, distance: CGFloat = 0, height: @escaping (CGFloat) -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Group(subviews: actions) { parts in
                    if !parts.isEmpty { VStack(spacing: Theme.Space.xs) { ForEach(parts) { $0 } }.padding(margins).leistenGrund().padding(.top, distance) }
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: height)
        }
    }

    private func leistenGrund() -> some View {
        background {
            // Feste Höhe für den Übergang: Die Fläche reicht bis unter die Tastatur, ein Anteil davon läge dann erst hinter dem Eingabefeld.
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.page.opacity(0), Theme.page], startPoint: .top, endPoint: .bottom).frame(height: Theme.Space.xl)
                Theme.page
            }
            .padding(.top, -Theme.Space.xl).ignoresSafeArea().allowsHitTesting(false)
        }
    }
}

/// Blatt mit einem Text und einer Handlung, die unten fest steht. Es wird so hoch wie sein Inhalt, bei sehr großer Schrift nimmt es die ganze Höhe.
struct Textblatt<Content: View, Actions: View>: View {
    let glow: Color
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contentHeight: CGFloat = 0
    @State private var headHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0

    private var detents: Set<PresentationDetent> {
        typeSize.isAccessibilitySize ? [.large] : contentHeight > 0 && barHeight > 0 ? [.height(contentHeight + headHeight + barHeight)] : [.medium]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m, content: content)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .umbruchwache()     // am Text selbst, damit der Bedientest sie im Blatt findet und nicht auf der Seite dahinter
                    .accessibilityElement(children: .contain).accessibilityIdentifier("blatttext")
                    .padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.xl)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { headHeight = $0 }
            .scrollBounceBehavior(.basedOnSize).unterLeisteAusblenden()
            .untenFest(actions(), margins: EdgeInsets(top: Theme.Space.s, leading: Theme.Space.xl, bottom: Theme.Space.s, trailing: Theme.Space.xl)) { barHeight = $0 }
            .pageBackground(glow, strength: 0.16)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .blattHoehe(detents)
    }
}

/// Text einer Antwort. Aufzählungen bekommen einen Punkt und einen hängenden Einzug, am Wortlaut ändert sich nichts.
struct AntwortText: View {
    let text: String, isTorn: Bool
    init(_ text: String, isTorn: Bool = false) { self.text = text; self.isTorn = isTorn }
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let lines = AnswerLine.split(text)
        Group {
            if lines.contains(where: { $0.marker != nil }) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(lines.indices, id: \.self) { index in
                        if let marker = lines[index].marker, typeSize.isAccessibilitySize {
                            // Der Einzug nähme hier zu viel Breite.
                            styled("\(marker) \(lines[index].text)")
                        } else if let marker = lines[index].marker {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) { Text.ganz(marker).foregroundStyle(Theme.textSoft); styled(lines[index].text) }
                        } else { styled(lines[index].text) }
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(Self.spoken(text)).accessibilityAddTraits(.isStaticText)
            } else { styled(text) }
        }
        .font(.subheadline).lineSpacing(4).foregroundStyle(isTorn ? Theme.textFaint : Theme.text).textSelection(.enabled).padding(.top, 4)
    }

    private func styled(_ text: String) -> Text { Text(Self.parsed(text.withGluedNumbers)).typesettingLanguage(Umbruchwache.language).accessibilityLabel(Self.spoken(text)) }

    nonisolated private static func parsed(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    /// Der Wortlaut für VoiceOver, ohne die Zeichen der Auszeichnung und ohne Adressen.
    nonisolated static func spoken(_ text: String) -> String {
        AnswerLine.split(text).map { line in
            let words = String(parsed(line.text).characters)
            return if let marker = line.marker, marker != "•" { "\(marker) \(words)" } else { words }
        }.joined(separator: "\n")
    }
}

extension String {
    /// Nur für die Anzeige: Zahl und Einheit, „Im Notfall“ und die Nummer der TelefonSeelsorge bleiben in einer Zeile.
    var withGluedNumbers: String {
        let number = HelpLine.counseling.rawValue
        return replacingOccurrences(of: number, with: number.replacingOccurrences(of: " ", with: "\u{A0}")).replacingOccurrences(of: "Im Notfall", with: "Im\u{A0}Notfall").tidyUnits
    }

    /// Eine Zahl bleibt bei dem kurzen Wort danach: „4 Wochen“, „30 Min.“, „28. Dez.“, „4 von 5“, „6 × 2“, „110 kcal“. Lange Wörter dürfen in die nächste Zeile.
    var tidyUnits: String {
        replacing(#/(\d) (von|×) (\d)/#) { "\($0.1)\u{A0}\($0.2)\u{A0}\($0.3)" }
            .replacing(#/(\d\.) (Jan|Feb|März|Apr|Mai|Jun|Jul|Aug|Sep|Okt|Nov|Dez)/#) { "\($0.1)\u{A0}\($0.2)" }
            .replacing(#/(\d) (%|°|\p{L}{1,10}(?!\p{L}))/#) { "\($0.1)\u{A0}\($0.2)" }
    }
}
