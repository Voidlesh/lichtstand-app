import LichtstandKit
import LichtstandUI
import SwiftUI

/// Aktueller Satz, Pause oder Abschluss.
struct StrengthPage: View {
    @Environment(TrainingRunner.self) private var runner

    var body: some View {
        if let rest = runner.rest {
            RestView(rest: rest)
        } else if let flow = runner.flow, let cursor = flow.cursor, let block = flow.currentBlock, let set = flow.currentSet {
            SetView(block: block, set: set, number: cursor.set + 1).id(set.id)
        } else {
            AllDoneView()
        }
    }
}

private struct AllDoneView: View {
    @Environment(TrainingRunner.self) private var runner
    var body: some View {
        VStack(spacing: Theme.Space.s) {
            WatchNote(symbol: "checkmark.seal.fill", title: "Alle Sätze erledigt", text: "Weitere Sätze fügst du in der Übungsliste rechts hinzu.", color: Theme.good)
            Button { runner.finish() } label: { Text.ganz("Beenden und sichern").frame(maxWidth: .infinity) }
                .mainButton()
        }.padding(.horizontal, Theme.Space.s)
    }
}

/// Kopfzeile mit Zeit und Puls.
private struct StatusLine: View {
    @Environment(TrainingRunner.self) private var runner
    var body: some View {
        HStack {
            ElapsedText()
            Spacer()
            HStack(spacing: 3) {
                Image(systemName: "heart.fill").foregroundStyle(Theme.alert)
                Text.ganz(runner.reading.heartRate.map { Format.number($0) } ?? "–").foregroundStyle(Theme.text)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Puls").accessibilityValue(runner.reading.heartRate.map { Format.number($0) } ?? "keine Messung")
        }.font(.caption2.monospacedDigit())
    }
}

private struct SetView: View {
    let block: ExerciseBlock, set: StrengthSet, number: Int
    @Environment(TrainingRunner.self) private var runner
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed
    @FocusState private var focus: Field?
    @State private var weight: Double
    @State private var amount: Double
    private enum Field: Hashable { case weight, amount }

    init(block: ExerciseBlock, set: StrengthSet, number: Int) {
        self.block = block; self.set = set; self.number = number
        _weight = State(initialValue: set.weightKg)
        _amount = State(initialValue: Double(set.seconds ?? set.reps))
    }

    private var exercise: Exercise? { model.state?.exercises.first { $0.id == block.exerciseID } }
    private var isTimed: Bool { exercise?.isTimed ?? (set.seconds != nil) }
    private var weightStep: Double {
        switch exercise?.equipment { case .barbell, .machine, .cable: 1.25; default: 1 }
    }
    /// Nur gedrehte Werte auf die Schrittweite runden, geplante bleiben wie sie sind.
    private var finalWeight: Double { weight == set.weightKg ? weight : (weight / weightStep).rounded() * weightStep }
    private var finalAmount: Int { Int(amount.rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            StatusLine()
            VStack(alignment: .leading, spacing: 0) {
                Text.ganz(exercise?.name ?? "Unbekannte Übung").font(.system(.headline)).foregroundStyle(Theme.text).lineLimit(2).minimumScaleFactor(0.75)
                Text("Satz \(number) von \(block.sets.count) · \(WatchText.set(set.kind))").font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(spacing: 6) {
                dial(.weight, "Gewicht", WatchText.weight(finalWeight), "kg")
                    .digitalCrownRotation($weight, from: 0, through: 500, by: weightStep, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .accessibilityAdjustableAction { weight = min(max(finalWeight + ($0 == .increment ? weightStep : -weightStep), 0), 500) }
                dial(.amount, isTimed ? "Dauer" : "Wiederholungen", "\(finalAmount)", isTimed ? "Sek." : "Wdh.")
                    .digitalCrownRotation($amount, from: 0, through: isTimed ? 900 : 100, by: isTimed ? 5 : 1, sensitivity: isTimed ? .medium : .low, isContinuous: false, isHapticFeedbackEnabled: true)
                    .accessibilityAdjustableAction { amount = min(max(amount + ($0 == .increment ? 1 : -1) * (isTimed ? 5 : 1), 0), isTimed ? 900 : 100) }
            }
            if !isDimmed {
                Button(action: complete) { Label(ganz: set.done ? "Ändern" : "Satz fertig", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .mainButton(Theme.strength)
                    .disabled(finalAmount == 0)
                    .handGestureShortcut(.primaryAction)
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .onAppear { focus = isTimed || set.weightKg == 0 && exercise?.equipment == .bodyweight ? .amount : .weight }
    }

    private func complete() {
        runner.completeSet(weightKg: finalWeight, reps: isTimed ? set.reps : finalAmount, seconds: isTimed ? finalAmount : nil)
    }

    private func dial(_ field: Field, _ name: String, _ value: String, _ unit: String) -> some View {
        let isActive = focus == field && !isDimmed
        return VStack(spacing: -3) {
            Text(value).font(.figure(28)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text.ganz(unit).font(.caption2).foregroundStyle(isActive ? Theme.strength : Theme.textFaint)
        }
        .padding(.top, 2).padding(.bottom, 5)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(isActive ? Theme.card : Theme.page, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isActive ? Theme.strength : Theme.line, lineWidth: isActive ? 2 : 1) }
        .contentShape(.rect)
        .focusable()
        .focused($focus, equals: field)
        .onTapGesture { focus = field }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(value) \(unit)")
    }
}

/// Satzpause: Der Ring leert sich, bis es weitergeht.
private struct RestView: View {
    let rest: ClosedRange<Date>
    @Environment(TrainingRunner.self) private var runner
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: Theme.Space.m) {
                TimelineView(.periodic(from: rest.lowerBound, by: 1)) { context in
                    RingMeter(fraction: remaining(at: context.date), ramp: .accent) {
                        Image(systemName: "timer").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
                .frame(width: 66, height: 66).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pause").font(.footnote).foregroundStyle(Theme.textSoft)
                    Text(timerInterval: rest, countsDown: true, showsHours: false).font(.figure(40)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }.frame(maxHeight: 92)
            Text.ganz(nextText).font(.caption2).foregroundStyle(Theme.textSoft).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            if !isDimmed {
                HStack(spacing: 6) {
                    Button { runner.extendRest(by: -15) } label: { Text("−15").frame(maxWidth: .infinity) }.accessibilityLabel("Pause 15 Sekunden kürzer")
                    Button { runner.extendRest(by: 15) } label: { Text("+15").frame(maxWidth: .infinity) }.accessibilityLabel("Pause 15 Sekunden länger")
                    Button { runner.cancelRest() } label: { Image(systemName: "forward.fill").frame(maxWidth: .infinity) }.accessibilityLabel("Pause überspringen")
                }.softButton()
            }
        }.padding(.horizontal, Theme.Space.s)
    }

    private func remaining(at date: Date) -> Double {
        let total = rest.upperBound.timeIntervalSince(rest.lowerBound)
        return total > 0 ? rest.upperBound.timeIntervalSince(date) / total : 0
    }
    private var nextText: String {
        guard let flow = runner.flow, let cursor = flow.cursor, let block = flow.currentBlock else { return "" }
        let name = model.state?.exercises.first { $0.id == block.exerciseID }?.name ?? "Unbekannte Übung"
        return "Danach: \(name), Satz \(cursor.set + 1)"
    }
}

/// Alle Übungen der Routine; antippen springt dorthin.
struct ExerciseList: View {
    let onSelect: () -> Void
    @Environment(TrainingRunner.self) private var runner
    @Environment(WatchModel.self) private var model

    var body: some View {
        UhrRollseite {
            VStack(spacing: 6) {
                if let flow = runner.flow {
                    Text.ganz("\(flow.doneCount) von \(flow.totalCount) Sätzen").font(.footnote).foregroundStyle(Theme.textSoft)
                    ForEach(Array(flow.session.blocks.enumerated()), id: \.element.id) { index, block in
                        row(index, block, isCurrent: flow.cursor?.block == index)
                    }
                }
            }.padding(.horizontal, Theme.Space.s)
        }
    }

    private func row(_ index: Int, _ block: ExerciseBlock, isCurrent: Bool) -> some View {
        let done = block.sets.filter(\.done).count
        let name = model.state?.exercises.first { $0.id == block.exerciseID }?.name ?? "Unbekannte Übung"
        return HStack(spacing: 4) {
            Button { runner.select(block: index); onSelect() } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text.ganz(name).font(.footnote).foregroundStyle(isCurrent ? Theme.strength : Theme.text).lineLimit(2)
                    Text.ganz("\(done) von \(block.sets.count) Sätzen").font(.caption2).foregroundStyle(done == block.sets.count ? Theme.good : Theme.textSoft)
                    LevelBar(value: Double(done) / Double(max(block.sets.count, 1)), color: done == block.sets.count ? Theme.good : Theme.strength, height: 4).padding(.top, 3)
                }
                .padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }.buttonStyle(.plain)
            Button { runner.addSet(block: index); onSelect() } label: {
                Image(systemName: "plus").foregroundStyle(Theme.textSoft).frame(width: 44, height: 44).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel("Satz zu \(name) hinzufügen")
        }
        .padding(.leading, Theme.Space.s)
        .background(isCurrent ? Theme.card : Theme.page, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
    }
}
