import LichtstandKit
import LichtstandUI
import SwiftUI

/// Wie Claude spricht: vier Arten zum Wischen, dazu ein eigener Wunsch.
struct PersoenlichkeitView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wish = ""
    @State private var isLoaded = false
    @FocusState private var isTyping: Bool
    @State private var shown: Persona?

    private var chosen: Persona { model.data.settings.persona }
    private var isHeld: Bool { PrivateWords.hide(memory: wish) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                Text.ganz("So antwortet Claude auf die Frage „Soll ich heute trainieren?“").font(.subheadline).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.l)
                cards
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text.ganz("So sollst du mit mir reden").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    // Über dem Feld, darunter läge der Hinweis hinter der Tastatur.
                    Text.ganz(isHeld ? "Dein Wunsch geht nicht mit, weil darin ein geschützter Wert wie Labor, Zyklus oder Wecker vorkommt." : "Zum Beispiel: „Erklär Fachwörter und fass dich kurz.“")
                        .font(.footnote).foregroundStyle(isHeld ? Theme.text : Theme.textSoft)
                    TextField(leise: "Dein Wunsch", text: $wish, axis: .vertical).lineLimit(3...8).focused($isTyping).foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading).glassCard().tippKasten($isTyping).accessibilityLabel("So sollst du mit mir reden").schreibzeileSichtbar(wish)
                        .onChange(of: wish) { if wish.count > Persona.longestWish { wish = String(wish.prefix(Persona.longestWish)) } }
                    Text.ganz("\(wish.count) von \(Persona.longestWish) Zeichen").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.l)
                Label { Text.ganz("Beides gilt ab dem nächsten Gespräch mit Claude.") } icon: { Image(systemName: "info.circle") }.labelStyle(ZeichenUeberText())
                    .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.l)
            }
            .padding(.vertical, Theme.Space.l)
        }
        .scrollDismissesKeyboard(.interactively).unterLeisteAusblenden().pageBackground(Theme.sleep, strength: 0.14).tint(Theme.accent)
        .navigationTitle("Persönlichkeit").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Die Eingabetaste macht hier einen Absatz, und auf dem kleinen iPhone verdeckt die Tastatur den Rest der Seite.
            // Oben, denn über der Tastatur schwebt der Knopf und läge auf der Ecke des Felds.
            if isTyping { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { isTyping = false } } }
        }
        .onAppear { if !isLoaded { wish = model.data.settings.toneWish; isLoaded = true } }
        // Nicht bei jedem Buchstaben sichern.
        .task(id: wish) { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { save() } }
        .onDisappear(perform: save)
    }

    private func save() {
        guard isLoaded, wish != model.data.settings.toneWish else { return }
        let new = wish
        model.update(\.settings, recompute: false) { $0.toneWish = new }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.m) {
                ForEach(Persona.allCases, id: \.self) { persona in
                    Button {
                        model.update(\.settings, recompute: false) { $0.persona = persona }
                        // Eine angeschnittene Karte rückt in die Mitte, sonst läge die gewählte halb neben dem Bildschirm.
                        withAnimation(reduceMotion ? nil : .smooth) { shown = persona }
                    } label: { PersonaKarte(persona: persona, isSelected: persona == chosen) }
                        .buttonStyle(.card).frame(width: typeSize.isAccessibilitySize ? 320 : 272).accessibilityAddTraits(persona == chosen ? .isSelected : [])
                }
            }
            .fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
        }
        .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollPosition(id: $shown, anchor: .center).scrollIndicators(.hidden)
        // Erst nach dem ersten Aufbau: Vorher kennt iOS die Karten noch nicht und bliebe bei der ersten stehen.
        .task { try? await Task.sleep(for: .milliseconds(50)); shown = chosen }
        .sensoryFeedback(.selection, trigger: chosen)
    }
}

private struct PersonaKarte: View {
    let persona: Persona, isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                FarbSymbol(symbol: persona.symbol, color: persona.color)
                Text.ganz(persona.name).font(.headline).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isSelected ? Theme.accent : Theme.textFaint).accessibilityHidden(true)
            }
            Text.ganz(persona.note).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            Text.ganz("„\(persona.example)“").font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(Theme.Space.m).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.row, style: .continuous))
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).glassCard()
        .overlay { if isSelected { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2) } }
        .accessibilityElement(children: .combine)
    }
}

extension Persona {
    var name: String { switch self { case .friendly: "Freundlich"; case .direct: "Direkt"; case .calm: "Ruhig"; case .analytic: "Zahlenmensch" } }
    fileprivate var symbol: String { switch self { case .friendly: "face.smiling.inverse"; case .direct: "arrow.right"; case .calm: "leaf.fill"; case .analytic: "number" } }
    fileprivate var color: Color { switch self { case .friendly: Theme.load; case .direct: Theme.today; case .calm: Theme.accent; case .analytic: Theme.sleep } }
    fileprivate var note: String {
        switch self {
        case .friendly: "Warm und aufmunternd, lobt auch kleine Schritte."
        case .direct: "Kurz und klar, zuerst die Antwort."
        case .calm: "Sachlich und gelassen, ordnet in Ruhe ein."
        case .analytic: "Mit Werten, Vergleichen und Gründen."
        }
    }
    fileprivate var example: String {
        switch self {
        case .friendly: "Schön, dass du Lust hast! Deine Erholung ist heute etwas niedriger. Eine lockere Runde tut dir bestimmt gut."
        case .direct: "Ja, aber locker. 30 Minuten reichen, die Intervalle kommen übermorgen."
        case .calm: "Dein Körper ist noch etwas müde, das ist nach gestern normal. Ein ruhiges Training passt gut."
        case .analytic: "Erholung 58, dein Schnitt ist 67. Die Nacht war 40 Minuten kürzer. Bleib heute bei Puls unter 140."
        }
    }
}
