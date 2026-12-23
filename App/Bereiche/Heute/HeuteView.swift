import LichtstandKit
import LichtstandUI
import SwiftUI

/// Startseite: der gewählte Tag auf einen Blick.
struct HeuteView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    TodayHeader()
                    if model.data.settings.demoMode { demoNote }
                    LoadFailureNote()
                    content
                }
                .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s).padding(.bottom, Theme.Space.xxl)
            }
            .refreshable { await reload() }
            .nightBackground(Daytime.now.glow, strength: 0.30)
            .navigationTitle("Heute").navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar { HauptToolbar() }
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

    @ViewBuilder private var content: some View {
        if model.needsHealthAccess {
            HealthAccessCard()
            // Ohne Zugriff gibt es nur, was selbst eingetragen ist. Leere Karten bleiben weg.
            if let report = model.selected, report.load != nil || report.recovery != nil || report.sleep != nil { TodayWindows(report: report) }
            TodayNutrition(report: model.selected?.nutrition)
        } else if let report = model.selected {
            TodayWindows(report: report)
            BriefingPager(briefings: report.briefings).id(report.day)
            TodayPulseCards(report: report)
            TodayVitals(vitals: report.vitals)
            if report.day == .today { TonightSection(plan: report.sleep?.tonight) }
            TodayNutrition(report: report.nutrition)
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

    private var demoNote: some View {
        Button { router.sheet = .einstellungen } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: "theatermasks").foregroundStyle(Theme.recovery).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Du siehst Beispieldaten").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    Text("In den Einstellungen wechselst du zu deinen eigenen Werten.").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .glassCard(padding: Theme.Space.m, radius: Theme.Radius.small, interactive: true)
        }
        .buttonStyle(.plain)
    }

    /// Eigener Task: SwiftUI darf die Zieh-Geste abbrechen, die Berechnung läuft trotzdem zu Ende.
    private func reload() async {
        await Task {
            await model.refresh()
            if model.data.settings.weatherEnabled { await WeatherService.shared.refresh() }
        }.value
    }
}

/// Tageszeit für Begrüßung und Lichtschein.
enum Daytime {
    case morning, day, evening, night

    static var now: Daytime {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<11: .morning
        case 11..<18: .day
        case 18..<23: .evening
        default: .night
        }
    }
    var greeting: String {
        switch self { case .morning: "Guten Morgen"; case .day: "Guten Tag"; case .evening: "Guten Abend"; case .night: "Gute Nacht" }
    }
    var glow: Color {
        switch self { case .morning: Theme.recovery; case .day: Theme.sleep; case .evening: Theme.load; case .night: Theme.sleep.opacity(0.5) }
    }
}

private struct TodayHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) { title.fixedSize(); Spacer(minLength: 0); weather.fixedSize() }
                VStack(alignment: .leading, spacing: Theme.Space.s) { title.fixedSize(horizontal: false, vertical: true); weather }
            }
            DaySwitcher().frame(maxWidth: .infinity)
        }
    }

    private var title: some View {
        Text(titleText).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
    }

    private var titleText: String {
        guard model.selectedDay == .today else { return HeuteText.dayTitle(model.selectedDay) }
        let name = model.data.profile.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? Daytime.now.greeting : "\(Daytime.now.greeting), \(name)"
    }

    @ViewBuilder private var weather: some View {
        if model.data.settings.weatherEnabled, model.selectedDay == .today, let now = WeatherService.shared.current {
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: now.symbol).symbolRenderingMode(.hierarchical).accessibilityHidden(true)
                    Text("\(Format.number(now.temperature))°").monospacedDigit()
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                Text("Open-Meteo").font(.caption2).foregroundStyle(Theme.textFaint)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(now.text), \(Format.number(now.temperature)) Grad\(now.place.map { " in \($0)" } ?? ""). Quelle: Open-Meteo")
        }
    }
}

// MARK: Die drei Fenster

private struct TodayWindows: View {
    let report: DayReport
    @Namespace private var space
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.m))
        layout {
            NavigationLink { BelastungView().modifier(GentleZoom(id: "load", space: space)) } label: {
                WindowLabel(id: "load", space: space, name: "Belastung", word: HeuteText.loadWord(report.load),
                            value: report.load?.score, color: Theme.load, standing: report.load?.standing ?? .unknown,
                            target: report.load?.target)
            }
            NavigationLink { ErholungView().modifier(GentleZoom(id: "recovery", space: space)) } label: {
                WindowLabel(id: "recovery", space: space, name: "Erholung", word: HeuteText.recoveryWord(report.recovery),
                            value: report.recovery?.score, color: Theme.recovery, standing: report.recovery?.standing ?? .unknown, target: nil)
            }
            NavigationLink { SchlafView().modifier(GentleZoom(id: "sleep", space: space)) } label: {
                WindowLabel(id: "sleep", space: space, name: "Schlaf", word: HeuteText.sleepWord(report.sleep),
                            value: report.sleep?.score, color: Theme.sleep, standing: report.sleep?.standing ?? .unknown, target: nil)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct WindowLabel: View {
    let id: String, space: Namespace.ID
    let name: String, word: String, value: Double?, color: Color, standing: Standing, target: LoadTarget?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Space.l))
            : AnyLayout(VStackLayout(alignment: .center, spacing: Theme.Space.m))
        layout {
            LightWindow(value: value, color: color, target: target)
                .aspectRatio(0.74, contentMode: .fit)
                .frame(maxWidth: typeSize.isAccessibilitySize ? 104 : .infinity)
                .matchedTransitionSource(id: id, in: space)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .center, spacing: 2) {
                Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                Text(word).font(.footnote).foregroundStyle(standing == .okay ? Theme.textSoft : Theme.color(standing)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        guard let value else { return "keine Daten" }
        let goal = target.map { ", \($0.text)" } ?? ""
        return "\(Format.number(value)) von 100, \(word)\(goal)"
    }
}

/// Weicher Übergang aus dem Fenster; bei „Bewegung reduzieren“ der normale Seitenwechsel.
private struct GentleZoom: ViewModifier {
    let id: String, space: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if reduceMotion { content } else { content.navigationTransition(.zoom(sourceID: id, in: space)) }
    }
}
