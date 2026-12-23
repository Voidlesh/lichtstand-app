import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hauptknopf des Bereichs.
struct TrainingHauptknopf: View {
    let title: String, symbol: String?, action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) { self.title = title; self.symbol = symbol; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.headline).foregroundStyle(isEnabled ? Theme.onAccent : Theme.textSoft).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glassProminent).tint(Theme.load)
    }
}

/// Zeile mit Symbol, Titel und Unterzeile; Grundform aller Listen im Bereich.
struct TrainingZeile<Trailing: View>: View {
    let symbol: String, title: String, detail: String, detailLines: Int?, trailing: Trailing
    init(symbol: String, title: String, detail: String, detailLines: Int? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.symbol = symbol; self.title = title; self.detail = detail; self.detailLines = detailLines; self.trailing = trailing()
    }
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: symbol).font(.body).foregroundStyle(Theme.load).dynamicTypeSize(...DynamicTypeSize.xLarge).frame(width: 36, height: 44)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.cardStrong)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.text)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Theme.textSoft).lineLimit(detailLines) }
            }
            .multilineTextAlignment(.leading)
            // Ein Spacer daneben nähme dem Text die halbe Breite weg.
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(minHeight: 44).contentShape(.rect)
    }
}

struct TrainingPfeil: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint).accessibilityHidden(true) }
}

/// Anstrengung 1–10 mit Worten. Ohne Auswahl bleibt der Wert offen.
struct TrainingAnstrengung: View {
    @Binding var value: Double?
    private var selected: Int? { value.map { TrainingEffort.index($0) + 1 } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value.map { TrainingEffort.word($0) } ?? "Noch nicht eingeschätzt").font(.headline).foregroundStyle(value == nil ? Theme.textSoft : Theme.text)
                Text(value.map { TrainingEffort.detail($0) } ?? "Wie hart hat es sich insgesamt angefühlt?").font(.subheadline).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHidden(true)
            row(1...5)
            row(6...10)
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func row(_ range: ClosedRange<Int>) -> some View {
        HStack(spacing: Theme.Space.s) { ForEach(Array(range), id: \.self) { step in button(step) } }
    }

    private func button(_ step: Int) -> some View {
        let isOn = selected == step
        return Button { value = Double(step) } label: {
            Text("\(step)").font(.figure(20)).foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(isOn ? Theme.load : Theme.cardStrong))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Anstrengung \(step) von 10, \(TrainingEffort.words[step - 1])")
        .accessibilityHint(TrainingEffort.details[step - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Zahlenfeld mit deutschem Komma. Hält den getippten Text, solange er zum Wert passt.
struct TrainingZahlenfeld: View {
    @Binding var value: Double
    let decimals: Bool, maximum: Double, label: String
    let focus: FocusState<SatzFeld?>.Binding, field: SatzFeld
    @State private var text = ""

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(decimals ? .decimalPad : .numberPad)
            .font(.system(.title3, weight: .medium).monospacedDigit())
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.cardStrong))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(isFocused ? Theme.load : Color.clear, lineWidth: 1.5))
            .focused(focus, equals: field)
            .accessibilityLabel(label)
            .onAppear { text = shown(value) }
            .onChange(of: text) { _, new in read(new) }
            .onChange(of: value) { _, new in if TrainingText.parse(text) ?? 0 != new { text = shown(new) } }
            .onChange(of: isFocused) { _, focused in
                if focused { selectAll() } else { text = shown(value) }
            }
    }

    private var isFocused: Bool { focus.wrappedValue == field }
    private func shown(_ v: Double) -> String { v == 0 ? "" : TrainingText.weight(v) }

    private func read(_ new: String) {
        let typed = new.isEmpty ? 0 : TrainingText.parse(new)
        guard let typed else { return }
        let next = min(decimals ? typed : typed.rounded(), maximum)
        if next != value { value = next }
        if next != typed { text = shown(next) }
    }

    /// Beim Antippen ist der alte Wert markiert und wird direkt überschrieben.
    private func selectAll() {
        Task { @MainActor in
            UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
        }
    }
}

/// Leiste über der Tastatur: Schritte, Scheiben, weiter, fertig.
struct TrainingTastatur: ToolbarContent {
    let field: SatzFeld?, stepText: String, showsPlates: Bool
    let step: (Bool) -> Void, plates: () -> Void, next: () -> Void, done: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            if field != nil {
                Button { step(false) } label: { Text("−\(stepText)").monospacedDigit() }.accessibilityLabel("\(stepText) weniger")
                Button { step(true) } label: { Text("+\(stepText)").monospacedDigit() }.accessibilityLabel("\(stepText) mehr")
                if showsPlates { Button(action: plates) { Image(systemName: "circle.circle") }.accessibilityLabel("Scheiben berechnen") }
            }
            Spacer()
            if field != nil { Button(action: next) { Image(systemName: "arrow.right.to.line") }.accessibilityLabel("Nächstes Feld") }
            Button("Fertig", action: done).fontWeight(.semibold)
        }
    }
}

/// Reihenfolge ändern und Übungen löschen.
struct TrainingReihenfolge: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var blocks: [ExerciseBlock]
    let save: ([ExerciseBlock]) -> Void

    init(blocks: [ExerciseBlock], save: @escaping ([ExerciseBlock]) -> Void) { _blocks = State(initialValue: blocks); self.save = save }

    var body: some View {
        NavigationStack {
            List {
                ForEach(blocks) { block in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.exerciseName(block.exerciseID)).foregroundStyle(Theme.text)
                        Text(detail(block)).font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    .listRowBackground(Theme.card)
                }
                .onMove { from, to in blocks.move(fromOffsets: from, toOffset: to); blocks.normalizeSupersets() }
                .onDelete { offsets in blocks.remove(atOffsets: offsets); blocks.normalizeSupersets() }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .trainingScreen()
            .navigationTitle("Reihenfolge").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Übernehmen") { save(blocks); dismiss() } }
            }
        }
    }

    private func detail(_ block: ExerciseBlock) -> String {
        let sets = TrainingText.count(block.sets.count, "Satz", "Sätze")
        return block.supersetGroup == nil ? sets : "\(sets), Supersatz"
    }
}

/// Linien- oder Flächenverlauf mit Datum für einzelne Kennzahlen.
struct TrainingVerlauf: View {
    let samples: [Sample], unit: String, name: String, digits: Int

    var body: some View {
        Chart(samples, id: \.date) { (sample: Sample) in
            LineMark(x: .value("Datum", sample.date), y: .value(name, sample.value))
                .foregroundStyle(Theme.load).interpolationMethod(.monotone)
            PointMark(x: .value("Datum", sample.date), y: .value(name, sample.value))
                .foregroundStyle(Theme.load).symbolSize(28)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .dateAxis(period).trainingValueAxis()
        .frame(height: 160)
        .accessibilityLabel("\(name) im Verlauf")
        .accessibilityValue(summary)
    }

    private var period: ClosedRange<Date> {
        let dates = samples.map(\.date), first = dates.min() ?? Date(), last = dates.max() ?? first
        return first...max(last, first.addingTimeInterval(86_400))
    }

    private var summary: String {
        guard let first = samples.first, let last = samples.last else { return "Keine Werte" }
        return "Von \(Format.number(first.value, digits: digits)) auf \(Format.number(last.value, digits: digits)) \(unit), \(samples.count) Einträge"
    }
}

extension View {
    /// Werteachse mit wenigen Marken. Die Zeitachse kommt aus `Diagrammachsen`.
    func trainingValueAxis() -> some View {
        chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { (_: AxisValue) in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel().foregroundStyle(Theme.textFaint)
            }
        }
    }
}
