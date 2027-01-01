import Foundation
import ThresholdKit

/// What `Tools/run-simulator.sh` asks a debug build to show, with made-up days: THRESHOLD_DEMO=<screen> or <screen>/<argument>.
/// A screen of `Router`, or one of these: `empty/<tab>` (the first day), `years/<tab>` (three years), `past/<year>` (Home at that year), `elsewhere/<home or settings>` (another device writes the copy in iCloud), `doubts/<tab>`, `doubts/review`,
/// `doubts/day` or `doubts/journey` (a lone photo, a journey overnight), `months/<first day>` (the calendar at that month), `stays`, `rule/<number>`, `editor/<number>`, `preset/<id>`,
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
        case "years", "past": model.loadDemo(.threeYears)
        case "elsewhere": model.loadDemo(); model.loseCloud()
        case "doubts": model.loadDemo(.doubts)
        case "onboarding": model.loadDemo(argument == "found" ? .photosRead : .welcome)
        default: model.loadDemo()
        }
        let rule = Int(argument).flatMap { model.rules.indices.contains($0) ? model.rules[$0] : nil }
        switch screen {
        case "doubts" where argument == "review": router.sheet = .review
        case "doubts" where argument == "journey": router.sheet = .day(Day(2026, 10, 2))
        case "doubts" where argument == "day": router.sheet = .day(AppModel.lonePhotoDay)
        case "elsewhere" where argument == "settings": router.sheet = .settings
        case "empty", "years", "doubts", "elsewhere": router.tab = Router.Tab(rawValue: argument) ?? .home
        case "stays", "months": router.tab = .calendar
        case "preset": router.sheet = .ruleCatalog
        case "rule": if let rule { router.tab = .limits; router.sheet = .rule(rule.id) }
        case "editor": if let rule { router.tab = .limits; router.sheet = .ruleEditor(rule) }
        default: if let screen, let url = URL(string: "threshold://\(screen)/\(argument)") { router.open(url) }
        }
    }
}
