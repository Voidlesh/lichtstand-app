import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine Tagebuchzeile, passend zur Art des Eintrags.
struct TagebuchZeile: View {
    @Environment(AppModel.self) private var model
    let tag: JournalTag
    let day: DayKey
    let editAmount: () -> Void
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28.0
    @ScaledMetric(relativeTo: .subheadline) private var answerPadding = 8.0

    private var value: Double? { model.entry(tag.id, on: day)?.value }

    var body: some View {
        content
            .padding(.vertical, Theme.Space.s)
            .sensoryFeedback(.selection, trigger: value)
    }

    @ViewBuilder private var content: some View {
        switch tag.input {
        case .yesNo:
            adaptive(title(value == nil ? "offen" : nil), yesNo)
        case .amount(let unit, _):
            adaptive(title(nil), amountButton(unit))
        case .scale:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                title(value.map { TagebuchSkala.word(Int($0), isMood: isMood) } ?? "offen")
                TagebuchSkalaWahl(name: tag.name, selected: value.map { Int($0) }, isMood: isMood) { picked in
                    model.setEntry(tag.id, on: day, value: picked.map { Double($0) })
                }
            }
        }
    }

    /// Nebeneinander, wenn es passt, sonst die Antwort linksbündig unter dem Titel.
    private func adaptive(_ title: some View, _ answer: some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                title
                Spacer(minLength: Theme.Space.s)
                answer
            }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                title
                answer.padding(.leading, symbolWidth + Theme.Space.m)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isMood: Bool { tag.id == model.moodTag?.id }

    private func title(_ note: String?) -> some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: tag.symbol).foregroundStyle(Theme.sleep).frame(width: symbolWidth).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tag.name).foregroundStyle(Theme.text)
                if let note { Text(note).font(.footnote).foregroundStyle(Theme.textFaint) }
            }
        }
    }

    private func amountButton(_ unit: String) -> some View {
        let text = value.map { "\(TagebuchZahl.text($0)) \(unit)" } ?? "offen"
        return Button(action: editAmount) {
            Text(text).monospacedDigit().frame(minWidth: 72, minHeight: 30)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("\(tag.name): \(text). Menge ändern")
    }

    /// Bei sehr großer Schrift bleiben nur die Wörter, damit beide Antworten nebeneinander passen.
    private var yesNo: some View {
        ViewThatFits(in: .horizontal) {
            answers(showsSymbols: true)
            answers(showsSymbols: false)
        }
    }

    private func answers(showsSymbols: Bool) -> some View {
        HStack(spacing: Theme.Space.xs) {
            answer("Nein", showsSymbols ? "xmark" : nil, stored: 0, fill: Theme.textSoft)
            answer("Ja", showsSymbols ? "checkmark" : nil, stored: 1, fill: Theme.recovery)
        }
        .padding(3)
        .background(Theme.card, in: Capsule())
    }

    /// Erneutes Tippen auf die gewählte Antwort löscht sie.
    private func answer(_ word: String, _ symbol: String?, stored: Double, fill: Color) -> some View {
        let isOn = value.map { ($0 > 0) == (stored > 0) } ?? false
        return Button {
            model.setEntry(tag.id, on: day, value: isOn ? nil : stored)
        } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(word)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
            .padding(.horizontal, answerPadding)
            .padding(.vertical, Theme.Space.xs)
            .frame(minWidth: 68, minHeight: 44)
            .background(isOn ? fill : Color.clear, in: Capsule())
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tag.name): \(word)")
        .accessibilityHint(isOn ? "Löscht die Antwort" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Skala 1–5, alle Felder gleich groß; erneutes Tippen löscht die Antwort.
struct TagebuchSkalaWahl: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    let selected: Int?
    let isMood: Bool
    let pick: (Int?) -> Void

    /// Ab dieser Schriftgröße passen die Wörter nicht mehr in die Felder und stehen als Enden der Skala darunter.
    private var showsWords: Bool { typeSize <= .xLarge }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                ForEach(1...5, id: \.self) { step in
                    button(step)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !showsWords { ends }
        }
    }

    private var ends: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text(TagebuchSkala.word(1, isMood: isMood))
            Spacer(minLength: 0)
            Text(TagebuchSkala.word(5, isMood: isMood)).multilineTextAlignment(.trailing)
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSoft)
        .accessibilityHidden(true)
    }

    private func button(_ step: Int) -> some View {
        let isOn = selected == step
        return Button {
            pick(isOn ? nil : step)
        } label: {
            VStack(spacing: 2) {
                Text("\(step)").font(.system(.headline, design: .serif))
                if showsWords {
                    Text(TagebuchSkala.word(step, isMood: isMood))
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 6)
            .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity)
            .background(isOn ? Theme.recovery : Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name): \(step) von 5, \(TagebuchSkala.word(step, isMood: isMood))")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Menge mit Stepper eintragen.
struct TagebuchMengeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tag: JournalTag
    let day: DayKey
    @State private var amount = 0.0

    private var unit: String {
        if case .amount(let unit, _) = tag.input { return unit }
        return ""
    }
    private var step: Double {
        if case .amount(_, let step) = tag.input, step > 0 { return step }
        return 1
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.xl) {
                Text("\(TagebuchZahl.text(amount)) \(unit)")
                    .font(.figure(48))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Stepper("Menge", value: $amount, in: 0...100_000, step: step)
                    .labelsHidden()
                    .accessibilityValue("\(TagebuchZahl.text(amount)) \(unit)")
                if model.entry(tag.id, on: day) != nil {
                    Button("Antwort löschen", systemImage: "trash") {
                        model.setEntry(tag.id, on: day, value: nil)
                        dismiss()
                    }
                    .buttonStyle(.glass)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Theme.Space.l)
            .nightBackground(Theme.sleep, strength: 0.14)
            .navigationTitle(tag.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        model.setEntry(tag.id, on: day, value: amount)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { amount = model.entry(tag.id, on: day)?.value ?? 0 }
    }
}
