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

/// Übung und Satz, daneben die Pause.
struct KraftAktuell: View {
    let stand: KraftStand, isOver: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stand.exerciseText).font(.sectionTitle).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.7)
                if let text = stand.setText { Text(text).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textSoft).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let rest = stand.runningRest(isOver: isOver) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Pause").font(.caption).foregroundStyle(Theme.textSoft)
                    KraftCountdown(rest: rest).font(.figure(34)).foregroundStyle(Theme.load).minimumScaleFactor(0.6)
                }
                .frame(width: 104, alignment: .trailing)
            } else if stand.rest != nil {
                Text("Pause vorbei").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.load).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Balken: in der Pause die Restzeit, sonst die erledigten Sätze.
struct KraftBalken: View {
    let stand: KraftStand, isOver: Bool

    var body: some View {
        if let rest = stand.runningRest(isOver: isOver) {
            ProgressView(timerInterval: rest, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(Theme.load).accessibilityHidden(true)
        } else {
            LevelBar(value: stand.fraction, color: Theme.load)
        }
    }
}

/// Sperrbildschirm und Banner.
struct KraftAktivitaetAnsicht: View {
    let title: String, start: Date, stand: KraftStand
    var isOver = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "dumbbell.fill").foregroundStyle(Theme.load).accessibilityHidden(true)
                Text(title).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                KraftDauer(start: start).foregroundStyle(Theme.textSoft).frame(width: 74, alignment: .trailing)
            }
            .font(.footnote.weight(.semibold))
            KraftAktuell(stand: stand, isOver: isOver)
            KraftBalken(stand: stand, isOver: isOver)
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
            KraftCountdown(rest: rest).foregroundStyle(Theme.load).minimumScaleFactor(0.7).frame(width: 44)
        } else if stand.exercise != nil {
            Text("\(stand.set)/\(stand.sets)").monospacedDigit().foregroundStyle(Theme.text).lineLimit(1)
                .accessibilityLabel(stand.setText ?? "")
        } else {
            Image(systemName: stand.totalSets == 0 ? "plus" : "checkmark").foregroundStyle(Theme.load).accessibilityLabel(stand.exerciseText)
        }
    }
}
