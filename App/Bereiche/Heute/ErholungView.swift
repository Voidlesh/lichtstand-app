import LichtstandKit
import LichtstandUI
import SwiftUI

struct ErholungView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DetailPage(title: "Erholung", glow: Theme.recovery) {
            if let recovery = model.selected?.recovery {
                DetailHero(label: "Erholung", value: recovery.score, color: Theme.recovery, word: HeuteText.recoveryWord(recovery),
                           wordColor: Theme.color(recovery.standing), headline: recovery.headline)
                if recovery.baselineCoverage < 0.995 { baselineNote(recovery.baselineCoverage) }
                PartsSection(parts: recovery.parts, color: Theme.recovery)
            } else {
                EmptyNote(symbol: "sun.max", title: "Keine Erholung berechnet", text: "Dafür braucht Lichtstand Herzwerte aus dieser Nacht und mindestens zwei frühere Nächte zum Vergleich. Trage deine Apple Watch im Schlaf.")
            }
            heart
            TwoWeekSection(title: "14 Tage", color: Theme.recovery, metric: .recovery) { $0.recovery?.score }
            MeaningSection(
                "Der Wert schätzt, wie bereit dein Körper für neue Belastung ist. Er vergleicht deine Nacht mit deinen eigenen letzten Wochen.",
                "Eine höhere Herzfrequenzvariabilität und ein niedriger Ruhepuls sprechen für gute Erholung. Wie stark jeder Teil zählt, steht oben als Anteil.",
                "An Tagen mit niedrigem Wert passt lockere Bewegung besser als ein hartes Training. Dein Gefühl zählt trotzdem mehr als eine Zahl.")
        }
    }

    @ViewBuilder private var heart: some View {
        let vitals = (model.selected?.vitals ?? []).filter { ($0.kind == .hrv || $0.kind == .restingHeartRate) && !$0.history.isEmpty }
        if !vitals.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                SectionHeader("Herzwerte über 30 Tage")
                ForEach(vitals) { (vital: VitalReport) in VitalCard(vital: vital, color: Theme.recovery) }
            }
        }
    }

    private func baselineNote(_ coverage: Double) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Dein Vergleichswert entsteht noch").font(.headline).foregroundStyle(Theme.text)
            LevelBar(value: coverage, color: Theme.recovery)
            Text("\(Format.percent(coverage)) der nötigen Nächte sind da. Bis dahin ist der Wert eine vorsichtige Schätzung.")
                .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}
