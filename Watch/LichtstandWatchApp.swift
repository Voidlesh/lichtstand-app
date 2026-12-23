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
                .environment(delegate.wake)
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
    let wake = WeckerUhr()

    func applicationDidFinishLaunching() {
        // Zuerst der Wecker: watchOS kann die App gerade für ihn gestartet haben.
        #if DEBUG
        if Pruefansicht.isOpen { wake.preview(Pruefansicht.wecker) }
        #endif
        wake.load()
        runner.onEvent = { [weak model] event in model?.send(event) }
        wake.onEvent = { [weak model] event in model?.send(event) }
        wake.ask = { [weak model] event, reply in if let model { model.ask(event, reply: reply) } else { reply(nil) } }
        model.onWake = { [weak wake] new in wake?.receive(new) }
        model.start()
        #if DEBUG
        if let page = Pruefansicht.training { runner.preview(page, routine: model.state?.routines.first); return }
        #endif
        Task { await runner.restore() }
    }

    /// watchOS übergibt hier die Sitzung des Weckers, wenn die App inzwischen beendet war.
    func handle(_ session: WKExtendedRuntimeSession) { wake.take(session) }

    /// Das System startet die App nach einem Absturz während eines Trainings hierüber neu.
    func handleActiveWorkoutRecovery() { Task { await runner.restore() } }
}
