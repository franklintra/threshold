import AppIntents
import SwiftUI
import ThresholdKit

enum CountError: Error, CustomLocalizedStringResourceConvertible {
    case noHistory, noLimit
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noHistory: LocalizedStringResource("Open Threshold once, then try again.")
        case .noLimit: LocalizedStringResource("You have no limit yet. Add one in Threshold.")
        }
    }
}

struct DaysInCountryIntent: AppIntent {
    static let title: LocalizedStringResource = "Days in a country"
    static let description = IntentDescription("Counts your days in a country over a period.")
    static var parameterSummary: some ParameterSummary { Summary("Count the days in \(\.$country), \(\.$period)") }

    @Parameter(title: "Country") var country: CountryEntity
    @Parameter(title: "Period", default: .thisYear) var period: CountPeriod

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog & ShowsSnippetView {
        guard let overview = Overview.current() else { throw CountError.noHistory }
        let code = country.country, range = period.range(on: overview.today)
        let tally = overview.ledger.tallies(in: range)[code] ?? Tally()
        var sentence = period.sentence(code.localizedName, Phrases.days(tally.days))
        if tally.unchecked > 0 { sentence += " " + String(localized: "\(tally.unchecked) of them are to check.") }
        return .result(value: tally.days, dialog: IntentDialog("\(sentence)")) {
            CountSnippet(figure: tally.days, sentence: sentence, overview: overview, range: range, countries: [code])
        }
    }
}

struct DaysLeftIntent: AppIntent {
    static let title: LocalizedStringResource = "Days left"
    static let isDiscoverable = false // With the limits: see `Features`.
    static let description = IntentDescription("Says how many days you have left before a limit. The number is negative when you are over it.")
    static var parameterSummary: some ParameterSummary { Summary("Days left for \(\.$limit)") }

    /// Without it, the limit that Home shows in large type.
    @Parameter(title: "Limit") var limit: LimitEntity?

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog & ShowsSnippetView {
        guard let overview = Overview.current() else { throw CountError.noHistory }
        guard let chosen = overview.limits.chosen(limit) else { throw CountError.noLimit }
        let evaluation = chosen.evaluation, sentence = chosen.sentence
        let left = chosen.rule.goal == .reach ? evaluation.remaining : evaluation.limit - evaluation.used
        // A limit can start tomorrow: it was made today, and the phone has flown west since.
        let range = min(overview.today, max(evaluation.window.lowerBound, overview.today.advanced(by: -364)))...overview.today
        return .result(value: left, dialog: IntentDialog("\(sentence)")) {
            CountSnippet(figure: chosen.figure, sentence: sentence, overview: overview, range: range, countries: Set(chosen.rule.countries))
        }
    }
}

struct WhereWasIIntent: AppIntent {
    static let title: LocalizedStringResource = "Where was I"
    static let description = IntentDescription("Gives the country or countries where you were on a date.")
    static var parameterSummary: some ParameterSummary { Summary("Where was I on \(\.$date)") }
    /// A past day says more than a count, so a locked phone does not answer.
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Date", kind: .date) var date: Date

    func perform() async throws -> some IntentResult & ReturnsValue<[CountryEntity]> & ProvidesDialog {
        guard let overview = Overview.current() else { throw CountError.noHistory }
        let record = overview.ledger[Day(date, in: .current)]
        let sentence = Self.sentence(for: record, in: overview.ledger)
        return .result(value: record.countries.map(CountryEntity.init), dialog: IntentDialog("\(sentence)"))
    }

    static func sentence(for record: DayRecord, in ledger: Ledger) -> String {
        let date = record.day.formatted(.init().day().month(.wide).year())
        func names(_ countries: [CountryCode], _ type: ListFormatStyle<StringStyle, [String]>.ListType) -> String {
            countries.map(\.localizedName).formatted(.list(type: type))
        }
        if record.counts {
            if record.isToCheck {
                let countries = names(record.countries, .and)
                return String(localized: "On \(date): most likely \(countries), to check.")
            }
            let countries = names(record.countries, .and), likely = names(record.assumed, .and)
            return record.assumed.isEmpty ? String(localized: "On \(date): \(countries).") : String(localized: "On \(date): \(countries). No proof for \(likely), only a journey.")
        }
        if record.status == .unresolved, !record.candidates.isEmpty {
            let countries = names(record.candidates, .or)
            return String(localized: "On \(date): to check, perhaps \(countries).")
        }
        // The snapshot holds three years: an older day may exist in the app.
        if let first = ledger.first, record.day < first {
            let start = first.formatted(.init().day().month(.wide).year())
            return String(localized: "This action goes back to \(start). For an older day, open Threshold.")
        }
        return String(localized: "Threshold knows no country for this date: \(date).")
    }
}

/// The answer in one look: the number, the sentence, and the days that count in the mosaic.
struct CountSnippet: View {
    var figure: Int
    var sentence: String
    var overview: Overview
    var range: ClosedRange<Day>
    var countries: Set<CountryCode>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(figure, format: .number)
                .font(.system(size: 52, weight: .bold)).monospacedDigit()
                .foregroundStyle(Palette.ink)
                .accessibilityHidden(true)
            Text(verbatim: sentence).font(.subheadline).foregroundStyle(Palette.secondary)
            Mosaic(ledger: overview.ledger, range: range, colors: overview.colors, columns: 31, spacing: 2, today: overview.today, highlighted: countries)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}
