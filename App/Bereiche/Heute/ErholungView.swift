import LichtstandKit
import LichtstandUI
import SwiftUI

struct ErholungView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let report = model.selected
        DetailPage(title: "Erholung", look: .landscape, about: [
            "Der Wert schätzt, wie bereit dein Körper für neue Belastung ist. Er vergleicht deine Nacht mit deinen eigenen letzten Wochen.",
            "Eine höhere Herzfrequenzvariabilität und ein niedriger Ruhepuls sprechen für gute Erholung. Wie stark jeder Teil zählt, steht auf der Seite als Anteil.",
            "An Tagen mit niedrigem Wert passt lockere Bewegung besser als ein hartes Training. Dein Gefühl zählt trotzdem mehr als eine Zahl.",
        ]) {
            if let recovery = report?.recovery {
                DetailHero(label: "Erholung", value: recovery.score, ramp: .recovery, headline: recovery.headline, standing: recovery.standing)
            }
            heart(report?.vitals ?? [])
            ZyklusHinweis(vitals: report?.vitals ?? [])
            if let recovery = report?.recovery {
                HinweisStapel(briefings: (report?.briefings ?? []).filter { $0.topic == .recovery || $0.topic == .vitals }).id(model.selectedDay)
                if recovery.baselineCoverage < 0.995 { baselineNote(recovery.baselineCoverage) }
            } else {
                EmptyNote(symbol: "leaf", title: "Keine Erholung berechnet", text: "Dafür braucht Lichtstand Herzwerte aus dieser Nacht und mindestens zwei frühere Nächte zum Vergleich. Trage deine Apple Watch im Schlaf.")
            }
            TwoWeekSection(title: "14 Tage", ramp: .recovery, metric: .recovery, text: { "\(Format.number($0)) %" }) { $0.recovery?.score }
            if let recovery = report?.recovery { PartsSection(parts: recovery.parts, color: Theme.recovery) }
        }
    }

    @ViewBuilder private func heart(_ vitals: [VitalReport]) -> some View {
        let tiles = [VitalReport.Kind.hrv, .restingHeartRate].compactMap { kind in vitals.first { $0.kind == kind && ($0.value != nil || !$0.history.isEmpty) } }
        if !tiles.isEmpty {
            PairGrid {
                ForEach(tiles) { (vital: VitalReport) in
                    NavigationLink { VitalDetailView(kind: vital.kind) } label: { HeartTile(vital: vital) }.buttonStyle(.card)
                }
            }
        }
    }

    private func baselineNote(_ coverage: Double) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text.ganz("Dein Vergleichswert entsteht noch").font(.headline).foregroundStyle(Theme.text)
            LevelBar(value: coverage, color: Theme.recovery)
            Text.ganz("\(Format.percent(coverage)) der nötigen Nächte sind da. Bis dahin ist der Wert eine vorsichtige Schätzung.")
                .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}

/// Zwei gleich breite Kacheln nebeneinander, bei sehr großer Schrift untereinander.
struct PairGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let column = GridItem(.flexible(), spacing: Abstand.card, alignment: .top)
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [column] : [column, column], spacing: Abstand.card) { content() }
    }
}

/// Ruhewert des Herzens mit Pfeil zur Mitte des eigenen Bereichs.
private struct HeartTile: View {
    let vital: VitalReport

    /// Richtung gegenüber der Mitte deines Bereichs. Kleine Abweichungen zählen als gleich.
    private var change: (symbol: String, color: Color, spoken: String)? {
        guard let value = vital.value, let low = vital.low, let high = vital.high, high > low else { return nil }
        let place = (value - (low + high) / 2) / (high - low)
        guard abs(place) >= 0.08 else { return ("equal", Theme.textSoft, "wie üblich") }
        let isUp = place > 0, isGood = isUp == (vital.kind == .hrv)
        let color = vital.standing == .attention ? Theme.attention : isGood ? Theme.good : Theme.textSoft
        let isInside = value >= low && value <= high
        return (isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill", color, isInside ? "im üblichen Bereich" : isUp ? "höher als üblich" : "niedriger als üblich")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: 6) {
                Image(systemName: vital.kind.symbol).imageScale(.small).accessibilityHidden(true)
                Text(vital.kind == .hrv ? "Ruhe-HRV" : "Ruhepuls").lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, -Theme.Space.l)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text.ganz(vital.value.map { Format.number($0) } ?? "–").scaledFigure(25).foregroundStyle(Theme.text)
                Text.ganz(vital.unit).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
                Spacer(minLength: 0)
                if let change { Image(systemName: change.symbol).font(.subheadline.weight(.bold)).foregroundStyle(change.color).accessibilityLabel(change.spoken) }
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.top, 2)
            Text.ganz(change?.spoken ?? vital.positionWord).font(.footnote).foregroundStyle(change?.color ?? Theme.textSoft).lineLimit(2).accessibilityHidden(change != nil)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}
