import SwiftUI
import ThresholdKit

@main
struct ThresholdApp: App {
    @State private var model = AppModel.shared
    @State private var router = Router.shared
    @Environment(\.scenePhase) private var phase

    init() {
        OpenScreenIntent.handler = { Router.shared.open($0) }
        #if DEBUG
        if let screen = ProcessInfo.processInfo.environment["THRESHOLD_DEMO"] {
            AppModel.shared.loadDemo()
            if let url = URL(string: "threshold://\(screen)") { Router.shared.open(url) }
            return
        }
        #endif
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
        .onChange(of: phase) { if phase == .active, !Self.isDemo { model.refresh() } }
    }
    static var isDemo: Bool { ProcessInfo.processInfo.environment["THRESHOLD_DEMO"] != nil }
}
