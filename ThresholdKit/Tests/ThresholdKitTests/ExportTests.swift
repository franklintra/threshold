import Foundation
import Testing
@testable import ThresholdKit

@Suite struct ExportTests {
    func read(_ text: String) throws -> [Day: [CountryCode]] {
        Dictionary(uniqueKeysWithValues: try Export.overrides(fromCSV: text).map { ($0.day, $0.countries) })
    }

    @Test func writesOneLinePerDay() {
        var archive = Archive()
        archive.sightings = [Make.seen(date("2026-05-01"), "CH", .photo), Make.seen(date("2026-05-01"), "CH", at: 13), Make.seen(date("2026-05-03"), "FR", .visit)]
        archive.overrides = [DayOverride(day: date("2026-05-04"), countries: ["FR", "CH"], note: "Train, \"late\"\nthen home")]
        let ledger = LedgerBuilder.build(sightings: archive.sightings, overrides: archive.overrides, through: date("2026-05-05"))
        #expect(Export.daysCSV(ledger: ledger, archive: archive) == """
            date,countries,status,sources,note
            2026-05-01,CH,observed,live+photo,
            2026-05-02,CH+FR,unresolved,,
            2026-05-03,FR,observed,visit,
            2026-05-04,FR+CH,manual,,"Train, ""late""
            then home"
            2026-05-05,CH,inferred,,

            """)
        #expect(Export.daysCSV(ledger: ledger, archive: archive, range: date("2026-05-05")...date("2026-12-31")) == "date,countries,status,sources,note\n2026-05-05,CH,inferred,,\n")
        #expect(Export.daysCSV(ledger: Ledger(), archive: Archive()) == "date,countries,status,sources,note\n")
    }
    @Test func readsItsOwnFile() throws {
        var archive = Archive()
        archive.overrides = [DayOverride(day: date("2026-05-01"), countries: ["FR", "CH"], note: "a\n\"b\",c"), DayOverride(day: date("2026-05-03"), countries: [], note: ""),
                             DayOverride(day: date("2026-05-05"), countries: ["IT"])]
        let ledger = LedgerBuilder.build(sightings: [], overrides: archive.overrides, through: date("2026-05-05"))
        // The unresolved days stay unknown; the day that counts nowhere stays so.
        #expect(try read(Export.daysCSV(ledger: ledger, archive: archive)) == [date("2026-05-01"): ["FR", "CH"], date("2026-05-03"): [], date("2026-05-05"): ["IT"]])
    }

    /// Only what was seen, and what the user said, may come back as the user's word.
    @Test func aGuessDoesNotComeBackAsACorrection() throws {
        var archive = Archive()
        archive.sightings = [Make.seen(date("2026-05-01"), "CH"), Make.seen(date("2026-05-03"), "CH"), Make.seen(date("2026-05-05"), "FR")]
        let today = date("2026-05-06"), ledger = LedgerBuilder.build(sightings: archive.sightings, overrides: [], through: today), csv = Export.daysCSV(ledger: ledger, archive: archive)
        #expect(csv.contains("2026-05-04,CH+FR,unresolved") && csv.contains("2026-05-02,CH,inferred"))
        let seen: [Day: [CountryCode]] = [date("2026-05-01"): ["CH"], date("2026-05-03"): ["CH"], date("2026-05-05"): ["FR"]]
        #expect(try read(csv) == seen)
        // Also after a spreadsheet saved it, and with a day added by hand.
        #expect(try read(csv.replacingOccurrences(of: ",", with: ";") + "2026-06-01;IT\n") == seen.merging([date("2026-06-01"): ["IT"]]) { a, _ in a })
        // The third column of another file is its own affair.
        #expect(try read("date,country,remark\n2026-05-01,CH,inferred\n2026-05-02,FR,holidays") == [date("2026-05-01"): ["CH"], date("2026-05-02"): ["FR"]])
    }

    @Test func dates() throws {
        #expect(try read("2026-01-31,CH\n31/01/2025,CH\n31.01.2024,CH\n1/2/2023,CH").keys.sorted() == [date("2023-02-01"), date("2024-01-31"), date("2025-01-31"), date("2026-01-31")])
        #expect(CSVReader.day("29/02/2024") == date("2024-02-29"))
        for bad in ["29/02/2026", "01/31/2026", "2026-13-01", "26-01-31", "2026-01", "2026-01-31-", "+026-01-31", "0026-01-31", "٢٠٢٦-01-31", ""] { #expect(CSVReader.day(bad) == nil, "\(bad)") }
    }
    @Test func separatorsAndLineEnds() throws {
        let expected: [Day: [CountryCode]] = [date("2026-01-30"): ["CH"], date("2026-01-31"): ["FR", "CH"]]
        #expect(try read("2026-01-30,CH\n2026-01-31,FR+CH") == expected)
        #expect(try read("\u{FEFF}date;countries\r\n2026-01-30;CH\r\n2026-01-31;FR+CH\r\n") == expected)
        #expect(try read("Date\tCountries\r2026-01-30\tCH\r2026-01-31\tFR/CH\r") == expected)
        #expect(try read("\n2026-01-30,CH,seen,\n\n,,,\n2026-01-31,FR;CH,seen,\n") == expected)
        #expect(try read("\"date\",\"countries\"\n\"2026-01-30\",\"CH\"\n \"2026-01-31\" , \"FR, CH\" ") == expected)
        #expect(try read("30/01/2026; ch\n31/01/2026; fr | ch") == expected)
    }
    @Test func countryNames() throws {
        for (text, code) in ["Switzerland": "CH", "france": "FR", "United States": "US", "usa": "US", "UK": "GB", "United Kingdom": "GB", "Turkey": "TR",
                             "Côte d'Ivoire": "CI", "Cote d’Ivoire": "CI", "The Netherlands": "NL", "Czech Republic": "CZ", "Czechia": "CZ", "Hong Kong": "HK",
                             "South Korea": "KR", "Saint Lucia": "LC", "St. Lucia": "LC", "Bosnia and Herzegovina": "BA", "Kosovo": "XK", "XZ": "XZ",
                             "Trinidad & Tobago": "TT", "New Zealand": "NZ", " de ": "DE"] {
            #expect(CSVReader.country(Substring(text)) == CountryCode(code), "\(text)")
        }
        #expect(CSVReader.codes.count == 251)
        #expect(try read("2026-01-31,\"Korea, Republic of\"") == [date("2026-01-31"): ["KR"]])
    }
    @Test func twoLinesForADayAddUp() throws {
        #expect(try read("2026-01-31,FR\n2026-01-31,CH") == [date("2026-01-31"): ["FR", "CH"]])
    }
    @Test func aDayWithoutACountryIsUnknown() throws {
        #expect(try read("2026-01-30,\n2026-01-31,CH") == [date("2026-01-31"): ["CH"]])
    }

    @Test func errorsNameTheLine() {
        func fails(_ text: String, _ error: ImportError) { #expect(throws: error) { try Export.overrides(fromCSV: text) } }
        fails("date,countries\r\n2026-01-30,CH\r\n32/01/2026,CH", .badDate(line: 3, text: "32/01/2026"))
        fails("2026-01-30,CH\n\n2026-01-31,CH+Atlantis", .unknownCountry(line: 3, text: "Atlantis"))
        fails("2026-01-30,CH,,,\"two\nlines\"\nhello,CH", .badDate(line: 3, text: "hello"))
        fails("2026-01-30,CH\n2026-01-31", .noCountry(line: 2))
        fails("2026-01-30,CH\n2026-01-31,\"CH\n2026-02-01,CH", .openQuote(line: 2))
        fails("", .noDays)
        fails("date,countries\n", .noDays)
        #expect(ImportError.badDate(line: 3, text: "32/01/2026").localizedDescription == "Line 3: “32/01/2026” is not a date like 2026-01-31 or 31/01/2026.")
        #expect(ImportError.noCountry(line: 2).localizedDescription == "Line 2: there is no country after the date.")
    }
}
