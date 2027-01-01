import ThresholdKit

extension Rule {
    /// True when this day adds one to the count of the rule.
    func counts(_ record: DayRecord) -> Bool {
        switch counting {
        case .anyPart: record.countries.contains { $0 != .internationalWaters && countries.contains($0) }
        case .midnight: record.countries.last.map { $0 != .internationalWaters && countries.contains($0) } ?? false
        }
    }
    /// True when it counts, and only a short gap or a journey says so.
    func countsAsInferred(_ record: DayRecord) -> Bool {
        var proven = record
        proven.countries = record.countries.filter { !record.isInferred(in: $0) }
        return record.status != .unresolved && counts(record) && !counts(proven)
    }
}

/// The count of a rule on any day, past or planned. `RuleEngine` gives the numbers of today; this gives the curve of the chart and the
/// answers of the planner, with the same windows. It works on a copy, so a plan never reaches the real days.
struct RuleTimeline {
    let rule: Rule
    private let start: Day
    /// At index i: the days that count from `start` to the day before `start + i`.
    private var counted = [0]

    /// `planned`: days to come, spent in a country of the rule. The other days after the ledger are spent elsewhere.
    init(rule: Rule, ledger: Ledger, planned: ClosedRange<Day>? = nil, through end: Day) {
        self.rule = rule
        start = min(ledger.first ?? end, planned?.lowerBound ?? end, end)
        counted.reserveCapacity(start.distance(to: end) + 2)
        for number in start.number...end.number {
            let day = Day(number: number)
            let isIn = planned?.contains(day) == true || rule.counts(ledger[day])
            counted.append(counted[counted.count - 1] + (isIn ? 1 : 0))
        }
    }

    func used(on day: Day) -> Int {
        switch rule.window {
        case .year(let month, let dayOfMonth):
            let year = Day(day.year, month, dayOfMonth) <= day ? day.year : day.year - 1
            return days(Day(year, month, dayOfMonth), day)
        case .rolling(let days): return self.days(day.advanced(by: 1 - max(1, days)), day)
        case .rollingMonths(let count): return days(day.adding(months: -max(1, count)).advanced(by: 1), day)
        case .since(let first): return days(first, day)
        case .substantialPresence:
            let sixths = zip(0..., [6, 2, 1]).map { ago, weight in
                weight * days(.startOfYear(day.year - ago), min(day, .endOfYear(day.year - ago)))
            }
            return sixths.reduce(0, +) / 6
        }
    }

    /// The first day of `range` on which the count is over the limit.
    func firstDayOver(in range: ClosedRange<Day>) -> Day? { range.first { used(on: $0) > rule.limit } }
    /// The first day of `range` on which the count is at the limit.
    func firstDayReached(in range: ClosedRange<Day>) -> Day? { range.first { used(on: $0) >= rule.limit } }

    private func days(_ first: Day, _ last: Day) -> Int {
        func total(before day: Day) -> Int { counted[min(counted.count - 1, max(0, start.distance(to: day)))] }
        return first <= last ? total(before: last.advanced(by: 1)) - total(before: first) : 0
    }
}
