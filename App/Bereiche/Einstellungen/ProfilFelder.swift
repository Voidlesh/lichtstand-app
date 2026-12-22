import LichtstandKit
import LichtstandUI
import SwiftUI

// Eingabefelder für das Profil, gemeinsam benutzt von Onboarding und Einstellungen.

/// Geburtsdatum, das auch fehlen darf.
struct GeburtsdatumFeld: View {
    @Binding var date: Date?

    private static let suggestion = DayKey(year: 2000, month: 1, day: 1).start()
    private var range: ClosedRange<Date> { DayKey.today.adding(-365 * 110).start()...DayKey.today.start() }

    var body: some View {
        if let current = date {
            DatePicker("Geburtsdatum", selection: Binding(get: { current }, set: { date = $0 }), in: range, displayedComponents: .date)
                .environment(\.locale, Locale(identifier: "de_DE"))
            Button("Geburtsdatum entfernen", role: .destructive) { date = nil }.font(.footnote)
        } else {
            Button { date = Self.suggestion } label: {
                HStack {
                    Text("Geburtsdatum").foregroundStyle(Theme.text)
                    Spacer()
                    Text("Eintragen")
                }
            }
        }
    }
}

struct GeschlechtFeld: View {
    @Binding var sex: Sex
    var body: some View {
        Picker("Biologisches Geschlecht", selection: $sex) {
            Text("Weiblich").tag(Sex.female)
            Text("Männlich").tag(Sex.male)
            Text("Keine Angabe").tag(Sex.unspecified)
        }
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
                Text(title).foregroundStyle(Theme.text)
                Spacer()
                TextField("–", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    .focused($isFocused).accessibilityLabel("\(title) in \(unit)")
                Text(unit).foregroundStyle(Theme.textFaint)
            }
            if !isValid && !isFocused {
                Text("Bitte einen Wert von \(Format.number(range.lowerBound)) bis \(Format.number(range.upperBound)) eintragen.")
                    .font(.footnote).foregroundStyle(Theme.attention)
            }
        }
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { text = value.map { Format.number($0, digits: $0.rounded() == $0 ? 0 : 1).replacingOccurrences(of: ".", with: "") } ?? "" }
        .onChange(of: text) {
            if text.isEmpty { value = nil } else if let parsed, range.contains(parsed) { value = parsed }
        }
        .toolbar {
            if isFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { isFocused = false }
                }
            }
        }
    }
}

extension View {
    /// Einheitliches Aussehen aller Formularseiten.
    func lichtForm(_ glow: Color = Theme.recovery) -> some View {
        self.scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively).nightBackground(glow, strength: 0.14)
    }
}
