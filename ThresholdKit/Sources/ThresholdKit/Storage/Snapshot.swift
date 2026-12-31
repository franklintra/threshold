import Foundation

/// What the app hands to the widgets, through the shared keychain group. It must stay under 60 KB, so days are coded as runs.
/// The widgets run the same engine on it: a count is right after midnight without the app.
public struct Snapshot: Codable, Hashable, Sendable {
    public struct Run: Codable, Hashable, Sendable {
        public var first: Day
        public var length: Int
        public var status: DayStatus
        public var countries: [CountryCode]
        public var candidates: [CountryCode]
    }
    public var written: Date
    public var runs: [Run]
    public var rules: [Rule]
    public var colors: [String: Int]
    public var currentCountry: CountryCode?
    public var currentPlace: String?

    /// Keeps the last three years, and the older days a rule with a `.since` window needs.
    public init(ledger: Ledger, rules: [Rule], colors: [String: Int], currentCountry: CountryCode?, currentPlace: String?, now: Date = Date()) {
        written = now; self.rules = rules; self.colors = colors; self.currentCountry = currentCountry; self.currentPlace = currentPlace
        runs = [] // STUB: engine
    }
    /// The ledger again, extended to `today`: the days since the last record repeat the current country as inferred.
    public func ledger(through today: Day) -> Ledger { Ledger() } // STUB: engine
}
