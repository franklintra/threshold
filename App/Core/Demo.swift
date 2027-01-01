import Foundation
import ThresholdKit

/// What `Tools/run-simulator.sh` asks a debug build to show, with made-up days: THRESHOLD_DEMO=<screen> or <screen>/<argument>.
/// A screen of `Router`, or one of these: `empty/<tab>` (the first day), `years/<tab>` (three years), `stays`, `rule/<number>`, `editor/<number>`, `preset/<id>`,
/// `onboarding` (with THRESHOLD_STEP), `onboarding/found` (the photos are read), `widgets/<page>`, `controls`.
enum Demo {
    #if DEBUG
    private static let words = (ProcessInfo.processInfo.environment["THRESHOLD_DEMO"] ?? "").split(separator: "/", maxSplits: 1).map(String.init)
    #else
    private static let words: [String] = []
    #endif
    /// nil in normal use, and always in a release build.
    static let screen = words.first
    static let argument = words.count > 1 ? words[1] : ""

    @MainActor static func start() {
        let model = AppModel.shared, router = Router.shared
        switch screen {
        case "empty": model.loadDemo(.firstDay)
        case "years": model.loadDemo(.threeYears)
        case "onboarding": model.loadDemo(argument == "found" ? .photosRead : .welcome)
        default: model.loadDemo()
        }
        let rule = Int(argument).flatMap { model.rules.indices.contains($0) ? model.rules[$0] : nil }
        switch screen {
        case "empty", "years": router.tab = Router.Tab(rawValue: argument) ?? .home
        case "stays": router.tab = .calendar
        case "preset": router.sheet = .ruleCatalog
        case "rule": if let rule { router.tab = .limits; router.sheet = .rule(rule.id) }
        case "editor": if let rule { router.tab = .limits; router.sheet = .ruleEditor(rule) }
        default: if let screen, let url = URL(string: "threshold://\(screen)/\(argument)") { router.open(url) }
        }
    }
}
