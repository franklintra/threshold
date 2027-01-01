import Foundation
import ThresholdKit

/// The words for counts, shared by the widgets, VoiceOver and Siri.
enum Phrases {
    static func days(_ count: Int) -> String { String(localized: "\(count) days") }
    /// "112 days", or "112 to 115 days" when some days are still to check.
    static func days(_ tally: Tally) -> String {
        let most = tally.days + tally.possible
        return tally.possible > 0 ? String(localized: "\(tally.days) to \(most) days") : days(tally.days)
    }
    /// "Switzerland: 112 days"
    static func pair(_ name: String, _ value: String) -> String { String(localized: "\(name): \(value)") }

    /// The snapshot holds three years, so a longer stay has no exact number.
    static func streak(_ count: Int) -> String {
        count > 1_000 ? String(localized: "More than 1,000 days") : String(localized: "Day \(count)")
    }
    static func presence(_ overview: Overview) -> String? {
        guard let country = overview.country else { return nil }
        let place = [country.localizedName, overview.place].compactMap { $0 }.joined(separator: ", ")
        let sentence = String(localized: "You are here: \(place).")
        return [sentence, overview.streak.map(streak)].compactMap { $0 }.joined(separator: " ")
    }
}

extension Overview.Limit {
    private var isMet: Bool { rule.goal == .reach && evaluation.remaining == 0 }
    private var over: Int { rule.goal == .stayWithin ? max(0, evaluation.used - evaluation.limit) : 0 }

    /// The number in large type; `caption` says what it is.
    var figure: Int { isMet ? evaluation.used : over > 0 ? over : evaluation.remaining }
    var caption: String {
        if isMet { return String(localized: "Goal reached") }
        if over > 0 { return over == 1 ? String(localized: "day over") : String(localized: "days over") }
        if evaluation.remaining == 0 { return String(localized: "Limit reached") }
        let one = evaluation.remaining == 1
        if rule.goal == .reach { return one ? String(localized: "day to go") : String(localized: "days to go") }
        return one ? String(localized: "day left") : String(localized: "days left")
    }
    /// The number and its caption in one text: "71 days left".
    var summary: String {
        if isMet || (over == 0 && evaluation.remaining == 0) { return caption }
        if over > 0 { return String(localized: "\(over) days over") }
        let remaining = evaluation.remaining
        return rule.goal == .reach ? String(localized: "\(remaining) days to go") : String(localized: "\(remaining) days left")
    }
    /// For a narrow column, next to a limit that has its caption.
    var shortFigure: String { over > 0 ? "+\(over.formatted())" : evaluation.remaining.formatted() }

    /// "112 of 183", or "112 to 115 of 183" when some days are still to check.
    var count: String {
        let used = evaluation.used, most = used + evaluation.possible, limit = evaluation.limit
        return evaluation.possible > 0 ? String(localized: "\(used) to \(most) of \(limit)") : String(localized: "\(used) of \(limit)")
    }
    /// From 0 to 1, for a bar.
    var progress: Double { evaluation.limit > 0 ? min(1, Double(evaluation.used) / Double(evaluation.limit)) : 1 }
    var possibleProgress: Double { evaluation.limit > 0 ? min(1, Double(evaluation.used + evaluation.possible) / Double(evaluation.limit)) : 1 }

    /// A full sentence, for Siri and VoiceOver.
    var sentence: String {
        let name = rule.displayName
        if isMet { return String(localized: "\(name): you have reached your goal.") }
        if over > 0 {
            let days = Phrases.days(over)
            return String(localized: "\(name): you are \(days) over the limit.")
        }
        if evaluation.remaining == 0 { return String(localized: "\(name): you have reached the limit.") }
        let days = Phrases.days(evaluation.remaining)
        return rule.goal == .reach ? String(localized: "\(name): you need \(days) more.") : String(localized: "\(name): you have \(days) left.")
    }
    var spoken: String {
        let count = count
        return sentence + " " + String(localized: "Days counted: \(count).")
    }
}
