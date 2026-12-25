import LichtstandKit
import LichtstandUI
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingNotice = false
    @State private var place = Place.section(.heute)
    @State private var target = Mitteilungsziel.shared

    /// Ziele der unteren Leiste: die vier Bereiche und das Plus.
    private enum Place: Hashable { case section(AppRouter.Section), add }

    var body: some View {
        content
            .tint(Theme.text)
            .preferredColorScheme(.dark)
            .ohneSilbentrennung()
            #if DEBUG
            .overlay(alignment: .topLeading) { AnfragenZaehler() }
            .overlay(alignment: .topTrailing) { KalenderProbeZeile() }
            #endif
            .task { await model.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    checkDay()
                    showNotice()
                    Gespraeche.shared.prune(model)
                    Task { await model.checkWecker() }
                    Task { await model.settleAccess() }
                    // Vielleicht wurde der Standort gerade in den iOS-Einstellungen erlaubt.
                    if model.data.settings.weatherEnabled { Task { await WeatherService.shared.refresh() } }
                }
                // Noch offene Löschungen nachholen und vor dem Weglegen den letzten Stand übertragen.
                if phase == .active { Abgleich.shared.changed(); KalenderZugang.shared.changed() }
                // Die Zeit ist weitergegangen, und die Erlaubnis kann sich geändert haben.
                if phase == .active { Task { await CheckInMitteilungen.reschedule(model) } }
                if phase == .background { KalenderZugang.shared.syncNow() }
                if phase == .background { Task { await ClaudeLeitung.finishing { await Abgleich.shared.run() } } }
                guard phase == .active, let last = model.lastRefresh, Date().timeIntervalSince(last) > 300 else { return }
                Task { await model.refresh() }
            }
            .task(id: scenePhase == .active) { if scenePhase == .active { await Abgleich.shared.watch() } }
            // An der Wurzel, damit es auf jeder Seite gilt, auch im Gespräch und in Blättern.
            // Verglichen wird mit dem Tag im Modell, gleich beim Erscheinen und danach kurz nach Mitternacht.
            // Die Meldung von iOS richtet sich nach dessen eigener Uhr und Zeitzone, deshalb sieht die App zusätzlich selbst nach.
            .task { repeat { checkDay() } while (try? await Task.sleep(for: .seconds(DayKey.nextCheck(after: Date())))) != nil }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in checkDay() }
            .onChange(of: target.opensChanges, initial: true) { _, isOn in if isOn { target.opensChanges = false; router.show(.aenderungen) } }
            // Erst, wenn die eigenen Daten da sind: Vorher sähe es aus, als gäbe es den Check-in nicht.
            .onChange(of: Offen(target: target.checkIn, isReady: model.phase != .loading), initial: true) { _, open in
                guard open.isReady, let next = open.target else { return }
                target.checkIn = nil
                if model.data.settings.onboardingDone { router.open(next) }
            }
            .onChange(of: CheckInMitteilungen.stand(model), initial: true) { Task { await CheckInMitteilungen.reschedule(model) } }
            .onChange(of: Kartenlage(model, scenePhase), initial: true) { old, new in
                if old.isOn, !new.isOn { Kartenvorrat.shared.clear(keepsCount: true) }
                if new.isOn, new.isActive { Kartenvorrat.shared.refresh(model, isPulled: false) }
            }
            #if DEBUG
            .task(id: model.phase == .ready) { if model.phase == .ready { CheckInBeispiel.prepare(model) } }
            #endif
            .onChange(of: model.notice) { showNotice() }
            .onChange(of: model.finishedAnswer) { showNotice() }
    }

    /// Eine angetippte Mitteilung und ob die App schon bereit ist.
    private struct Offen: Equatable { let target: CheckInNotice.Target?, isReady: Bool }
    /// Wann es sich lohnt, nach Karten zu fragen. Ob es erlaubt ist, entscheidet `Kartenvorrat`.
    private struct Kartenlage: Equatable {
        let isOn: Bool, isActive: Bool, values: Date?
        @MainActor init(_ model: AppModel, _ phase: ScenePhase) { isOn = Kartenvorrat.isOn(model) && model.phase != .loading; isActive = phase == .active; values = model.lastRefresh }
    }

    private func checkDay() { Task { await model.checkDay() } }

    /// Zeigt den wartenden Hinweis, danach einen inzwischen dazugekommenen.
    private func showNotice() {
        guard !isShowingNotice else { return }
        if let text = model.notice {
            isShowingNotice = HinweisFenster.show(text, title: model.noticeTitle) {
                isShowingNotice = false
                if model.notice == text { model.notice = nil }
                showNotice()
            }
        } else if let answer = model.finishedAnswer {
            isShowingNotice = HinweisFenster.show(answer.text, open: { Gespraeche.shared.open(answer.id, model); router.ask() }) {
                isShowingNotice = false
                if model.finishedAnswer == answer { model.finishedAnswer = nil }
                showNotice()
            }
        }
    }

    @ViewBuilder private var content: some View {
        if model.phase == .loading {
            ZStack { Theme.page.ignoresSafeArea(); LightOrb(isMoving: true).frame(width: 72, height: 72) }.accessibilityLabel("Lichtstand lädt")
        } else {
            #if DEBUG
            if let screen = Pruefansicht.current, screen.section == nil { screen.view(model) } else { main }
            #else
            main
            #endif
        }
    }

    @ViewBuilder private var main: some View {
        if model.data.settings.onboardingDone { tabs } else { StartView() }
    }

    private var tabs: some View {
        @Bindable var router = router
        return TabView(selection: $place) {
            Tab("Übersicht", image: "Haus", value: Place.section(.heute)) { HeuteView() }
            Tab("Journal", systemImage: "text.book.closed.fill", value: Place.section(.tagebuch)) { TagebuchView() }
            Tab("Fitness", systemImage: "figure.run", value: Place.section(.training)) { TrainingView() }
            Tab("Biologie", systemImage: "heart.fill", value: Place.section(.koerper)) { KoerperView() }
            // iOS stellt diese Rolle als eigenen runden Knopf neben die Leiste. Sie öffnet nur das Blatt, siehe `onChange`.
            Tab("Eintragen", systemImage: "plus", value: Place.add, role: .search) { Theme.page.ignoresSafeArea() }
        }
        .tabViewBottomAccessory { FrageLeiste { router.ask() } }
        .onChange(of: place) { old, new in
            switch new {
            case .section(let section): router.section = section
            case .add: place = old; router.sheet = .schnellEintrag
            }
        }
        .onChange(of: router.section, initial: true) { _, section in place = .section(section) }
        .sheet(item: $router.sheet, onDismiss: { router.closed() }) { sheet in
            switch sheet {
            case .schnellEintrag: SchnellEintragSheet()
            case .assistent: AssistentView()
            case .einstellungen: EinstellungenView()
            case .aenderungen: AenderungenBlatt()
            case .plan(let id):
                NavigationStack {
                    PlanDetailView(planID: id).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { router.sheet = nil } } }
                }
            case .routine(let routine): RoutineEditor(routine: routine)
            }
        }
    }
}

/// Glasleiste über den Bereichen: ein Tipp öffnet das Gespräch.
private struct FrageLeiste: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let open: () -> Void
    var body: some View {
        TimelineView(.everyMinute) { _ in bar(hasDue: !Gespraeche.shared.shownCheckIns(model, isLarge: typeSize.isAccessibilitySize).isEmpty) }
    }
    private func bar(hasDue: Bool) -> some View {
        Button(action: open) {
            HStack(spacing: Theme.Space.m) {
                LightOrb().frame(width: 28, height: 28).ungelesen(model.data.talks.hasUnread || hasDue)
                Text("Frag Lichtstand etwas").font(.body).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityValue([model.data.talks.hasUnread ? "Eine Antwort ist ungelesen" : nil, hasDue ? "Ein Check-in ist offen" : nil].compactMap { $0 }.joined(separator: ". "))
    }
}
