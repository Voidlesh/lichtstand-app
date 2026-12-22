#if canImport(SwiftUI)
import LichtstandKit
import SwiftUI

public extension View {
    /// Standardkarte: ruhige Glasfläche. Für antippbare Karten `interactive: true`.
    @ViewBuilder func glassCard(padding: CGFloat = Theme.Space.l, radius: CGFloat = Theme.Radius.card, interactive: Bool = false) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: radius))
            .glassEffect(interactive ? .regular.tint(Theme.card).interactive() : .regular.tint(Theme.card), in: .rect(cornerRadius: radius))
    }

    /// Hintergrund jeder Seite: Nacht mit weichem Lichtschein in der Farbe des Themas.
    func nightBackground(_ glow: Color = Theme.recovery, strength: Double = 0.20) -> some View {
        background {
            ZStack {
                Theme.night
                RadialGradient(colors: [glow.opacity(strength), .clear], center: .init(x: 0.5, y: -0.05), startRadius: 0, endRadius: 420)
            }.ignoresSafeArea()
        }
    }
}

public struct SectionHeader<Trailing: View>: View {
    let title: String, trailing: Trailing
    public init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.title = title; self.trailing = trailing() }
    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing.font(.subheadline).foregroundStyle(Theme.textSoft)
        }.padding(.top, Theme.Space.s)
    }
}

/// Leerzustand mit Grund und optionaler Handlung. Nie eine leere Fläche zeigen.
public struct EmptyNote: View {
    let symbol: String, title: String, text: String, actionTitle: String?, action: (() -> Void)?
    public init(symbol: String, title: String, text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.symbol = symbol; self.title = title; self.text = text; self.actionTitle = actionTitle; self.action = action
    }
    public var body: some View {
        VStack(spacing: Theme.Space.s) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(Theme.text)
            Text(text).font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.glass).padding(.top, Theme.Space.xs) }
        }.frame(maxWidth: .infinity).glassCard(padding: Theme.Space.xl)
    }
}

/// Zeile, die einen Score-Bestandteil erklärt.
public struct ScorePartRow: View {
    let part: ScorePart, color: Color
    public init(_ part: ScorePart, color: Color) { self.part = part; self.color = color }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(part.name).foregroundStyle(Theme.text)
                Spacer()
                Text(part.valueText).font(.body.monospacedDigit()).foregroundStyle(Theme.color(part.standing))
            }
            LevelBar(value: part.points / 100, color: color)
            HStack {
                if let c = part.comparison { Text(c) }
                Spacer()
                Text("Anteil \(Int((part.weight * 100).rounded())) %")
            }.font(.footnote).foregroundStyle(Theme.textFaint)
        }.accessibilityElement(children: .combine)
    }
}

public struct LevelBar: View {
    let value: Double, color: Color, height: CGFloat
    public init(value: Double, color: Color, height: CGFloat = 5) { self.value = value; self.color = color; self.height = height }
    public var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.cardStrong)
                Capsule().fill(color).frame(width: g.size.width * min(max(value, 0), 1))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

/// Kleine Kennzahl: Beschriftung, Wert, Einheit.
public struct StatTile: View {
    let label: String, value: String, unit: String?, standing: Standing
    public init(_ label: String, value: String, unit: String? = nil, standing: Standing = .okay) { self.label = label; self.value = value; self.unit = unit; self.standing = standing }
    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Theme.textSoft)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.figure(24, relativeTo: .title2)).foregroundStyle(Theme.color(standing)).lineLimit(1).minimumScaleFactor(0.7)
                if let unit { Text(unit).font(.footnote).foregroundStyle(Theme.textFaint) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Einheitliche deutsche Zahlen- und Zeitformate.
public enum Format {
    public static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded()); return m < 60 ? "\(m) Min." : (m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60) Std. \(m % 60) Min.")
    }
    public static func number(_ v: Double, digits: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "de_DE"))) }
    public static func signed(_ v: Double, digits: Int = 1) -> String { (v > 0 ? "+" : v < 0 ? "−" : "±") + number(abs(v), digits: digits) }
    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded())) %" }
    public static func time(_ d: Date) -> String { d.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour(.twoDigits(amPM: .omitted)).minute()) }
}
#endif
