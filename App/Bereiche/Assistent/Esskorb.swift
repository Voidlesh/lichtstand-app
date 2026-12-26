import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Der Korb über dem Eingabefeld: was geschätzt ist und erst auf der Prüfseite eingetragen wird.
struct Esskorb: View {
    @Environment(AppModel.self) private var model
    let basket: Basket
    let check: () -> Void, empty: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { summary.fixedSize(horizontal: true, vertical: false); Spacer(minLength: Theme.Space.s); actions }
            VStack(alignment: .leading, spacing: 0) {
                summary.padding([.top, .trailing], Theme.Space.s)
                HStack(spacing: 0) { Spacer(minLength: 0); actions }
            }
        }
        .padding(.leading, Theme.Space.m).padding(.trailing, Theme.Space.xs).padding(.vertical, Theme.Space.xs)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        // Größer nähme der Korb auf kleinen iPhones dem Gespräch den Platz.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain).accessibilityIdentifier("korb")
    }

    /// „Frühstück“, nach Mitternacht „Frühstück, gestern“, wie auf der Prüfseite.
    private var meal: String {
        let day = basket.day()
        return day == model.day ? basket.slot.name : "\(basket.slot.name), \(TagebuchDatum.inSentence(day, today: model.day))"
    }

    private var summary: some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "basket.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.food).frame(width: 32, height: 32).background(Theme.food.opacity(0.16), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text.ganz(basket.text).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.text)
                Text.ganz("\(meal), geschätzt").font(.caption).foregroundStyle(Theme.textSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Korb: \(basket.text), \(meal), geschätzt, noch nicht eingetragen")
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button(action: check) {
                Text("Prüfen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, Theme.Space.m).frame(minHeight: 36).background(Theme.selected, in: .capsule)
                    .tapArea()
            }
            .buttonStyle(.plain)
            Button(action: empty) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textSoft).tapSquare()
            }
            .buttonStyle(.plain).accessibilityLabel("Korb leeren")
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Dieselbe Mahlzeit an ihrer Stelle im Gespräch. Ein Tipp führt auch dann zur Prüfseite, wenn der Korb gerade keinen Platz hat.
struct Korbzeile: View {
    @Environment(AppModel.self) private var model
    let basket: Basket
    let check: () -> Void

    var body: some View {
        Button(action: check) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ZeichenReihe { Aktionssymbol(record: basket.record) } content: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz(basket.record.summary).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                        Text.ganz(basket.day() == model.day ? "Geschätzt. Liegt im Korb und ist noch nicht eingetragen." : "Geschätzt für \(TagebuchDatum.inSentence(basket.day(), today: model.day)). Liegt im Korb und ist noch nicht eingetragen.").font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint).padding(.top, 13).accessibilityHidden(true)
            }
            .padding(Theme.Space.m).glassCard(padding: 0, radius: 22)
        }
        .buttonStyle(.card).accessibilityElement(children: .combine).accessibilityHint("Öffnet die Prüfseite").accessibilityIdentifier("korbzeile")
    }
}
