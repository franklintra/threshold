import Foundation
import Testing
@testable import ThresholdKit

@Suite struct LedgerTests {
    func build(_ sightings: [Sighting], _ overrides: [DayOverride] = [], through today: Day, gap: Int = 14) -> Ledger {
        LedgerBuilder.build(sightings: sightings, overrides: overrides, through: today, settings: LedgerSettings(longestInferredGap: gap))
    }

    @Test func nothingGivesNothing() {
        #expect(build([], through: date("2026-05-01")) == Ledger())
        #expect(build([Make.seen(date("2026-05-02"), "CH")], through: date("2026-05-01")) == Ledger())
    }
    @Test func oneSightingToday() {
        #expect(build([Make.seen(date("2026-05-01"), "CH")], through: date("2026-05-01")) == Make.ledger(from: date("2026-05-01"), "CH"))
    }
    @Test func countriesFollowTheDay() {
        let day = date("2026-05-01")
        #expect(build([Make.seen(day, "CH", at: 18), Make.seen(day, "FR", at: 9)], through: day)[day].countries == ["FR", "CH"])
        // A return the same day keeps the last position.
        #expect(build([Make.seen(day, "CH", at: 7), Make.seen(day, "CH", at: 22), Make.seen(day, "FR", at: 9)], through: day)[day].countries == ["FR", "CH"])
    }
    @Test func aGapWithTheSameCountryIsInferred() {
        #expect(build([Make.seen(date("2026-05-01"), "CH"), Make.seen(date("2026-05-04"), "CH")], through: date("2026-05-04")) == Make.ledger(from: date("2026-05-01"), "CH ~CH ~CH CH"))
    }
    @Test func theLongestGap() {
        let first = date("2026-05-01")
        for length in 13...15 {
            let last = first.advanced(by: length + 1), ledger = build([Make.seen(first, "CH"), Make.seen(last, "CH")], through: last)
            let record = ledger[first.advanced(by: 1)]
            #expect(record.status == (length <= 14 ? .inferred : .unresolved))
            #expect(record.candidates == (length <= 14 ? [] : ["CH"]))
            #expect(record.countries == ["CH"] && record.assumed == (length <= 14 ? [] : ["CH"]))
            #expect(ledger.records.count == length + 2)
        }
    }
    @Test func aGapBetweenTwoCountriesIsSharedBetweenThem() {
        let first = date("2026-05-01")
        for (length, guess) in [(1, "CH+IT"), (2, "CH CH+IT"), (3, "CH CH+IT IT"), (4, "CH CH CH+IT IT"), (5, "CH CH CH+IT IT IT")] {
            let last = first.advanced(by: length + 1), days = guess.split(separator: " ").map { "\($0)?CH+IT" }.joined(separator: " ")
            #expect(build([Make.seen(first, "CH"), Make.seen(last, "IT")], through: last) == Make.ledger(from: first, "CH \(days) IT"), "\(length)")
        }
        // However long, one day alone holds both.
        let last = first.advanced(by: 41), ledger = build([Make.seen(first, "CH"), Make.seen(last, "IT")], through: last)
        #expect(ledger.tallies(in: first...last) == ["CH": Tally(days: 22, unchecked: 21, possible: 19), "IT": Tally(days: 21, unchecked: 20, possible: 20)])
    }
    @Test func aGapTouchesTheNearestCountries() {
        // The first day ends in FR; the last one begins in FR, although its list says IT, FR after the return.
        let sightings = [Make.seen(date("2026-05-01"), "CH", at: 8), Make.seen(date("2026-05-01"), "FR", at: 20),
                         Make.seen(date("2026-05-03"), "FR", at: 8), Make.seen(date("2026-05-03"), "IT", at: 12), Make.seen(date("2026-05-03"), "FR", at: 20)]
        #expect(build(sightings, through: date("2026-05-03")) == Make.ledger(from: date("2026-05-01"), "CH+FR ~FR IT+FR"))
    }
    @Test func daysWithoutEvidenceUpToToday() {
        let ledger = build([Make.seen(date("2026-05-01"), "CH")], through: date("2026-05-05"), gap: 2)
        #expect(ledger == Make.ledger(from: date("2026-05-01"), "CH ~CH ~CH CH?CH CH?CH"))
        #expect(build([Make.seen(date("2026-05-01"), "CH")], through: date("2026-05-02"), gap: 0) == Make.ledger(from: date("2026-05-01"), "CH CH?CH"))
    }
    @Test func outsideTheLedgerIsEmpty() {
        let ledger = build([Make.seen(date("2026-05-01"), "CH")], through: date("2026-05-02"))
        #expect(ledger[date("2026-04-30")].status == .empty)
        #expect(ledger[date("2026-05-03")].status == .empty)
    }
    @Test func anOverrideWins() {
        let ledger = build([Make.seen(date("2026-05-01"), "CH")], [DayOverride(day: date("2026-05-01"), countries: ["FR", "IT"])], through: date("2026-05-01"))
        #expect(ledger[date("2026-05-01")] == DayRecord(day: date("2026-05-01"), status: .manual, countries: ["FR", "IT"]))
    }
    @Test func anOverrideSplitsAGap() {
        let ends = [Make.seen(date("2026-05-01"), "CH"), Make.seen(date("2026-05-05"), "CH")]
        let ledger = build(ends, [DayOverride(day: date("2026-05-03"), countries: ["FR"])], through: date("2026-05-05"))
        #expect(ledger.records.map(\.status) == [.observed, .unresolved, .manual, .unresolved, .observed])
        #expect(ledger == Make.ledger(from: date("2026-05-01"), "CH CH+FR?CH+FR =FR FR+CH?FR+CH CH"))
        // Two short gaps instead of one long one.
        let far = [Make.seen(date("2026-05-01"), "CH"), Make.seen(date("2026-05-21"), "CH")]
        #expect(build(far, [DayOverride(day: date("2026-05-11"), countries: ["CH"])], through: date("2026-05-21")).gaps().isEmpty)
    }
    @Test func anEmptyOverrideCountsNowhere() {
        let ends = [Make.seen(date("2026-05-01"), "CH"), Make.seen(date("2026-05-05"), "CH")]
        let ledger = build(ends, [DayOverride(day: date("2026-05-03"), countries: [])], through: date("2026-05-05"))
        #expect(ledger[date("2026-05-03")] == DayRecord(day: date("2026-05-03"), status: .manual))
        #expect(ledger == Make.ledger(from: date("2026-05-01"), "CH ?CH . ?CH CH"))
        #expect(ledger.tallies(in: date("2026-05-01")...date("2026-05-05")) == ["CH": Tally(days: 2, inferred: 0, possible: 2)])
        // Nothing says where the days after it are.
        #expect(build([], [DayOverride(day: date("2026-05-01"), countries: [])], through: date("2026-05-02")) == Make.ledger(from: date("2026-05-01"), ". -"))
    }
    @Test func overridesOnly() {
        let ledger = build([], [DayOverride(day: date("2026-05-04"), countries: ["CH"]), DayOverride(day: date("2026-05-01"), countries: ["CH"])], through: date("2026-05-05"))
        #expect(ledger.records.map(\.status) == [.manual, .inferred, .inferred, .manual, .inferred])
    }
    @Test func overrideWithAReturn() {
        #expect(build([], [DayOverride(day: date("2026-05-01"), countries: ["CH", "FR", "CH"])], through: date("2026-05-01"))[date("2026-05-01")].countries == ["FR", "CH"])
    }
    @Test func aClockNeverSetAddsNoCenturies() {
        #expect(build([Make.seen(Day(1, 1, 1), "CH"), Make.seen(date("2026-05-01"), "CH")], through: date("2026-05-01")).records.count == 1)
    }
    @Test func theOrderOfTheInputDoesNotMatter() {
        var rng = Seeded(1)
        let sightings = Make.journey(from: date("2025-12-01"), days: 90, &rng), ledger = build(sightings, through: date("2026-03-10"))
        for _ in 0..<5 { #expect(build(sightings.shuffled(using: &rng), through: date("2026-03-10")) == ledger) }
    }
    @Test func recordsAreConsecutive() {
        var rng = Seeded(2)
        let ledger = build(Make.journey(from: date("2023-12-20"), days: 80, &rng).filter { _ in rng.chance(0.1) }, through: date("2024-04-01"), gap: 3)
        #expect(ledger.last == date("2024-04-01"))
        #expect(zip(ledger.records, ledger.records.dropFirst()).allSatisfy { $0.day.distance(to: $1.day) == 1 })
    }

    @Test func talliesCountEveryKind() {
        let ledger = Make.ledger(from: date("2025-12-30"), "CH ch+FR ~FR FR?FR+IT IT!US ?IT+CH")
        #expect(ledger.tallies(in: date("2025-12-30")...date("2026-01-04")) == [
            "CH": Tally(days: 2, inferred: 1, possible: 1), "FR": Tally(days: 3, inferred: 1, unchecked: 1), "IT": Tally(days: 1, possible: 2), "US": Tally(possible: 1)])
        #expect(ledger.tallies(in: date("2026-01-02")...date("2026-12-31"))["CH"]?.days == 0)
        #expect(ledger.tallies(in: date("2020-01-01")...date("2020-12-31")).isEmpty)
    }
    @Test func staysOverlapOnTravelDays() {
        let ledger = Make.ledger(from: date("2026-05-01"), "CH CH CH+FR FR ?FR+CH CH FR+CH CH")
        #expect(ledger.stays() == [Stay(country: "CH", first: date("2026-05-06"), last: date("2026-05-08")), Stay(country: "FR", first: date("2026-05-07"), last: date("2026-05-07")),
                                   Stay(country: "FR", first: date("2026-05-03"), last: date("2026-05-04")), Stay(country: "CH", first: date("2026-05-01"), last: date("2026-05-03"))])
        #expect(ledger.stays(in: date("2026-05-02")...date("2026-05-03")) == [Stay(country: "FR", first: date("2026-05-03"), last: date("2026-05-03")), Stay(country: "CH", first: date("2026-05-02"), last: date("2026-05-03"))])
        #expect(Ledger().stays().isEmpty)
    }
    @Test func gapsAreRuns() {
        let ledger = Make.ledger(from: date("2026-05-01"), "CH ?CH ?CH CH ~CH ?CH+FR FR")
        #expect(ledger.gaps() == [date("2026-05-06")...date("2026-05-06"), date("2026-05-02")...date("2026-05-03")])
        #expect(ledger.gaps(in: date("2026-05-03")...date("2026-05-04")) == [date("2026-05-03")...date("2026-05-03")])
        // Each question has its own run: the photo from the United States is not a part of the gap around it.
        let mixed = Make.ledger(from: date("2026-05-01"), "CH CH?CH+FR CH+FR?CH+FR FR?CH+FR+US FR!US FR")
        #expect(mixed.gaps() == [date("2026-05-05")...date("2026-05-05"), date("2026-05-04")...date("2026-05-04"), date("2026-05-02")...date("2026-05-03")])
    }
    @Test func theSampleSightingsGiveTheSampleLedger() {
        let archive = SampleData.archive
        #expect(build(archive.sightings, through: SampleData.today) == SampleData.ledger)
        #expect(build(EvidenceReducer.reduce(archive.sightings), through: SampleData.today) == SampleData.ledger)
    }

    /// The build runs on the main thread. The aim is 30 ms in release; the bound is loose for a debug build on a shared machine.
    @Test func fifteenYearsAreFast() {
        var rng = Seeded(3)
        let countries = Make.places.keys.sorted(), first = date("2012-01-01")
        var sightings: [Sighting] = []
        for i in 0..<20_000 { sightings.append(Make.seen(first.advanced(by: i * 5_479 / 20_000), countries[i / 40 % 7], at: .random(in: 0..<24, using: &rng), .photo)) }
        sightings.shuffle(using: &rng)
        let clock = ContinuousClock()
        var ledger = Ledger()
        let build = clock.measure { ledger = self.build(sightings, through: date("2026-12-31")) }
        let rule = Rule(countries: ["CH", "FR"], window: .rolling(days: 180), limit: 90)
        let evaluate = clock.measure { for _ in 0..<10 { _ = RuleEngine.evaluate(rule, in: ledger, on: date("2026-12-31")) } }
        let reduce = clock.measure { _ = EvidenceReducer.reduce(sightings) }
        print("20,000 sightings: build \(build), ten rules \(evaluate), reduce \(reduce)")
        #expect(ledger.records.count == 5_479)
        #expect(build < .seconds(2))
    }
}
