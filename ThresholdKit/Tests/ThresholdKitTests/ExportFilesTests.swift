import Foundation
import Testing
@testable import ThresholdKit

@Suite struct SheetFileTests {
    let words = SheetFile.Words(dayTitles: ["Date", "Codes", "Statut", "Pays", "Preuve", "Note"], stayTitles: ["Code", "Pays", "Début", "Fin", "Jours", "Vus", "Déduits", "À vérifier", "À la main"],
                                countryName: { $0.name(in: Locale(identifier: "fr_FR")) }, source: \.basis.rawValue)
    func text(_ rows: [[String]], _ separator: SheetFile.Separator) -> String { String(decoding: SheetFile.data(rows, separator: separator), as: UTF8.self) }

    @Test func theImportReadsTheDayFile() throws {
        var archive = Archive()
        archive.overrides = [DayOverride(day: date("2026-05-01"), countries: ["FR", "CH"], note: "a\n\"b\",c; d"), DayOverride(day: date("2026-05-03"), countries: [], note: ""),
                             DayOverride(day: date("2026-05-05"), countries: ["IT"])]
        let today = date("2026-05-05"), ledger = LedgerBuilder.build(sightings: [], overrides: archive.overrides, through: today)
        let report = try #require(PresenceReport(ledger: ledger, scope: ExportScope(range: date("2026-05-01")...today), today: today))
        let rows = SheetFile.days(report.days(sightings: [], overrides: archive.overrides), words: words)
        #expect(rows.allSatisfy { $0.count == SheetFile.dayColumns })
        for separator in SheetFile.Separator.allCases {
            let back = try Export.overrides(fromCSV: text(rows, separator))
            #expect(Dictionary(uniqueKeysWithValues: back.map { ($0.day, $0.countries) }).filter { $0.key != date("2026-05-02") && $0.key != date("2026-05-04") }
                == [date("2026-05-01"): ["FR", "CH"], date("2026-05-03"): [], date("2026-05-05"): ["IT"]])
        }
        #expect(text(rows, .semicolon).hasPrefix("\u{FEFF}Date;Codes;Statut;Pays;Preuve;Note\r\n2026-05-01;FR+CH;manual;France + Suisse;manual;\"a\n\"\"b\"\",c; d\"\r\n"))
    }
    @Test func oneLinePerStay() throws {
        let ledger = Make.ledger(from: date("2026-05-01"), "CH ~CH CH+FR FR")
        let report = try #require(PresenceReport(ledger: ledger, scope: ExportScope(range: date("2026-01-01")...date("2026-12-31")), today: date("2026-05-04")))
        let rows = SheetFile.stays(report.stays, words: words)
        #expect(rows.allSatisfy { $0.count == SheetFile.stayColumns })
        #expect(text(rows, .comma) == "\u{FEFF}Code,Pays,Début,Fin,Jours,Vus,Déduits,À vérifier,À la main\r\nCH,Suisse,2026-05-01,2026-05-03,3,2,1,0,0\r\nFR,France,2026-05-03,2026-05-04,2,2,0,0,0\r\n")
    }
    @Test func separatorOfTheRegion() {
        for (id, separator) in ["en_US": SheetFile.Separator.comma, "en_GB": .comma, "fr_FR": .semicolon, "fr_CH": .semicolon, "de_CH": .semicolon, "en_CH": .semicolon, "de_DE": .semicolon] {
            #expect(SheetFile.Separator(for: Locale(identifier: id)) == separator, "\(id)")
        }
    }
    @Test func fileNames() {
        #expect(ExportName.period(date("2026-01-01")...date("2026-12-31")) == "2026")
        #expect(ExportName.period(date("2019-01-01")...date("2026-12-31")) == "2019-2026")
        #expect(ExportName.period(date("2026-03-01")...date("2026-05-31")) == "2026-03-01 - 2026-05-31")
        #expect(ExportName.period(date("2026-03-01")...date("2026-03-01")) == "2026-03-01")
    }
}

@Suite struct CalendarFileTests {
    /// Folded lines put together again.
    func lines(_ text: String) -> [String] { text.replacingOccurrences(of: "\r\n ", with: "").components(separatedBy: "\r\n") }

    @Test func wholeDayEvents() {
        let stay = Stay(country: "FR", first: date("2026-12-30"), last: date("2026-12-31"))
        let text = CalendarFile.text([.init(stay: stay, title: "🇫🇷 France", notes: "2 days; 1 to check,\nsee \\ app", isTentative: true)],
                                     calendarName: "Threshold", version: "0.1.0", now: Date(timeIntervalSince1970: 1791965045))
        #expect(lines(text) == ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Threshold//Threshold 0.1.0//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH", "X-WR-CALNAME:Threshold",
                                "BEGIN:VEVENT", "UID:stay-FR-2026-12-30@threshold", "DTSTAMP:20261014T080405Z", "SEQUENCE:20740", "DTSTART;VALUE=DATE:20261230", "DTEND;VALUE=DATE:20270101",
                                "SUMMARY:🇫🇷 France", "DESCRIPTION:2 days\\; 1 to check\\,\\nsee \\\\ app", "STATUS:TENTATIVE", "TRANSP:TRANSPARENT", "END:VEVENT", "END:VCALENDAR", ""])
    }
    @Test func linesHold75Bytes() {
        for text in [String(repeating: "é", count: 200), String(repeating: "🇨🇭", count: 60), String(repeating: "a", count: 75), String(repeating: "abc 🇫🇷 é", count: 40)] {
            let folded = CalendarFile.folded("SUMMARY:" + text)
            #expect(folded.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
            #expect(folded.replacingOccurrences(of: "\r\n ", with: "") == "SUMMARY:" + text)
        }
        #expect(!CalendarFile.folded(String(repeating: "a", count: 75)).contains("\r\n"))
    }
    @Test func controlCharactersDoNotBreakTheFile() {
        #expect(CalendarFile.escaped("a\r\nb\u{0}c\u{7F}\rd") == "a\\nbc\\nd")
    }
}

@Suite struct PageFlowTests {
    typealias Item = PageFlow.Item
    typealias Piece = PageFlow.Piece

    @Test func oneItem() {
        #expect(PageFlow.pages([Item(height: 10, gap: 5)], headers: [], height: 100) == [[Piece(.item(0), y: 0)]])
        #expect(PageFlow.pages([], headers: [], height: 100) == [])
    }
    @Test func aTableRepeatsItsHeader() {
        let rows = (0..<5).map { _ in Item(height: 30, header: 0) }
        #expect(PageFlow.pages(rows, headers: [20], height: 90) == [
            [Piece(.header(0), y: 0), Piece(.item(0), y: 20), Piece(.item(1), y: 50)],
            [Piece(.header(0), y: 0), Piece(.item(2), y: 20), Piece(.item(3), y: 50)],
            [Piece(.header(0), y: 0), Piece(.item(4), y: 20)],
        ])
    }
    @Test func aHeadingGoesWithItsTable() {
        let items = [Item(height: 50), Item(height: 10, gap: 10, keepsWithNext: true), Item(height: 20, header: 0)]
        #expect(PageFlow.pages(items, headers: [20], height: 100).map(\.count) == [1, 3])
        #expect(PageFlow.pages(items, headers: [20], height: 110).map(\.count) == [4])
    }
    @Test func randomDocumentsKeepTheRules() {
        var rng = Seeded(3)
        for _ in 0..<300 {
            let height: CGFloat = 200
            let items = (0..<Int.random(in: 1...120, using: &rng)).map { _ in
                Item(height: .random(in: 5...60, using: &rng), gap: .random(in: 0...10, using: &rng), keepsWithNext: rng.chance(0.15), header: rng.chance(0.6) ? 0 : nil)
            }
            let pages = PageFlow.pages(items, headers: [15], height: height)
            #expect(pages.flatMap { $0 }.compactMap { if case .item(let i) = $0.content { i } else { nil } } == Array(items.indices))
            for page in pages {
                var end: CGFloat = 0, wasHeader = false, table: Int?
                for piece in page {
                    #expect(piece.y >= end)
                    switch piece.content {
                    case .header(let h): end = piece.y + 15; wasHeader = true; table = h
                    case .item(let i):
                        if items[i].header != nil { #expect(table == items[i].header) }
                        table = items[i].header
                        end = piece.y + items[i].height; wasHeader = false
                    }
                }
                #expect(end <= height && !wasHeader)
            }
        }
    }
    @Test func aBlockTallerThanAPageGetsItsOwn() {
        #expect(PageFlow.pages([Item(height: 10), Item(height: 500), Item(height: 10)], headers: [], height: 100).map(\.count) == [1, 1, 1])
    }
    @Test func yearGrid() {
        let grid = YearGrid(year: 2024, width: 500, margin: 30, top: 12)
        let squares = stride(from: grid.days.lowerBound, through: grid.days.upperBound, by: 1).map(grid.square)
        #expect(squares.count == 366)
        #expect(squares[0].origin == CGPoint(x: 30, y: 12))
        #expect(abs(grid.square(of: date("2024-12-31")).maxX - 500) < 0.001 && abs(grid.square(of: date("2024-12-31")).maxY - grid.height) < 0.001)
        #expect(grid.side < grid.step)
    }
}
