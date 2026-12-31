import Foundation

/// A civil date, with no time and no time zone: the unit every count is made of.
/// Stored as the number of days since 1970-01-01; coded as "2026-12-31".
public struct Day: Hashable, Sendable, Comparable, Strideable {
    public let number: Int
    public init(number: Int) { self.number = number }

    public init(_ year: Int, _ month: Int, _ day: Int) {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        number = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    /// The date on the wall in `timeZone` at `instant`.
    public init(_ instant: Date, in timeZone: TimeZone) {
        let local = instant.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: instant))
        number = Int((local / 86_400).rounded(.down))
    }

    /// Reads "2026-12-31".
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard text.count == 10, parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(parts[0], parts[1], parts[2])
        guard ymd.day == parts[2] else { return nil }
    }

    public static func today(in timeZone: TimeZone = .current) -> Day { Day(Date(), in: timeZone) }

    public var ymd: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }
    public var year: Int { ymd.year }
    public var month: Int { ymd.month }
    public var dayOfMonth: Int { ymd.day }
    /// 0 = Monday … 6 = Sunday.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 }

    /// Noon UTC: format it with a UTC calendar, never with the device's time zone.
    public var noonUTC: Date { Date(timeIntervalSince1970: Double(number) * 86_400 + 43_200) }

    public static func startOfYear(_ year: Int) -> Day { Day(year, 1, 1) }
    public static func endOfYear(_ year: Int) -> Day { Day(year, 12, 31) }

    /// The same date `count` months later, held to the month's last day.
    public func adding(months count: Int) -> Day {
        let (y, m, d) = ymd
        let index = y * 12 + m - 1 + count
        let year = Int((Double(index) / 12).rounded(.down)), month = index - year * 12 + 1
        let next = month == 12 ? Day(year + 1, 1, 1) : Day(year, month + 1, 1)
        return Day(year, month, Swift.min(d, next.advanced(by: -1).dayOfMonth))
    }

    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    public func advanced(by n: Int) -> Day { Day(number: number + n) }
    public func distance(to other: Day) -> Int { other.number - number }
}

extension Day: Codable, CustomStringConvertible {
    public var description: String {
        let (y, m, d) = ymd
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return "\(y)-\(two(m))-\(two(d))"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer(), text = try c.decode(String.self)
        guard let day = Day(text) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a date: \(text)") }
        self = day
    }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(description) }
}
