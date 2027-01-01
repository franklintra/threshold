import ThresholdKit

extension AppModel {
    /// The countries the user knows: the present one, then those with the most days in the last two years.
    var familiarCountries: [CountryCode] {
        let tallies = ledger.tallies(in: today.advanced(by: -730)...today)
        let visited = tallies.filter { $0.value.days > 0 && $0.key != .internationalWaters }
            .sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }.map(\.key)
        guard let here = presence?.country, here != .internationalWaters else { return visited }
        return [here] + visited.filter { $0 != here }
    }

    /// The three presets most likely to matter: those of the present country, then of the others the user visits.
    var suggestedPresets: [RulePreset] {
        var found: [RulePreset] = []
        func add(_ presets: [RulePreset], most: Int) { found += presets.filter { !found.contains($0) }.prefix(most) }
        for (i, country) in familiarCountries.prefix(4).enumerated() {
            let all = RuleCatalog.presets.filter { $0.flagged == country }, limits = all.filter { $0.template.goal == .stayWithin }
            // Some countries, such as Monaco, only have a number of days to reach.
            let own = limits.isEmpty ? all : limits
            add(own, most: i == 0 ? 2 : 1)
            if i == 0, !own.contains(where: { $0.kind != .visa }) { add(RuleCatalog.presets.filter(\.needsCountry), most: 1) }
            if RuleCatalog.schengen.contains(country) { add([RuleCatalog.preset("schengen-90-180")].compactMap(\.self), most: 1) }
        }
        add(["schengen-90-180", "generic-183", "uk-183", "us-substantial-presence"].compactMap { RuleCatalog.preset($0) }.filter { !$0.needsCountry || !familiarCountries.isEmpty }, most: 3)
        return Array(found.prefix(3))
    }

    /// True when the same law is already followed for the same country.
    func follows(_ preset: RulePreset, for country: CountryCode?) -> Bool {
        rules.contains { $0.presetID == preset.id && (!preset.needsCountry || $0.countries == [country].compactMap(\.self)) }
    }
}
