import LichtstandUI
import SwiftUI
import UserNotifications

@main
struct LichtstandApp: App {
    @State private var model = AppModel()
    @State private var router = AppRouter()

    init() {
        BackgroundRefresh.register()
        UNUserNotificationCenter.current().delegate = ForegroundNotices.shared
        #if DEBUG
        if let section = Pruefansicht.current?.section { _router = State(initialValue: AppRouter(section: section)) }
        #endif
    }

    var body: some Scene {
        WindowGroup { RootView().schriftgradMelden().environment(model).environment(router) }
            .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { await BackgroundRefresh.run(model) }
    }
}
