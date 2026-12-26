import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine Journalzeile: ja/nein direkt am Schalter, Mengen und Skalen öffnen ein Blatt.
struct TagebuchZeile: View {
    @Environment(AppModel.self) private var model
    let tag: JournalTag
    let day: DayKey
    let edit: () -> Void

    private var value: Double? { model.entry(tag.id, on: day)?.value }

    var body: some View {
        switch tag.input {
        case .yesNo:
            TagebuchReihe(emoji: TagebuchEmoji.of(tag), title: tag.name) {
                TagebuchDreierschalter(name: tag.name, value: value) { model.setEntry(tag.id, on: day, value: $0) }
            }
            .sensoryFeedback(.selection, trigger: value)
        case .amount(let unit, _):
            row(value.map { "\(TagebuchZahl.text($0)) \(unit)" } ?? "–")
        case .scale:
            row(value.map { TagebuchSkala.word(Int($0), isMood: tag.id == model.moodTag?.id) } ?? "–")
        }
    }

    private func row(_ text: String) -> some View {
        Button(action: edit) {
            TagebuchReihe(emoji: TagebuchEmoji.of(tag), title: tag.name) { TagebuchWert(text); ArrowBox() }
        }
        .buttonStyle(.card)
        .accessibilityValue(value == nil ? "nicht beantwortet" : text)
        .accessibilityLabel(tag.name)
    }
}

/// Blatt für eine Skala von 1 bis 5. Ein Tipp übernimmt und schließt, erneutes Tippen auf die Auswahl löscht die Antwort.
struct TagebuchSkalaBlatt: View {
    @Environment(\.dismiss) private var dismiss
    let name: String, day: DayKey, selected: Int?, isMood: Bool
    let pick: (Int?) -> Void

    var body: some View {
        TagebuchBlatt(title: name) {
            VStack(spacing: Theme.Space.xs) {
                Text.ganz(isMood ? "Wie geht es dir?" : "Wie viel war es?").font(.title3.weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                TagebuchTagHinweis(day: day)
            }
            .padding(.top, Theme.Space.l)
            TagebuchSkalaWahl(name: name, selected: selected, isMood: isMood) { picked in
                pick(picked)
                dismiss()
            }
        } actions: {
            if selected != nil {
                Button("Antwort löschen", systemImage: "trash") {
                    pick(nil)
                    dismiss()
                }
                .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
        }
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
        VStack(spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                ForEach(1...5, id: \.self) { step in button(step) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !showsWords { ends }
        }
    }

    private var ends: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text.ganz(TagebuchSkala.word(1, isMood: isMood))
            Spacer(minLength: 0)
            Text.ganz(TagebuchSkala.word(5, isMood: isMood)).multilineTextAlignment(.trailing)
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSoft)
        .accessibilityHidden(true)
    }

    private func button(_ step: Int) -> some View {
        let isOn = selected == step
        return Button { pick(isOn ? nil : step) } label: {
            VStack(spacing: Theme.Space.xs) {
                Text(isMood ? TagebuchSkala.faces[step - 1] : "\(step)").font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5)
                if showsWords {
                    Text.ganz(TagebuchSkala.word(step, isMood: isMood), isNarrow: true).font(.caption2.weight(.medium))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 2).padding(.vertical, 10)
            .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 78, maxHeight: .infinity)
            .background(isOn ? Theme.selected : Theme.card, in: .rect(cornerRadius: Theme.Radius.row, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.card)
        .accessibilityLabel("\(name): \(step) von 5, \(TagebuchSkala.word(step, isMood: isMood))")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Menge mit Minus und Plus eintragen.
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
        TagebuchBlatt(title: tag.name) {
            Text.ganz(TagebuchEmoji.of(tag)).font(.system(size: 44)).padding(.top, Theme.Space.s).accessibilityHidden(true)
            TagebuchTagHinweis(day: day)
            TagebuchMengenwahl(unit: unit, range: 0...100_000, step: step, value: $amount)
            Text.ganz("0 zählt als Tag ohne „\(tag.name)“.").font(.footnote).foregroundStyle(Theme.textFaint).multilineTextAlignment(.center)
        } actions: {
            if model.entry(tag.id, on: day) != nil {
                Button("Antwort löschen", systemImage: "trash") {
                    model.setEntry(tag.id, on: day, value: nil)
                    dismiss()
                }
                .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            Button("Sichern") {
                model.setEntry(tag.id, on: day, value: amount)
                dismiss()
            }
            .buttonStyle(.main)
        }
        .onAppear { amount = model.entry(tag.id, on: day)?.value ?? 0 }
    }
}
