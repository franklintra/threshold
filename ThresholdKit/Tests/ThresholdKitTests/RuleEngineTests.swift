import Foundation
import Testing
@testable import ThresholdKit

@Suite struct RuleEngineTests {
    let calendarYear = Rule.Window.year(startMonth: 1, startDay: 1)
    func rule(_ window: Rule.Window, _ limit: Int, _ countries: [CountryCode] = ["CH"], goal: Rule.Goal = .stayWithin,
              counting: Rule.Counting = .anyPart, alerts: [Int] = [30, 7, 0]) -> Rule {
        Rule(countries: countries, window: window, limit: limit, goal: goal, counting: counting, alerts: alerts)
    }

    // MARK: Counting

    @Test func guessedDaysCountAndAreToldApart() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH ~CH CH?CH+FR FR?FR+CH FR ch+FR ?CH+FR FR!CH FR?FR+IT")
        let e = RuleEngine.evaluate(rule(calendarYear, 183), in: ledger, on: date("2026-01-09"))
        #expect(e.used == 4)
        #expect(e.unchecked == 1)
        #expect(e.possible == 3)
        #expect(e.remaining == 179)
        #expect(e.state == .comfortable)
        #expect(e.window == date("2026-01-01")...date("2026-12-31"))
    }
    @Test func aDayInTwoCountriesOfARuleCountsOnce() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH+FR FR CH+FR?CH+FR CH?CH+FR")
        let e = RuleEngine.evaluate(rule(.rolling(days: 180), 90, ["CH", "FR"]), in: ledger, on: date("2026-01-04"))
        #expect((e.used, e.unchecked, e.possible) == (4, 2, 0))
    }
    @Test func midnightCountsTheLastCountry() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH+FR FR FR+CH")
        #expect(RuleEngine.evaluate(rule(calendarYear, 183, ["FR"], counting: .midnight), in: ledger, on: date("2026-01-03")).used == 2)
        #expect(RuleEngine.evaluate(rule(calendarYear, 183, ["FR"]), in: ledger, on: date("2026-01-03")).used == 3)
        // The day of a guessed journey counts where it ends, and may still have ended where it began.
        let guess = Make.ledger(from: date("2026-01-01"), "CH CH+FR?CH+FR FR")
        let there = RuleEngine.evaluate(rule(calendarYear, 183, ["FR"], counting: .midnight), in: guess, on: date("2026-01-03"))
        let back = RuleEngine.evaluate(rule(calendarYear, 183, ["CH"], counting: .midnight), in: guess, on: date("2026-01-03"))
        #expect((there.used, there.unchecked, there.possible) == (2, 1, 0) && (back.used, back.unchecked, back.possible) == (1, 0, 1))
    }
    @Test func internationalWatersNeverCount() {
        let e = RuleEngine.evaluate(rule(calendarYear, 183, ["XZ"]), in: Make.ledger(from: date("2026-01-01"), "XZ XZ?XZ+CH"), on: date("2026-01-02"))
        #expect((e.used, e.unchecked, e.possible) == (0, 0, 0))
    }
    @Test func anEmptyLedger() {
        for window in [calendarYear, .rolling(days: 180), .rollingMonths(count: 12), .since(date("2020-01-01")), .substantialPresence] {
            let e = RuleEngine.evaluate(rule(window, 90), in: Ledger(), on: date("2026-05-01"))
            #expect((e.used, e.possible, e.state) == (0, 0, .comfortable))
            #expect(e.nextFreedDay == nil)
        }
    }
    @Test func laterRecordsDoNotCount() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH CH CH CH")
        #expect(RuleEngine.evaluate(rule(calendarYear, 183), in: ledger, on: date("2026-01-02")).used == 2)
    }

    // MARK: Windows

    @Test func yearsThatStartOnAnotherDate() {
        let uk = rule(.year(startMonth: 4, startDay: 6), 182, ["GB"])
        #expect(RuleEngine.window(of: uk, on: date("2026-04-05")) == date("2025-04-06")...date("2026-04-05"))
        #expect(RuleEngine.window(of: uk, on: date("2026-04-06")) == date("2026-04-06")...date("2027-04-05"))
        #expect(RuleEngine.window(of: rule(.year(startMonth: 7, startDay: 1), 182), on: date("2028-02-29")) == date("2027-07-01")...date("2028-06-30"))
        #expect(RuleEngine.window(of: rule(calendarYear, 183), on: date("2025-12-31")) == date("2025-01-01")...date("2025-12-31"))
        let ledger = Make.ledger(from: date("2026-04-04"), "GB GB GB GB")
        #expect(RuleEngine.evaluate(uk, in: ledger, on: date("2026-04-05")).used == 2)
        #expect(RuleEngine.evaluate(uk, in: ledger, on: date("2026-04-07")).used == 2)
    }
    @Test func rollingWindowsIncludeToday() {
        #expect(RuleEngine.window(of: rule(.rolling(days: 180), 90), on: date("2026-06-29")) == date("2026-01-01")...date("2026-06-29"))
        #expect(RuleEngine.window(of: rule(.rollingMonths(count: 12), 183), on: date("2026-12-31")) == date("2026-01-01")...date("2026-12-31"))
        #expect(RuleEngine.window(of: rule(.rollingMonths(count: 12), 183), on: date("2028-02-29")) == date("2027-03-01")...date("2028-02-29"))
    }
    @Test func sinceADate() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH CH CH CH")
        #expect(RuleEngine.evaluate(rule(.since(date("2026-01-03")), 10, goal: .reach), in: ledger, on: date("2026-01-04")).used == 2)
        let future = RuleEngine.evaluate(rule(.since(date("2026-02-01")), 10, goal: .reach), in: ledger, on: date("2026-01-04"))
        #expect(future.used == 0)
        #expect(future.horizon == date("2026-02-10"))
    }

    // MARK: State

    @Test func states() {
        let ledger = Make.ledger(from: date("2026-01-01"), through: date("2026-01-10"), "CH", on: [date("2026-01-01")...date("2026-01-10")])
        func state(_ limit: Int, _ goal: Rule.Goal = .stayWithin, alerts: [Int] = [30, 7, 0]) -> RuleEvaluation.State {
            RuleEngine.evaluate(rule(calendarYear, limit, goal: goal, alerts: alerts), in: ledger, on: date("2026-01-10")).state
        }
        #expect(state(41) == .comfortable)
        #expect(state(40) == .near)
        #expect(state(11, alerts: [0]) == .comfortable)
        #expect(state(11, alerts: []) == .comfortable)
        #expect(state(10) == .reached)
        #expect(state(9) == .exceeded)
        #expect(state(9, .reach) == .reached)
        #expect(state(11, .reach) == .near)
    }

    // MARK: Horizon and freed days

    @Test func horizonOfACalendarYear() {
        // 10 days used on 10 January; 183 on 2 July.
        let ledger = Make.ledger(from: date("2026-01-01"), through: date("2026-01-10"), "CH", on: [date("2026-01-01")...date("2026-01-10")])
        #expect(RuleEngine.evaluate(rule(calendarYear, 183), in: ledger, on: date("2026-01-10")).horizon == date("2026-07-02"))
    }
    @Test func horizonCrossesTheNewYear() {
        // Too late in 2026 to spend 183 days: the count starts again and ends in 2027.
        let e = RuleEngine.evaluate(rule(calendarYear, 183), in: Make.ledger(from: date("2026-10-01"), "CH"), on: date("2026-10-01"))
        #expect(e.horizon == date("2027-07-02"))
    }
    @Test func horizonCountsTodayOnce() {
        #expect(RuleEngine.evaluate(rule(calendarYear, 3), in: Make.ledger(from: date("2026-01-01"), "CH"), on: date("2026-01-01")).horizon == date("2026-01-03"))
        #expect(RuleEngine.evaluate(rule(calendarYear, 3), in: Make.ledger(from: date("2026-01-01"), "FR"), on: date("2026-01-01")).horizon == date("2026-01-03"))
    }
    @Test func noHorizon() {
        let days = Make.ledger(from: date("2026-01-01"), "CH CH CH FR")
        // Already exceeded.
        #expect(RuleEngine.evaluate(rule(calendarYear, 2), in: days, on: date("2026-01-04")).horizon == nil)
        // All used, and today is not one of them: today would exceed.
        #expect(RuleEngine.evaluate(rule(calendarYear, 3), in: days, on: date("2026-01-04")).horizon == nil)
        // A limit that no stay can exceed.
        #expect(RuleEngine.evaluate(rule(.rolling(days: 180), 180), in: days, on: date("2026-01-04")).horizon == nil)
    }
    @Test func schengen() {
        // 60 days that begin to leave the window on 30 June, then a new stay from 1 June.
        let ledger = Make.ledger(from: date("2026-01-01"), through: date("2026-06-01"), "CH", on: [date("2026-01-01")...date("2026-03-01"), date("2026-06-01")...date("2026-06-01")])
        let e = RuleEngine.evaluate(rule(.rolling(days: 180), 90), in: ledger, on: date("2026-06-01"))
        #expect(e.used == 61)
        #expect(e.nextFreedDay == date("2026-06-30"))
        // 30 June is day 90; from then on, each day of the stay frees an old one, until the 60 old days are gone.
        #expect(e.horizon == date("2026-08-29"))
    }
    @Test func freedDays() {
        let ledger = Make.ledger(from: date("2026-01-30"), "FR CH FR CH")
        #expect(RuleEngine.evaluate(rule(.rolling(days: 10), 5), in: ledger, on: date("2026-02-02")).nextFreedDay == date("2026-02-10"))
        #expect(RuleEngine.evaluate(rule(.rolling(days: 2), 5), in: ledger, on: date("2026-02-02")).nextFreedDay == date("2026-02-04"))
        // 31 January is in the window of 28 February, and out of the one of 1 March.
        #expect(RuleEngine.evaluate(rule(.rollingMonths(count: 1), 5), in: ledger, on: date("2026-02-02")).nextFreedDay == date("2026-03-01"))
        #expect(RuleEngine.evaluate(rule(calendarYear, 5), in: ledger, on: date("2026-02-02")).nextFreedDay == nil)
    }
    @Test func aGuessedDayLeavesTheWindowLikeTheOthers() {
        // Ten days: two guessed, then one seen. On 10 January the window still holds them all.
        let ledger = Make.ledger(from: date("2026-01-01"), "FR CH?CH+FR CH?CH+FR CH FR FR FR FR FR FR FR")
        let full = RuleEngine.evaluate(rule(.rolling(days: 10), 5), in: ledger, on: date("2026-01-10"))
        #expect((full.used, full.unchecked, full.possible, full.nextFreedDay) == (3, 2, 0, date("2026-01-12")))
        // From today: three days used, two more, then each new day frees an old one until they are gone.
        #expect(full.horizon == date("2026-01-14"))
        #expect(RuleEngine.evaluate(rule(.rolling(days: 10), 5), in: Make.ledger(from: date("2026-01-02"), "CH?CH+FR CH?CH+FR CH"), on: date("2026-01-12")).used == 2)
        // For the other country the same days only widen the count.
        let other = RuleEngine.evaluate(rule(.rolling(days: 9), 5, ["FR"]), in: ledger, on: date("2026-01-10"))
        #expect((other.used, other.unchecked, other.possible) == (6, 0, 2))
    }
    @Test func goals() {
        let ledger = Make.ledger(from: date("2026-01-01"), "CH CH FR")
        #expect(RuleEngine.evaluate(rule(calendarYear, 5, goal: .reach), in: ledger, on: date("2026-01-03")).horizon == date("2026-01-05"))
        #expect(RuleEngine.evaluate(rule(calendarYear, 2, goal: .reach), in: ledger, on: date("2026-01-03")).horizon == date("2026-01-03"))
        // Five years towards a permit: further than the two years of a limit.
        #expect(RuleEngine.evaluate(rule(.since(date("2026-01-01")), 1_826, goal: .reach), in: ledger, on: date("2026-01-03")).horizon == date("2030-12-31"))
        #expect(RuleEngine.evaluate(rule(.rolling(days: 10), 11, goal: .reach), in: ledger, on: date("2026-01-03")).horizon == nil)
    }

    // MARK: Substantial presence

    @Test func substantialPresence() {
        // The example of the IRS: 120 days in each of three years give 120 + 40 + 20 = 180.
        let ledger = Make.ledger(from: date("2024-01-01"), through: date("2026-04-30"), "US", on: [date("2024-01-01")...date("2024-04-29"), date("2025-01-01")...date("2025-04-30"), date("2026-01-01")...date("2026-04-30")])
        let e = RuleEngine.evaluate(rule(.substantialPresence, 183, ["US"]), in: ledger, on: date("2026-04-30"))
        #expect(e.used == 180)
        #expect(e.window == date("2024-01-01")...date("2026-12-31"))
        #expect(e.state == .near)
        #expect(e.horizon == date("2026-05-03"))
    }
    @Test func sixthsAreRoundedDown() {
        // 31 + 1/3 + 1/6 = 31.5; 32 is met only when the sum is.
        let ledger = Make.ledger(from: date("2024-12-31"), through: date("2026-01-31"), "US", on: [date("2024-12-31")...date("2025-01-01"), date("2026-01-01")...date("2026-01-31")])
        #expect(RuleEngine.evaluate(rule(.substantialPresence, 32, ["US"]), in: ledger, on: date("2026-01-31")).used == 31)
        // 2/3 + 2/6 is one whole day: rounding each year alone would lose it.
        let whole = Make.ledger(from: date("2024-12-30"), through: date("2026-01-31"), "US", on: [date("2024-12-30")...date("2025-01-02"), date("2026-01-01")...date("2026-01-31")])
        #expect(RuleEngine.evaluate(rule(.substantialPresence, 32, ["US"]), in: whole, on: date("2026-01-31")).used == 32)
    }
    @Test func substantialPresenceNeedsAMonthThisYear() {
        let stays: [ClosedRange<Day>] = [date("2024-01-01")...date("2025-12-31"), date("2026-01-01")...date("2026-02-15")]
        let ledger = Make.ledger(from: date("2024-01-01"), through: date("2026-02-15"), "US", on: stays), test = rule(.substantialPresence, 183, ["US"], alerts: [])
        // 365 / 3 + 366 / 6 = 182.67 before the first day of the year.
        let early = RuleEngine.evaluate(test, in: ledger, on: date("2026-01-30"))
        #expect(early.used == 212)
        #expect(early.state == .near)
        #expect(early.horizon == date("2026-01-30"))
        #expect(RuleEngine.evaluate(test, in: ledger, on: date("2026-01-31")).state == .exceeded)
    }

    // MARK: Against a plain recount

    /// The definition itself, with no memory from one day to the next.
    func recount(_ rule: Rule, _ ledger: Ledger, on day: Day, stayingFrom today: Day? = nil, where isKept: (DayRecord) -> Bool = { _ in true }) -> (used: Int, thisYear: Int) {
        func counts(_ d: Day) -> Bool {
            if let today, d >= today { return true }
            guard isKept(ledger[d]) else { return false }
            let countries = ledger[d].countries.filter { $0 != .internationalWaters }
            return rule.counting == .midnight ? ledger[d].countries.last.map { countries.contains($0) && rule.countries.contains($0) } ?? false
                : countries.contains { rule.countries.contains($0) }
        }
        func count(_ range: ClosedRange<Day>) -> Int { stride(from: range.lowerBound, through: min(range.upperBound, day), by: 1).filter(counts).count }
        let thisYear = count(Day.startOfYear(day.year)...day)
        guard case .substantialPresence = rule.window else { return (count(RuleEngine.window(of: rule, on: day)), thisYear) }
        let last = count(Day.startOfYear(day.year - 1)...Day.endOfYear(day.year - 1)), older = count(Day.startOfYear(day.year - 2)...Day.endOfYear(day.year - 2))
        return ((6 * thisYear + 2 * last + older) / 6, thisYear)
    }

    @Test(arguments: 0..<12) func matchesARecount(seed: Int) {
        var rng = Seeded(seed)
        let first = Day(2023, 1, 1).advanced(by: .random(in: 0..<400, using: &rng)), ledger = Make.randomLedger(from: first, days: 700, &rng)
        let windows: [Rule.Window] = [.rolling(days: 180), .rolling(days: 7), .rollingMonths(count: 12), .rollingMonths(count: 1), calendarYear,
                                      .year(startMonth: 4, startDay: 6), .since(first.advanced(by: 100)), .substantialPresence]
        for window in windows {
            let rule = rule(window, .random(in: 1...200, using: &rng), [["CH"], ["CH", "FR"], ["XZ", "IT"]].randomElement(using: &rng)!,
                            goal: rng.chance(0.3) ? .reach : .stayWithin, counting: rng.chance(0.5) ? .midnight : .anyPart)
            let today = first.advanced(by: .random(in: 300..<700, using: &rng)), e = RuleEngine.evaluate(rule, in: ledger, on: today)
            #expect(e.used == recount(rule, ledger, on: today).used, "\(window)")
            #expect(e.used - e.unchecked == recount(rule, ledger, on: today) { $0.status != .unresolved }.used, "\(window)")
            // Every day to check goes to the rule, wherever it may be.
            let generous = Ledger(records: ledger.records.map { record in
                var record = record
                if let country = record.alternatives.first(where: { $0 != .internationalWaters && rule.countries.contains($0) }) ?? record.countries.first(where: { $0 != .internationalWaters && rule.countries.contains($0) }),
                   record.isToCheck { record.countries = [country] }
                return record
            })
            #expect(e.used + e.possible == recount(rule, generous, on: today).used, "\(window)")

            // Two months of the future are enough to compare the horizon day by day.
            let isTest = window == .substantialPresence
            let end = (0..<60).map(today.advanced).first {
                let c = recount(rule, ledger, on: $0, stayingFrom: today)
                return (rule.goal == .reach ? c.used >= rule.limit : c.used > rule.limit) && (!isTest || c.thisYear >= 31)
            }
            if e.state == .exceeded || (rule.goal == .stayWithin && end == today) {
                #expect(e.horizon == nil, "\(window)")
            } else if let end {
                #expect(e.horizon == (rule.goal == .reach ? end : end.advanced(by: -1)), "\(window)")
            } else {
                #expect(e.horizon.map { today.distance(to: $0) >= 59 } ?? true, "\(window)")
            }

            guard let freed = e.nextFreedDay else { continue }
            /// The old days still in the window, when nothing new is added.
            func left(_ day: Day) -> Int { recount(rule, Ledger(records: Array(ledger.records(in: first...today))), on: day).used }
            #expect(left(freed) < e.used, "\(window)")
            #expect(left(freed.advanced(by: -1)) == e.used, "\(window)")
        }
    }
}
