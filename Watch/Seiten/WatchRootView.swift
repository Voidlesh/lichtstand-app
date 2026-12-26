import LichtstandUI
import SwiftUI

/// Hauptseiten oder, solange eines läuft, das Training.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(TrainingRunner.self) private var runner
    @Environment(WeckerUhr.self) private var wake
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .onOpenURL { model.open($0) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.refreshDay() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.refreshDay(); wake.activate() }
                // Wer die Uhr nach dem Training weglegt, soll das Protokoll trotzdem am iPhone finden.
                if phase == .background, case .summary = runner.phase { runner.releaseStrength(effort: nil) }
            }
            .alert("Hinweis", isPresented: noticeShown, actions: { Button("Verstanden") { clearNotice() } }, message: { Text(notice ?? "") })
    }

    private var isWaking: Bool { if case .ringing = wake.phase { true } else { wake.showsOutcome } }

    @ViewBuilder private var content: some View {
        if isWaking { WeckerKlingelt() } else { pages }
    }

    @ViewBuilder private var pages: some View {
        switch runner.phase {
        case .idle: MainPages()
        case .starting: WaitView(text: "Training wird vorbereitet")
        case .active: ActiveTrainingView()
        case .saving: WaitView(text: "Training wird gesichert")
        case .unsaved(let reason): UnsavedView(reason: reason)
        case .summary(let summary): SummaryView(summary: summary)
        }
    }

    private var notice: String? { runner.notice ?? model.notice }
    private var noticeShown: Binding<Bool> { Binding(get: { notice != nil }, set: { if !$0 { clearNotice() } }) }
    private func clearNotice() { if runner.notice != nil { runner.notice = nil } else { model.notice = nil } }
}

private struct WaitView: View {
    let text: String
    var body: some View {
        VStack(spacing: Theme.Space.s) {
            ProgressView().tint(Theme.accent).frame(height: 40)
            Text.ganz(text).font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { NightGlow(color: Theme.accent) }
    }
}

private struct MainPages: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.page) {
            if let snapshot = model.snapshot {
                StandPage(snapshot: snapshot)
                    .containerBackground(for: .tabView) { NightGlow(color: Theme.sleep) }.tag(WatchModel.Page.stand)
                EnergiePage(snapshot: snapshot)
                    .containerBackground(for: .tabView) { NightGlow(color: Theme.energy) }.tag(WatchModel.Page.energie)
                StressPage(snapshot: snapshot)
                    .containerBackground(for: .tabView) { NightGlow(color: Theme.neutral) }.tag(WatchModel.Page.stress)
                NachtPage(snapshot: snapshot)
                    .containerBackground(for: .tabView) { NightGlow(color: Theme.sleep) }.tag(WatchModel.Page.nacht)
            } else {
                FirstSyncPage()
                    .containerBackground(for: .tabView) { NightGlow(color: Theme.sleep) }.tag(WatchModel.Page.stand)
            }
            WeckerPage()
                .containerBackground(for: .tabView) { NightGlow(color: Theme.sleep) }.tag(WatchModel.Page.wecker)
            TrainingPage()
                .containerBackground(for: .tabView) { NightGlow(color: Theme.accent) }.tag(WatchModel.Page.training)
            WasserPage()
                .containerBackground(for: .tabView) { NightGlow(color: Theme.water) }.tag(WatchModel.Page.wasser)
        }
        .tabViewStyle(.verticalPage)
    }
}

private struct FirstSyncPage: View {
    var body: some View {
        UhrRollseite {
            VStack(spacing: Theme.Space.s) {
                LightOrb().frame(width: 52, height: 52)
                WatchNote(symbol: "iphone", title: "Noch kein Stand", text: "Öffne Lichtstand einmal auf deinem iPhone. Danach erscheinen deine Werte hier von selbst. Training und Wasser gehen schon jetzt.")
            }.padding(.horizontal, Theme.Space.s)
        }
    }
}
