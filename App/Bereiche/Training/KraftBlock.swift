import LichtstandKit
import LichtstandUI
import SwiftUI

/// Was man an einer Übung tun kann. Laufendes Training und Routine reagieren selbst darauf.
enum KraftAktion {
    case toggle(UUID), addSet, moveUp, moveDown, reorder, linkNext, unlink, replace, remove, detail, plates(Double)
}

/// Karte einer Übung mit allen Sätzen. `isLive` zeigt Haken und Werte vom letzten Mal.
struct KraftBlockKarte: View {
    @Binding var block: ExerciseBlock
    let exercise: Exercise?, last: [StrengthSet], isLive: Bool, position: Int, count: Int
    let focus: FocusState<SatzFeld?>.Binding
    let perform: (KraftAktion) -> Void
    @State private var showsNote = false

    private var isTimed: Bool { TrainingSets.isTimed(block, exercise) }
    private var weightTitle: String { exercise?.equipment == .bodyweight ? "Zusatz kg" : "kg" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if showsNote || !block.note.isEmpty { note }
            if block.sets.isEmpty {
                Text("Noch keine Sätze.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                columns
                ForEach(block.sets) { set in row(set) }
            }
            footer
        }
        .glassCard()
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                if block.supersetGroup != nil {
                    Label("Supersatz \(block.supersetGroup ?? 1)", systemImage: "link").font(.footnote.weight(.semibold)).foregroundStyle(Theme.strength)
                }
                Text(exercise?.name ?? TrainingText.unknownExercise).font(.headline).foregroundStyle(Theme.text)
                Text(subtitle).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            Spacer()
            menu
        }
    }

    private var subtitle: String {
        guard let exercise else { return "Die Übung gibt es nicht mehr, deine Sätze bleiben." }
        return (exercise.primary.map(\.name) + [exercise.equipment.name]).joined(separator: " · ")
    }

    private var menu: some View {
        Menu {
            if exercise != nil { Button("Ausführung und Verlauf", systemImage: "info.circle") { perform(.detail) } }
            Button(block.note.isEmpty ? "Notiz hinzufügen" : "Notiz löschen", systemImage: "note.text") {
                if block.note.isEmpty { showsNote = true } else { block.note = ""; showsNote = false }
            }
            Section {
                if position + 1 < count { Button("Supersatz mit nächster Übung", systemImage: "link") { perform(.linkNext) } }
                if block.supersetGroup != nil { Button("Aus Supersatz lösen", systemImage: "link.badge.plus") { perform(.unlink) } }
            }
            Section {
                if position > 0 { Button("Nach oben", systemImage: "arrow.up") { perform(.moveUp) } }
                if position + 1 < count { Button("Nach unten", systemImage: "arrow.down") { perform(.moveDown) } }
                if count > 1 { Button("Alle umsortieren", systemImage: "arrow.up.arrow.down") { perform(.reorder) } }
            }
            Section {
                Button("Übung ersetzen", systemImage: "arrow.triangle.2.circlepath") { perform(.replace) }
                Button("Übung entfernen", systemImage: "trash", role: .destructive) { perform(.remove) }
            }
        } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Theme.textSoft).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("Optionen für \(exercise?.name ?? TrainingText.unknownExercise)")
    }

    private var note: some View {
        TextField(leise: "Notiz zur Übung", text: $block.note, axis: .vertical).font(.subheadline).foregroundStyle(Theme.text)
            .padding(Theme.Space.m).background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.track))
    }

    private var columns: some View {
        HStack(spacing: Theme.Space.s) {
            Text("Satz").frame(width: 44)
            Text(weightTitle).frame(maxWidth: .infinity)
            Text(isTimed ? "Sekunden" : "Wdh.").frame(maxWidth: .infinity)
            if isLive { Color.clear.frame(width: 44, height: 1) }
        }
        .font(.caption.weight(.medium)).foregroundStyle(Theme.textFaint).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, Theme.Space.xs).padding(.bottom, -Theme.Space.xs).accessibilityHidden(true)
    }

    private func row(_ set: StrengthSet) -> some View {
        KraftSatzZeile(
            set: binding(set), number: number(of: set), previous: StrengthMath.previous(for: set, in: block.sets, last: last),
            isTimed: isTimed, isLive: isLive, focus: focus,
            toggle: { perform(.toggle(set.id)) },
            remove: { block.sets.removeAll { $0.id == set.id } })
    }

    private func binding(_ set: StrengthSet) -> Binding<StrengthSet> {
        Binding(get: { block.sets.first { $0.id == set.id } ?? set },
                set: { new in if let i = block.sets.firstIndex(where: { $0.id == set.id }) { block.sets[i] = new } })
    }

    /// Laufende Nummer ohne Aufwärmsätze.
    private func number(of set: StrengthSet) -> Int {
        let counted = block.sets.filter { $0.kind != .warmup }
        return (counted.firstIndex { $0.id == set.id } ?? 0) + 1
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s) { setButtons; Spacer(minLength: 0); restMenu }
            VStack(alignment: .leading, spacing: Theme.Space.s) { setButtons; restMenu }
        }
        .buttonStyle(.trainingNeben).padding(.top, 2)
    }

    @ViewBuilder private var setButtons: some View {
        Button { perform(.addSet) } label: { Label("Satz", systemImage: "plus").lineLimit(1) }.accessibilityLabel("Satz hinzufügen")
        if exercise?.equipment == .barbell {
            Button { perform(.plates(plateTarget)) } label: { Label("Scheiben", systemImage: "circle.circle").lineLimit(1) }
        }
    }

    private var plateTarget: Double { (block.sets.first { !$0.done && $0.weightKg > 0 } ?? block.sets.last { $0.weightKg > 0 })?.weightKg ?? 20 }

    private var restMenu: some View {
        let choices = Array(Set([0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300, block.restSeconds])).sorted()
        return Menu {
            Picker("Pause", selection: $block.restSeconds) {
                ForEach(choices, id: \.self) { seconds in Text(TrainingText.rest(seconds)).tag(seconds) }
            }
        } label: {
            Label(block.restSeconds == 0 ? "Aus" : TrainingText.clock(block.restSeconds), systemImage: "timer").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.textSoft).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Pause nach dem Satz").accessibilityValue(TrainingText.rest(block.restSeconds))
    }
}

struct KraftSatzZeile: View {
    @Binding var set: StrengthSet
    let number: Int, previous: StrengthSet?, isTimed: Bool, isLive: Bool
    let focus: FocusState<SatzFeld?>.Binding
    let toggle: () -> Void, remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Theme.Space.s) {
                kindMenu
                TrainingZahlenfeld(value: $set.weightKg, decimals: true, maximum: 999, label: "Satz \(number), Gewicht in Kilogramm",
                                   focus: focus, field: SatzFeld(setID: set.id, part: .weight))
                TrainingZahlenfeld(value: amount, decimals: false, maximum: isTimed ? 3600 : 999, label: "Satz \(number), \(isTimed ? "Sekunden" : "Wiederholungen")",
                                   focus: focus, field: SatzFeld(setID: set.id, part: .amount))
                if isLive { check }
            }
            if isLive, let previous {
                Text("Letztes Mal \(TrainingText.result(previous))").font(.caption.monospacedDigit()).foregroundStyle(set.done ? Theme.textSoft : Theme.textFaint).padding(.leading, 52).padding(.bottom, 3)
            }
        }
        .padding(Theme.Space.xs)
        .background(set.done ? Theme.good.opacity(0.20) : Theme.cardStrong.opacity(0.55), in: .rect(cornerRadius: 16, style: .continuous))
        .animation(.smooth(duration: 0.2), value: set.done)
    }

    private var amount: Binding<Double> {
        Binding(get: { isTimed ? Double(set.seconds ?? 0) : Double(set.reps) },
                set: { new in if isTimed { set.seconds = Int(new) } else { set.reps = Int(new) } })
    }

    private var kindMenu: some View {
        Menu {
            Picker("Satzart", selection: $set.kind) { ForEach(SetKind.allCases, id: \.self) { kind in Text(kind.trainingName).tag(kind) } }
            Button("Satz löschen", systemImage: "trash", role: .destructive, action: remove)
        } label: {
            Text(set.kind.trainingMark ?? "\(number)").font(.figure(18)).foregroundStyle(set.kind == .work ? Theme.text : Theme.strength)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("Satz \(number), \(set.kind.trainingName)").accessibilityHint("Satzart ändern oder Satz löschen")
    }

    private var check: some View {
        Button(action: toggle) {
            Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(set.done ? Theme.onAccent : Theme.textSoft)
                .frame(width: 34, height: 34).background(set.done ? Theme.good : Color.clear, in: .circle)
                .overlay { Circle().strokeBorder(set.done ? Color.clear : Theme.textFaint, lineWidth: 1.5) }
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Satz \(number) erledigt").accessibilityAddTraits(set.done ? .isSelected : [])
    }
}
