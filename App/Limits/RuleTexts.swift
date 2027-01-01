import SwiftUI
import ThresholdKit

extension RulePreset {
    var title: String { String(localized: String.LocalizationValue(name)) }
    var text: String { String(localized: String.LocalizationValue(summary)) }
    /// True for the plain 183 days, where the user chooses the country.
    var needsCountry: Bool { template.countries.isEmpty }

    /// A new rule from the preset. The template has one id for the whole life of the app, so each rule needs its own.
    func rule(for country: CountryCode?) -> Rule {
        var rule = template
        rule.id = UUID()
        if needsCountry, let country {
            rule.countries = [country]
            rule.name = Self.genericName(country)
        }
        return rule
    }
    /// The plain preset does not name its country, so the rule does.
    static func genericName(_ country: CountryCode) -> String { String(localized: "\(country.localizedName), 183 days") }
}

extension Rule {
    /// What a list shows before the name. A large group has one flag when it has one, else the first three.
    var flags: String {
        if countries.count > 3, Set(countries) == Set(RuleCatalog.schengen) { return RuleCatalog.europe.flag }
        return countries.prefix(3).map(\.flag).joined(separator: " ")
    }
    /// A group of countries has no colour of its own.
    @MainActor func color(in model: AppModel) -> Color { countries.count == 1 ? model.color(countries[0]) : Palette.ink }

    /// Not the law of the preset any more once one of these changes.
    func follows(_ preset: RulePreset) -> Bool {
        let law = preset.template
        return window == law.window && limit == law.limit && goal == law.goal && counting == law.counting
            && (preset.needsCountry ? countries.count == 1 : Set(countries) == Set(law.countries))
    }

    var windowText: String {
        switch window {
        case .year(1, 1): String(localized: "Calendar year")
        case .year(let month, let day): String(localized: "Year from \(Day(2024, month, day).formatted())")
        case .rolling(let days): String(localized: "Last \(days) days")
        case .rollingMonths(let count): String(localized: "Last \(count) months")
        case .since(let day): String(localized: "Since \(day.formatted(.init().day().month(.wide).year()))")
        case .substantialPresence: String(localized: "This year, a third of last year and a sixth of the year before")
        }
    }
    var countingText: String {
        switch counting {
        case .anyPart: String(localized: "Any part of a day")
        case .midnight: String(localized: "Where you are at midnight")
        }
    }
    var limitText: String {
        switch goal {
        case .stayWithin: String(localized: "At most \(limit) days")
        case .reach: String(localized: "At least \(limit) days")
        }
    }
}

/// The sentences about a rule: the number, the count, and what comes next.
struct RuleOutlook {
    var rule: Rule
    var evaluation: RuleEvaluation
    var today: Day
    /// The user is in one of the countries now.
    var isThere: Bool
    /// Days in a row that leave the window from `nextFreedDay` on.
    var freed = 0
    /// Of the days used, those that are inferred.
    var inferred = 0

    @MainActor init(_ rule: Rule, _ evaluation: RuleEvaluation, in model: AppModel) {
        self.rule = rule; self.evaluation = evaluation; today = model.today
        isThere = model.presence.map { rule.countries.contains($0.country) } ?? false
        let records = model.ledger.records(in: evaluation.window).filter { $0.day <= model.today }
        if evaluation.nextFreedDay != nil { freed = records.drop { !rule.counts($0) }.prefix { rule.counts($0) }.count }
        // The weights of the US test only matter for its first year; a day of this year is a whole day.
        let whole = rule.window == .substantialPresence ? Day.startOfYear(today.year) : evaluation.window.lowerBound
        inferred = min(evaluation.used, records.count { $0.day >= whole && rule.countsAsInferred($0) })
    }

    var isReached: Bool { rule.goal == .reach && evaluation.used >= evaluation.limit }
    var isOver: Bool { rule.goal == .stayWithin && evaluation.state == .exceeded }

    /// A whole sentence that starts with its number.
    var headline: String {
        let e = evaluation
        if isReached { return String(localized: "\(e.used) days, goal reached") }
        if rule.goal == .reach { return String(localized: "\(e.remaining) days still to go") }
        if isOver { return String(localized: "\(e.used - e.limit) days over the limit") }
        return String(localized: "\(e.remaining) days left")
    }
    var count: String {
        let e = evaluation
        return e.unchecked > 0 ? String(localized: "\(e.used) of \(e.limit), \(e.unchecked) to check") : String(localized: "\(e.used) of \(e.limit)")
    }
    /// How far the days to check can move the count. nil when they cannot.
    var spread: String? {
        let e = evaluation
        guard e.unchecked + e.possible > 0 else { return nil }
        return String(localized: "They count for the most likely country. Depending on your answers, the count goes from \(e.used - e.unchecked) to \(e.used + e.possible).")
    }

    /// The one line of the list.
    var next: String? { isOver || (evaluation.remaining == 0 && rule.goal == .stayWithin) ? comingBack ?? staying : staying }

    /// What an unbroken stay from today gives.
    var staying: String? {
        let horizon = evaluation.horizon
        if rule.goal == .reach {
            guard !isReached, let horizon else { return nil }
            return isThere ? String(localized: "You reach it on \(date(horizon)) if you stay.")
                : String(localized: "If you arrive today and stay, you reach it on \(date(horizon)).")
        }
        if isOver { return nil }
        guard let horizon else {
            return evaluation.remaining == 0 ? String(localized: "One more day goes over the limit.") : String(localized: "You can stay for the next two years.")
        }
        if horizon <= today { return String(localized: "Today is the last day you can stay.") }
        return isThere ? String(localized: "You can stay until \(date(horizon)).") : String(localized: "If you arrive today, you can stay until \(date(horizon)).")
    }

    /// When the count goes down.
    var comingBack: String? {
        guard rule.goal == .stayWithin, evaluation.used > 0 else { return nil }
        switch rule.window {
        case .rolling, .rollingMonths:
            guard freed > 0, let day = evaluation.nextFreedDay else { return nil }
            return String(localized: "\(freed) days come back from \(date(day)).")
        case .year: return String(localized: "The count starts again on \(date(evaluation.window.upperBound.advanced(by: 1))).")
        case .substantialPresence: return String(localized: "Past days weigh less from \(date(.startOfYear(today.year + 1))).")
        case .since: return nil
        }
    }

    func date(_ day: Day) -> String { day.dated(from: today).unbroken }
}

extension Day {
    /// With the year only when it is not the present one.
    func dated(from today: Day) -> String {
        year == today.year ? formatted() : formatted(.init().day().month(.wide).year())
    }
}
