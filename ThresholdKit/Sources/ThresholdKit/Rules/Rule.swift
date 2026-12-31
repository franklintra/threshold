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
}

public struct RuleEvaluation: Hashable, Sendable {
    public enum State: String, Sendable { case comfortable, near, reached, exceeded }
    /// The days that count at present. For `substantialPresence` it spans three years.
    public var window: ClosedRange<Day>
    /// Days used, rounded up when a rule weighs them.
    public var used: Int
    /// Unresolved days that could add to `used`.
    public var possible: Int
    public var limit: Int
    /// Days left before the limit; 0 when it is reached. For `.reach`, the days still missing.
    public var remaining: Int { max(0, limit - used) }
    public var state: State
    /// `.stayWithin`: the last day the user can stay without a break from today and still be within the limit. nil:
    /// no such day in the next two years, or the limit is already exceeded.
    /// `.reach`: the day the goal is reached with an unbroken stay from today.
    public var horizon: Day?
    /// Rolling windows: the next day on which an old day leaves the window and gives one back.
    public var nextFreedDay: Day?
    public init(window: ClosedRange<Day>, used: Int, possible: Int, limit: Int, state: State, horizon: Day? = nil, nextFreedDay: Day? = nil) {
        self.window = window; self.used = used; self.possible = possible; self.limit = limit; self.state = state
        self.horizon = horizon; self.nextFreedDay = nextFreedDay
    }
}

public enum RuleEngine {
    public static func evaluate(_ rule: Rule, in ledger: Ledger, on today: Day) -> RuleEvaluation {
        RuleEvaluation(window: Day.startOfYear(today.year)...Day.endOfYear(today.year), used: 0, possible: 0, limit: rule.limit, state: .comfortable) // STUB: engine
    }
}
