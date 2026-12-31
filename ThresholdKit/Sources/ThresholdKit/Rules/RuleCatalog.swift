import Foundation

/// A rule the app knows, with its official source. The texts are English keys: the app localizes them (Strings/rules.json).
public struct RulePreset: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable { case tax, visa, residence }
    public var id: String
    public var kind: Kind
    /// The country or countries the preset is listed under.
    public var flagged: CountryCode
    public var name: String
    /// Two sentences at most: what the law counts, and what else it looks at besides days.
    public var summary: String
    public var source: URL
    /// The date on which the source was read.
    public var checked: Day
    public var template: Rule
    public init(id: String, kind: Kind, flagged: CountryCode, name: String, summary: String, source: URL, checked: Day, template: Rule) {
        self.id = id; self.kind = kind; self.flagged = flagged; self.name = name; self.summary = summary
        self.source = source; self.checked = checked; self.template = template
    }
}

public enum RuleCatalog {
    /// The countries of the Schengen area.
    public static let schengen: [CountryCode] = [] // STUB: engine
    public static let presets: [RulePreset] = [] // STUB: engine
    public static func preset(_ id: String?) -> RulePreset? { presets.first { $0.id == id } }
    /// The plain 183-day calendar-year rule for any country.
    public static func generic183(_ country: CountryCode) -> Rule {
        Rule(presetID: "generic-183", countries: [country], window: .year(startMonth: 1, startDay: 1), limit: 183)
    }
}
