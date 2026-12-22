import SwiftUI

@main
struct LichtstandApp: App {
    @State private var model = AppModel()
    @State private var router = AppRouter()

    init() { BackgroundRefresh.register() }

    var body: some Scene {
        WindowGroup { RootView().environment(model).environment(router) }
            .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { await BackgroundRefresh.run(model) }
    }
}
