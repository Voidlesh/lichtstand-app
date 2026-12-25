import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hinweise als Stapel: Der erste liegt oben, bis zu zwei schauen darunter hervor. Der Pfeil legt sie untereinander.
struct HinweisStapel: View {
    let items: [HintItem]
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var open: HintItem?
    /// Hinweis, zu dem es nach dem Schließen des Blatts im Gespräch weitergeht.
    @State private var question: CoachQuestion?
    @State private var card: AssistantCard?

    init(briefings: [Briefing]) { items = briefings.map(HintItem.fixed) }
    /// Mit Karten vom Assistenten, siehe `Kartenvorrat`.
    init(items: [HintItem]) { self.items = items }

    private var isStacked: Bool { items.count > 1 && !isExpanded }

    var body: some View {
        if !items.isEmpty {
            VStack(spacing: 0) {
                VStack(spacing: Abstand.card) {
                    ForEach(isExpanded ? items : Array(items.prefix(1))) { (item: HintItem) in button(item) }
                }
                .background(alignment: .bottom) { if isStacked { edges } }
                .padding(.bottom, isStacked ? 13 : 0)
                if items.count > 1 { toggle }
            }
            .sheet(item: $open, onDismiss: ask) { (item: HintItem) in
                switch item {
                case .fixed(let briefing): HinweisBlatt(briefing: briefing) { question = $0; open = nil }
                case .card(let card, let made): KartenBlatt(card: card, made: made) { self.card = card; open = nil }
                }
            }
        }
    }

    private func button(_ item: HintItem) -> some View {
        Button { open = item } label: {
            switch item {
            case .fixed(let briefing): InsightCard(emoji: briefing.topic.emoji, title: briefing.title, text: briefing.text, stamp: briefing.stamp)
            case .card(let card, let made): InsightCard(emoji: card.topic.emoji, title: card.title, text: card.text, stamp: "Vom Assistenten, \(Format.time(made))")
            }
        }
        .buttonStyle(.card).accessibilityHint(item.isFixed ? "Öffnet den ganzen Hinweis" : "Vom Assistenten geschrieben. Öffnet den ganzen Hinweis").accessibilityIdentifier(item.isFixed ? "hinweis" : "karte")
    }

    /// Unterkanten der Karten darunter, die hintere schmaler und blasser.
    private var edges: some View {
        ZStack(alignment: .bottom) {
            if items.count > 2 { edge(inset: 28, drop: 13, opacity: 0.55) }
            edge(inset: 14, drop: 7, opacity: 0.85)
        }.accessibilityHidden(true)
    }
    private func edge(inset: CGFloat, drop: CGFloat, opacity: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return shape.fill(Theme.card).overlay { shape.strokeBorder(GlassEdge.gradient, lineWidth: 1) }
            .frame(height: 60).padding(.horizontal, inset).offset(y: drop).opacity(opacity)
    }

    private var toggle: some View {
        Button {
            if reduceMotion { isExpanded.toggle() } else { withAnimation(.smooth(duration: 0.35)) { isExpanded.toggle() } }
        } label: {
            Image(systemName: isExpanded ? "chevron.compact.up" : "chevron.compact.down").font(.title2.weight(.medium)).foregroundStyle(Theme.textFaint)
                .frame(width: 88, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).padding(.bottom, -Theme.Space.m)
        .accessibilityLabel(isExpanded ? "Hinweise stapeln" : "Alle \(items.count) Hinweise zeigen")
    }

    private func ask() {
        if let card { self.card = nil; router.ask(about: card) }
        guard let question else { return }
        self.question = nil
        router.ask(question)
    }
}

private extension HintItem { var isFixed: Bool { if case .fixed = self { true } else { false } } }

/// Ganzer Text einer Karte vom Assistenten. Fremder Text: Er erscheint nur als Text, ohne Link und Markdown.
private struct KartenBlatt: View {
    let card: AssistantCard, made: Date, ask: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text(card.topic.emoji).font(.largeTitle).accessibilityHidden(true)
                    PageTitle(card.title, subtitle: "Vom Assistenten, heute um \(Format.time(made)) Uhr")
                    Text.ganz(card.text).font(.body).lineSpacing(5).foregroundStyle(Theme.text).padding(.top, Theme.Space.xs)
                    Text.ganz("Claude hat das aus deinen Werten geschrieben und kann sich irren.").font(.footnote).foregroundStyle(Theme.textSoft)
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz("Diese Frage geht mit dem Text der Karte an Claude:").font(.footnote).foregroundStyle(Theme.textSoft)
                        Text.ganz(card.question).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    }
                    .padding(.top, Theme.Space.s)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.xl)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Dazu nachfragen", systemImage: "bubble.left.fill", action: ask).buttonStyle(.main).padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.s)
            }
            .pageBackground(card.topic.color, strength: 0.16)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        // Auf halber Höhe verdeckte der Knopf in sehr großer Schrift den Text.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

/// Ganzer Text eines Hinweises mit dem Weg ins Gespräch.
private struct HinweisBlatt: View {
    let briefing: Briefing, ask: (CoachQuestion) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text(briefing.topic.emoji).font(.largeTitle).accessibilityHidden(true)
                    PageTitle(briefing.title, subtitle: HeuteText.titledDay(day) + (briefing.stamp.map { ", \($0) Uhr" } ?? ""))
                    Text.tidy(briefing.text).font(.body).lineSpacing(5).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Theme.Space.xs)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.xl)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Dazu nachfragen", systemImage: "bubble.left.fill") { ask(question) }.buttonStyle(.main)
                    .padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.s)
            }
            .pageBackground(briefing.topic.color, strength: 0.16)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// Aus dem Tagesbericht, weil das Datum am Tagesende schon auf den nächsten Tag fällt.
    private var day: DayKey { model.output.days.first { $0.value.briefings.contains { $0.id == briefing.id } }?.key ?? DayKey(briefing.date) }

    private var question: CoachQuestion {
        CoachQuestion(about: briefing, dated: day == .today ? nil : HeuteText.compactDay(day), tags: model.data.tags, foreign: ForeignTexts(model.data.foreignTexts))
    }
}

private extension Briefing {
    /// Uhrzeit nur bei Hinweisen von heute. Die Kennung beginnt mit dem Tag; das Datum selbst liegt am Tagesende schon auf Mitternacht danach.
    var stamp: String? { id.hasPrefix("\(DayKey.today)-") ? Format.time(date) : nil }
}

private extension Briefing.Topic {
    var emoji: String {
        switch self {
        case .morning: "☀️"
        case .sleep: "🌙"
        case .recovery: "🌿"
        case .load: "🔥"
        case .stress: "🧘"
        case .vitals: "🌡️"
        case .training: "🏋️"
        case .journal: "📓"
        }
    }
    var color: Color {
        switch self {
        case .sleep: Theme.sleep
        case .recovery, .morning: Theme.recovery
        case .load, .training: Theme.load
        case .stress: Ramp.stress.start
        case .vitals, .journal: Theme.accent
        }
    }
}

/// Aktuelles Wetter als kleine Kapsel. Ohne Wetterdaten steht hier nichts.
struct WetterKapsel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.data.settings.weatherEnabled, let now = WeatherService.shared.current {
            WetterZeile(now: now).font(.footnote.weight(.semibold))
                .padding(.horizontal, Theme.Space.m).frame(minHeight: 33)
                .background(Theme.cardStrong, in: .capsule)
        }
    }
}

/// Symbol und Temperatur, vorgelesen mit Wetterlage und Ort.
struct WetterZeile: View {
    let now: WeatherService.Current
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: now.symbol).symbolRenderingMode(.hierarchical).foregroundStyle(Theme.textSoft)
            Text("\(Format.number(now.temperature)) °C").monospacedDigit().foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(now.text), \(Format.number(now.temperature)) Grad\(now.place.map { " in \($0)" } ?? "")")
    }
}
