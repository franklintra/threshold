import SwiftUI
import ThresholdKit

/// The number in large type, and the words under it. The words come from one whole sentence ("71 days left in Switzerland"), so each
/// language keeps its own grammar and VoiceOver reads it as it is; the number is then taken off its front.
struct Headline: Equatable {
    var number: Int
    var sentence: String
    var details: [String] = []
    var rule: UUID?

    /// The sentence without the number it starts with.
    var words: String { String(sentence.drop { !$0.isLetter }) }

    @MainActor static func make(_ model: AppModel, year: Int) -> Headline? {
        guard year == model.today.year else { return topCountry(model, year: year) }
        if let status = model.headline { return rule(status, model) }
        guard let presence = model.presence else { return topCountry(model, year: year) }
        let days = model.ledger.tallies(in: Day.startOfYear(year)...model.today)[presence.country]?.days ?? 0
        return Headline(number: presence.streak, sentence: String(localized: "\(presence.streak) days in a row \(presence.country.located)"),
                        details: days > 0 ? [String(localized: "\(days) days since 1 January.")] : [])
    }

    @MainActor private static func rule(_ status: AppModel.RuleStatus, _ model: AppModel) -> Headline {
        let rule = status.rule, e = status.evaluation
        let place = rule.countries.count == 1 ? rule.countries[0].located : nil
        var result = Headline(number: e.remaining, sentence: "", rule: rule.id)
        switch (rule.goal, e.state) {
        case (.reach, _) where e.used >= e.limit:
            result.number = e.used
            result.sentence = place.map { String(localized: "\(e.used) days \($0), goal reached") } ?? String(localized: "\(e.used) days, goal reached")
        case (.reach, _):
            result.sentence = place.map { String(localized: "\(e.remaining) days to go \($0)") } ?? String(localized: "\(e.remaining) days to go")
        case (.stayWithin, .exceeded):
            let over = e.used - e.limit
            result.number = over
            result.sentence = place.map { String(localized: "\(over) days over the limit \($0)") } ?? String(localized: "\(over) days over the limit")
        case (.stayWithin, _):
            result.sentence = place.map { String(localized: "\(e.remaining) days left \($0)") } ?? String(localized: "\(e.remaining) days left")
        }
        if place == nil { result.details.append("\(rule.displayName).") }
        result.details.append(e.unchecked > 0 ? String(localized: "\(e.used) of \(e.limit), \(e.unchecked) to check.") : String(localized: "\(e.used) of \(e.limit)."))
        if let line = presenceLine(model) { result.details.append(line) }
        return result
    }

    /// Names the town only when the whole stay was there: the streak counts the country.
    @MainActor private static func presenceLine(_ model: AppModel) -> String? {
        guard let presence = model.presence else { return nil }
        let start = model.today.advanced(by: 1 - presence.streak)
        let towns = Set(model.archive.sightings.lazy.filter { $0.day >= start && $0.country == presence.country }.compactMap(\.place))
        if let place = presence.place, towns.isSubset(of: [place]) { return String(localized: "In \(place) for \(presence.streak) days.") }
        return String(localized: "\(presence.streak) days in a row \(presence.country.located).")
    }

    @MainActor private static func topCountry(_ model: AppModel, year: Int) -> Headline? {
        let tallies = model.ledger.tallies(in: Day.startOfYear(year)...Day.endOfYear(year))
        guard let top = tallies.max(by: { ($0.value.days, $1.key) < ($1.value.days, $0.key) }), top.value.days > 0 else { return nil }
        return Headline(number: top.value.days, sentence: String(localized: "\(top.value.days) days \(top.key.located)"),
                        details: [String(localized: "The country where you spent the most days in \(String(year)).")])
    }
}

struct HeadlineView: View {
    var headline: Headline
    /// Grows with Dynamic Type, then shrinks to the width: a long number is never cut.
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 92

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline.number, format: .number)
                .font(.system(size: size, weight: .bold))
                .monospacedDigit()
                .tracking(-size * 0.03)
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .contentTransition(.numericText(value: Double(headline.number)))
                // The line box of a font this large leaves empty bands above and below the digits.
                .padding(.vertical, -size * 0.09)
            Text(headline.words)
                .font(.title3.weight(.semibold))
                .contentTransition(.opacity)
            Text(headline.details.joined(separator: " "))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Palette.secondary)
                .contentTransition(.numericText())
                .padding(.top, 4)
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: headline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(headline.sentence))
        .accessibilityValue(Text(headline.details.joined(separator: " ")))
    }
}
