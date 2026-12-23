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
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(summary.title).font(.system(.title3, design: .serif, weight: .medium)).foregroundStyle(Theme.text).lineLimit(2)
                line("Dauer", WatchText.clock(summary.seconds))
                if let v = summary.reading.kcal { line("Aktiv", "\(Format.number(v)) kcal") }
                if summary.kind.hasDistance, let v = summary.reading.meters { line("Strecke", "\(Format.number(v / 1000, digits: 2)) km") }
                if let v = summary.reading.average { line("Ø Puls", "\(Format.number(v)) S/min") }
                if let v = summary.reading.highest { line("Höchster Puls", "\(Format.number(v)) S/min") }
                if let strength = summary.strength { strengthLines(strength) }
                if summary.workoutID == nil {
                    Text("Apple Health legt das Training ab, sobald die Uhr entsperrt ist.").font(.caption2).foregroundStyle(Theme.textSoft)
                }
                Button { if summary.canRate { isRating = true } else { runner.close(effort: nil) } } label: {
                    Text(summary.canRate ? "Weiter" : "Fertig").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).foregroundStyle(Theme.onAccent).padding(.top, 4)
            }.padding(.horizontal, Theme.Space.s)
        }
        .background { NightGlow(color: Theme.load) }
    }

    @ViewBuilder private func strengthLines(_ session: StrengthSession) -> some View {
        let sets = session.blocks.flatMap(\.sets)
        line("Sätze", "\(sets.filter(\.done).count) von \(sets.count)")
        if session.volumeKg > 0 { line("Bewegt", "\(Format.number(session.volumeKg)) kg") }
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Theme.textSoft)
            Spacer()
            Text(value).foregroundStyle(Theme.text).monospacedDigit()
        }
        .font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.vertical, 2)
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
            Text("Wie anstrengend?").font(.system(.headline, design: .serif)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: Theme.Space.m) {
                ArchMeter(fraction: Double(level) / 10, color: Theme.load) { tone in
                    Text("\(level)").font(.figure(32)).foregroundStyle(tone)
                }.frame(width: 70)
                Text(WatchText.effort(level)).font(.footnote).foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity, alignment: .leading)
            }
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation($value, from: 1, through: 10, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Anstrengung")
            .accessibilityValue("\(level) von 10, \(WatchText.effort(level))")
            .accessibilityAdjustableAction { value = min(max(Double(level) + ($0 == .increment ? 1 : -1), 1), 10) }
            HStack(spacing: 6) {
                Button { onClose(nil) } label: { Text("Ohne").frame(maxWidth: .infinity) }.buttonStyle(.glass).accessibilityLabel("Ohne Angabe schließen")
                Button { onClose(Double(level)) } label: { Text("Sichern").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).foregroundStyle(Theme.onAccent)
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
        ScrollView {
            VStack(spacing: Theme.Space.s) {
                WatchNote(symbol: "exclamationmark.triangle.fill", title: "Noch nicht gesichert", text: "Apple Health hat das Training nicht angenommen: \(reason)")
                Button { Task { await runner.retrySaving() } } label: { Text("Erneut sichern").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).foregroundStyle(Theme.onAccent)
                Button { isAsking = true } label: { Text("Verwerfen").frame(maxWidth: .infinity) }.buttonStyle(.glass)
            }.padding(.horizontal, Theme.Space.s)
        }
        .background { NightGlow(color: Theme.attention) }
        .confirmationDialog("Training verwerfen?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { runner.discard() }
            Button("Behalten", role: .cancel) { isAsking = false }
        } message: { Text("Puls, Zeit und Sätze gehen verloren.") }
    }
}
