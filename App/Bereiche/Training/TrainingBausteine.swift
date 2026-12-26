import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

// MARK: Knöpfe

/// Haupthandlung einer Seite als helle Kapsel.
struct TrainingHauptknopf: View {
    let title: String, symbol: String?, action: () -> Void
    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text.ganz(title)
            }
        }
        .buttonStyle(.main)
    }
}

/// Ruhige Kapsel für Nebenhandlungen auf Karten und Seiten.
struct TrainingNebenStil: ButtonStyle {
    let isWide: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Space.l).padding(.vertical, 6)
            .tapArea(maxWidth: isWide ? .infinity : nil)
            .background(Theme.cardStrong, in: .capsule).contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == TrainingNebenStil {
    static var trainingNeben: TrainingNebenStil { TrainingNebenStil(isWide: false) }
    static var trainingNebenBreit: TrainingNebenStil { TrainingNebenStil(isWide: true) }
}

/// Rundes Plus neben einer Überschrift, mit voller Trefferfläche.
struct TrainingPlus: View {
    var body: some View {
        Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            .frame(width: 33, height: 33).background(Theme.card, in: .circle).tapSquare()
    }
}

/// „i“ neben einer Überschrift, dahinter die Erklärung in einem kleinen Blatt.
struct TrainingInfo: View {
    let title: String, text: String
    @State private var isShown = false
    var body: some View {
        Button { isShown = true } label: { Image(systemName: "info.circle").font(.body) }
            .accessibilityLabel("Erklärung zu \(title)")
            .sheet(isPresented: $isShown) { TrainingErklaerung(title: title, text: text) }
    }
}

private struct TrainingErklaerung: View {
    let title: String, text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text.ganz(text).foregroundStyle(Theme.text).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.l)
            }
            .trainingScreen()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .blattHoehe([.medium, .large])
    }
}

// MARK: Aufbau

/// Abschnitt mit Überschrift und Karten in den festen Abständen des Entwurfs.
struct TrainingAbschnitt<Trailing: View, Content: View>: View {
    let title: String, trailing: Trailing, content: Content
    init(_ title: String, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title; self.trailing = trailing(); self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeader(title) { trailing }
            VStack(alignment: .leading, spacing: 10) { content }
        }
    }
}

extension TrainingAbschnitt where Trailing == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; trailing = EmptyView(); self.content = content() }
}

/// Seite mit Abschnitten: 26 Punkt zwischen den Abschnitten, 8 davon bringt die Überschrift mit.
struct TrainingSeite<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content() }
                .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s).padding(.bottom, Theme.Space.xxl)
        }
    }
}

/// Rundes Symbol mit leichter Füllung.
struct TrainingSymbol: View {
    let symbol: String, color: Color, size: CGFloat
    init(_ symbol: String, color: Color, size: CGFloat = 40) { self.symbol = symbol; self.color = color; self.size = size }
    var body: some View { ActivityDot(.done(symbol: symbol, color: color), size: size) }
}

/// Zeile mit rundem Symbol, Titel und Unterzeile; Grundform aller Listen im Bereich.
struct TrainingZeile<Trailing: View>: View {
    let symbol: String, title: String, detail: String, color: Color, trailing: Trailing
    init(symbol: String, title: String, detail: String, color: Color = Theme.accent, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.symbol = symbol; self.title = title; self.detail = detail; self.color = color; self.trailing = trailing()
    }
    var body: some View {
        HStack(spacing: 14) {
            TrainingSymbol(symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                if !detail.isEmpty { Text.ganz(detail).font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            // Ein Spacer daneben nähme dem Text die halbe Breite weg.
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .tapArea()
    }
}

struct TrainingPfeil: View {
    var body: some View { Image(systemName: "arrow.right").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true) }
}

/// Zwei bis drei Kennzahlen nebeneinander mit feinen Trennern, bei großer Schrift untereinander.
struct TrainingWerte: View {
    struct Wert: Identifiable {
        let label: String, value: String, unit: String?
        var id: String { label }
        init(_ label: String, _ value: String, unit: String? = nil) { self.label = label; self.value = value; self.unit = unit }
    }
    let values: [Wert]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Theme.Space.m) { ForEach(values) { item in cell(item) } }
        } else {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ForEach(values) { item in
                    if item.id != values.first?.id { Rectangle().fill(Theme.line).frame(width: 1, height: 34).accessibilityHidden(true) }
                    cell(item)
                }
            }
        }
    }

    private func cell(_ item: Wert) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label).font(.footnote).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text.ganz(item.value).scaledFigure(19, relativeTo: .headline).foregroundStyle(Theme.text)
                if let unit = item.unit { Text.ganz(unit).font(.footnote).foregroundStyle(Theme.textFaint) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Kacheln in zwei Spalten, jede eine eigene Karte. Bei großer Schrift untereinander.
struct TrainingKacheln<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let column = GridItem(.flexible(), spacing: 10, alignment: .top)
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [column] : [column, column], spacing: 10) { content() }
    }
}

// MARK: Eingaben

/// Anstrengung 1–10 mit Worten. Ohne Auswahl bleibt der Wert offen.
struct TrainingAnstrengung: View {
    @Binding var value: Double?
    private var selected: Int? { value.map { TrainingEffort.index($0) + 1 } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(value.map { TrainingEffort.word($0) } ?? "Noch nicht eingeschätzt").font(.headline).foregroundStyle(value == nil ? Theme.textSoft : Theme.text)
                Text.ganz(value.map { TrainingEffort.detail($0) } ?? "Wie hart hat es sich insgesamt angefühlt?").font(.subheadline).foregroundStyle(Theme.textSoft)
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
            Text.ganz("\(step)").font(.figure(19)).foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(isOn ? Ramp.load.color(at: Double(step - 1) / 9) : Theme.cardStrong, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Anstrengung \(step) von 10, \(TrainingEffort.words[step - 1])")
        .accessibilityHint(TrainingEffort.details[step - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Knopf zum An- und Abwählen in einem Raster, z. B. Dauer, Scheiben, Muskeln.
struct TrainingWahl: View {
    let title: String, isOn: Bool, action: () -> Void
    init(_ title: String, isOn: Bool, action: @escaping () -> Void) { self.title = title; self.isOn = isOn; self.action = action }
    var body: some View {
        Button(action: action) {
            Text.ganz(title).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                .padding(.horizontal, Theme.Space.s).tapArea(maxWidth: .infinity)
                .background(isOn ? Theme.selected : Theme.cardStrong, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Zahlenfeld mit deutschem Komma. Hält den getippten Text, solange er zum Wert passt.
struct TrainingZahlenfeld: View {
    @Binding var value: Double
    let decimals: Bool, maximum: Double, label: String
    let focus: FocusState<SatzFeld?>.Binding, field: SatzFeld
    @State private var text = ""

    var body: some View {
        TextField(leise: "0", text: $text)
            .keyboardType(decimals ? .decimalPad : .numberPad)
            .font(.system(.title2, weight: .semibold).monospacedDigit())
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.track))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(isFocused ? Theme.strength : Color.clear, lineWidth: 1.5))
            .focused(focus, equals: field)
            .contentShape(.rect).onTapGesture { focus.wrappedValue = field }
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
                        Text.ganz(model.exerciseName(block.exerciseID)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                        Text.ganz(detail(block)).font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true).listRowBackground(Theme.card)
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

// MARK: Diagramme

/// Linienverlauf mit Datum für einzelne Kennzahlen, der letzte Wert hervorgehoben.
struct TrainingVerlauf: View {
    let samples: [Sample], unit: String, name: String, digits: Int

    var body: some View {
        Chart {
            ForEach(samples, id: \.date) { sample in
                LineMark(x: .value("Datum", sample.date), y: .value(name, sample.value))
                    .foregroundStyle(Theme.strength).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            if let last = samples.last {
                PointMark(x: .value("Datum", last.date), y: .value(name, last.value)).foregroundStyle(Theme.text).symbolSize(90)
                PointMark(x: .value("Datum", last.date), y: .value(name, last.value)).foregroundStyle(Theme.strength).symbolSize(40)
            }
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
    /// Werteachse rechts mit wenigen Marken. Die Zeitachse kommt aus `Diagrammachsen`.
    func trainingValueAxis() -> some View {
        chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { (_: AxisValue) in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel().foregroundStyle(Theme.textFaint)
            }
        }
    }
}
