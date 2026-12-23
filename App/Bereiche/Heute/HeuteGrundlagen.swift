import Charts
import Combine
import LichtstandKit
import LichtstandUI
import SwiftUI

// Gemeinsame Texte, Auswahlhilfen und Bausteine für „Heute“ und seine Detailseiten.

enum HeuteText {
    static let locale = Locale(identifier: "de_DE")

    static func longDay(_ day: DayKey) -> String {
        day.start().formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
    }
    static func shortDay(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated))
    }
    static func dayTitle(_ day: DayKey) -> String {
        switch day.days(since: .today) {
        case 0: "Heute"
        case -1: "Gestern"
        default: day.start().formatted(Date.FormatStyle(locale: locale).weekday(.wide))
        }
    }
    static func score(_ value: Double?) -> String { value.map { Format.number($0) } ?? "–" }

    static func sleepWord(_ report: SleepReport?) -> String {
        guard let report else { return "keine Daten" }
        return switch report.standing { case .good: "erholsam"; case .okay: "solide"; case .attention: "schwach"; case .unknown: "noch unklar" }
    }
    static func recoveryWord(_ report: RecoveryReport?) -> String {
        guard let report else { return "keine Daten" }
        return switch report.standing { case .good: "stark"; case .okay: "solide"; case .attention: "gering"; case .unknown: "noch unklar" }
    }
    static func loadWord(_ report: LoadReport?) -> String {
        guard let report else { return "keine Daten" }
        guard report.standing != .unknown else { return "noch unklar" }
        if report.isLimitOnly { return report.targetPosition == .above ? "über der Grenze" : "im Rahmen" }
        return switch report.targetPosition { case .below: "unter Ziel"; case .within: "im Ziel"; case .above: "über Ziel" }
    }
}

/// Die drei Stufen der Stresskurve, Grenzen aus dem Rechenkern.
enum StressLevel: CaseIterable {
    case low, medium, high
    static let mediumStart = StressReport.mediumStart, highStart = StressReport.highStart

    init(_ value: Double) { self = value < Self.mediumStart ? .low : (value < Self.highStart ? .medium : .high) }
    var name: String { switch self { case .low: "ruhig"; case .medium: "angeregt"; case .high: "hoch" } }
    var color: Color { switch self { case .low: Theme.sleep; case .medium: Theme.recovery; case .high: Theme.attention } }
}

extension Array where Element == Sample {
    /// Messung, die dem Finger am nächsten liegt.
    func nearest(to date: Date?) -> Sample? {
        guard let date else { return nil }
        return self.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

extension DayKey {
    var interval: ClosedRange<Date> { start()...adding(1).start() }
}

struct DayValue: Identifiable {
    let day: DayKey, value: Double?
    var id: DayKey { day }
}

extension AppModel {
    /// Die letzten `count` Tage bis einschließlich des gewählten Tages, Lücken bleiben als `nil` erhalten.
    func dayValues(_ count: Int, _ value: (DayReport) -> Double?) -> [DayValue] {
        (0..<count).reversed().map { (offset: Int) -> DayValue in
            let day = selectedDay.adding(-offset)
            return DayValue(day: day, value: report(day).flatMap(value))
        }
    }
    var firstDay: DayKey { min(records.keys.min() ?? DayKey.today.adding(-30), .today) }
}

// MARK: Tag wählen

struct DaySwitcher: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsCalendar = false

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", label: "Vorheriger Tag", days: -1, enabled: model.selectedDay > model.firstDay)
            Button { showsCalendar = true } label: {
                Text(HeuteText.longDay(model.selectedDay))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Space.xs).padding(.vertical, Theme.Space.s).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Kalender")
            arrow("chevron.right", label: "Nächster Tag", days: 1, enabled: model.selectedDay < .today)
        }
        .glassEffect(.regular.tint(Theme.card), in: .capsule)
        .sheet(isPresented: $showsCalendar) { CalendarSheet() }
    }

    private func arrow(_ symbol: String, label: String, days: Int, enabled: Bool) -> some View {
        Button {
            let next = model.selectedDay.adding(days)
            if reduceMotion { model.selectedDay = next } else { withAnimation(.smooth(duration: 0.35)) { model.selectedDay = next } }
        } label: {
            Image(systemName: symbol).font(.footnote.weight(.semibold))
                .foregroundStyle(enabled ? Theme.textSoft : Theme.textFaint.opacity(0.4))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(label)
    }
}

private struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Tag", selection: selection, in: model.firstDay.start()...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                    .environment(\.locale, HeuteText.locale)
                    .padding(.horizontal, Theme.Space.l)
            }
            .navigationTitle("Tag wählen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Heute") { model.selectedDay = .today; dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var selection: Binding<Date> {
        Binding(get: { model.selectedDay.start() }, set: { (date: Date) in model.selectedDay = DayKey(date); dismiss() })
    }
}

// MARK: Seitengerüst

/// Meldet einen neuen Tag, auch wenn die App über Mitternacht offen bleibt oder im Hintergrund war.
private struct NewDay: ViewModifier {
    let action: (_ previous: DayKey) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var known = DayKey.today

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in if phase == .active { check() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in check() }
    }
    private func check() {
        let previous = known
        guard previous != .today else { return }
        known = .today
        action(previous)
    }
}

extension View {
    func onNewDay(_ action: @escaping (_ previous: DayKey) -> Void) -> some View { modifier(NewDay(action: action)) }
}

/// Hinweis bei Ladefehlern; vorhandene Werte bleiben darunter sichtbar.
struct LoadFailureNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if case .failed(let reason) = model.phase {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden hat nicht geklappt", text: reason, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        }
    }
}

/// Einladung, Apple Health zu verbinden, solange noch nie danach gefragt wurde.
struct HealthAccessCard: View {
    @Environment(AppModel.self) private var model
    @State private var isAsking = false

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Image(systemName: "heart.text.clipboard").font(.title).foregroundStyle(Theme.recovery).accessibilityHidden(true)
            Text("Apple Health verbinden").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Lichtstand liest Schlaf, Puls und Bewegung und berechnet daraus deine Werte für jeden Tag.")
                .font(.subheadline).foregroundStyle(Theme.textSoft)
            Button(action: ask) {
                Text("Zugriff erlauben").font(.headline).foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent).tint(Theme.recovery).disabled(isAsking)
            .padding(.top, Theme.Space.xs)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity).glassCard(padding: Theme.Space.xl)
    }

    private func ask() {
        isAsking = true
        Task { await model.requestHealthAccess(); isAsking = false }
    }
}

struct DetailPage<Content: View>: View {
    let title: String, glow: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                DaySwitcher()
                LoadFailureNote()
                content()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s).padding(.bottom, Theme.Space.xxl)
        }
        .nightBackground(glow, strength: 0.26)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

/// Großes Fenster mit Einordnung und einem Satz.
struct DetailHero: View {
    let label: String, value: Double?, color: Color, headline: String
    /// Zusatz über der Überschrift, nur wenn er etwas anderes sagt als sie.
    var word: String?
    var wordColor = Theme.text
    /// Zeigt gut oder auffällig als farbiges Zeichen. Die Worte dazu stehen in der Überschrift.
    var standing = Standing.okay
    var target: ClosedRange<Double>?

    private var sign: String? {
        switch standing { case .good: "checkmark.circle.fill"; case .attention: "exclamationmark.circle.fill"; case .okay, .unknown: nil }
    }

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            LightWindow(value: value, color: color, target: target)
                .frame(width: 168, height: 226)
                .accessibilityLabel(label)
            VStack(spacing: Theme.Space.s) {
                if let sign { Image(systemName: sign).font(.title3).foregroundStyle(Theme.color(standing)).accessibilityHidden(true) }
                if let word { Text(word).font(.subheadline.weight(.semibold)).foregroundStyle(wordColor) }
                Text(headline).font(.sectionTitle).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.Space.s)
        }
        .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.s)
    }
}

/// Überschrift mit Karte darunter.
struct CardSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader(title)
            VStack(alignment: .leading, spacing: Theme.Space.l) { content() }.glassCard()
        }
    }
}

struct PartsSection: View {
    let parts: [ScorePart], color: Color
    var body: some View {
        if !parts.isEmpty {
            CardSection(title: "So setzt sich der Wert zusammen") {
                ForEach(parts) { (part: ScorePart) in ScorePartRow(part, color: color) }
            }
        }
    }
}

struct MeaningSection: View {
    let paragraphs: [String]
    init(_ paragraphs: String...) { self.paragraphs = paragraphs }
    var body: some View {
        CardSection(title: "Was der Wert bedeutet") {
            ForEach(paragraphs, id: \.self) { (text: String) in
                Text(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct TileGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 130), spacing: Theme.Space.l, alignment: .topLeading)]
    }
    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Space.l) { content() }
    }
}

// MARK: Diagramme

/// Zeile über einem Diagramm. Zeigt beim Berühren den gewählten Punkt, sonst die Zusammenfassung.
struct ChartReadout: View {
    let caption: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.footnote).foregroundStyle(Theme.textSoft)
            Text(value).scaledFigure(24).foregroundStyle(Theme.text)
                .contentTransition(.numericText()).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Senkrechte Linie und Punkt an der gewählten Stelle.
@MainActor
@ChartContentBuilder
func selectionMark(_ sample: Sample?) -> some ChartContent {
    if let sample {
        RuleMark(x: .value("Auswahl", sample.date)).foregroundStyle(Theme.textFaint).lineStyle(StrokeStyle(lineWidth: 1))
        PointMark(x: .value("Auswahl", sample.date), y: .value("Wert", sample.value)).foregroundStyle(Theme.text).symbolSize(54)
    }
}

extension View {
    /// Dichte Kurven liest VoiceOver als einen Satz vor statt als hunderte Einzelpunkte.
    func chartSummary(_ text: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// 14 Tage eines Werts mit Auswahl per Finger und Link zum vollen Verlauf.
struct TwoWeekSection: View {
    let title: String, color: Color
    var metric: TrendMetric?
    let value: (DayReport) -> Double?
    @Environment(AppModel.self) private var model
    @State private var selection: Date?

    var body: some View {
        let days = model.dayValues(14, value)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader(title) { link }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if days.compactMap(\.value).count < 2 {
                    Text("Ab dem zweiten Tag mit Werten siehst du hier deinen Verlauf.").font(.subheadline).foregroundStyle(Theme.textSoft)
                } else {
                    readout(days)
                    chart(days)
                }
            }
            .glassCard()
        }
    }

    @ViewBuilder private var link: some View {
        if let metric {
            NavigationLink { VerlaufView(metric: metric) } label: {
                HStack(spacing: Theme.Space.xs) { Text("Mehr"); Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
            }
            .accessibilityLabel("Längeren Verlauf öffnen")
        }
    }

    private func selected(_ days: [DayValue]) -> DayValue? {
        guard let selection else { return nil }
        let key = DayKey(selection)
        return days.first { $0.day == key }
    }

    private func average(_ days: [DayValue]) -> Double {
        let values = days.compactMap(\.value)
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    private func readout(_ days: [DayValue]) -> some View {
        let pick = selected(days)
        return ChartReadout(
            caption: pick.map { HeuteText.shortDay($0.day.start()) } ?? "Durchschnitt",
            value: pick.map { $0.value.map { Format.number($0) } ?? "keine Daten" } ?? Format.number(average(days)))
    }

    private func chart(_ days: [DayValue]) -> some View {
        let pick = selected(days)
        return Chart {
            ForEach(days) { (item: DayValue) in
                if let number = item.value {
                    BarMark(x: .value("Tag", item.day.start(), unit: .day), y: .value(title, number), width: .ratio(0.55))
                        .foregroundStyle(color.opacity(pick == nil || pick?.day == item.day ? 0.9 : 0.35))
                        .cornerRadius(4)
                }
            }
        }
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selection)
        .dayAxis(model.selectedDay.adding(-13).start()...model.selectedDay.adding(1).start(), every: 4).valueAxis([0, 50, 100])
        .frame(height: 150)
        .sensoryFeedback(.selection, trigger: pick?.day)
        .chartSummary("\(title), Durchschnitt \(Format.number(average(days)))")
    }
}
