import LichtstandKit
import LichtstandUI
import SwiftUI

/// Übersicht: der gewählte Tag auf einen Blick.
struct HeuteView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var openScore: DayScore?
    @State private var showsCalendar = false
    @Namespace private var space

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Abstand.section) {
                    TodayHeader()
                    WeckerWarnung()
                    if showsRings { DayRings(day: model.selectedDay, space: space) { openScore = $0 }.padding(.vertical, -Theme.Space.xs) }
                    LoadFailureNote()
                    content
                    if model.selectedDay == .today, model.data.settings.cycle.onToday { ZyklusEinstieg() }
                    credit
                }
                .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s).padding(.bottom, Theme.Space.l)
            }
            .refreshable { await reload() }
            .scrollingBackdrop { SkyBackdrop(weather: weather?.symbol, daytime: .at(model.clock)) }
            .navigationTitle("Übersicht").navigationBarTitleDisplayMode(.inline)
            .shownPage(.today)
            .toolbar(removing: .title)
            .toolbar { bar }
            .navigationDestination(item: $openScore) { (score: DayScore) in score.page.modifier(GentleZoom(id: score.rawValue, space: space)) }
            .sheet(isPresented: $showsCalendar) { CalendarSheet() }
        }
        .task(id: model.data.settings.weatherEnabled) {
            if model.data.settings.weatherEnabled { await WeatherService.shared.refresh() }
        }
        // Ein bewusst gewählter Tag bleibt stehen, nur „heute“ wandert mit.
        .onNewDay { previous in
            if model.selectedDay == previous { model.selectedDay = .today }
            Task { await reload() }
        }
        // Diese Seite steht als erste. Hier enden Live-Aktivitäten, zu denen es kein offenes Training mehr gibt.
        .onChange(of: model.openSession?.id, initial: true) { _, open in KraftAnzeige.end(except: open) }
    }

    private var weather: WeatherService.Current? { model.data.settings.weatherEnabled ? WeatherService.shared.current : nil }

    /// Ohne Zugriff auf Apple Health nur, wenn eigene Einträge schon einen Wert ergeben.
    private var showsRings: Bool {
        !model.needsHealthAccess || model.output.days.values.contains { $0.load != nil || $0.recovery != nil || $0.sleep != nil }
    }

    // MARK: Leiste

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showsCalendar = true } label: { dayLabel }.buttonStyle(.plain)
                .accessibilityLabel(HeuteText.titledDay(model.selectedDay)).accessibilityHint("Öffnet den Kalender")
                .accessibilityAction(named: "Vorheriger Tag") { move(-1) }
                .accessibilityAction(named: "Nächster Tag") { move(1) }
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { router.section = .training } label: {
                Image(systemName: "figure.run").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 33, height: 33).background(Theme.accent.opacity(0.24), in: .circle)
            }
            .accessibilityLabel("Zur Seite Fitness")
            ProfilKnopf()
        }
    }

    private var dayLabel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(HeuteText.dayTitle(model.selectedDay)).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
            HStack(spacing: 6) {
                Text(HeuteText.compactDay(model.selectedDay)).font(.headline).foregroundStyle(Theme.text)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft)
            }
        }
        .lineLimit(1).fixedSize().frame(minHeight: 44).contentShape(.rect).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func move(_ days: Int) {
        let next = model.selectedDay.adding(days)
        if next >= model.firstDay, next <= .today { model.selectedDay = next }
    }

    // MARK: Inhalt

    @ViewBuilder private var content: some View {
        if model.needsHealthAccess {
            // Ohne Zugriff gibt es nur, was selbst eingetragen ist. Leere Karten bleiben weg.
            HealthAccessCard()
            TodayNutrition(report: model.selected?.nutrition)
        } else if let report = model.selected {
            HinweisStapel(briefings: report.briefings).id(report.day)
            StressAndEnergy(report: report)
            TodayNutrition(report: report.nutrition)
            TodayVitals(vitals: report.vitals)
            if report.day == .today { TonightSection(plan: report.sleep?.tonight) }
        } else if model.isRefreshing {
            HStack(spacing: Theme.Space.m) {
                ProgressView()
                Text("Lichtstand liest deine Werte …").font(.subheadline).foregroundStyle(Theme.textSoft)
            }
            .glassCard()
        } else if model.phase == .ready {
            emptyDay
        }
    }

    @ViewBuilder private var emptyDay: some View {
        if model.selectedDay == .today {
            EmptyNote(symbol: "heart.text.clipboard", title: "Noch keine Werte für heute",
                      text: "Trage deine Apple Watch und erlaube Lichtstand das Lesen: Health-App, Profilbild, Apps, Lichtstand.",
                      actionTitle: "Neu laden") { Task { await reload() } }
        } else {
            EmptyNote(symbol: "calendar", title: "Keine Werte an diesem Tag",
                      text: "Apple Health hat für diesen Tag nichts aufgezeichnet.",
                      actionTitle: "Zu heute") { model.selectedDay = .today }
        }
    }

    /// Open-Meteo verlangt die Nennung mit Verweis.
    @ViewBuilder private var credit: some View {
        if weather != nil, let page = URL(string: "https://open-meteo.com/") {
            Link(destination: page) {
                Text("Wetterdaten von Open-Meteo.com").font(.caption).foregroundStyle(Theme.textFaint)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
        }
    }

    /// Eigener Task: SwiftUI darf die Zieh-Geste abbrechen, die Berechnung läuft trotzdem zu Ende.
    private func reload() async {
        await Task {
            await model.refresh()
            if model.data.settings.weatherEnabled { await WeatherService.shared.refresh() }
        }.value
    }
}

/// Tageszeit für Begrüßung und Himmel.
enum Daytime {
    case morning, day, evening, night

    static func at(_ date: Date) -> Daytime {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: .morning
        case 11..<18: .day
        case 18..<23: .evening
        default: .night
        }
    }
    var greeting: String {
        switch self { case .morning: "Guten Morgen"; case .day: "Guten Tag"; case .evening: "Guten Abend"; case .night: "Hallo" }
    }
}

// MARK: Begrüßung

private struct TodayHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            PageTitle(title)
            Group {
                if model.selectedDay != .today {
                    link("Zurück zu heute", symbol: "arrow.uturn.backward") { model.selectedDay = .today }
                } else if model.data.settings.weatherEnabled, let now = WeatherService.shared.current { place(now) }
                if model.data.settings.demoMode { link("Du siehst Beispieldaten", symbol: "arrow.right") { router.sheet = .einstellungen } }
            }
            .font(.callout.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
    }

    private var title: String {
        guard model.selectedDay == .today else { return HeuteText.longDay(model.selectedDay) }
        let greeting = Daytime.at(model.clock).greeting
        guard let first = model.data.profile.name.split(separator: " ").first else { return "\(greeting)!" }
        return "\(greeting), \(first)!"
    }

    private func place(_ now: WeatherService.Current) -> some View {
        HStack(spacing: 7) {
            if let place = now.place { Text("\(place) ·").accessibilityHidden(true) }
            WetterZeile(now: now)
        }
    }

    /// Zeile zum Tippen. Die Trefferfläche ragt über den Text hinaus, der Abstand bleibt wie beim Wetter.
    private func link(_ text: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { Text(text); Image(systemName: symbol).font(.footnote.weight(.semibold)).accessibilityHidden(true) }
        }
        .buttonStyle(TextButtonStyle(alignment: .leading)).padding(.vertical, -Theme.Space.m)
    }
}

// MARK: Die drei Ringe

enum DayScore: String, CaseIterable, Identifiable {
    case load, recovery, sleep
    var id: String { rawValue }
    var name: String { switch self { case .load: "Belastung"; case .recovery: "Erholung"; case .sleep: "Schlaf" } }
    var ramp: Ramp { switch self { case .load: .load; case .recovery: .recovery; case .sleep: .sleep } }

    func value(_ report: DayReport?) -> Double? {
        switch self { case .load: report?.load?.score; case .recovery: report?.recovery?.score; case .sleep: report?.sleep?.score }
    }
    func word(_ report: DayReport?) -> String {
        switch self { case .load: HeuteText.loadWord(report?.load); case .recovery: HeuteText.recoveryWord(report?.recovery); case .sleep: HeuteText.sleepWord(report?.sleep) }
    }
    @MainActor @ViewBuilder var page: some View {
        switch self { case .load: BelastungView(); case .recovery: ErholungView(); case .sleep: SchlafView() }
    }
}

/// Eine Seite Ringe je Tag. Wischen wechselt den Tag, wie der Kalender oben links.
private struct DayRings: View {
    let day: DayKey, space: Namespace.ID, open: (DayScore) -> Void
    @Environment(AppModel.self) private var model
    @State private var shown: DayKey?

    init(day: DayKey, space: Namespace.ID, open: @escaping (DayScore) -> Void) {
        self.day = day; self.space = space; self.open = open; _shown = State(initialValue: day)
    }

    private var days: [DayKey] {
        let first = model.firstDay
        return (0...max(DayKey.today.days(since: first), 0)).map { first.adding($0) }
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(days, id: \.self) { (item: DayKey) in
                    RingRow(day: item, isCurrent: item == day, space: space, open: open)
                        .padding(.horizontal, Theme.Space.l + 4).padding(.vertical, Theme.Space.m)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $shown).defaultScrollAnchor(.trailing).scrollIndicators(.hidden)
        .padding(.horizontal, -Theme.Space.l)
        .onChange(of: shown) { _, new in if let new, new != model.selectedDay { model.selectedDay = new } }
        .onChange(of: day) { _, new in if shown != new { shown = new } }
        .sensoryFeedback(.selection, trigger: day)
    }
}

private struct RingRow: View {
    let day: DayKey, isCurrent: Bool, space: Namespace.ID, open: (DayScore) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let report = model.report(day), isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.l)) : AnyLayout(HStackLayout(alignment: .top, spacing: 17))
        layout {
            ForEach(DayScore.allCases) { (score: DayScore) in
                Button { open(score) } label: { label(score, report, isLarge: isLarge) }
                    .buttonStyle(.card)
                    .accessibilityLabel(score.name).accessibilityValue(spoken(score, report))
            }
        }
        .accessibilityHidden(!isCurrent)
    }

    private func label(_ score: DayScore, _ report: DayReport?, isLarge: Bool) -> some View {
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: Theme.Space.l)) : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            ScoreRing(value: score.value(report), ramp: score.ramp, target: score == .load ? report?.load?.target.range : nil)
                .frame(maxWidth: 124)
                // Nur die Ringe des gewählten Tags sind Start und Ziel des Übergangs.
                .matchedTransitionSource(id: isCurrent ? score.rawValue : "\(score.rawValue)-\(day.id)", in: space)
            Text(score.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center).contentShape(.rect)
    }

    private func spoken(_ score: DayScore, _ report: DayReport?) -> String {
        guard let value = score.value(report) else { return "keine Daten" }
        let goal = score == .load ? report?.load.map { ", \($0.target.text) Prozent" } ?? "" : ""
        return "\(Format.number(value)) Prozent, \(score.word(report))\(goal)"
    }
}

/// Weicher Übergang aus dem Ring; bei „Bewegung reduzieren“ der normale Seitenwechsel.
private struct GentleZoom: ViewModifier {
    let id: String, space: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if reduceMotion { content } else { content.navigationTransition(.zoom(sourceID: id, in: space)) }
    }
}
