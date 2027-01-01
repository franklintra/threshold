import AppIntents

/// The phrases Siri knows without any setup. Their French is in App/Shortcuts/AppShortcuts.xcstrings.
struct ThresholdShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DaysLeftIntent(), phrases: [
            "How many days do I have left in \(.applicationName)",
            "Days left in \(.applicationName)",
            "Days left for \(\.$limit) in \(.applicationName)",
        ], shortTitle: "Days left", systemImageName: "gauge.with.needle")
        AppShortcut(intent: DaysInCountryIntent(), phrases: [
            "Count my days with \(.applicationName)",
            "Count my days for \(\.$country) with \(.applicationName)",
            "How many days for \(\.$country) in \(.applicationName)",
        ], shortTitle: "Days in a country", systemImageName: "square.grid.3x3.fill")
        AppShortcut(intent: WhereWasIIntent(), phrases: [
            "Where was I with \(.applicationName)",
            "Ask \(.applicationName) where I was",
        ], shortTitle: "Where was I", systemImageName: "calendar")
        AppShortcut(intent: OpenScreenIntent(), phrases: [
            "Show \(\.$target) in \(.applicationName)",
            "Open today in \(.applicationName)",
        ], shortTitle: "Open a screen", systemImageName: "arrow.up.forward.app")
    }
}
