import Foundation

/// A limit or a goal, in days, over a window, for a group of countries.
public struct Rule: Identifiable, Hashable, Codable, Sendable {
    public enum Window: Hashable, Codable, Sendable {
        /// A year that starts on this date: 1 January, or 6 April in the United Kingdom.
        case year(startMonth: Int, startDay: Int)
        /// The last `days` days, today included: Schengen's 180.
        case rolling(days: Int)
        /// The last `count` months, today included.
        case rollingMonths(count: Int)
        /// From a date with no end: days towards a permit or a citizenship.
        case since(Day)
        /// The US substantial presence test: this year + 1/3 of last year + 1/6 of the year before.
        case substantialPresence
    }
    public enum Goal: String, Codable, Sendable {
        /// Do not reach `limit` + 1 days.
        case stayWithin
        /// Reach `limit` days.
        case reach
    }
    /// Which days count.
    public enum Counting: String, Codable, Sendable {
        /// Any part of the day: a day with a border counts in both countries.
        case anyPart
        /// Where the day ended, at midnight.
        case midnight
    }

    public var id: UUID
    /// The preset it comes from; nil for the user's own rule.
    public var presetID: String?
    /// The user's name for it. Empty: the app shows the preset's localized name.
    public var name: String
    public var countries: [CountryCode]
    public var window: Window
    public var limit: Int
    public var goal: Goal
    public var counting: Counting
    /// Alerts, in days left before the limit, such as [30, 7, 0].
    public var alerts: [Int]
    /// The rule the Home screen shows in large type; the first pinned one wins.
    public var isPinned: Bool

    public init(id: UUID = UUID(), presetID: String? = nil, name: String = "", countries: [CountryCode], window: Window, limit: Int,
                goal: Goal = .stayWithin, counting: Counting = .anyPart, alerts: [Int] = [30, 7, 0], isPinned: Bool = false) {
        self.id = id; self.presetID = presetID; self.name = name; self.countries = countries; self.window = window; self.limit = limit
        self.goal = goal; self.counting = counting; self.alerts = alerts; self.isPinned = isPinned
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.value(.id, default: UUID()), presetID: try c.decodeIfPresent(String.self, forKey: .presetID),
                  name: try c.value(.name, default: ""), countries: try c.decode([CountryCode].self, forKey: .countries),
                  window: try c.decode(Window.self, forKey: .window), limit: try c.decode(Int.self, forKey: .limit),
                  goal: try c.value(.goal, default: .stayWithin), counting: try c.value(.counting, default: .anyPart),
                  alerts: try c.value(.alerts, default: [30, 7, 0]), isPinned: try c.value(.isPinned, default: false))
    }
}

public struct RuleEvaluation: Hashable, Sendable {
    public enum State: String, Sendable { case comfortable, near, reached, exceeded }
    /// The days that count at present. For `substantialPresence` it spans three years.
    public var window: ClosedRange<Day>
    /// Days used. A weighted sum is rounded down: "at least 183" is then exact for the sum and for `used` alike, and `remaining`
    /// is the number of whole days still to spend before the limit.
    public var used: Int
    /// What the guessed days add to `used`: without them, the count is `used - unchecked`.
    public var unchecked: Int
    /// What the days to check that count elsewhere could add to `used`.
    public var possible: Int
    public var limit: Int
    /// Days left before the limit; 0 when it is reached. For `.reach`, the days still missing.
    public var remaining: Int { max(0, limit - used) }
    public var state: State
    /// `.stayWithin`: the last day the user can stay without a break from today and still be within the limit. nil:
    /// no such day in the next two years, or the limit is already exceeded, or today itself would exceed it.
    /// `.reach`: the day the goal is reached with an unbroken stay from today; today when it is reached already. nil: never.
    public var horizon: Day?
    /// Rolling windows: the next day on which an old day leaves the window and gives one back.
    public var nextFreedDay: Day?
    public init(window: ClosedRange<Day>, used: Int, unchecked: Int = 0, possible: Int, limit: Int, state: State, horizon: Day? = nil, nextFreedDay: Day? = nil) {
        self.window = window; self.used = used; self.unchecked = unchecked; self.possible = possible; self.limit = limit; self.state = state
        self.horizon = horizon; self.nextFreedDay = nextFreedDay
    }
}

public enum RuleEngine {
    /// The United States test needs this many days in the current year, whatever the weighted sum.
    static let substantialPresenceMinimum = 31

    public static func evaluate(_ rule: Rule, in ledger: Ledger, on today: Day) -> RuleEvaluation {
        let window = window(of: rule, on: today)
        let history = History(rule: rule, ledger: ledger, from: window.lowerBound, today: today)
        let score = score(rule, history, on: today, staying: false)
        let state = state(rule, score)
        return RuleEvaluation(window: window, used: score.used, unchecked: score.unchecked, possible: score.possible, limit: rule.limit, state: state,
                              horizon: state == .exceeded ? nil : horizon(rule, history, today: today),
                              nextFreedDay: nextFreedDay(rule, history, window: window))
    }

    /// The days that count for `rule` on `day`.
    static func window(of rule: Rule, on day: Day) -> ClosedRange<Day> {
        switch rule.window {
        case .year(let month, let dayOfMonth):
            let month = min(12, max(1, month)), dayOfMonth = min(31, max(1, dayOfMonth))
            let year = Day(day.year, month, dayOfMonth) <= day ? day.year : day.year - 1
            return Day(year, month, dayOfMonth)...Day(year + 1, month, dayOfMonth).advanced(by: -1)
        case .rolling(let days): return day.advanced(by: 1 - max(1, days))...day
        case .rollingMonths(let count): return day.adding(months: -max(1, count)).advanced(by: 1)...day
        case .since(let first): return first...max(first, day)
        case .substantialPresence: return Day.startOfYear(day.year - 2)...Day.endOfYear(day.year)
        }
    }

    private struct Score {
        var used: Int
        var unchecked: Int
        var possible: Int
        /// False while a condition besides the limit is not met.
        var qualifies = true
    }

    private static func score(_ rule: Rule, _ history: History, on day: Day, staying: Bool) -> Score {
        guard case .substantialPresence = rule.window else {
            let start = window(of: rule, on: day).lowerBound
            return Score(used: history.days(start, day, staying: staying), unchecked: history.unchecked(start, day), possible: history.possible(start, day))
        }
        // In sixths: 6 for a day of this year, 2 for one of last year, 1 for one of the year before.
        var used = 0, unchecked = 0, possible = 0
        for (yearsAgo, weight) in [(0, 6), (1, 2), (2, 1)] {
            let start = Day.startOfYear(day.year - yearsAgo), end = min(day, Day.endOfYear(day.year - yearsAgo))
            used += weight * history.days(start, end, staying: staying)
            unchecked += weight * history.unchecked(start, end)
            possible += weight * history.possible(start, end)
        }
        return Score(used: used / 6, unchecked: used / 6 - (used - unchecked) / 6, possible: (used + possible) / 6 - used / 6,
                     qualifies: history.days(Day.startOfYear(day.year), day, staying: staying) >= substantialPresenceMinimum)
    }

    private static func state(_ rule: Rule, _ score: Score) -> RuleEvaluation.State {
        if score.used >= rule.limit {
            guard score.qualifies else { return .near }
            return rule.goal == .stayWithin && score.used > rule.limit ? .exceeded : .reached
        }
        guard let alert = rule.alerts.filter({ $0 > 0 }).max() else { return .comfortable }
        return rule.limit - score.used <= alert ? .near : .comfortable
    }

    private static func horizon(_ rule: Rule, _ history: History, today: Day) -> Day? {
        let twoYears = 731
        // A permit or a citizenship can need more than two years, and an unbroken stay reaches any goal it can reach in this time.
        let steps = rule.goal == .reach ? min(36_525, max(twoYears, rule.limit + 366)) : twoYears
        for step in 0...steps {
            let day = today.advanced(by: step), score = score(rule, history, on: day, staying: true)
            guard score.qualifies else { continue }
            switch rule.goal {
            case .reach: if score.used >= rule.limit { return day }
            case .stayWithin: if score.used > rule.limit { return step == 0 ? nil : day.advanced(by: -1) }
            }
        }
        return nil
    }

    private static func nextFreedDay(_ rule: Rule, _ history: History, window: ClosedRange<Day>) -> Day? {
        guard let oldest = history.firstCounted else { return nil }
        switch rule.window {
        case .rolling(let days): return oldest.advanced(by: max(1, days))
        case .rollingMonths(let count):
            // Months differ in length, so the day found by adding them can be a few days early.
            var day = max(window.upperBound.advanced(by: 1), oldest.adding(months: max(1, count)))
            while self.window(of: rule, on: day).lowerBound <= oldest { day = day.advanced(by: 1) }
            return day
        case .year, .since, .substantialPresence: return nil
        }
    }

    /// Running totals of the days up to today: any range costs two lookups, so the horizon moves its window without a recount.
    private struct History {
        let start: Day
        let today: Day
        /// At index i: the days that count, those of them that are guesses, and those that may count, from `start` to the day before `start + i`.
        var counted = [0], guessed = [0], open = [0]
        var firstCounted: Day?

        init(rule: Rule, ledger: Ledger, from lower: Day, today: Day) {
            start = max(lower, ledger.first ?? lower)
            self.today = today
            let countries = Set(rule.countries).subtracting([.internationalWaters])
            guard start <= today else { return }
            for record in ledger.records(in: start...today) {
                let isIn = switch rule.counting {
                case .anyPart: record.countries.contains(where: countries.contains)
                case .midnight: record.countries.last.map(countries.contains) ?? false
                }
                let mayBeIn = !isIn && record.candidates.contains(where: countries.contains)
                if isIn && firstCounted == nil { firstCounted = record.day }
                counted.append(counted.last! + (isIn ? 1 : 0))
                guessed.append(guessed.last! + (isIn && record.status == .unresolved ? 1 : 0))
                open.append(open.last! + (mayBeIn ? 1 : 0))
            }
        }

        /// The days that count from `first` to `last`. `staying`: today and every later day count.
        func days(_ first: Day, _ last: Day, staying: Bool) -> Int {
            guard staying else { return sum(counted, first, last) }
            return sum(counted, first, min(last, today.advanced(by: -1))) + max(0, max(first, today).distance(to: last) + 1)
        }
        func possible(_ first: Day, _ last: Day) -> Int { sum(open, first, last) }
        func unchecked(_ first: Day, _ last: Day) -> Int { sum(guessed, first, last) }

        private func sum(_ totals: [Int], _ first: Day, _ last: Day) -> Int {
            func total(before day: Day) -> Int { totals[min(totals.count - 1, max(0, start.distance(to: day)))] }
            return first <= last ? total(before: last.advanced(by: 1)) - total(before: first) : 0
        }
    }
}
