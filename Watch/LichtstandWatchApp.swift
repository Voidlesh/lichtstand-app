import LichtstandUI
import SwiftUI
import WatchKit

@main
struct LichtstandWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(delegate.model)
                .environment(delegate.runner)
                .tint(Theme.cardStrong)      // Schließen-Knopf der Blätter: weißes Kreuz auf Graphit
        }
        .backgroundTask(.watchConnectivity) { await delegate.model.receiveInBackground() }
    }
}

/// Hält Zustand und Training, damit beides auch bei einem Start im Hintergrund da ist.
@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    let model = WatchModel()
    let runner = TrainingRunner()

    func applicationDidFinishLaunching() {
        runner.onEvent = { [weak model] event in model?.send(event) }
        model.start()
        #if DEBUG
        if let page = Pruefansicht.training { runner.preview(page, routine: model.state?.routines.first); return }
        #endif
        Task { await runner.restore() }
    }

    /// Das System startet die App nach einem Absturz während eines Trainings hierüber neu.
    func handleActiveWorkoutRecovery() { Task { await runner.restore() } }
}
