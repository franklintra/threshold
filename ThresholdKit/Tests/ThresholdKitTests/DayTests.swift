import Foundation
import Testing
@testable import ThresholdKit

@Test func dayRoundTrips() {
    for n in stride(from: -200_000, through: 200_000, by: 37) {
        let day = Day(number: n), (y, m, d) = day.ymd
        #expect(Day(y, m, d) == day)
    }
    #expect(Day("2024-02-29") != nil)
    #expect(Day("2026-02-29") == nil)
    #expect(Day(2026, 12, 31).weekday == 3)
    #expect(Day(2026, 1, 31).adding(months: 1) == Day(2026, 2, 28))
    #expect(Day(2026, 1, 15).adding(months: -1) == Day(2025, 12, 15))
}

@Test func dayFollowsTheTimeZone() {
    let instant = Date(timeIntervalSince1970: 1_767_225_000) // 2025-12-31 23:50 UTC
    #expect(Day(instant, in: TimeZone(identifier: "Europe/Zurich")!) == Day(2026, 1, 1))
    #expect(Day(instant, in: TimeZone(identifier: "America/New_York")!) == Day(2025, 12, 31))
}
