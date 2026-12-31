import Foundation

/// Everything the app knows. It is the file on disk and the backup the user exports.
public struct Archive: Codable, Hashable, Sendable {
    public var version = 1
    public var sightings: [Sighting] = []
    public var overrides: [DayOverride] = []
    public var rules: [Rule] = []
    public var settings = Settings()
    public init() {}

    public struct Settings: Codable, Hashable, Sendable {
        public var ledger = LedgerSettings()
        /// The colour of each country, by order of first appearance: an index in the palette.
        public var colors: [String: Int] = [:]
        public var onboarded = false
        public var alertsEnabled = false
        /// The newest photo already read, so that a later scan is short.
        public var photosReadUntil: Date?
        public init() {}
    }
}

/// Keeps the archive in one file. Writes are atomic, and the last good file stays next to it.
public actor Vault {
    public let url: URL
    public init(url: URL) { self.url = url }
    /// The archive; an empty one on first use. When the file is damaged it falls back to the last good copy, and throws only
    /// when neither can be read, so that a damaged file is never overwritten by an empty one.
    public func load() throws -> Archive { Archive() } // STUB: engine
    public func save(_ archive: Archive) throws {} // STUB: engine
}

/// Rules that keep the evidence small: a phone gives thousands of fixes and photos.
public enum EvidenceReducer {
    /// For each day and country, keeps the first and the last sighting of each source, plus every change of country, so that the order
    /// of the day is not lost. Drops impossible ones (see docs/design.md). The result does not depend on the order of the input.
    public static func reduce(_ sightings: [Sighting]) -> [Sighting] { sightings } // STUB: engine
}

public enum Export {
    /// One line per day: date,countries,status,sources,note.
    public static func daysCSV(ledger: Ledger, archive: Archive, range: ClosedRange<Day>? = nil) -> String { "" } // STUB: engine
    /// Reads "date,countries" (countries split by "+" or ";", more columns ignored) as overrides.
    public static func overrides(fromCSV text: String) throws -> [DayOverride] { [] } // STUB: engine
    public static func json(_ archive: Archive) throws -> Data { try JSONEncoder().encode(archive) } // STUB: engine
    public static func archive(fromJSON data: Data) throws -> Archive { try JSONDecoder().decode(Archive.self, from: data) } // STUB: engine
}
