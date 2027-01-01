import SwiftUI
import ThresholdKit

extension Day {
    /// Formats the civil date itself. Always use this: `Date.formatted` would shift it with the phone's time zone.
    func formatted(_ style: Date.FormatStyle = .init().day().month(.wide)) -> String {
        var style = style
        style.timeZone = .gmt
        let text = noonUTC.formatted(style)
        // French writes "1er mai"; the system writes "1 mai".
        guard dayOfMonth == 1, Bundle.main.preferredLocalizations.first?.hasPrefix("fr") == true else { return text }
        return text.replacing(/(^|\s)1(?=\s\p{L})/) { "\($0.output.1)1er" }
    }
}

extension String {
    /// Keeps a short date on one line: "4 May" must not end a line with its number.
    var unbroken: String { replacing(" ", with: "\u{A0}") }
}

extension CountryCode {
    var localizedName: String { self == .internationalWaters ? String(localized: "International waters") : name() }
}

extension Rule {
    /// The user's name for the rule, or the preset's, or the countries.
    var displayName: String {
        if !name.isEmpty { return name }
        if let preset = RuleCatalog.preset(presetID) { return String(localized: String.LocalizationValue(preset.name)) }
        return countries.map(\.localizedName).formatted(.list(type: .and, width: .narrow))
    }
}
