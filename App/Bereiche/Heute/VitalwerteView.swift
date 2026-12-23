import LichtstandKit
import LichtstandUI
import SwiftUI

struct VitalwerteView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let vitals = model.selected?.vitals ?? []
        DetailPage(title: "Vitalwerte", glow: Theme.sleep) {
            if vitals.contains(where: { $0.value != nil || !$0.history.isEmpty }) {
                summary(vitals)
                ForEach(vitals) { (vital: VitalReport) in VitalCard(vital: vital, color: Theme.sleep, showsExplanation: true) }
                MeaningSection(
                    "Verglichen wirst du mit dir selbst. Dein Bereich stammt aus deinen eigenen Messungen der letzten Wochen. Nur beim Sauerstoff gilt zusätzlich eine feste Grenze: Unter 92 % ist er immer auffällig.",
                    "Ein einzelner Ausreißer sagt wenig. Mehrere Tage außerhalb des Bereichs sind ein Anlass, genauer hinzusehen.",
                    "Lichtstand ist kein Medizinprodukt und stellt keine Diagnosen. Bei Beschwerden wende dich an eine Ärztin oder einen Arzt.")
            } else {
                EmptyNote(symbol: "heart", title: "Keine Vitalwerte", text: "Die Apple Watch misst sie vor allem nachts. Trage sie im Schlaf und prüfe in der Health-App, ob Lichtstand lesen darf.")
            }
        }
    }

    private func summary(_ vitals: [VitalReport]) -> some View {
        let judged = vitals.filter { $0.value != nil && $0.standing != .unknown }
        let striking = judged.filter { $0.standing == .attention }, harmless = judged.filter { $0.standing == .okay }
        let outside = striking + harmless
        return VStack(spacing: Theme.Space.s) {
            Text(headline(judged: judged.count, striking: striking.count, harmless: harmless.count))
                .font(.pageTitle).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            if !outside.isEmpty {
                Text(outside.map { "\($0.name) \($0.positionWord)" }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.l)
        .accessibilityElement(children: .combine)
    }

    private func headline(judged: Int, striking: Int, harmless: Int) -> String {
        if judged == 0 { return "Dein Bereich entsteht noch" }
        if striking > 0 { return "\(striking) von \(judged) auffällig" }
        return harmless == 0 ? "Alles im gewohnten Bereich" : "Nichts auffällig"
    }
}
