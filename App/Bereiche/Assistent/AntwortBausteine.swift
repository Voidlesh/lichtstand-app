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

    private var sentence: some View { Text(text).foregroundStyle(Theme.textSoft) }

    private var call: some View {
        Link(destination: HelpLine.emergency.url) {
            HStack(spacing: Theme.Space.xs) {
                if !lead.isEmpty { Text(lead).foregroundStyle(Theme.textSoft) }
                Text(action).fontWeight(.semibold).underline().foregroundStyle(Theme.text)
            }
            .fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.borderless).accessibilityLabel(lead.isEmpty ? "112 anrufen" : "Im Notfall 112 anrufen").accessibilityInputLabels(["112", "Ruf die 112", "112 anrufen"]).accessibilityIdentifier("notruf-fest")
        .accessibilityShowsLargeContentViewer { Label("Notruf 112", systemImage: "phone.fill") }
    }
}

extension View {
    /// Lässt den Inhalt enden, bevor er unter Uhrzeit und Kopfleiste rollt. Ausgeblendet statt zugedeckt: So bleibt der farbige Seitengrund, wie er ist.
    /// Der Übergang liegt in der Lücke unter den Knöpfen und nimmt der Seite keine Höhe.
    func unterLeisteAusblenden() -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Theme.Space.m)
                Color.black
            }
            // Unten reicht die Maske weit über den Rand: Hinter der Eingabe blendet deren eigener Grund aus.
            .padding(.top, -Theme.Space.m).padding(.bottom, -1000).padding(.horizontal, -100)
        }
    }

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

extension Text {
    /// Mit geschützten Leerzeichen gezeichnet, vorgelesen und gefunden wird der Text selbst. Ein Schlusszeichen bleibt beim Wort davor.
    static func tidy(_ text: String) -> Text { Text(text.tidyUnits.replacingOccurrences(of: "“", with: "\u{2060}“")).accessibilityLabel(text) }
}
