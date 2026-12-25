import Charts
import Combine
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

// Gemeinsame Texte, Auswahlhilfen und Bausteine für die Übersicht und ihre Unterseiten.

/// Abstände der Übersicht und ihrer Unterseiten. Überschriften bringen oben 8 Punkt mit, daraus werden 28 zwischen Abschnitten.
enum Abstand { static let section = 20.0, header = 11.0, card = 10.0 }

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
    /// „23. Dez.“
    static func compactDay(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated)) }
    /// „Heute, 23. Dezember“
    static func titledDay(_ day: DayKey) -> String {
        "\(dayTitle(day)), \(day.start().formatted(Date.FormatStyle(locale: locale).day().month(.wide)))"
    }
    /// Kurze Dauer für Kacheln: „22 Min.“, „1:48 Std.“
    static func compactDuration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m < 60 ? "\(m) Min." : String(format: "%d:%02d Std.", m / 60, m % 60)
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
    var name: String { switch self { case .low: "niedrig"; case .medium: "mittel"; case .high: "hoch" } }
    var title: String { name.capitalized }
    var color: Color { switch self { case .low: Ramp.stress.start; case .medium: Ramp.stress.middle; case .high: Ramp.stress.end } }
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

/// Zeile unter dem Seitentitel: „‹ Heute, 23. Dezember ⌄ ›“. Der Tag öffnet den Kalender.
struct DaySwitcher: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsCalendar = false

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", label: "Vorheriger Tag", days: -1, enabled: model.selectedDay > model.firstDay)
            Button { showsCalendar = true } label: {
                HStack(spacing: 6) {
                    Text(HeuteText.titledDay(model.selectedDay)).multilineTextAlignment(.center)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                .padding(.horizontal, Theme.Space.xs).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("Öffnet den Kalender")
            arrow("chevron.right", label: "Nächster Tag", days: 1, enabled: model.selectedDay < .today)
        }
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showsCalendar) { CalendarSheet() }
    }

    private func arrow(_ symbol: String, label: String, days: Int, enabled: Bool) -> some View {
        Button {
            let next = model.selectedDay.adding(days)
            if reduceMotion { model.selectedDay = next } else { withAnimation(.smooth(duration: 0.35)) { model.selectedDay = next } }
        } label: {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).opacity(enabled ? 1 : 0.3)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(label)
    }
}

struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Tag", selection: selection, in: model.firstDay.start()...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent)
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
/// Die Meldung von iOS richtet sich nach dessen eigener Uhr und Zeitzone, deshalb sieht die App zusätzlich selbst nach.
private struct NewDay: ViewModifier {
    let action: (_ previous: DayKey) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var known = DayKey.today

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in if phase == .active { check() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in check() }
            .task {
                while (try? await Task.sleep(for: .seconds(DayKey.nextCheck(after: Date())))) != nil { check() }
            }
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
            Image(systemName: "heart.text.clipboard").font(.title).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("Apple Health verbinden").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Lichtstand liest Schlaf, Puls und Bewegung und berechnet daraus deine Werte für jeden Tag.")
                .font(.subheadline).foregroundStyle(Theme.textSoft)
            Button("Zugriff erlauben", action: ask).buttonStyle(.main).disabled(isAsking)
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

/// Hintergrund einer Unterseite.
enum PageLook { case glow(Color), night, landscape }

private struct PageLookBackground: ViewModifier {
    let look: PageLook
    @ViewBuilder func body(content: Content) -> some View {
        switch look {
        case .glow(let color): content.pageBackground(color, strength: 0.26)
        case .night: content.nightSkyBackground()
        case .landscape: content.scrollingBackdrop { LandscapeBackdrop() }
        }
    }
}

/// Kulisse, die mit dem Inhalt nach oben wandert. Darunter bleibt das Graphit der Seite stehen.
private struct ScrollingBackdrop<Backdrop: View>: ViewModifier {
    @ViewBuilder let backdrop: () -> Backdrop
    @State private var offset: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { min(max($0.contentOffset.y + $0.contentInsets.top, 0), 600) } action: { _, new in offset = new }
            .background { ZStack { Theme.page.ignoresSafeArea(); backdrop().offset(y: -offset) } }
    }
}
extension View {
    func scrollingBackdrop<Backdrop: View>(@ViewBuilder _ backdrop: @escaping () -> Backdrop) -> some View { modifier(ScrollingBackdrop(backdrop: backdrop)) }
}

/// Gerüst jeder Unterseite: Titel, Tag darunter, Inhalt, Erklärung hinter dem „i“.
struct DetailPage<Content: View>: View {
    let title: String, look: PageLook
    /// Absätze für das Blatt hinter dem „i“.
    var about: [String] = []
    /// Seiten ohne Tagesbezug lassen die Tageswahl weg.
    var showsDay = true
    @ViewBuilder let content: () -> Content
    @State private var showsAbout = false

    var body: some View {
        ScrollView {
            VStack(spacing: Abstand.section) {
                if showsDay { DaySwitcher().padding(.bottom, -Theme.Space.m) }
                LoadFailureNote()
                content()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.xxl)
        }
        .modifier(PageLookBackground(look: look))
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .shownPage(ShownPage(rawValue: title))
        .toolbar {
            if !about.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Erklärung", systemImage: "info") { showsAbout = true }
                }
            }
        }
        .sheet(isPresented: $showsAbout) { AboutSheet(title: title, paragraphs: about) }
    }
}

/// Was ein Wert bedeutet, in ganzen Sätzen.
private struct AboutSheet: View {
    let title: String, paragraphs: [String]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    ForEach(paragraphs, id: \.self) { (text: String) in
                        Text(text).font(.body).lineSpacing(4).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.xl)
            }
            .pageBackground()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Großer Ring in der Mitte mit einem Satz darunter.
struct DetailHero: View {
    let label: String, value: Double?, ramp: Ramp, headline: String
    /// Zeigt gut oder auffällig als farbiges Zeichen. Die Worte dazu stehen in der Überschrift.
    var standing = Standing.okay
    @ScaledMetric(relativeTo: .title2) private var size = 158.0

    private var sign: String? {
        switch standing { case .good: "checkmark.circle.fill"; case .attention: "exclamationmark.triangle.fill"; case .okay, .unknown: nil }
    }

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            ScoreRing(value: value, ramp: ramp).frame(width: min(size, 240), height: min(size, 240)).accessibilityLabel(label)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let sign { Image(systemName: sign).imageScale(.small).foregroundStyle(Theme.color(standing)).accessibilityHidden(true) }
                Text(headline).foregroundStyle(Theme.text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Überschrift mit Karte darunter.
struct CardSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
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

/// Verweis neben einer Überschrift, der den langen Verlauf eines Werts öffnet.
struct TrendLink: View {
    let metric: TrendMetric
    var body: some View {
        NavigationLink { VerlaufView(metric: metric) } label: { LinkText("Mehr") }
            .accessibilityLabel("Längeren Verlauf öffnen: \(metric.name)")
    }
}
