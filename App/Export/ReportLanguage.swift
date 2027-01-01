import Foundation
import ThresholdKit

/// The language of a file, which can differ from the language of the app: a report goes to someone else.
struct ReportLanguage: Sendable {
    enum Code: String, CaseIterable, Identifiable, Sendable {
        case en, fr
        var id: Self { self }
        var name: String { self == .en ? "English" : "Français" }
        static var ofTheApp: Code { Bundle.main.preferredLocalizations.first?.hasPrefix("fr") == true ? .fr : .en }
    }
    let code: Code
    let locale: Locale
    private let bundle: Bundle

    init(_ code: Code, region: Locale.Region? = Locale.current.region, resources: Bundle = .main) {
        self.code = code
        locale = Locale(identifier: region.map { "\(code.rawValue)_\($0.identifier)" } ?? code.rawValue)
        // The folder of the language itself: with the bundle of the app, the lookup follows the language of the phone.
        bundle = resources.url(forResource: code.rawValue, withExtension: "lproj").flatMap { Bundle(url: $0) } ?? resources
    }

    func text(localized key: String.LocalizationValue) -> String { String(localized: key, bundle: bundle, locale: locale) }
    func days(_ count: Int) -> String { text(localized: "\(count) days") }
    func name(_ country: CountryCode) -> String {
        country == .internationalWaters ? text(localized: "International waters") : country.name(in: locale)
    }
    func names(_ countries: [CountryCode], or: Bool = false) -> String {
        countries.map(name).formatted(.list(type: or ? .or : .and).locale(locale))
    }
    func date(_ day: Day, _ style: Date.FormatStyle = .init().day().month(.wide).year()) -> String {
        var style = style.locale(locale)
        style.timeZone = .gmt
        return first(day.noonUTC.formatted(style))
    }
    func period(_ range: ClosedRange<Day>) -> String {
        guard range.lowerBound < range.upperBound else { return date(range.lowerBound) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: .gmt).day().month(.wide).year()
        return first((range.lowerBound.noonUTC..<range.upperBound.noonUTC).formatted(style))
    }
    /// "1er mai – 3 juin", where the system writes "1 mai–3 juin".
    private func first(_ date: String) -> String {
        let spaced = date.replacing(/\s*–\s*/, with: " – ")
        return code == .fr ? spaced.replacing(/(^|\s)1(?=\s\p{L})/) { "\($0.output.1)1er" } : spaced
    }

    /// How a day is known, with the countries a day to check may have been in.
    func source(_ line: PresenceReport.DayLine) -> String {
        // A country that no proof gives, or that only a photo gives, must not pass for one that was seen.
        var source = basis(line)
        if !line.journey.isEmpty { source += "; " + text(localized: "inferred from the journey: \(names(line.journey))") }
        if line.basis != .toCheck, !line.alternatives.isEmpty { source += "; " + text(localized: "to check: a lone photo, \(names(line.alternatives))") }
        return source
    }
    private func basis(_ line: PresenceReport.DayLine) -> String {
        switch line.basis {
        case .location: text(localized: "Phone location")
        case .photo: text(localized: "Photo")
        case .locationAndPhoto: text(localized: "Phone location and photo")
        case .manual: text(localized: "Set by hand")
        case .inferred: text(localized: "Inferred between two dates")
        case .continued: text(localized: "Inferred since the last proof")
        case .toCheck:
            if !line.record.counts {
                if line.alternatives.isEmpty { text(localized: "To check") } else { text(localized: "To check: may be \(names(line.alternatives, or: true))") }
            } else if line.alternatives.isEmpty {
                text(localized: "To check: most likely country")
            } else {
                text(localized: "To check: most likely country, or \(names(line.alternatives, or: true))")
            }
        }
    }

    var sheetWords: SheetFile.Words {
        SheetFile.Words(
            dayTitles: [text(localized: "Date"), text(localized: "Country codes"), text(localized: "Status code"), text(localized: "Countries"), text(localized: "Source"), text(localized: "Note")],
            stayTitles: [text(localized: "Country code"), text(localized: "Country"), text(localized: "First day"), text(localized: "Last day"), text(localized: "Days"),
                         text(localized: "Seen"), text(localized: "Inferred"), text(localized: "To check"), text(localized: "By hand")],
            countryName: name, source: source)
    }
}
