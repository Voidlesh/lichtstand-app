import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hinweis und Nummern zum Antippen, immer vor der Antwort.
struct Notrufblock: View {
    let note: String?, calls: [HelpLine]
    var measured: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let note { Text(note.withGluedNumbers).accessibilityLabel(note).font(.footnote).foregroundStyle(Theme.textSoft) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s) { buttons }
                // Untereinander darf die Schrift eher kleiner werden als abgeschnitten.
                VStack(alignment: .leading, spacing: Theme.Space.s) { buttons }.minimumScaleFactor(0.6)
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
    }

    private var buttons: some View {
        ForEach(calls, id: \.self) { line in
            Link(destination: line.url) {
                // Kein `Label`: In einer Formularzeile rückt es Zeichen und Text weit auseinander.
                HStack(spacing: Theme.Space.s) { Image(systemName: "phone.fill").accessibilityHidden(true); Text(line.title) }.font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1).padding(.horizontal, Theme.Space.m).frame(minHeight: 44).background(Theme.cardStrong, in: .capsule)
            }
            // In einer Formularzeile löste sonst ein Tipp irgendwo alle Knöpfe aus.
            .buttonStyle(.borderless).accessibilityLabel(line.spoken)
        }
    }
}

/// Die 112, fest in der Ansicht. Sie hängt an keinem Zustand und an keiner Erkennung: Wer etwas schreibt, das die App nicht versteht, sieht sie trotzdem.
struct Notrufzeile: View {
    let text: String, action: String
    static let talk = Notrufzeile(text: "Kein Ersatz für ärztlichen Rat. Im Notfall", action: "112")
    static let meal = Notrufzeile(text: "Giftiges oder zu viele Tabletten geschluckt?", action: "Ruf die 112")

    var body: some View {
        HStack(spacing: 0) {
            // Der Abstand zählt erst bei zwei Zeilen, eine ist mit ihm niedriger als der Knopf.
            Text(text).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).padding(.vertical, Theme.Space.xs)
            Link(destination: HelpLine.emergency.url) {
                Text(action).fontWeight(.semibold).underline().foregroundStyle(Theme.text).fixedSize().padding(.horizontal, Theme.Space.xs).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless).accessibilityLabel("112 anrufen").accessibilityInputLabels(["112", "Ruf die 112", "112 anrufen"]).accessibilityIdentifier("notruf-fest")
            .accessibilityShowsLargeContentViewer { Label("Notruf 112", systemImage: "phone.fill") }
        }
        .font(.caption).frame(maxWidth: .infinity).padding(.horizontal, Theme.Space.l)
        // Größer nähme die Zeile auf kleinen iPhones dem Eingabefeld und den Antworten den Platz.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

extension View {
    /// Grund für eine Leiste am unteren Rand. Ohne ihn läge ihre Schrift auf dem, was dahinter rollt.
    func leistenGrund() -> some View {
        background {
            // Feste Höhe für den Übergang: Die Fläche reicht bis unter die Tastatur, ein Anteil davon läge dann erst hinter dem Eingabefeld.
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.page.opacity(0), Theme.page], startPoint: .top, endPoint: .bottom).frame(height: Theme.Space.xl + Theme.Space.m)
                Theme.page
            }
            .padding(.top, -Theme.Space.xl).ignoresSafeArea().allowsHitTesting(false)
        }
    }
}

/// Text einer Antwort. Aufzählungen bekommen einen Punkt und einen hängenden Einzug, am Wortlaut ändert sich nichts.
struct AntwortText: View {
    let text: String, isTorn: Bool
    init(_ text: String, isTorn: Bool = false) { self.text = text; self.isTorn = isTorn }

    var body: some View {
        let lines = AnswerLine.split(text)
        Group {
            if lines.contains(where: { $0.marker != nil }) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(lines.indices, id: \.self) { index in
                        if let marker = lines[index].marker {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) { Text(marker).foregroundStyle(Theme.textSoft); styled(lines[index].text) }
                        } else { styled(lines[index].text) }
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(text.replacingOccurrences(of: "**", with: "")).accessibilityAddTraits(.isStaticText)
            } else { styled(text) }
        }
        .font(.subheadline).lineSpacing(4).foregroundStyle(isTorn ? Theme.textFaint : Theme.text).textSelection(.enabled).padding(.top, 4)
    }

    private func styled(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let shown = text.withGluedNumbers
        return Text((try? AttributedString(markdown: shown, options: options)) ?? AttributedString(shown))
    }
}

extension String {
    /// Nur für die Anzeige: Zahl und Einheit und die Nummer der TelefonSeelsorge bleiben in einer Zeile.
    var withGluedNumbers: String {
        let number = HelpLine.counseling.rawValue
        return replacingOccurrences(of: number, with: number.replacingOccurrences(of: " ", with: "\u{A0}"))
            .replacingOccurrences(of: " %", with: "\u{A0}%").replacingOccurrences(of: " Min.", with: "\u{A0}Min.")
    }
}
