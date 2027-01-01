import AppIntents
import SwiftUI

/// Opens the app on a screen, from Control Center or a shortcut. The system runs it in the app, which is why both targets hold it.
struct OpenScreenIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open a screen"
    static let description = IntentDescription("Opens Threshold on the screen you choose.")
    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$target)") }

    @Parameter(title: "Screen", default: .today) var target: AppScreen

    init() {}
    init(_ screen: AppScreen) { target = screen }

    /// The app sets it to `Router.open`. Without it the link goes through the system and comes back to `onOpenURL`.
    @MainActor static var handler: ((URL) -> Void)?

    @MainActor func perform() async throws -> some IntentResult {
        if let handler = Self.handler { handler(target.url) } else { EnvironmentValues().openURL(target.url) }
        return .result()
    }
}
