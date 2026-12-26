import LichtstandKit
import LichtstandUI
import SwiftUI

struct VitalwerteView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let vitals = model.selected?.vitals ?? []
        DetailPage(title: "Vitalwerte", look: .glow(Theme.sleep), about: [
            "Verglichen wirst du mit dir selbst. Dein Bereich stammt aus deinen eigenen Messungen der letzten Wochen. Nur beim Sauerstoff gilt zusätzlich eine feste Grenze: Unter 92 % ist er immer auffällig.",
            "Ein einzelner Ausreißer sagt wenig. Mehrere Tage außerhalb des Bereichs sind ein Anlass, genauer hinzusehen.",
        ]) {
            if vitals.contains(where: { $0.value != nil || !$0.history.isEmpty }) {
                summary(VitalState(vitals))
                VStack(spacing: Abstand.card) {
                    ForEach(vitals) { (vital: VitalReport) in
                        NavigationLink { VitalDetailView(kind: vital.kind) } label: { card(vital) }.buttonStyle(.card)
                    }
                }
                Text.ganz("Lichtstand ist kein Medizinprodukt und stellt keine Diagnosen. Bei Beschwerden wende dich an eine Ärztin oder einen Arzt.")
                    .font(.footnote).foregroundStyle(Theme.textFaint).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else {
                EmptyNote(symbol: "heart", title: "Keine Vitalwerte", text: "Die Apple Watch misst sie vor allem nachts. Trage sie im Schlaf und prüfe in der Health-App, ob Lichtstand lesen darf.")
            }
        }
    }

    private func card(_ vital: VitalReport) -> some View {
        let band: ClosedRange<Double>? = if let low = vital.low, let high = vital.high, low <= high { low...high } else { nil }
        return MetricCard(symbol: vital.kind.symbol, title: vital.shortName, value: vital.valueText, status: vital.statusText, standing: vital.standing,
                          values: vital.history.map { Optional($0.value) }, band: band, color: vital.standing == .attention ? Theme.attention : Theme.sleep)
    }

    private func summary(_ state: VitalState) -> some View {
        VStack(spacing: Theme.Space.s) {
            PageTitle(state.headline, alignment: .center)
            if !state.outside.isEmpty {
                Text.ganz(state.outside.map { "\($0.name) \($0.positionWord)" }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
    }
}

private extension VitalReport {
    /// Einordnung für die Karte, ausgeschrieben.
    var statusText: String {
        guard let value else { return "Keine Messung" }
        if let low, value < low { return "Unter deinem Bereich" }
        if let high, value > high { return "Über deinem Bereich" }
        switch standing {
        case .attention: return "Niedrig"
        case .good, .okay: return "Üblicher Bereich"
        case .unknown: return "Dein Bereich entsteht noch"
        }
    }
}
