import Foundation

public struct LedgerSettings: Hashable, Codable, Sendable {
    /// The longest gap, in days, that the same country on both sides fills by itself.
    public var longestInferredGap = 14
    public init(longestInferredGap: Int = 14) { self.longestInferredGap = longestInferredGap }
}

public enum LedgerBuilder {
    /// Turns the evidence into one record per day, up to `today`. See docs/design.md, "How a day is decided".
    public static func build(sightings: [Sighting], overrides: [DayOverride], through today: Day, settings: LedgerSettings = .init()) -> Ledger {
        Ledger() // STUB: engine
    }
}

extension Ledger {
    /// Days per country in `range`.
    public func tallies(in range: ClosedRange<Day>) -> [CountryCode: Tally] {
        [:] // STUB: engine
    }
    /// Stays, newest first. A day in two countries belongs to both stays.
    public func stays(in range: ClosedRange<Day>? = nil) -> [Stay] {
        [] // STUB: engine
    }
    /// Runs of unresolved days, newest first: the list "To check".
    public func gaps(in range: ClosedRange<Day>? = nil) -> [ClosedRange<Day>] {
        [] // STUB: engine
    }
}
