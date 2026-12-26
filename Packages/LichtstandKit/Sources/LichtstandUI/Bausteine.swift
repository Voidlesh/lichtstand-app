#if canImport(SwiftUI)
import LichtstandKit
import SwiftUI

/// Textknopf ohne Fläche mit mindestens 44 × 44 Punkt zum Tippen. Der Rahmen gehört zum Knopf, außen gesetzt vergrößert er nichts.
public struct TextButtonStyle: ButtonStyle {
    let alignment: Alignment
    public init(alignment: Alignment = .center) { self.alignment = alignment }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(alignment == .leading ? .leading : alignment == .trailing ? .trailing : .center)
            .tapArea(isWide: true, alignment: alignment)
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Karten und Zeilen zum Antippen: geben beim Drücken leicht nach.
public struct CardButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1).scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}
public extension ButtonStyle where Self == CardButtonStyle { static var card: CardButtonStyle { CardButtonStyle() } }

/// Kräftige Kapsel für die eine Haupthandlung einer Seite. Ab zwei Zeilen begrenzt die Rundung sich selbst, sonst ragte die Schrift in großer Schrift über die Ecken.
public struct MainButtonStyle: ButtonStyle {
    let color: Color
    /// Einzeilig ist das noch genau die Kapsel: Mehr als die halbe Höhe rundet SwiftUI nicht.
    public static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
    @Environment(\.isEnabled) private var isEnabled
    public init(_ color: Color = Theme.selected) { self.color = color }
    public func makeBody(configuration: Configuration) -> some View {
        // Gesperrt wechselt die Farbe, statt durchsichtig zu werden: So bleibt die Schrift lesbar.
        configuration.label.font(.headline).foregroundStyle(isEnabled ? Theme.onAccent : Theme.textSoft).multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 50).background(isEnabled ? color : Theme.cardStrong, in: Self.shape).contentShape(Self.shape)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
public extension ButtonStyle where Self == MainButtonStyle {
    static var main: MainButtonStyle { MainButtonStyle() }
    static func main(_ color: Color) -> MainButtonStyle { MainButtonStyle(color) }
}

// MARK: Überschriften

/// Titel einer Hauptseite mit grauer Zeile darunter.
public struct PageTitle: View {
    let title: String, subtitle: String?, alignment: HorizontalAlignment
    public init(_ title: String, subtitle: String? = nil, alignment: HorizontalAlignment = .leading) { self.title = title; self.subtitle = subtitle; self.alignment = alignment }
    public var body: some View {
        VStack(alignment: alignment, spacing: alignment == .center ? Theme.Space.s : 2) {
            Text.ganz(title).scaledTitle().foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let subtitle { Text.ganz(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft) }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}
private struct ScaledTitle: ViewModifier {
    /// Mehr passt nicht: „einverstanden?“ steht damit auch auf dem kleinen iPhone in einer Zeile.
    private static let largest = 48.0
    @ScaledMetric(relativeTo: .title2) private var size = 24.0
    func body(content: Content) -> some View { content.font(.system(size: min(size, Self.largest), weight: .semibold)) }
}
private extension View { func scaledTitle() -> some View { modifier(ScaledTitle()) } }

/// Überschrift eines Abschnitts. Knöpfe rechts daneben bekommen von selbst die volle Trefferfläche.
public struct SectionHeader<Trailing: View>: View {
    let title: String, trailing: Trailing
    public init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.title = title; self.trailing = trailing() }
    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer()
            // Die Trefferfläche ragt über die Zeile hinaus, damit der Abstand zur Karte gleich bleibt.
            trailing.font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
                .buttonStyle(TextButtonStyle(alignment: .trailing)).padding(.vertical, -Theme.Space.m)
        }.padding(.top, Theme.Space.s)
    }
}

/// Unterstrichener Verweis neben einer Überschrift, z. B. „Alle anzeigen“.
public struct LinkText: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View { Text.ganz(text).underline() }
}

// MARK: Zeichen

/// Runder Knopf mit Pfeil unten rechts auf Karten. Nur Zeichen, getippt wird die Karte.
public struct ArrowBadge: View {
    public init() {}
    public var body: some View {
        Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            .frame(width: 33, height: 33).background(Theme.cardStrong, in: .circle).accessibilityHidden(true)
    }
}

/// Pfeil in einem abgerundeten Kästchen am Ende einer flachen Zeile.
public struct ArrowBox: View {
    public init() {}
    public var body: some View {
        Image(systemName: "arrow.right").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textSoft)
            .frame(width: 37, height: 37)
            .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }.accessibilityHidden(true)
    }
}

/// Sportart eines Tages im Kreis: erledigt gefüllt, geplant gestrichelt, Ruhetag mit Zzz.
public struct ActivityDot: View {
    public enum State: Sendable { case done(symbol: String, color: Color), planned(symbol: String, color: Color), missed(symbol: String), rest, plannedRest }
    let state: State, size: CGFloat
    public init(_ state: State, size: CGFloat = 32) { self.state = state; self.size = size }
    public var body: some View {
        ZStack {
            switch state {
            case .done(let symbol, let color): Circle().fill(color.opacity(0.28)); icon(symbol, color)
            case .planned(let symbol, let color): ring(color.opacity(0.6), dashed: true, width: 1.5); icon(symbol, color)
            case .missed(let symbol): ring(Theme.textFaint.opacity(0.5), dashed: true, width: 1.5); icon(symbol, Theme.textFaint)
            case .rest: ring(Theme.textFaint.opacity(0.4), dashed: false, width: 1); icon("zzz", Theme.textFaint)
            case .plannedRest: ring(Theme.textFaint.opacity(0.4), dashed: true, width: 1); icon("zzz", Theme.textFaint)
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
    private func icon(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).resizable().scaledToFit().fontWeight(.semibold).foregroundStyle(color).frame(width: size * 0.56, height: size * 0.56)
    }
    private func ring(_ color: Color, dashed: Bool, width: CGFloat) -> some View {
        Circle().strokeBorder(color, style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dashed ? [size * 0.09, size * 0.11] : []))
    }
}

/// Einordnung mit Zeichen und Farbe, z. B. „Üblicher Bereich“.
public struct StandingLabel: View {
    let text: String, standing: Standing
    public init(_ text: String, _ standing: Standing) { self.text = text; self.standing = standing }
    public var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
            Text.ganz(text)
        }.font(.footnote.weight(.semibold)).foregroundStyle(standing == .okay ? Theme.textSoft : Theme.color(standing))
    }
    private var symbol: String? {
        switch standing { case .good: "checkmark.circle.fill"; case .attention: "exclamationmark.triangle.fill"; case .okay, .unknown: nil }
    }
}

// MARK: Auswahl

/// Wischbare Reihe von Kapseln, eine davon hell gewählt.
public struct PillPicker<Item: Hashable>: View {
    let items: [Item], wraps: Bool, name: (Item) -> String
    @Binding var selection: Item
    @Environment(\.dynamicTypeSize) private var typeSize
    /// `wraps`: Reicht die Breite nicht, stehen die Kapseln in zwei Reihen oder untereinander, statt seitlich zu laufen.
    public init(_ items: [Item], selection: Binding<Item>, wraps: Bool = false, name: @escaping (Item) -> String) {
        self.items = items; self._selection = selection; self.wraps = wraps; self.name = name
    }
    public var body: some View {
        Group {
            if wraps {
                ViewThatFits(in: .horizontal) {
                    row(items).fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? Theme.Space.s : 0) { row(Array(items.prefix((items.count + 1) / 2))); row(Array(items.suffix(items.count / 2))) }.fixedSize(horizontal: true, vertical: false)
                    // Sehr große Schrift: jede in einer eigenen Reihe, sonst bricht der Name mitten im Wort.
                    VStack(alignment: .leading, spacing: Theme.Space.s) { ForEach(items, id: \.self) { row([$0]) } }
                }
            } else {
                ScrollView(.horizontal) { row(items) }.scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func row(_ items: [Item]) -> some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(items, id: \.self) { item in
                let isSelected = item == selection
                Button { withAnimation(.smooth(duration: 0.25)) { selection = item } } label: {
                    Text(name(item)).font(.footnote.weight(.semibold)).foregroundStyle(isSelected ? Theme.onAccent : Theme.textSoft)
                        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 33).background(isSelected ? Theme.selected : Theme.card, in: .capsule)
                        .tapArea()
                }
                .buttonStyle(.plain).accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }
}

// MARK: Karten

/// Hinweis zum Tag: Emoji, Titel, Text, der ausläuft, Uhrzeit und Pfeil.
public struct InsightCard: View {
    let emoji: String, title: String, text: String, stamp: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0
    public init(emoji: String, title: String, text: String, stamp: String? = nil) { self.emoji = emoji; self.title = title; self.text = text; self.stamp = stamp }
    /// „+23 %“ bleibt in einer Zeile.
    private var glued: Text { Text(text.replacingOccurrences(of: " %", with: "\u{A0}%")) }
    public var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: 6) { Text(emoji).accessibilityHidden(true); Text(title).lineLimit(typeSize.isAccessibilitySize ? 3 : 1) }
                .font(.headline).foregroundStyle(Theme.text)
            // Der unsichtbare Text gibt vier Zeilen Höhe vor, der sichtbare läuft darin aus, ohne „…“ am Ende.
            glued.lineLimit(4, reservesSpace: true).hidden().frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                .overlay(alignment: .topLeading) {
                    glued.foregroundStyle(Theme.text.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                }
                .clipped()
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.62), .init(color: .black.opacity(isCut ? 0.12 : 1), location: 1)], startPoint: .top, endPoint: .bottom) }
                .font(.system(.subheadline)).lineSpacing(4)
            HStack {
                if let stamp { Text(stamp).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textFaint) }
                Spacer(minLength: 0)
                ArrowBadge()
            }.padding(.bottom, -Theme.Space.xs)
        }
        .multilineTextAlignment(.leading)
        .glassCard(featured: true)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(title). \(text)")
    }
    /// Der Text ist länger als die vier Zeilen der Karte.
    private var isCut: Bool { fullHeight > shownHeight + 1 }
}

/// Messwert als Karte: Name, Wert, Einordnung und kleine Kurve mit persönlichem Bereich.
public struct MetricCard: View {
    let symbol: String, title: String, value: String, unit: String?, status: String?, standing: Standing, values: [Double?], band: ClosedRange<Double>?, color: Color
    public init(symbol: String, title: String, value: String, unit: String? = nil, status: String? = nil, standing: Standing = .okay, values: [Double?] = [], band: ClosedRange<Double>? = nil, color: Color) {
        self.symbol = symbol; self.title = title; self.value = value; self.unit = unit; self.status = status; self.standing = standing; self.values = values; self.band = band; self.color = color
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title).lineLimit(2)
                Spacer(minLength: Theme.Space.s)
                Image(systemName: "arrow.right").accessibilityHidden(true)
            }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
            HStack(alignment: .bottom, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value).scaledFigure(23).foregroundStyle(Theme.text)
                        if let unit { Text(unit).font(.body.weight(.medium)).foregroundStyle(Theme.textSoft) }
                    }.lineLimit(1).minimumScaleFactor(0.6)
                    if let status { StandingLabel(status, standing) }
                }
                Spacer(minLength: 0)
                if values.compactMap({ $0 }).count > 1 { Sparkline(values, band: band, color: color).frame(width: 124, height: 44) }
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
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
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Theme.textSoft).frame(width: 44, height: 44).background(Theme.cardStrong, in: .circle).accessibilityHidden(true)
            Text.ganz(title).font(.headline).foregroundStyle(Theme.text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.glass).controlSize(.large).padding(.top, Theme.Space.xs) }
        }.frame(maxWidth: .infinity).glassCard(padding: Theme.Space.xl)
    }
}

/// Zeile, die einen Score-Bestandteil erklärt.
public struct ScorePartRow: View {
    let part: ScorePart, color: Color
    public init(_ part: ScorePart, color: Color) { self.part = part; self.color = color }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { name; Spacer(); value }
                VStack(alignment: .leading, spacing: 2) { name; value }
            }
            LevelBar(value: part.points / 100, color: color)
            ViewThatFits(in: .horizontal) {
                HStack { comparison; Spacer(); share }
                VStack(alignment: .leading, spacing: 2) { comparison; share }
            }.font(.footnote).foregroundStyle(Theme.textFaint)
        }.accessibilityElement(children: .combine)
    }
    private var name: some View { Text(part.name).foregroundStyle(Theme.text) }
    private var value: some View { Text.ganz(part.valueText).font(.body.monospacedDigit()).foregroundStyle(Theme.color(part.standing)) }
    @ViewBuilder private var comparison: some View { if let c = part.comparison { Text(c) } }
    private var share: some View { Text("Anteil \(Int((part.weight * 100).rounded())) %") }
}

/// Kleine Kennzahl: Beschriftung, Wert, Einheit.
public struct StatTile: View {
    let label: String, value: String, unit: String?, standing: Standing
    public init(_ label: String, value: String, unit: String? = nil, standing: Standing = .okay) { self.label = label; self.value = value; self.unit = unit; self.standing = standing }
    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Theme.textSoft)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 3) { figure; note.fixedSize() }
                VStack(alignment: .leading, spacing: 0) { figure.minimumScaleFactor(0.7); note }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private var figure: some View { Text(value).scaledFigure(24).foregroundStyle(Theme.color(standing)).lineLimit(1) }
    @ViewBuilder private var note: some View { if let unit { Text(unit).font(.footnote).foregroundStyle(Theme.textFaint) } }
}

/// Beschriftung links, Wert rechts. Reicht die Breite nicht, steht der Wert darunter statt getrennt zu werden.
public struct ValueLine: View {
    let label: String, value: String, color: Color
    public init(_ label: String, _ value: String, color: Color = Theme.text) { self.label = label; self.value = value; self.color = color }
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) { name; Spacer(minLength: Theme.Space.m); figure }
            VStack(alignment: .leading, spacing: 2) { name; figure }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
    private var name: some View { Text(label).foregroundStyle(Theme.textSoft) }
    /// Englisch trennt iOS keine Wörter: In einer Adresse oder Einheit wäre ein Bindestrich falsch.
    private var figure: some View { Text(value).typesettingLanguage(Locale.Language(identifier: "en")).monospacedDigit().foregroundStyle(color) }
}

/// Einheitliche deutsche Zahlen- und Zeitformate.
public enum Format {
    public static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded()); return m < 60 ? "\(m) Min." : (m % 60 == 0 ? "\(m / 60) Std." : "\(m / 60) Std. \(m % 60) Min.")
    }
    public static func number(_ v: Double, digits: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "de_DE"))) }
    public static func signed(_ v: Double, digits: Int = 1) -> String { (v > 0 ? "+" : v < 0 ? "−" : "±") + number(abs(v), digits: digits) }
    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))\u{a0}%" }
    /// Uhrzeit immer mit zwei Stellen je Teil: „07:00“. Das Systemformat kürzte volle Stunden zu „07:0“.
    public static func time(_ d: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
    /// „07:00 Uhr“ mit festem Leerzeichen, sonst steht „Uhr“ in großer Schrift allein in der nächsten Zeile.
    public static func clock(_ d: Date) -> String { "\(time(d))\u{A0}Uhr" }
}

// MARK: Wecker

public extension WakeTone {
    var color: Color { switch self { case .good: Theme.good; case .soft: Theme.textSoft; case .hint: Theme.load; case .warn: Theme.attention } }
}

/// Text zum Wecker, der Namen (App, Menüpunkt) und kurze Verben nie trennt, die Uhrzeit bei ihrem „um“ und die Einheit bei ihrer Zahl hält.
public struct WeckerText: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View { Text(unbroken).accessibilityLabel(text) }

    private var unbroken: String {
        ["Lichtstand", "Allgemein", "klingelt", "öffnen"].reduce(text) { $0.replacingOccurrences(of: $1, with: $1.map(String.init).joined(separator: "\u{2060}")) }
            .replacingOccurrences(of: #"\b(um|ab|für) (\d\d:\d\d)"#, with: "$1\u{00A0}$2", options: .regularExpression)
            .replacingOccurrences(of: #"(\d) (Std\.|Min\.|Stunden|Minuten|Tage?n?)"#, with: "$1\u{00A0}$2", options: .regularExpression)
    }
}
#endif
