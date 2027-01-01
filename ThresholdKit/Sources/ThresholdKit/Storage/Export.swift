import Foundation

public enum Export {
    /// One line per day: date,countries,status,sources,note.
    public static func daysCSV(ledger: Ledger, archive: Archive, range: ClosedRange<Day>? = nil) -> String {
        var sources: [Day: Set<Sighting.Source>] = [:]
        for s in archive.sightings { sources[s.day, default: []].insert(s.source) }
        let notes = Dictionary(archive.overrides.map { ($0.day, $0.note) }, uniquingKeysWith: { first, _ in first })
        var lines = ["date,countries,status,sources,note"]
        for record in range.map({ ledger.records(in: $0) }) ?? ledger.records[...] {
            let from = Sighting.Source.allCases.filter { sources[record.day]?.contains($0) ?? false }
            lines.append([record.day.description, record.countries.map(\.rawValue).joined(separator: "+"), record.status.rawValue,
                          from.map(\.rawValue).joined(separator: "+"), notes[record.day] ?? ""].map(quoted).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Reads "date,countries" (countries split by "+" or ";", more columns ignored) as overrides.
    /// A line with no country is skipped: it says that the day is unknown, not that it counts nowhere. Only `daysCSV` can say the
    /// second, with the status "manual". In our own file, the days that are inferred or guessed are skipped too: they would come back as the
    /// user's word. Two lines with the same date add up.
    public static func overrides(fromCSV text: String) throws -> [DayOverride] {
        var days: [DayOverride] = [], index: [Day: Int] = [:]
        let rows = try CSVReader.rows(text)
        // Ours has the status in the third column of every line, whatever the language of the titles.
        let states = rows.filter { CSVReader.day($0.cells[0].trimmingCharacters(in: .whitespaces)) != nil && $0.cells.count > 2 }.map { DayStatus(rawValue: $0.cells[2]) }
        let isOurs = !states.contains(nil)
        for (n, row) in rows.enumerated() {
            let cells = row.cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if n == 0, !cells[0].unicodeScalars.contains(where: { ("0"..."9").contains($0) }) { continue }
            guard let day = CSVReader.day(cells[0]) else { throw ImportError.badDate(line: row.line, text: cells[0]) }
            guard cells.count > 1 else { throw ImportError.noCountry(line: row.line) }
            if isOurs, cells.count > 2, [DayStatus.unresolved, .inferred].map(\.rawValue).contains(cells[2]) { continue }
            let countries = try CSVReader.countries(cells[1], line: row.line)
            if countries.isEmpty, cells.count < 3 || cells[2] != DayStatus.manual.rawValue { continue }
            if let i = index[day] {
                days[i].countries += countries
            } else {
                index[day] = days.count
                days.append(DayOverride(day: day, countries: countries))
            }
        }
        guard !days.isEmpty else { throw ImportError.noDays }
        return days
    }

    public static func json(_ archive: Archive) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(archive)
    }
    public static func archive(fromJSON data: Data) throws -> Archive {
        do { return try JSONDecoder().decode(Archive.self, from: data) } catch let error as ArchiveError { throw error } catch { throw ArchiveError.notABackup }
    }

    private static func quoted(_ cell: String) -> String {
        guard cell.unicodeScalars.contains(where: { ",;\t\"\r\n".unicodeScalars.contains($0) }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

public enum ImportError: Error, Equatable, LocalizedError {
    case badDate(line: Int, text: String)
    case noCountry(line: Int)
    case unknownCountry(line: Int, text: String)
    case openQuote(line: Int)
    case noDays

    public var errorDescription: String? {
        switch self {
        case .badDate(let line, let text): localized("Line %lld: “%@” is not a date like 2026-01-31 or 31/01/2026.", line, text as NSString)
        case .noCountry(let line): localized("Line %lld: there is no country after the date.", line)
        case .unknownCountry(let line, let text): localized("Line %lld: “%@” is not a country. Use a code such as CH, or the English name.", line, text as NSString)
        case .openQuote(let line): localized("Line %lld: a quotation mark is never closed.", line)
        case .noDays: localized("There is no day in this file.")
        }
    }
}

/// Reads the CSV files that spreadsheets write.
enum CSVReader {
    /// The lines that hold something, each with its number in the file.
    /// It works on scalars, because Swift takes CR LF for one character.
    static func rows(_ text: String) throws -> [(line: Int, cells: [String])] {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        let separator = separator(scalars)
        var rows: [(line: Int, cells: [String])] = [], cells: [String] = [], cell = String.UnicodeScalarView()
        var line = 1, start = 1, isQuoted = false, i = 0

        func isBlank(_ s: String.UnicodeScalarView) -> Bool { s.allSatisfy(\.properties.isWhitespace) }
        func endRow() {
            cells.append(String(cell))
            if !cells.allSatisfy({ isBlank($0.unicodeScalars) }) { rows.append((start, cells)) }
            cells = []; cell = .init()
        }
        while i < scalars.count {
            let c = scalars[i], next = i + 1 < scalars.count ? scalars[i + 1] : nil
            let isLineEnd = c == "\n" || c == "\r"
            if c == "\r", next == "\n" { i += 1 }
            if isLineEnd { line += 1 }
            if isQuoted {
                if c != "\"" { cell.append(isLineEnd ? "\n" : c) } else if next == "\"" { cell.append(c); i += 1 } else { isQuoted = false }
            } else if isLineEnd {
                endRow()
                start = line
            } else if c == separator {
                cells.append(String(cell)); cell = .init()
            } else if c == "\"", isBlank(cell) {
                isQuoted = true; cell = .init()
            } else {
                cell.append(c)
            }
            i += 1
        }
        guard !isQuoted else { throw ImportError.openQuote(line: start) }
        endRow()
        return rows
    }

    /// The first separator of the file is the one after the first date or its title: "2026-01-31,FR;CH" has commas.
    private static func separator(_ scalars: [Unicode.Scalar]) -> Unicode.Scalar {
        var isQuoted = false
        for c in scalars {
            if c == "\"" { isQuoted.toggle() } else if !isQuoted, c == "," || c == ";" || c == "\t" { return c }
        }
        return ","
    }

    /// Reads 2026-01-31, 31/01/2026 and 31.01.2026.
    static func day(_ text: String) -> Day? {
        for (mark, isYearFirst) in [("-", true), ("/", false), (".", false)] as [(Character, Bool)] where text.contains(mark) {
            let parts = text.split(separator: mark, omittingEmptySubsequences: false)
            guard parts.count == 3, parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
            let ordered = isYearFirst ? Array(parts) : parts.reversed()
            guard ordered[0].count == 4, (1...2).contains(ordered[1].count), (1...2).contains(ordered[2].count),
                  let y = Int(ordered[0]), let m = Int(ordered[1]), let d = Int(ordered[2]), (1900...2100).contains(y), (1...12).contains(m) else { return nil }
            let day = Day(y, m, d)
            return day.ymd == (y, m, d) ? day : nil
        }
        return nil
    }

    static func countries(_ cell: String, line: Int) throws -> [CountryCode] {
        try cell.split(whereSeparator: { "+;/|".contains($0) }).flatMap { part -> [CountryCode] in
            // The whole part first: "Korea, Republic of" is one country, and "FR, CH" in quotes is two.
            if let country = country(part) { return [country] }
            return try part.split(separator: ",").compactMap { piece in
                let name = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                guard let country = country(piece) else { throw ImportError.unknownCountry(line: line, text: name) }
                return country
            }
        }
    }

    // MARK: Names

    static func country(_ text: Substring) -> CountryCode? {
        let code = CountryCode(text.trimmingCharacters(in: .whitespacesAndNewlines))
        return codes.contains(code) ? code : names[simplified(String(text))]
    }

    /// ISO 3166-1, with Kosovo and international waters.
    static let codes = Set("""
        AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM \
        CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY \
        HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF \
        MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE \
        RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ \
        VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW XK XZ
        """.split(separator: " ").map { CountryCode(String($0)) })

    private static let names: [String: CountryCode] = {
        // What the system does not call them.
        var names = [
            "uk": "GB", "greatbritain": "GB", "britain": "GB", "england": "GB", "scotland": "GB", "wales": "GB", "northernireland": "GB",
            "usa": "US", "unitedstatesofamerica": "US", "america": "US", "uae": "AE", "holland": "NL", "czechrepublic": "CZ", "turkey": "TR", "turkiye": "TR",
            "hongkong": "HK", "macao": "MO", "macau": "MO", "ivorycoast": "CI", "capeverde": "CV", "swaziland": "SZ", "burma": "MM", "myanmar": "MM",
            "korea": "KR", "republicofkorea": "KR", "korearepublicof": "KR", "russianfederation": "RU", "vatican": "VA", "holysee": "VA", "bosnia": "BA",
            "palestine": "PS", "macedonia": "MK", "easttimor": "TL", "republicofireland": "IE", "vietnam": "VN", "laos": "LA", "syria": "SY",
            "democraticrepublicofthecongo": "CD", "drc": "CD", "republicofthecongo": "CG", "congo": "CG", "internationalwaters": "XZ", "highseas": "XZ",
        ].mapValues { CountryCode($0) }
        let english = Locale(identifier: "en_US")
        for code in codes where code != .internationalWaters {
            guard let name = english.localizedString(forRegionCode: code.rawValue) else { continue }
            names[simplified(name)] = code
        }
        return names
    }()

    /// "The Côte d’Ivoire" and "cote d'ivoire" are the same name.
    private static func simplified(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: "and").replacingOccurrences(of: "saint ", with: "st")
        let letters = String(String.UnicodeScalarView(folded.unicodeScalars.filter { ("a"..."z").contains($0) }))
        return letters.hasPrefix("the") ? String(letters.dropFirst(3)) : letters
    }
}
