import LichtstandKit
import LichtstandUI
import SwiftUI

// Kleine Bausteine für Journal, Ernährung und Schnelleintrag.

/// Emoji vor einem Journal-Eintrag. Gespeichert ist weiter nur das SF Symbol.
enum TagebuchEmoji {
    private static let tags = [
        "mood": "😊", "soreness": "💪", "illness": "🤒", "pain": "🤕", "morning-light": "🌅", "creatine": "🥄", "vitamin-d": "🌤️",
        "stress-day": "😣", "stretching": "🤸", "sauna": "🧖", "cold-shower": "🚿", "meditation": "🧘", "social": "👥", "travel": "✈️",
        "smoking": "🚬", "late-caffeine": "☕️", "alcohol": "🍷", "late-meal": "🍽️", "late-training": "🏃", "screen-in-bed": "📱",
        "reading": "📖", "magnesium": "💊", "melatonin": "🌙", "cool-bedroom": "❄️", "earplugs": "👂"
    ]
    /// Auswahl für eigene Einträge: SF Symbol, wie es gespeichert wird, Emoji und Name zum Vorlesen.
    static let choices: [(symbol: String, emoji: String, name: String)] = [
        ("star", "⭐️", "Stern"), ("heart", "❤️", "Herz"), ("leaf", "🌿", "Blatt"), ("moon", "🌙", "Mond"), ("sun.max", "☀️", "Sonne"),
        ("drop", "💧", "Tropfen"), ("cup.and.saucer", "☕️", "Tasse"), ("wineglass", "🍷", "Weinglas"), ("fork.knife", "🍽️", "Besteck"), ("pills", "💊", "Tablette"),
        ("figure.walk", "🚶", "Gehen"), ("dumbbell", "🏋️", "Hantel"), ("book", "📖", "Buch"), ("music.note", "🎵", "Musik"), ("iphone", "📱", "Handy"),
        ("tv", "📺", "Fernseher"), ("bed.double", "🛏️", "Bett"), ("shower", "🚿", "Dusche"), ("brain.head.profile", "🧘", "Meditation"), ("person.2", "👥", "Menschen")
    ]
    static func of(_ tag: JournalTag) -> String { tags[tag.id] ?? choices.first { $0.symbol == tag.symbol }?.emoji ?? "📝" }
    static func meal(_ slot: MealSlot) -> String {
        switch slot { case .breakfast: "🥣"; case .lunch: "🥗"; case .dinner: "🍲"; case .snack: "🍎" }
    }
}

/// Graue Überschrift über einer Gruppe von Zeilen.
struct TagebuchGruppe<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

/// Emoji, Name und rechts die Antwort. Bei Bedienungshilfen-Schriftgrößen steht die Antwort darunter.
struct TagebuchReihe<Answer: View>: View {
    let emoji: String, title: String
    @ViewBuilder let answer: () -> Answer
    @Environment(\.dynamicTypeSize) private var typeSize

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.m)) : AnyLayout(HStackLayout(spacing: Theme.Space.s))
    }

    var body: some View {
        layout {
            HStack(spacing: 10) {
                Text(emoji).font(.system(size: 19)).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) { answer() }.layoutPriority(1)
        }
        .rowCard()
    }
}

/// Wert am Ende einer Zeile.
struct TagebuchWert: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textSoft).lineLimit(1) }
}

/// Nein, nicht beantwortet, Ja. Die Felder sind 37 Punkt hoch, tippen lässt sich die volle Fläche von 44.
struct TagebuchDreierschalter: View {
    private enum Answer: CaseIterable { case no, open, yes }

    let name: String, value: Double?
    let pick: (Double?) -> Void

    private var current: Answer {
        guard let value else { return .open }
        return value > 0 ? .yes : .no
    }
    private let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Answer.allCases, id: \.self) { answer in field(answer) }
        }
        .background { shape.fill(Theme.card).overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }.frame(height: 37) }
        .padding(.vertical, -3)      // die Trefferfläche macht die Zeile nicht höher
    }

    private func field(_ answer: Answer) -> some View {
        let isOn = answer == current
        return Button { pick(Self.stored(answer)) } label: {
            Image(systemName: Self.symbol(answer)).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? (answer == .open ? Theme.textSoft : Theme.text) : Theme.textFaint.opacity(0.75))
                .frame(width: 44, height: 37)
                .background { if isOn { shape.fill(Self.fill(answer)).overlay { shape.strokeBorder(Self.edge(answer), lineWidth: 1) } } }
                .frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name): \(Self.word(answer))")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private static func stored(_ answer: Answer) -> Double? {
        switch answer { case .no: 0; case .open: nil; case .yes: 1 }
    }
    private static func symbol(_ answer: Answer) -> String {
        switch answer { case .no: "xmark"; case .open: "minus"; case .yes: "checkmark" }
    }
    private static func word(_ answer: Answer) -> String {
        switch answer { case .no: "Nein"; case .open: "Nicht beantwortet"; case .yes: "Ja" }
    }
    private static func fill(_ answer: Answer) -> Color {
        switch answer { case .no: Theme.cardStrong; case .open: Theme.cardFlat; case .yes: Theme.good.opacity(0.42) }
    }
    private static func edge(_ answer: Answer) -> Color {
        switch answer { case .no: Theme.textFaint.opacity(0.7); case .open: Theme.textFaint.opacity(0.4); case .yes: Theme.good.opacity(0.7) }
    }
}

/// Rundes Farbsymbol mit Beschriftung. Nur Zeichen, getippt wird der Knopf darum.
struct TagebuchKachel: View {
    let title: String, note: String?, symbol: String, color: Color
    init(_ title: String, note: String? = nil, symbol: String, color: Color, alignment: Alignment = .center) {
        self.title = title; self.note = note; self.symbol = symbol; self.color = color; self.alignment = alignment
    }
    private let alignment: Alignment
    @ScaledMetric(relativeTo: .title2) private var size = 50.0

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(color)
                .frame(width: size, height: size).background(color.opacity(0.18), in: .circle).accessibilityHidden(true)
            VStack(spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                if let note { Text(note).font(.caption).foregroundStyle(Theme.textSoft) }
            }
            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 6).padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .background(Theme.card, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// Gleich breite Spalten, bei Bedienungshilfen-Schriftgrößen höchstens zwei.
struct TagebuchRaster<Content: View>: View {
    let columns: Int
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = typeSize.isAccessibilitySize ? min(columns, 2) : columns
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: count), spacing: 10, content: content)
            .buttonStyle(.card)
    }
}

/// Runder Knopf für Plus und Minus, wiederholt sich beim Halten.
struct TagebuchRundknopf: View {
    let label: String, symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(isEnabled ? Theme.text : Theme.textFaint.opacity(0.5))
                .frame(width: 52, height: 52).background(Theme.cardStrong, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.card).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

/// Große Zahl zwischen Minus und Plus.
struct TagebuchMengenwahl: View {
    let unit: String, range: ClosedRange<Double>, step: Double
    @Binding var value: Double

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            TagebuchRundknopf(label: "Weniger", symbol: "minus") { change(-step) }.disabled(value <= range.lowerBound)
            VStack(spacing: 0) {
                Text(TagebuchZahl.text(value)).scaledFigure(44, relativeTo: .largeTitle).foregroundStyle(Theme.text).contentTransition(.numericText())
                Text(unit).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            TagebuchRundknopf(label: "Mehr", symbol: "plus") { change(step) }.disabled(value >= range.upperBound)
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    /// Rundet auf Tausendstel, damit sich Schritte wie 0,1 nicht zu krummen Zahlen aufsummieren.
    private func change(_ amount: Double) {
        let next = ((value + amount) * 1000).rounded() / 1000
        value = min(max(next, range.lowerBound), range.upperBound)
    }
}

/// Kleines Blatt: Titel, Inhalt und unten die Haupthandlung.
struct TagebuchBlatt<Content: View, Actions: View>: View {
    let title: String
    var detents: Set<PresentationDetent> = [.medium, .large]
    /// Das Blatt wird so hoch wie sein Inhalt, bei sehr großer Schrift gilt `detents`.
    var fitsContent = false
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contentHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0

    private var activeDetents: Set<PresentationDetent> {
        fitsContent && !typeSize.isAccessibilitySize && contentHeight > 0 ? [.height(contentHeight + barHeight + actionsHeight)] : detents
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl, content: content).padding(Theme.Space.l).frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { barHeight = $0 }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively).unterLeisteAusblenden()
            .untenFest(distance: Theme.Space.s) {
                VStack(spacing: Theme.Space.xs, content: actions).padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.s)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { actionsHeight = $0 + Theme.Space.s }
            }
            .pageBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents(activeDetents)
    }
}
