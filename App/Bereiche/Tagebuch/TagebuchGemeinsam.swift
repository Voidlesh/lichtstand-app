import LichtstandKit
import LichtstandUI
import SwiftUI

// Kleine Helfer für Journal, Ernährung und Schnelleintrag.

enum TagebuchDatum {
    private static let german = Date.FormatStyle(locale: Locale(identifier: "de_DE"))

    static func noon(_ day: DayKey) -> Date { day.start().addingTimeInterval(43_200) }
    static func month(_ day: DayKey) -> String { noon(day).formatted(german.month(.abbreviated).year()) }
    static func short(_ day: DayKey) -> String { noon(day).formatted(german.day().month(.wide)) }
    static func long(_ day: DayKey) -> String { noon(day).formatted(german.weekday(.wide).day().month(.wide)) }

    /// `today` ist `AppModel.day`: Nur der wird um Mitternacht neu gezeichnet.
    static func title(_ day: DayKey, today: DayKey) -> String {
        if day == today { return "Heute" }
        if day == today.adding(-1) { return "Gestern" }
        return long(day)
    }

    /// Für den Satz „Eintrag für …“.
    static func inSentence(_ day: DayKey, today: DayKey) -> String {
        if day == today { return "heute" }
        if day == today.adding(-1) { return "gestern" }
        return long(day)
    }

    static func weekStart(_ day: DayKey) -> DayKey {
        // Calendar zählt Sonntag als 1, die Woche hier beginnt am Montag.
        let weekday = Calendar.current.component(.weekday, from: noon(day))
        return day.adding(-((weekday + 5) % 7))
    }

    /// Zeitpunkt für einen Eintrag: heute jetzt, an früheren Tagen die angegebene Stunde.
    static func moment(on day: DayKey, hour: Int = 12) -> Date {
        day == .today ? Date() : day.start().addingTimeInterval(Double(hour) * 3600)
    }

    static func hour(for slot: MealSlot) -> Int {
        switch slot {
        case .breakfast: 8
        case .lunch: 13
        case .dinner: 19
        case .snack: 16
        }
    }

    static func currentSlot() -> MealSlot {
        switch Calendar.current.component(.hour, from: Date()) {
        case 4..<11: .breakfast
        case 11..<15: .lunch
        case 17..<22: .dinner
        default: .snack
        }
    }
}

/// Nennt im Blatt den Tag des Eintrags, wenn er nicht heute ist, auch wenn das Blatt über Mitternacht offen blieb.
struct TagebuchTagHinweis: View {
    @Environment(AppModel.self) private var model
    let day: DayKey

    var body: some View {
        if day != model.day {
            Text.ganz("Eintrag für \(TagebuchDatum.inSentence(day, today: model.day))").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
        }
    }
}

enum TagebuchZahl {
    /// Liest „12,5“ wie „12.5“; leer oder ungültig ergibt `nil`.
    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// Menge eines Lebensmittels: über 0 und höchstens 5.000 g.
    static func grams(_ text: String) -> Double? { parse(text).flatMap { $0 > 0 && $0 <= 5000 ? $0 : nil } }

    static func text(_ value: Double) -> String {
        Format.number(value, digits: value == value.rounded() ? 0 : 1)
    }

    /// Wie `text`, aber ohne Tausenderpunkt, damit `parse` den Wert wieder lesen kann.
    static func input(_ value: Double, digits: Int = 1) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.\(digits)f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",")
    }
}

extension AppModel {
    /// Der Skalen-Eintrag für die Stimmung, falls es ihn gibt.
    var moodTag: JournalTag? {
        data.tags.first { tag in
            tag.input == .scale && (tag.id.lowercased().contains("mood") || tag.id.lowercased().contains("stimmung") || tag.name.lowercased().contains("stimmung"))
        }
    }

    /// Speichert die Stimmung und legt den Eintrag an, falls er fehlt.
    func saveMood(_ value: Int, on day: DayKey) {
        let tag: JournalTag
        if let existing = moodTag {
            tag = existing
        } else {
            let created = JournalTag(id: "mood", name: "Stimmung", symbol: "face.smiling", input: .scale, daypart: .evening)
            update(\.tags, recompute: false) { $0.append(created) }
            tag = created
        }
        if !tag.isActive {
            update(\.tags, recompute: false) { list in
                if let index = list.firstIndex(where: { $0.id == tag.id }) { list[index].isActive = true }
            }
        }
        setEntry(tag.id, on: day, value: Double(value))
    }

    /// Holt eine Fehlermeldung ab, damit sie im offenen Sheet erscheint statt dahinter.
    func takeNotice() -> String? {
        let message = notice
        notice = nil
        return message
    }
}

enum TagebuchSkala {
    static let faces = ["😞", "🙁", "😐", "🙂", "😄"]

    static func word(_ value: Int, isMood: Bool) -> String {
        let mood = ["Sehr schlecht", "Schlecht", "Mittel", "Gut", "Sehr gut"]
        let amount = ["Sehr wenig", "Wenig", "Mittel", "Viel", "Sehr viel"]
        let words = isMood ? mood : amount
        return words[min(max(value, 1), 5) - 1]
    }
}

extension JournalTag.Daypart {
    var title: String {
        switch self {
        case .morning: "Morgens"
        case .day: "Tagsüber"
        case .evening: "Abends"
        }
    }
}

/// Rückmeldung nach einer Aktion. In Blättern außen am `NavigationStack` anbringen, sonst verschwindet sie beim Seitenwechsel.
struct TagebuchHinweis: Equatable {
    var text: String
    var isError = false
    var id = UUID()
}

private struct TagebuchHinweisModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var hint: TagebuchHinweis?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                ZStack {
                    if let hint { capsule(hint) }
                }
                .animation(reduceMotion ? nil : .smooth, value: hint)
                .allowsHitTesting(false)
            }
            .sensoryFeedback(trigger: hint) { _, new in
                guard let new else { return nil }
                return new.isError ? .error : .success
            }
            .task(id: hint) {
                guard let current = hint else { return }
                AccessibilityNotification.Announcement(current.text).post()
                try? await Task.sleep(for: .seconds(current.isError ? 6 : 4))
                if !Task.isCancelled { hint = nil }
            }
    }

    private func capsule(_ hint: TagebuchHinweis) -> some View {
        Label(ganz: hint.text, systemImage: hint.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").labelStyle(ZeichenUeberText())
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(hint.isError ? Theme.attention : Theme.text)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
            .glassEffect(.regular.tint(Theme.raised), in: .rect(cornerRadius: Theme.Radius.card))
            .padding(Theme.Space.l)
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
    }
}

extension View {
    func tagebuchHinweis(_ hint: Binding<TagebuchHinweis?>) -> some View { modifier(TagebuchHinweisModifier(hint: hint)) }
}

/// Zahlenfeld mit Beschriftung und Einheit für Formulare.
struct TagebuchZahlFeld: View {
    let title: String
    let unit: String
    @Binding var text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Passt der Name nicht daneben, steht die Zahl darunter. Die Wahl hängt nie an der getippten Zahl, sonst verlöre das Feld beim Tippen die Tastatur.
                ViewThatFits(in: .horizontal) {
                    row
                    VStack(alignment: .leading, spacing: Theme.Space.xs) { Text.ganz(title); HStack { field.frame(maxWidth: .infinity); unitText } }
                }
            } else { row }
        }
        .formularZeile()
    }

    private var row: some View {
        HStack {
            Text.ganz(title)
            Spacer()
            field.frame(minWidth: 60, idealWidth: 110, maxWidth: 110)
            unitText
        }
    }

    private var field: some View {
        TextField(leise: "0", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel("\(title) in \(unit)")
    }

    private var unitText: some View { Text.ganz(unit).foregroundStyle(Theme.textFaint) }
}
