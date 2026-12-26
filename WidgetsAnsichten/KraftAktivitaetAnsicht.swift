import LichtstandKit
import LichtstandUI
import SwiftUI

// Ansichten der Live-Aktivität. Sie kennen ActivityKit nicht und lassen sich deshalb auch in Tests zeichnen.

extension KraftStand {
    /// Pause, solange sie läuft. `isOver`: Ihr Ende ist erreicht, die App konnte den Stand aber noch nicht erneuern.
    func runningRest(isOver: Bool) -> ClosedRange<Date>? { isOver ? nil : rest }
    var exerciseText: String { exercise ?? (totalSets == 0 ? "Noch keine Übung" : "Alle Sätze erledigt") }
    var setText: String? { exercise == nil ? nil : "Satz \(set) von \(sets)" }
    var fraction: Double { totalSets == 0 ? 0 : Double(doneSets) / Double(totalSets) }
}

/// Zählt vom System aus weiter, ohne dass die App etwas aktualisiert.
struct KraftDauer: View {
    let start: Date
    var body: some View {
        Text(timerInterval: start...start.addingTimeInterval(86_400), countsDown: false)
            .monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1)
    }
}

struct KraftCountdown: View {
    let rest: ClosedRange<Date>
    var body: some View {
        Text(timerInterval: rest, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1)
    }
}

/// Ring, der mit der Pause abläuft. Bewegt wird er vom System.
struct KraftPausenring: View {
    let rest: ClosedRange<Date>
    var body: some View {
        ProgressView(timerInterval: rest, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            .progressViewStyle(.circular).tint(Theme.strength).accessibilityHidden(true)
    }
}

/// Übung und Satz, daneben die Pause als große Zahl mit Ring.
struct KraftAktuell: View {
    let stand: KraftStand, isOver: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(stand.exerciseText).font(.headline).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.7)
                if let text = stand.setText { Text(text).font(.subheadline.weight(.medium).monospacedDigit()).foregroundStyle(Theme.textSoft).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let rest = stand.runningRest(isOver: isOver) {
                KraftCountdown(rest: rest).font(.figure(36)).foregroundStyle(Theme.text).minimumScaleFactor(0.6).frame(width: 92, alignment: .trailing)
                KraftPausenring(rest: rest).frame(width: 40, height: 40)
            } else if stand.rest != nil {
                Text("Pause vorbei").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.strength).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Erledigte Sätze als Balken mit Zahl.
struct KraftBalken: View {
    let stand: KraftStand

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            LevelBar(value: stand.fraction, color: Theme.good, height: 6)
            Text("\(stand.doneSets) / \(stand.totalSets)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.textSoft).lineLimit(1)
                .accessibilityLabel("\(stand.doneSets) von \(stand.totalSets) Sätzen erledigt")
        }
    }
}

/// Zeichen der Einheit im Kreis.
struct KraftZeichen: View {
    let size: CGFloat
    var body: some View { ActivityDot(.done(symbol: "figure.strengthtraining.traditional", color: Theme.strength), size: size) }
}

/// Sperrbildschirm und Banner.
struct KraftAktivitaetAnsicht: View {
    let title: String, start: Date, stand: KraftStand
    var isOver = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Theme.Space.s) {
                KraftZeichen(size: 24)
                Text(title).foregroundStyle(Theme.strength).lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                KraftDauer(start: start).foregroundStyle(Theme.textSoft).frame(width: 74, alignment: .trailing)
            }
            .font(.footnote.weight(.semibold))
            KraftAktuell(stand: stand, isOver: isOver)
            KraftBalken(stand: stand)
        }
        .padding(Theme.Space.l)
        // Das System schneidet ab 160 Punkt Höhe ab, deshalb wächst die Schrift hier nur begrenzt.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Schmale Stelle der Dynamic Island: Pause als Countdown, sonst der Satz.
struct KraftKurz: View {
    let stand: KraftStand, isOver: Bool

    var body: some View {
        if let rest = stand.runningRest(isOver: isOver) {
            KraftCountdown(rest: rest).foregroundStyle(Theme.strength).minimumScaleFactor(0.7).frame(width: 44)
        } else if stand.exercise != nil {
            Text("\(stand.set)/\(stand.sets)").monospacedDigit().foregroundStyle(Theme.text).lineLimit(1)
                .accessibilityLabel(stand.setText ?? "")
        } else {
            Image(systemName: stand.totalSets == 0 ? "plus" : "checkmark").foregroundStyle(Theme.strength).accessibilityLabel(stand.exerciseText)
        }
    }
}
