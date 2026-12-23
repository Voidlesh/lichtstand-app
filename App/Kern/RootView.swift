import LichtstandUI
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingNotice = false

    var body: some View {
        content
            .tint(Theme.recovery)
            .preferredColorScheme(.dark)
            .task { await model.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { showNotice() }
                guard phase == .active, let last = model.lastRefresh, Date().timeIntervalSince(last) > 300 else { return }
                Task { await model.refresh() }
            }
            .onChange(of: model.notice) { showNotice() }
    }

    /// Zeigt den wartenden Hinweis, danach einen inzwischen dazugekommenen.
    private func showNotice() {
        guard !isShowingNotice, let text = model.notice else { return }
        isShowingNotice = HinweisFenster.show(text) {
            isShowingNotice = false
            if model.notice == text { model.notice = nil } else { showNotice() }
        }
    }

    @ViewBuilder private var content: some View {
        if model.phase == .loading {
            ZStack { Theme.night.ignoresSafeArea(); MothMark().frame(width: 72, height: 72) }.accessibilityLabel("Lichtstand lädt")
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
        return TabView(selection: $router.section) {
            Tab("Heute", systemImage: "sun.horizon.fill", value: AppRouter.Section.heute) { HeuteView() }
            Tab("Tagebuch", systemImage: "text.book.closed.fill", value: AppRouter.Section.tagebuch) { TagebuchView() }
            Tab("Training", systemImage: "dumbbell.fill", value: AppRouter.Section.training) { TrainingView() }
            Tab("Körper", systemImage: "figure.stand", value: AppRouter.Section.koerper) { KoerperView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .schnellEintrag: SchnellEintragSheet()
            case .falter: FalterView()
            case .einstellungen: EinstellungenView()
            }
        }
    }
}
