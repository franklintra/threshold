import Foundation

/// How sure the ledger is of a day.
public enum DayStatus: String, Codable, Sendable {
    /// The user said so.
    case manual
    /// At least one sighting that day.
    case observed
    /// No sighting, but the same country on both sides of a short gap. It counts.
    case inferred
    /// No sighting, and the country is a guess: the gap is long, or the country changed. It does
    /// not count, but it widens the range a rule shows ("112, up to 115").
    case unresolved
    /// Before the first sighting, or still in the future.
    case empty
}

public struct DayRecord: Hashable, Codable, Sendable {
    public var day: Day
    public var status: DayStatus
    /// Every country of the day, in order: a border crossed that day gives two. Empty when unresolved.
    public var countries: [CountryCode]
    /// For an unresolved day: where it may have been.
    public var candidates: [CountryCode]
    public init(day: Day, status: DayStatus, countries: [CountryCode] = [], candidates: [CountryCode] = []) {
        self.day = day; self.status = status; self.countries = countries; self.candidates = candidates
    }
    public var counts: Bool { !countries.isEmpty }
}

public struct Tally: Hashable, Codable, Sendable {
    /// Days that count, inferred ones included.
    public var days = 0
    /// Of `days`, those that are inferred.
    public var inferred = 0
    /// Unresolved days that may add to `days`.
    public var possible = 0
    public init(days: Int = 0, inferred: Int = 0, possible: Int = 0) { self.days = days; self.inferred = inferred; self.possible = possible }
}

/// A run of consecutive days in one country.
public struct Stay: Hashable, Codable, Sendable, Identifiable {
    public var country: CountryCode
    public var first: Day
    public var last: Day
    public var id: String { "\(country.rawValue)-\(first)" }
    public var length: Int { first.distance(to: last) + 1 }
    public init(country: CountryCode, first: Day, last: Day) { self.country = country; self.first = first; self.last = last }
}

/// One record per day, without a hole, from the first evidence to the last day asked for.
public struct Ledger: Hashable, Codable, Sendable {
    public private(set) var records: [DayRecord]
    /// `records` must be consecutive days.
    public init(records: [DayRecord] = []) { self.records = records }

    public var first: Day? { records.first?.day }
    public var last: Day? { records.last?.day }
    public subscript(day: Day) -> DayRecord {
        guard let first, day >= first, first.distance(to: day) < records.count else { return DayRecord(day: day, status: .empty) }
        return records[first.distance(to: day)]
    }
    public func records(in range: ClosedRange<Day>) -> ArraySlice<DayRecord> {
        guard let first, let last, range.upperBound >= first, range.lowerBound <= last else { return [] }
        return records[first.distance(to: max(first, range.lowerBound))...first.distance(to: min(last, range.upperBound))]
    }
}
