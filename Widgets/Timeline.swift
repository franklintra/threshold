import AppIntents
import ThresholdKit
import WidgetKit

struct OverviewEntry<Configuration: Sendable>: TimelineEntry, Sendable {
    var date: Date
    /// nil: the app has not written its history yet.
    var overview: Overview?
    var configuration: Configuration
    /// Raises the widget in a Smart Stack.
    var score: Float = 0
    var relevance: TimelineEntryRelevance? { TimelineEntryRelevance(score: score) }
}

/// The counts change at midnight even when the app does not run, so a timeline holds one entry just after each of the next midnights.
enum Midnights {
    static func next(_ count: Int, after now: Date, in calendar: Calendar = .current) -> [Date] {
        (1...count).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map { calendar.startOfDay(for: $0).addingTimeInterval(1) }
    }

    static func timeline<C: Sendable>(_ configuration: C, score: (Overview) -> Float = { _ in 0 }) -> Timeline<OverviewEntry<C>> {
        let now = Date()
        guard let snapshot = Overview.stored() else {
            // The app reloads the widgets when it writes. This covers a phone that just restarted: its keychain is closed until the first unlock.
            return Timeline(entries: [OverviewEntry(date: now, configuration: configuration)], policy: .after(now.addingTimeInterval(3_600)))
        }
        let entries = ([now] + next(7, after: now)).map { date in
            let overview = Overview(snapshot, today: Day(date, in: .current))
            return OverviewEntry(date: date, overview: overview, configuration: configuration, score: score(overview))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    /// The gallery shows the user's own days when there are some, else the made-up year.
    static func snapshot<C: Sendable>(_ configuration: C, isPreview: Bool) -> OverviewEntry<C> {
        OverviewEntry(date: Date(), overview: Overview.current() ?? (isPreview ? .sample : nil), configuration: configuration)
    }
}

struct ConfiguredProvider<Configuration: WidgetConfigurationIntent>: AppIntentTimelineProvider {
    var score: @Sendable (Overview, Configuration) -> Float = { _, _ in 0 }

    func placeholder(in context: Context) -> OverviewEntry<Configuration> {
        OverviewEntry(date: Date(), overview: .sample, configuration: Configuration())
    }
    func snapshot(for configuration: Configuration, in context: Context) async -> OverviewEntry<Configuration> {
        Midnights.snapshot(configuration, isPreview: context.isPreview)
    }
    func timeline(for configuration: Configuration, in context: Context) async -> Timeline<OverviewEntry<Configuration>> {
        Midnights.timeline(configuration) { score($0, configuration) }
    }
}

struct PlainProvider: TimelineProvider {
    func placeholder(in context: Context) -> OverviewEntry<Bool> { OverviewEntry(date: Date(), overview: .sample, configuration: true) }
    func getSnapshot(in context: Context, completion: @escaping (OverviewEntry<Bool>) -> Void) {
        completion(Midnights.snapshot(true, isPreview: context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OverviewEntry<Bool>>) -> Void) { completion(Midnights.timeline(true)) }
}
