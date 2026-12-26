import LichtstandKit
import LichtstandUI
import SwiftUI

// Formularteile für alle Blätter und die Felder des Profils (Onboarding und Einstellungen).

/// Geburtsdatum, das auch fehlen darf.
struct GeburtsdatumFeld: View {
    @Binding var date: Date?

    private static let suggestion = DayKey(year: 2000, month: 1, day: 1).start()
    private var range: ClosedRange<Date> { DayKey.today.adding(-365 * 110).start()...DayKey.today.start() }

    var body: some View {
        if let current = date {
            DatePicker(selection: Binding(get: { current }, set: { date = $0 }), in: range, displayedComponents: .date) { Text.ganz("Geburtsdatum") }
                .foregroundStyle(Theme.text).tint(Theme.accent)
                .environment(\.locale, Locale(identifier: "de_DE"))
                .formularZeile()
            Button(role: .destructive) { date = nil } label: {
                Text.ganz("Geburtsdatum entfernen").font(.footnote).foregroundStyle(Theme.attention).tapArea()
            }
            .formularZeile()
        } else {
            Button { date = Self.suggestion } label: {
                HStack {
                    Text.ganz("Geburtsdatum").foregroundStyle(Theme.text)
                    Spacer()
                    Text("Eintragen").foregroundStyle(Theme.accent)
                }
                .tapArea()
            }
            .formularZeile()
        }
    }
}

struct GeschlechtFeld: View {
    @Binding var sex: Sex
    private static let options: [(value: Sex, name: String)] = [(.female, "Weiblich"), (.male, "Männlich"), (.unspecified, "Keine Angabe")]

    var body: some View {
        MenueFeld(title: "Biologisches Geschlecht", selection: $sex, options: Self.options)
    }
}

/// Zahl mit erlaubtem Bereich. Übernimmt nur gültige Werte und sagt, wenn etwas nicht passt.
struct ZahlFeld: View {
    let title: String, unit: String, range: ClosedRange<Double>
    @Binding var value: Double?
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var parsed: Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
    private var isValid: Bool { text.isEmpty || parsed.map { range.contains($0) } == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text.ganz(title).foregroundStyle(Theme.text)
                Spacer()
                TextField(leise: "–", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    .focused($isFocused).accessibilityLabel("\(title) in \(unit)")
                Text.ganz(unit).foregroundStyle(Theme.textFaint)
            }
            if !isValid && !isFocused {
                Text.ganz("Bitte einen Wert von \(Format.number(range.lowerBound)) bis \(Format.number(range.upperBound)) eintragen.")
                    .font(.footnote).foregroundStyle(Theme.attention)
            }
        }
        .formularZeile()
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { text = value.map { Format.number($0, digits: $0.rounded() == $0 ? 0 : 1).replacingOccurrences(of: ".", with: "") } ?? "" }
        .onChange(of: text) {
            if text.isEmpty { value = nil } else if let parsed, range.contains(parsed) { value = parsed }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isFocused {
                    Spacer()
                    Button("Fertig") { isFocused = false }
                }
            }
        }
    }
}

extension TextField where Label == Text {
    /// Eingabefeld mit gut lesbarem Platzhalter. Der graue Text von iOS ist auf dunklen Karten zu blass.
    init(leise title: String, text: Binding<String>, axis: Axis = .horizontal) {
        self.init(title, text: text, prompt: Text(verbatim: title).typesettingLanguage(Umbruchwache.language).foregroundStyle(Theme.textSoft), axis: axis)
    }
}

/// Auswahl aus wenigen Werten. Anders als der `Picker` von iOS ist die ganze Zeile antippbar und mindestens 44 Punkt hoch.
struct MenueFeld<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    private var current: String { options.first { $0.value == selection }?.name ?? "–" }

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { option in Text(option.name).tag(option.value) }
            }
        } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    // Passt der Wert nicht daneben, steht er darunter, statt mitten im Wort zu brechen.
                    ViewThatFits(in: .horizontal) {
                        row
                        VStack(alignment: .leading, spacing: Theme.Space.xs) { name; MenueWert(text: current, alignment: .leading) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Theme.Space.s)
                    }
                } else { row }
            }
            .tapArea(maxWidth: .infinity)
        }
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityLabel(title)
        .accessibilityValue(current)
        .formularZeile()
    }

    private var name: some View { Text.ganz(title).foregroundStyle(Theme.text).multilineTextAlignment(.leading) }
    private var row: some View { HStack(spacing: Theme.Space.s) { name; Spacer(minLength: Theme.Space.s); MenueWert(text: current).layoutPriority(typeSize.isAccessibilitySize ? 1 : 0) } }
}

/// Gewählter Wert mit dem Zeichen für ein Auswahlmenü.
struct MenueWert: View {
    let text: String
    /// Unter dem Namen linksbündig, daneben rechtsbündig.
    var alignment: TextAlignment = .trailing

    var body: some View {
        HStack(spacing: 6) {
            Text.ganz(text).multilineTextAlignment(alignment)
            Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium)).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.accent)
    }
}

private struct Formularzeile: ViewModifier {
    @Environment(\.tapSize) private var tapSize
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // In sehr großer Schrift füllt der Text die 44 Punkt ganz und klebte sonst am Rand der Karte.
        let inset = typeSize.isAccessibilitySize ? Theme.Space.m : Theme.Space.xs
        content.frame(minHeight: tapSize).listRowInsets(EdgeInsets(top: inset, leading: Theme.Space.l, bottom: inset, trailing: Theme.Space.l))
    }
}

extension View {
    /// Zeile mit 44 Punkt Trefferfläche, ohne dass sie höher wird als eine normale Formularzeile.
    func formularZeile() -> some View {
        modifier(Formularzeile())
    }

    /// Einheitliches Aussehen aller Formularseiten: Karten auf Graphit, auf Wunsch mit Schein. Schalter, Auswahl und Links sind mint, die Knöpfe der Kopfleiste bleiben weiß.
    func lichtForm(_ glow: Color? = nil) -> some View {
        self.scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively).tint(Theme.accent).toggleStyle(SchalterStil()).pageBackground(glow, strength: 0.14)
    }
}
