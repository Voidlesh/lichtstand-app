import LichtstandUI
import SwiftUI
import WatchKit

struct WasserPage: View {
    @Environment(WatchModel.self) private var model
    @State private var isEntering = false

    var body: some View {
        VStack(spacing: 6) {
            PageTitle("Wasser", detail: (model.isDemo ? "Beispiel, " : "") + "Ziel \(WatchText.liters(model.waterGoalMl)) l")
            HStack(spacing: Theme.Space.m) {
                ArchMeter(fraction: (model.waterMl ?? 0) / max(model.waterGoalMl, 1), color: Theme.sleep) { _ in EmptyView() }
                    .frame(width: 58).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.waterMl.map(WatchText.liters) ?? "–").font(.figure(36)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                    Text(model.waterMl == nil ? "Liter, heute noch unbekannt" : "Liter heute").font(.caption2).foregroundStyle(Theme.textSoft)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: 96)
            Button { isEntering = true } label: { Label("Eintragen", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).tint(Theme.sleep).foregroundStyle(Theme.onAccent)
        }
        .pageInset()
        .sheet(isPresented: $isEntering) { WaterEntry() }
    }
}

/// Menge mit der Krone einstellen und bestätigen.
private struct WaterEntry: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var hasCrown: Bool
    @State private var amount = 250.0
    @State private var isDone = false

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            ArchMeter(fraction: amount / 1000, color: Theme.sleep) { tone in
                VStack(spacing: 0) {
                    if isDone {
                        Image(systemName: "checkmark").font(.title2.weight(.semibold)).foregroundStyle(tone)
                    } else {
                        Text("\(milliliters)").font(.figure(30)).foregroundStyle(tone).minimumScaleFactor(0.6).lineLimit(1)
                        Text("ml").font(.caption2).foregroundStyle(tone)
                    }
                }
            }
            .frame(width: 88)
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation($amount, from: 50, through: 1000, by: 50, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Menge")
            .accessibilityValue("\(milliliters) Milliliter")
            .accessibilityAdjustableAction { direction in
                amount = min(max(amount + (direction == .increment ? 50 : -50), 50), 1000)
            }
            if model.isDemo {
                Text("Demo-Modus: kommt nicht in Apple Health").font(.caption2).foregroundStyle(Theme.textSoft)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            Button { Task { await save() } } label: {
                Text(isDone ? (model.isDemo ? "Im Beispiel" : "Gesichert") : model.isSavingWater ? "Sichert …" : "Sichern").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).tint(Theme.sleep).foregroundStyle(Theme.onAccent)
            .disabled(model.isSavingWater || isDone)
        }
        .padding(.horizontal, Theme.Space.s)
        .background { NightGlow(color: Theme.sleep) }
        .onAppear { hasCrown = true }
    }

    private var milliliters: Int { Int((amount / 50).rounded()) * 50 }

    private func save() async {
        guard await model.addWater(Double(milliliters)) else {
            WKInterfaceDevice.current().play(.failure)
            dismiss()
            return
        }
        WKInterfaceDevice.current().play(.success)
        isDone = true
        try? await Task.sleep(for: .seconds(0.9))
        dismiss()
    }
}
