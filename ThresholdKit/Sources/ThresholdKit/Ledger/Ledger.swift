import Foundation

/// How sure the ledger is of a day.
public enum DayStatus: String, Codable, Sendable {
    /// The user said so.
    case manual
    /// At least one sighting that day.
    case observed
    /// No sighting, but the same country on both sides of a short gap. It counts.
    case inferred
    /// No proof, and the country is a guess: the gap is long, the country changed, or a lone photo contradicts the days around it.
    /// The most likely country counts, and the day stays to check.
    case unresolved
    /// Before the first sighting, or still in the future.
    case empty
}

public struct DayRecord: Hashable, Codable, Sendable {
    public var day: Day
    public var status: DayStatus
    /// Every country of the day, in order: a border crossed that day gives two. For an unresolved day, the most likely ones; empty when
    /// nothing tells.
    public var countries: [CountryCode]
    /// For a day to check: every country where it may have been, those of `countries` included.
    public var candidates: [CountryCode]
    /// The countries of `countries` that no proof gives: all of them on an unresolved day, and on a day that was seen, the one that a
    /// journey must have touched.
    public var assumed: [CountryCode]
    public init(day: Day, status: DayStatus, countries: [CountryCode] = [], candidates: [CountryCode] = [], assumed: [CountryCode] = []) {
        self.day = day; self.status = status; self.countries = countries; self.candidates = candidates; self.assumed = assumed
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(day: try c.decode(Day.self, forKey: .day), status: try c.decode(DayStatus.self, forKey: .status),
                  countries: try c.value(.countries, default: []), candidates: try c.value(.candidates, default: []), assumed: try c.value(.assumed, default: []))
    }
    public var counts: Bool { !countries.isEmpty }
    /// The user should say where this day was. A day that was seen is one of them when a lone photo puts it in another country too.
    public var isToCheck: Bool { status == .unresolved || !candidates.isEmpty }
    /// Where the day may have been besides the countries it counts in.
    public var alternatives: [CountryCode] { candidates.filter { !countries.contains($0) } }
    /// Seen there, or set by hand. Every other country of a day is drawn paler.
    public func isCertain(in country: CountryCode) -> Bool { status == .manual || (status == .observed && !assumed.contains(country)) }
    /// Whether the day counts in this country without a proof and without a question: a short gap, or a journey.
    public func isInferred(in country: CountryCode) -> Bool { status == .inferred || (status == .observed && assumed.contains(country)) }
}

public struct Tally: Hashable, Codable, Sendable {
    /// Days that count, inferred and guessed ones included.
    public var days = 0
    /// Of `days`, those that are inferred: short gaps, and the days of a journey that no proof places here.
    public var inferred = 0
    /// Of `days`, those to check: this country is only the most likely one.
    public var unchecked = 0
    /// Days to check that count elsewhere and may have been here.
    public var possible = 0
    public init(days: Int = 0, inferred: Int = 0, unchecked: Int = 0, possible: Int = 0) {
        self.days = days; self.inferred = inferred; self.unchecked = unchecked; self.possible = possible
    }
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
