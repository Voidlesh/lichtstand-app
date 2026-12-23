import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hinweise als Stapel: Der erste liegt oben, bis zu zwei schauen darunter hervor. Der Pfeil legt sie untereinander.
struct HinweisStapel: View {
    let briefings: [Briefing]
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var open: Briefing?
    /// Frage, die nach dem Schließen des Blatts ans Gespräch geht.
    @State private var question: String?

    init(briefings: [Briefing]) { self.briefings = briefings }

    private var isStacked: Bool { briefings.count > 1 && !isExpanded }

    var body: some View {
        if !briefings.isEmpty {
            VStack(spacing: 0) {
                VStack(spacing: Abstand.card) {
                    ForEach(isExpanded ? briefings : Array(briefings.prefix(1))) { (item: Briefing) in card(item) }
                }
                .background(alignment: .bottom) { if isStacked { edges } }
                .padding(.bottom, isStacked ? 13 : 0)
                if briefings.count > 1 { toggle }
            }
            .sheet(item: $open, onDismiss: ask) { (item: Briefing) in
                HinweisBlatt(briefing: item) { question = $0; open = nil }
            }
        }
    }

    private func card(_ item: Briefing) -> some View {
        Button { open = item } label: {
            InsightCard(emoji: item.topic.emoji, title: item.title, text: item.text, stamp: item.stamp)
        }
        .buttonStyle(.card).accessibilityHint("Öffnet den ganzen Hinweis")
    }

    /// Unterkanten der Karten darunter, die hintere schmaler und blasser.
    private var edges: some View {
        ZStack(alignment: .bottom) {
            if briefings.count > 2 { edge(inset: 28, drop: 13, opacity: 0.55) }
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
        .accessibilityLabel(isExpanded ? "Hinweise stapeln" : "Alle \(briefings.count) Hinweise zeigen")
    }

    private func ask() {
        guard let question else { return }
        self.question = nil
        router.ask(question)
    }
}

/// Ganzer Text eines Hinweises mit dem Weg ins Gespräch.
private struct HinweisBlatt: View {
    let briefing: Briefing, ask: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text(briefing.topic.emoji).font(.largeTitle).accessibilityHidden(true)
                    PageTitle(briefing.title, subtitle: HeuteText.titledDay(day) + (briefing.stamp.map { ", \($0) Uhr" } ?? ""))
                    Text(briefing.text).font(.body).lineSpacing(5).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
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

    /// Heute eine Frage, die auch ohne Sprachmodell beantwortet wird. Frühere Tage nennt die Frage beim Datum.
    private var question: String {
        guard day == .today else { return "Was bedeutet der Hinweis „\(briefing.title)“ vom \(HeuteText.compactDay(day)) für mich? \(briefing.text)" }
        let topic: CoachFrage = switch briefing.topic {
        case .morning, .recovery, .vitals: .recovery
        case .sleep, .journal: .sleep
        case .load: .training
        case .stress: .stress
        case .training: .form
        }
        return topic.title(model)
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
