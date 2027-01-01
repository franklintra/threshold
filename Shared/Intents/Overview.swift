import Foundation
import ThresholdKit

/// What the widgets and the Shortcuts actions know at a date: the snapshot of the app, counted again for that day.
struct Overview: Sendable {
    struct Limit: Identifiable, Hashable, Sendable {
        var rule: Rule
        var evaluation: RuleEvaluation
        var id: UUID { rule.id }
    }

    var today: Day
    var ledger: Ledger
    var rules: [Rule]
    var colors: [String: Int]
    var country: CountryCode?
    var place: String?

    init(today: Day, ledger: Ledger, rules: [Rule], colors: [String: Int], country: CountryCode?, place: String?) {
        self.today = today; self.ledger = ledger; self.rules = rules; self.colors = colors; self.country = country; self.place = place
    }

    init(_ snapshot: Snapshot, today: Day) {
        // As in the app: what the user says about today wins, and a guess after two weeks without evidence does not say where someone is.
        let ledger = snapshot.ledger(through: today), country = ledger[today].status == .unresolved ? nil : ledger[today].countries.last
        self.init(today: today, ledger: ledger, rules: snapshot.rules, colors: snapshot.colors, country: country,
                  place: country == snapshot.currentCountry ? snapshot.currentPlace : nil)
    }

    /// nil until the app has written a history.
    static func stored() -> Snapshot? { SnapshotStore.read().flatMap { $0.runs.isEmpty ? nil : $0 } }
    static func current() -> Overview? { stored().map { Overview($0, today: .today()) } }

    static let sample = Overview(today: SampleData.today, ledger: SampleData.ledger, rules: SampleData.rules, colors: SampleData.colors,
                                 country: CountryCode("CH"), place: "Zürich")

    /// In the order of the app. Each read counts again, so keep the result.
    var limits: [Limit] { rules.map { Limit(rule: $0, evaluation: RuleEngine.evaluate($0, in: ledger, on: today)) } }

    /// Consecutive days in the present country, today included. nil when today is somewhere else or not known.
    var streak: Int? {
        guard let country else { return nil }
        var day = today
        while ledger[day].countries.contains(country) { day = day.advanced(by: -1) }
        return day == today ? nil : day.distance(to: today)
    }

    /// Countries of the range with their days, the longest first. The order is stable, so that a widget does not swap two shades.
    func countries(in range: ClosedRange<Day>) -> [(country: CountryCode, days: Int)] {
        ledger.tallies(in: range).filter { $0.value.days > 0 }.map { ($0.key, $0.value.days) }
            .sorted { ($1.days, $0.country) < ($0.days, $1.country) }
    }
}

extension [Overview.Limit] {
    /// The same choice as Home: the pinned one, else the one with the fewest days left.
    var headline: Overview.Limit? {
        first { $0.rule.isPinned } ?? filter { $0.rule.goal == .stayWithin }.min { $0.evaluation.remaining < $1.evaluation.remaining } ?? first
    }
    /// The limit chosen in a widget or a shortcut; the headline one when nothing is chosen or the limit is gone.
    func chosen(_ entity: LimitEntity?) -> Overview.Limit? { first { $0.id.uuidString == entity?.id } ?? headline }
}
