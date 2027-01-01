import Foundation

/// CSV files that a spreadsheet opens with a double click: UTF-8 with its mark, the separator of the region, CR LF.
public enum SheetFile {
    public enum Separator: String, Sendable, CaseIterable, Identifiable {
        case comma = ",", semicolon = ";"
        public var id: Self { self }
        /// Excel splits a file on the list separator of the region. That is a semicolon where the comma marks the decimals, and in Switzerland.
        public init(for locale: Locale) {
            self = locale.decimalSeparator == "," || ["CH", "LI"].contains(locale.region?.identifier) ? .semicolon : .comma
        }
    }
    public struct Words {
        public var countryName: (CountryCode) -> String
        public var source: (PresenceReport.DayLine) -> String
        /// The titles of the columns, in order.
        public var dayTitles: [String]
        public var stayTitles: [String]
        public init(dayTitles: [String], stayTitles: [String], countryName: @escaping (CountryCode) -> String, source: @escaping (PresenceReport.DayLine) -> String) {
            self.dayTitles = dayTitles; self.stayTitles = stayTitles; self.countryName = countryName; self.source = source
        }
    }
    public static let dayColumns = 6, stayColumns = 9

    /// date, country codes, status, country names, how the day is known, note.
    /// The first three columns are those that `Export.overrides(fromCSV:)` reads, so they keep their codes in every language.
    public static func days(_ lines: [PresenceReport.DayLine], words: Words) -> [[String]] {
        [words.dayTitles] + lines.map { line in
            [line.record.day.description, line.record.countries.map(\.rawValue).joined(separator: "+"), line.record.status.rawValue,
             line.record.countries.map(words.countryName).joined(separator: " + "), words.source(line), line.note]
        }
    }
    /// country code, country, first day, last day, days, seen, inferred, to check, set by hand.
    public static func stays(_ lines: [PresenceReport.StayLine], words: Words) -> [[String]] {
        [words.stayTitles] + lines.map { line in
            let c = line.count
            return [line.stay.country.rawValue, words.countryName(line.stay.country), line.stay.first.description, line.stay.last.description]
                + [c.days, c.seen, c.inferred, c.toCheck, c.byHand].map(String.init)
        }
    }

    public static func data(_ rows: [[String]], separator: Separator) -> Data {
        let text = rows.map { $0.map(quoted).joined(separator: separator.rawValue) }.joined(separator: "\r\n")
        return Data(("\u{FEFF}" + text + "\r\n").utf8)
    }
    private static func quoted(_ cell: String) -> String {
        guard cell.unicodeScalars.contains(where: { ",;\t\"\r\n".unicodeScalars.contains($0) }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

public enum ExportName {
    /// "2026", "2019-2026" for whole years, else "2026-03-01 - 2026-05-31".
    public static func period(_ range: ClosedRange<Day>) -> String {
        let first = range.lowerBound, last = range.upperBound
        guard first == .startOfYear(first.year), last == .endOfYear(last.year) else { return first == last ? "\(first)" : "\(first) - \(last)" }
        return first.year == last.year ? "\(first.year)" : "\(first.year)-\(last.year)"
    }
}
