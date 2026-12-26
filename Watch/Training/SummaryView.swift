import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zusammenfassung, danach die gefühlte Anstrengung.
struct SummaryView: View {
    let summary: TrainingRunner.Summary
    @Environment(TrainingRunner.self) private var runner
    @State private var isRating = false

    var body: some View {
        Group {
            if isRating { EffortView { runner.close(effort: $0) } } else { overview }
        }
        #if DEBUG
        .onAppear { if Pruefansicht.training == .anstrengung { isRating = true } }
        #endif
    }

    private var overview: some View {
        UhrRollseite {
            VStack(spacing: 6) {
                SportIcon(summary.kind.symbol, color: summary.kind.color, size: 40)
                Text.ganz(summary.title).font(.system(.headline)).foregroundStyle(Theme.text).lineLimit(2).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(WatchText.clock(summary.seconds)).font(.figure(38)).foregroundStyle(summary.kind.color).lineLimit(1).minimumScaleFactor(0.7).accessibilityLabel("Dauer")
                    .accessibilityValue(WatchText.clock(summary.seconds))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    ForEach(tiles, id: \.name) { $0 }
                }
                if summary.workoutID == nil {
                    Text.ganz("Apple Health legt das Training ab, sobald die Uhr entsperrt ist.").font(.caption2).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
                }
                Button { if summary.canRate { isRating = true } else { runner.close(effort: nil) } } label: {
                    Text.ganz(summary.canRate ? "Weiter" : "Fertig").frame(maxWidth: .infinity)
                }
                .mainButton().padding(.top, 4)
            }.padding(.horizontal, Theme.Space.s)
        }
        .background { NightGlow(color: summary.kind.color) }
    }

    /// Nur gemessene Werte.
    private var tiles: [SummaryTile] {
        var result: [SummaryTile] = []
        let reading = summary.reading
        if let v = reading.kcal { result.append(SummaryTile(name: "Aktiv", value: Format.number(v), unit: "kcal")) }
        if summary.measuresDistance, let v = reading.meters { result.append(SummaryTile(name: "Strecke", value: Format.number(v / 1000, digits: 2), unit: "km")) }
        if let v = reading.average { result.append(SummaryTile(name: "Ø Puls", value: Format.number(v), unit: "S/min")) }
        if let v = reading.highest { result.append(SummaryTile(name: "Höchster Puls", value: Format.number(v), unit: "S/min")) }
        if let session = summary.strength {
            let sets = session.blocks.flatMap(\.sets)
            result.append(SummaryTile(name: "Sätze", value: "\(sets.filter(\.done).count)", unit: "von \(sets.count)"))
            if session.volumeKg > 0 { result.append(SummaryTile(name: "Bewegt", value: Format.number(session.volumeKg), unit: "kg")) }
        }
        return result
    }
}

private struct SummaryTile: View {
    let name: String, value: String, unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text.ganz(name).font(.caption2).foregroundStyle(Theme.textSoft)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text.ganz(value).font(.figure(21)).foregroundStyle(Theme.text)
                Text.ganz(unit).font(.caption2).foregroundStyle(Theme.textFaint)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.page, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Gefühlte Anstrengung 1–10 mit der Krone.
private struct EffortView: View {
    let onClose: (Double?) -> Void
    @FocusState private var hasCrown: Bool
    @State private var value = 5.0
    private var level: Int { min(max(Int(value.rounded()), 1), 10) }

    var body: some View {
        VStack(spacing: 6) {
            Text("Wie anstrengend?").font(.system(.headline)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: Theme.Space.m) {
                RingMeter(fraction: Double(level) / 10, ramp: .load) {
                    Text.ganz("\(level)").font(.figure(32)).foregroundStyle(Theme.text)
                }.frame(width: 78, height: 78)
                Text.ganz(WatchText.effort(level)).font(.headline).foregroundStyle(Ramp.load.color(at: Double(level) / 10)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation($value, from: 1, through: 10, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Anstrengung")
            .accessibilityValue("\(level) von 10, \(WatchText.effort(level))")
            .accessibilityAdjustableAction { value = min(max(Double(level) + ($0 == .increment ? 1 : -1), 1), 10) }
            HStack(spacing: 6) {
                Button { onClose(nil) } label: { Text("Ohne").frame(maxWidth: .infinity) }.softButton().accessibilityLabel("Ohne Angabe schließen")
                Button { onClose(Double(level)) } label: { Text("Sichern").frame(maxWidth: .infinity) }.mainButton()
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .background { NightGlow(color: Theme.load) }
        .onAppear { hasCrown = true }
    }
}

/// Sichern fehlgeschlagen: noch einmal versuchen oder verwerfen.
struct UnsavedView: View {
    let reason: String
    @Environment(TrainingRunner.self) private var runner
    @State private var isAsking = false

    var body: some View {
        UhrRollseite {
            VStack(spacing: Theme.Space.s) {
                WatchNote(symbol: "exclamationmark.triangle.fill", title: "Noch nicht gesichert", text: "Apple Health hat das Training nicht angenommen: \(reason)", color: Theme.attention)
                Button { Task { await runner.retrySaving() } } label: { Text.ganz("Erneut sichern").frame(maxWidth: .infinity) }
                    .mainButton()
                Button { isAsking = true } label: { Text("Verwerfen").frame(maxWidth: .infinity) }.softButton()
            }.padding(.horizontal, Theme.Space.s)
        }
        .background { NightGlow(color: Theme.attention) }
        .confirmationDialog("Training verwerfen?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { runner.discard() }
            Button("Behalten", role: .cancel) { isAsking = false }
        } message: { Text("Puls, Zeit und Sätze gehen verloren.") }
    }
}
