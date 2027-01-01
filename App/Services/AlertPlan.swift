import Foundation
import ThresholdKit

/// One alert on the day a limit gets that near, if the user stays where they are.
struct PlannedAlert: Hashable, Sendable {
    var rule: Rule
    var daysLeft: Int
    var day: Day
    /// The same rule and the same alert keep their identifier, so a new plan replaces the old one.
    var id: String { "limit.\(rule.id.uuidString).\(daysLeft)" }
}

enum AlertPlan {
    /// iOS keeps 64 pending notifications for each app and drops the others without a word.
    static let most = 30
    static let hour = 10

    typealias Evaluate = (Rule, Ledger, Day) -> RuleEvaluation

    /// `country`: where the user is. A rule about other countries does not get nearer while they stay here.
    static func plan(rules: [Rule], ledger: Ledger, country: CountryCode?, today: Day,
                     evaluate: Evaluate = { RuleEngine.evaluate($0, in: $1, on: $2) }) -> [PlannedAlert] {
        guard let country else { return [] }
        let alerts = rules.filter { $0.countries.contains(country) }.flatMap { rule in
            Set(rule.alerts).compactMap { left in
                day(of: rule, daysLeft: left, ledger: ledger, today: today, evaluate: evaluate).map { PlannedAlert(rule: rule, daysLeft: left, day: $0) }
            }
        }
        return Array(alerts.sorted { ($0.day, $0.id) < ($1.day, $1.id) }.prefix(most))
    }

    /// The first day with at most `left` days left, today or later. nil when that day is past or does not come.
    static func day(of rule: Rule, daysLeft left: Int, ledger: Ledger, today: Day, evaluate: Evaluate) -> Day? {
        let target = rule.limit - left
        guard left >= 0, target > 0 else { return nil }
        // The engine already simulates a stay: ask it about a rule with a lower limit. `target` days are used on the day a goal of
        // `target` is reached, or on the first day over a limit of `target - 1`.
        var nearer = rule
        nearer.limit = rule.goal == .reach ? target : target - 1
        let now = evaluate(nearer, ledger, today), isPast: RuleEvaluation.State = rule.goal == .reach ? .reached : .exceeded
        if now.state == isPast {
            let yesterday = Ledger(records: Array(ledger.records.prefix { $0.day < today }))
            return evaluate(nearer, yesterday, today.advanced(by: -1)).state == isPast ? nil : today
        }
        return rule.goal == .reach ? now.horizon : now.horizon?.advanced(by: 1)
    }

    enum Delivery: Hashable, Sendable { case at(Day), now, done }
    /// `planned`: the day this alert had in the plan before. After 10:00, an alert that was already planned for today has fired.
    static func delivery(of alert: PlannedAlert, planned: Day?, today: Day, hourNow: Int) -> Delivery {
        if alert.day > today || hourNow < hour { return .at(alert.day) }
        return planned == today ? .done : .now
    }

    /// The rule to name when a border is crossed: the pinned one, else the one with the fewest days left.
    static func rule(for country: CountryCode, among all: [(rule: Rule, evaluation: RuleEvaluation)]) -> (rule: Rule, evaluation: RuleEvaluation)? {
        let mine = all.filter { $0.rule.countries.contains(country) }
        return mine.first { $0.rule.isPinned } ?? mine.filter { $0.rule.goal == .stayWithin }.min { $0.evaluation.remaining < $1.evaluation.remaining } ?? mine.first
    }
}
