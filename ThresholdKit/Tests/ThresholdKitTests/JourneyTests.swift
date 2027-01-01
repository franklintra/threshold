import Foundation
import Testing
@testable import ThresholdKit

/// A journey overnight leaves no proof of both countries on one day, and one of the two days had a part in both.
@Suite struct JourneyTests {
    let first = date("2026-05-01")
    /// "CH20 FR9+CH18": the country and the hour of each sighting, a word for each day; "-" for a day without one.
    func build(_ text: String, from first: Day? = nil, _ overrides: [Int: [CountryCode]] = [:]) -> Ledger {
        let first = first ?? self.first, words = text.split(separator: " ")
        let sightings = words.enumerated().flatMap { i, word in
            word == "-" ? [] : word.split(separator: "+").map { Make.seen(first.advanced(by: i), String($0.prefix(2)), at: Double($0.dropFirst(2))!) }
        }
        return LedgerBuilder.build(sightings: sightings, overrides: overrides.map { DayOverride(day: first.advanced(by: $0.key), countries: $0.value) },
                                   through: first.advanced(by: words.count - 1))
    }
    func expect(_ text: String, _ overrides: [Int: [CountryCode]] = [:], gives expected: String, _ comment: Comment? = nil, at place: SourceLocation = #_sourceLocation) {
        #expect(build(text, overrides) == Make.ledger(from: first, expected), comment, sourceLocation: place)
    }

    @Test func theDayWithMoreRoomTakesTheJourney() {
        expect("CH20 FR18", gives: "CH ch+FR")
        expect("CH9 FR8", gives: "CH+fr FR")
        expect("CH12 FR18", gives: "CH ch+FR", "a tie goes to the second day")
        // Nobody is likely to travel between midnight and six.
        expect("CH23.5 FR6.4", gives: "CH+fr FR")
        expect("CH23.9 FR2", gives: "CH+fr FR")
    }
    @Test func bothCountriesAreAlreadyThere() {
        expect("CH20 CH8+FR18", gives: "CH CH+FR")
        // France has a proof on the first day too: that day already counts in both.
        expect("FR8+CH10 FR9", gives: "FR+CH FR")
        expect("FR8+CH22 FR18", gives: "FR+CH ch+FR")
    }
    @Test func threeCountriesInThreeDays() {
        expect("CH22 IT16 FR10", gives: "CH ch+IT+fr FR")
        expect("CH9 IT9 FR9", gives: "CH+it IT+fr FR")
        // There and back: the day ends at home.
        #expect(build("CH22 FR16 CH10") == Ledger(records: [
            DayRecord(day: first, status: .observed, countries: ["CH"]),
            DayRecord(day: first.advanced(by: 1), status: .observed, countries: ["FR", "CH"], assumed: ["CH"]),
            DayRecord(day: first.advanced(by: 2), status: .observed, countries: ["CH"])]))
    }
    @Test func aYearsEnd() {
        let last = date("2026-12-31"), ledger = build("CH20 FR18", from: last)
        #expect(ledger.tallies(in: date("2026-01-01")...last) == ["CH": Tally(days: 1)])
        #expect(ledger.tallies(in: date("2027-01-01")...date("2027-12-31")) == ["CH": Tally(days: 1, inferred: 1), "FR": Tally(days: 1)])
        #expect(build("CH9 FR8", from: last).tallies(in: date("2026-01-01")...last)["FR"] == Tally(days: 1, inferred: 1))
    }
    @Test func aDaySetByHandStaysAsItIs() {
        expect("CH9 FR8", [0: ["CH"]], gives: "=CH ch+FR", "the other day takes the journey, whatever the hours")
        expect("CH20 FR18", [1: ["FR"]], gives: "CH+fr =FR")
        expect("CH20 FR18", [0: ["CH"], 1: ["FR"]], gives: "=CH =FR")
        expect("CH20 FR18", [0: []], gives: ". FR")
        expect("CH20 FR18", [0: ["CH", "FR"]], gives: "=CH+FR FR")
    }
    @Test func neverAtSeaNorNextToADayWithoutProof() {
        expect("XZ9 FR18", gives: "XZ FR")
        expect("FR9 XZ18", gives: "FR XZ")
        expect("CH20 - CH20 FR18", gives: "CH ~CH CH ch+FR")
        expect("CH20 - FR18", gives: "CH CH+FR?CH+FR FR")
    }
    @Test func theHoursAreThoseOfThePlace() {
        func seen(_ country: String, _ utc: String, _ zone: String) -> Sighting {
            let instant = ISO8601DateFormatter().date(from: utc)!, p = Make.places[country]!
            return Sighting(instant: instant, day: Day(instant, in: TimeZone(identifier: zone)!), timeZoneID: zone, country: CountryCode(country),
                            coordinate: Coordinate(latitude: p.0, longitude: p.1), source: .live)
        }
        // 22:00 in New York, then 13:00 in Paris: two hours against seven. On a UTC clock the first would be two in the morning.
        let ledger = LedgerBuilder.build(sightings: [seen("US", "2026-05-02T02:00:00Z", "America/New_York"), seen("FR", "2026-05-02T11:00:00Z", "Europe/Paris")], overrides: [], through: date("2026-05-02"))
        #expect(ledger == Make.ledger(from: first, "US us+FR"))
    }
    @Test func midnightCountsTheLastCountryOfTheDay() {
        func nights(_ text: String, _ country: CountryCode) -> Int {
            let rule = Rule(countries: [country], window: .year(startMonth: 1, startDay: 1), limit: 183, counting: .midnight)
            return RuleEngine.evaluate(rule, in: build(text), on: date("2026-05-02")).used
        }
        #expect(nights("CH20 FR18", "CH") == 1 && nights("CH20 FR18", "FR") == 1)
        #expect(nights("CH9 FR8", "CH") == 0 && nights("CH9 FR8", "FR") == 2)
    }
}

/// One photo that someone sent puts the user far away for a day.
@Suite struct LonePhotoTests {
    let first = date("2026-05-01")
    func day(_ i: Int) -> Day { first.advanced(by: i) }
    func photo(_ i: Int, _ country: String = "US", at hour: Double = 12) -> Sighting { Make.seen(day(i), country, at: hour, .photo) }
    func build(_ sightings: [Sighting], _ overrides: [DayOverride] = []) -> Ledger {
        LedgerBuilder.build(sightings: sightings, overrides: overrides, through: sightings.map(\.day).max()!)
    }
    func expect(_ sightings: [Sighting], gives expected: String, _ comment: Comment? = nil, at place: SourceLocation = #_sourceLocation) {
        #expect(build(sightings) == Make.ledger(from: first, expected), comment, sourceLocation: place)
    }
    /// France on the first and on the last day.
    func around(_ last: Int) -> [Sighting] { [Make.seen(day(0), "FR"), Make.seen(day(last), "FR")] }

    @Test func itsDayIsToCheck() {
        let ledger = build(around(2) + [photo(1)])
        #expect(ledger == Make.ledger(from: first, "FR FR?FR+US FR"))
        #expect(ledger.gaps() == [day(1)...day(1)])
        #expect(ledger.tallies(in: day(0)...day(2)) == ["FR": Tally(days: 3, unchecked: 1), "US": Tally(possible: 1)])
    }
    @Test func aDayWithItsOwnProofKeepsIt() {
        let ledger = build(around(2) + [Make.seen(day(1), "FR", at: 8), photo(1, at: 20)])
        #expect(ledger == Make.ledger(from: first, "FR FR!US FR"))
        #expect(ledger.gaps() == [day(1)...day(1)])
        // Before and after it on the same day is enough.
        expect([Make.seen(first, "FR", at: 8), photo(0, at: 14), Make.seen(first, "FR", at: 20)], gives: "FR!US")
    }
    @Test func moreThanOneTraceIsAStay() {
        expect(around(2) + [photo(1, at: 12), photo(1, at: 13)], gives: "FR FR?FR+US FR", "two within an hour are one")
        for more in [[photo(1, at: 14)], [photo(1, at: 12.2), photo(1, at: 12.4)], [Make.seen(day(1), "US", at: 12.5)], [Make.seen(day(1), "US", at: 12.5, .visit)]] {
            #expect(build(around(2) + [photo(1)] + more)[day(1)].candidates.isEmpty)
        }
        // A photo two days later, with nothing in between, makes it a journey of three days.
        #expect(build(around(4) + [photo(1), photo(3)]).gaps().isEmpty)
        #expect(build(around(3) + [photo(1), Make.seen(day(2), "US")]).gaps().isEmpty)
    }
    @Test func twoPhotosAroundMidnight() {
        expect(around(3) + [photo(1, at: 23.7), photo(2, at: 0.2)], gives: "FR FR?FR+US FR?FR+US FR")
    }
    @Test func aBorderIsNeverFarEnough() {
        // Milan is 218 km from Zürich.
        let ledger = build([Make.seen(day(0), "CH"), photo(1, "IT"), Make.seen(day(2), "CH")])
        #expect(ledger.gaps().isEmpty && ledger[day(1)].countries.contains("IT"))
    }
    @Test func onePhotoIsEnoughInAPlaceTheUserGoesTo() {
        let trip = around(2) + [photo(1)]
        func known(_ days: [Int]) -> Bool { build(trip + days.flatMap { [Make.seen(day($0), "US"), Make.seen(day($0), "US", at: 18)] } + [Make.seen(day(60), "FR")])[day(1)].countries.contains("US") }
        #expect(known([30, 31]))
        #expect(!known([30]), "one other day may come from the same friend")
        // Two lone photos do not vouch for each other.
        let twice = build(around(2) + [photo(1), photo(4), photo(7), Make.seen(day(3), "FR"), Make.seen(day(5), "FR"), Make.seen(day(6), "FR"), Make.seen(day(8), "FR")])
        #expect([1, 4, 7].allSatisfy { !twice[day($0)].countries.contains("US") })
    }
    @Test func theSameCountryWithinThreeDaysOnBothSides() {
        expect([Make.seen(day(0), "FR"), photo(3), Make.seen(day(6), "FR")], gives: "FR ~FR ~FR FR?FR+US ~FR ~FR FR")
        #expect(build([Make.seen(day(0), "FR"), photo(4), Make.seen(day(5), "FR")])[day(4)].countries.contains("US"))
        #expect(build([Make.seen(day(0), "FR"), photo(1), Make.seen(day(5), "FR")])[day(1)].countries.contains("US"))
        #expect(build([Make.seen(day(0), "FR"), photo(1), Make.seen(day(2), "IT")])[day(1)].countries.contains("US"))
        #expect(build([Make.seen(day(0), "FR"), photo(1)])[day(1)].countries.contains("US"))
        #expect(build([Make.seen(day(0), "XZ"), photo(1), Make.seen(day(2), "XZ")])[day(1)].countries == ["US"])
    }
    @Test func inAGapBetweenTwoCountries() {
        // France, Italy, nothing, the photo, France: the guess of the gap stands, and the photo adds a possibility.
        expect([Make.seen(day(0), "FR", at: 20), Make.seen(day(1), "IT", at: 18), photo(3), Make.seen(day(4), "FR")],
               gives: "FR fr+IT IT?IT+FR IT+FR?IT+FR+US FR")
    }
    @Test func theUserWins() {
        let sightings = around(3) + [photo(1)]
        #expect(build(sightings, [DayOverride(day: day(1), countries: ["US"])])[day(1)] == DayRecord(day: day(1), status: .manual, countries: ["US"]))
        // Who was there on the next day was there.
        #expect(build(sightings, [DayOverride(day: day(2), countries: ["US"])])[day(1)].status == .observed)
        // A correction of a day next to it takes its proof away.
        #expect(build(around(2) + [photo(1)], [DayOverride(day: day(0), countries: ["IT"])])[day(1)].countries.contains("US"))
    }
    @Test func theOrderOfTheInputDoesNotMatter() {
        var rng = Seeded(11)
        let first = date("2026-01-01")
        let sightings = Make.journey(from: first, days: 90, &rng) + stride(from: 2, to: 88, by: 3).map {
            Make.seen(first.advanced(by: $0), ["AU", "US", "GB"].randomElement(using: &rng)!, at: .random(in: 0..<24, using: &rng), .photo)
        }
        let today = date("2026-04-05"), ledger = LedgerBuilder.build(sightings: sightings, overrides: [], through: today)
        #expect(ledger.records.contains { $0.isToCheck })
        for _ in 0..<5 { #expect(LedgerBuilder.build(sightings: sightings.shuffled(using: &rng), overrides: [], through: today) == ledger) }
    }
}
