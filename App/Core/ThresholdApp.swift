import SwiftUI
import ThresholdKit

@main
struct ThresholdApp: App {
    @State private var model = AppModel.shared
    @State private var router = Router.shared
    @Environment(\.scenePhase) private var phase

    init() {
        OpenScreenIntent.handler = { Router.shared.open($0) }
        guard Demo.screen == nil else { Demo.start(); return }
        AppModel.shared.prepare()
        Task { await AppModel.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
                .onOpenURL { router.open($0) }
        }
        .onChange(of: phase) { if phase == .active, Demo.screen == nil { model.refresh() } }
    }
}
