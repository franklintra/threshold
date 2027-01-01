/// The colour of each country: an index in the palette, whose clearest hues come first.
public enum CountryColors {
    /// How many colours the palette has.
    public static let count = 12

    /// The colours of the twelve countries with the most days, all different. `old` is what this gave before: a country keeps its colour as
    /// long as it is one of the twelve, and one that joins them takes the colour of the one that leaves.
    public static func main(_ old: [String: Int], for ledger: Ledger) -> [String: Int] {
        // Older versions gave a number to every country, by first appearance, so that two of them could share a colour.
        let isValid = old.values.allSatisfy((0..<count).contains) && Set(old.values).count == old.count
        var days: [CountryCode: Int] = isValid ? Dictionary(uniqueKeysWithValues: old.keys.map { (CountryCode($0), 0) }) : [:]
        for record in ledger.records { for country in record.countries where country != .internationalWaters { days[country, default: 0] += 1 } }
        let first = ranked(days).prefix(count)
        var colors = isValid ? old.filter { first.contains(CountryCode($0.key)) } : [:]
        var free = (0..<count).filter { !colors.values.contains($0) }[...]
        for country in first where colors[country.rawValue] == nil { colors[country.rawValue] = free.popFirst() }
        return colors
    }

    /// The colours of every country of the ledger. The ones after the first twelve take the colour that the countries of the same years use
    /// the least. The `visited` ones without a day come last, each with the colour that the fewest countries have.
    public static func all(_ main: [String: Int], for ledger: Ledger, visited: [CountryCode] = []) -> [String: Int] {
        var days: [CountryCode: Int] = [:], years: [CountryCode: Set<Int>] = [:], year = 0, end: Day?
        for record in ledger.records {
            if end.map({ record.day > $0 }) ?? true { year = record.day.year; end = .endOfYear(year) }
            for country in record.countries + record.alternatives where country != .internationalWaters {
                days[country, default: 0] += 1
                years[country, default: []].insert(year)
            }
        }
        var colors = main
        for country in ranked(days) where colors[country.rawValue] == nil {
            var uses = [Int](repeating: 0, count: count)
            for (code, color) in colors { uses[color] += years[CountryCode(code)]?.intersection(years[country]!).count ?? 0 }
            colors[country.rawValue] = uses.firstIndex(of: uses.min()!)
        }
        for country in visited.sorted() where country != .internationalWaters && colors[country.rawValue] == nil {
            var uses = [Int](repeating: 0, count: count)
            for color in colors.values { uses[color] += 1 }
            colors[country.rawValue] = uses.firstIndex(of: uses.min()!)
        }
        return colors
    }

    /// The most days first.
    private static func ranked(_ days: [CountryCode: Int]) -> [CountryCode] { days.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key) }
}
