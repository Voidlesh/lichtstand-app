import LichtstandUI
import SwiftUI

/// „Das geht hinaus“ und „Das geht nie hinaus“, gleich für den Assistenten und die eigene KI.
struct Hinausliste: View {
    let leaves: [String], stays: [String]
    var note: String?
    @ScaledMetric(relativeTo: .footnote) private var symbolWidth = 18.0

    /// Gilt auf jedem Weg.
    static let never = ["Name und Geburtsdatum", "Laborwerte und Zyklus", "Blutzucker und Blutdruck", "Deine gestellten Weckzeiten"]
    static let ownEntries = "Eigene Journal-Einträge, die du nicht einzeln freigibst"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            list("Das geht hinaus", leaves, "arrow.up.right", Theme.accent)
            Divider().overlay(Theme.line)
            list("Das geht nie hinaus", stays, "lock.fill", Theme.textSoft)
            if let note { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .glassCard(padding: Theme.Space.xl)
    }

    private func list(_ title: String, _ items: [String], _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text.ganz(title).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                ZeichenReihe(alignment: .firstTextBaseline) {
                    Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(color).frame(width: symbolWidth).accessibilityHidden(true)
                } content: {
                    // Breite direkt am Text: Sonst misst er in voller Breite, wird in einer knapperen gezeichnet und verliert die letzte Zeile.
                    Text.ganz(item).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
