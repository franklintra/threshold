import Testing
@testable import ThresholdKit

@Suite struct CountryColorsTests {
    let codes = ["FR", "CH", "IT", "DE", "ES", "PT", "GB", "US", "NL", "BE", "AT", "SE", "NO", "DK", "FI"]
    /// Each country with its number of days, one after the other.
    func ledger(_ stays: [(String, Int)], from first: Day = date("2026-01-01")) -> Ledger {
        let days = stays.flatMap { Array(repeating: CountryCode($0.0), count: $0.1) }
        return Ledger(records: days.enumerated().map { DayRecord(day: first.advanced(by: $0.offset), status: .observed, countries: [$0.element]) })
    }

    @Test func theMostDaysTakeTheFirstColours() {
        let colors = CountryColors.main([:], for: ledger([("BE", 2), ("CH", 20), ("XZ", 90), ("FR", 30)]))
        #expect(colors == ["FR": 0, "CH": 1, "BE": 2])
        #expect(CountryColors.main([:], for: Ledger()).isEmpty)
    }
    @Test func aRankDoesNotMoveAColour() {
        let old = CountryColors.main([:], for: ledger([("FR", 30), ("CH", 20)]))
        #expect(CountryColors.main(old, for: ledger([("FR", 30), ("CH", 40), ("IT", 50)])) == ["FR": 0, "CH": 1, "IT": 2])
        #expect(CountryColors.main(SampleData.colors, for: SampleData.ledger) == SampleData.colors)
        // A correction taken back leaves the colours as they were.
        #expect(CountryColors.main(old, for: ledger([("FR", 30)])) == old)
    }
    @Test func aNewcomerTakesTheColourOfTheOneThatLeaves() {
        let days = codes.enumerated().map { ($0.element, 100 - $0.offset) }
        let old = CountryColors.main([:], for: ledger(days))
        #expect(old.count == 12 && Set(old.values) == Set(0..<12) && old["NO"] == nil)
        // Norway passes eleven countries at once, and Sweden, the last one, leaves.
        let new = CountryColors.main(old, for: ledger(days + [("NO", 50)]))
        #expect(new["NO"] == old["SE"] && new["SE"] == nil)
        #expect(new.filter { $0.key != "NO" } == old.filter { $0.key != "SE" })
    }
    /// Until now a colour was an index by first appearance, and the palette started again after twelve.
    @Test func theOldNumbersStartAgain() {
        let old = Dictionary(uniqueKeysWithValues: codes.reversed().enumerated().map { ($0.element, $0.offset) })
        let colors = CountryColors.main(old, for: ledger(codes.enumerated().map { ($0.element, 100 - $0.offset) }))
        #expect(colors == Dictionary(uniqueKeysWithValues: codes.prefix(12).enumerated().map { ($0.element, $0.offset) }))
        #expect(CountryColors.main(["FR": 3, "CH": 3], for: ledger([("FR", 2), ("CH", 1)])) == ["FR": 0, "CH": 1])
    }
    @Test func theOthersAvoidTheColoursOfTheirYear() {
        // 2024 holds the three countries of the first ranks and Denmark; the others fill the years after.
        let small = ledger([("FR", 200), ("CH", 100), ("IT", 60), ("DK", 1)], from: date("2024-01-01"))
        let rest = ledger([("XZ", 5)] + codes.dropFirst(3).filter { $0 != "DK" }.map { ($0, 50) }, from: small.last!.advanced(by: 1))
        let whole = Ledger(records: small.records + rest.records), main = CountryColors.main([:], for: whole), all = CountryColors.all(main, for: whole)
        #expect(main["DK"] == nil && all.count == codes.count)
        #expect(!["FR", "CH", "IT"].contains { all[$0] == all["DK"] })
        #expect(all.values.allSatisfy { (0..<12).contains($0) } && main.allSatisfy { all[$0.key] == $0.value })
    }
    @Test func aVisitedCountryTakesTheRarestColour() {
        let days = ledger([("FR", 30), ("CH", 20)]), main = CountryColors.main([:], for: days)
        #expect(CountryColors.all(main, for: days, visited: ["GR", "FR", "XZ", "AT"]) == ["FR": 0, "CH": 1, "AT": 2, "GR": 3])
    }
}
