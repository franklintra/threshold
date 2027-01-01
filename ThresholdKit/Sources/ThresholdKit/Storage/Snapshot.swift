import Foundation

/// What the app hands to the widgets, through the shared keychain group. It must stay under 60 KB, so days are coded as runs.
/// The widgets run the same engine on it: a count is right after midnight without the app.
public struct Snapshot: Codable, Hashable, Sendable {
    public struct Run: Codable, Hashable, Sendable {
        public var first: Day
        public var length: Int
        public var status: DayStatus
        public var countries: [CountryCode]
        public var candidates: [CountryCode]
        public var assumed: [CountryCode]
    }
    public var written: Date
    public var runs: [Run]
    public var rules: [Rule]
    public var colors: [String: Int]
    public var currentCountry: CountryCode?
    public var currentPlace: String?
    /// The user's setting (`LedgerSettings`), for the days after the last evidence.
    public var longestInferredGap = 14

    /// Keeps the last three years, and the older days a rule with a `.since` window needs.
    public init(ledger: Ledger, rules: [Rule], colors: [String: Int], currentCountry: CountryCode?, currentPlace: String?, now: Date = Date()) {
        written = now; self.rules = rules; self.colors = colors; self.currentCountry = currentCountry; self.currentPlace = currentPlace
        runs = []
        guard let last = ledger.last else { return }
        // The United States test reads two whole calendar years before this one.
        let oldest = rules.map { RuleEngine.window(of: $0, on: last).lowerBound } + [last.adding(months: -36), Day.startOfYear(last.year - 2)]
        for record in ledger.records(in: min(last, oldest.min()!)...last) {
            if let run = runs.last, run.status == record.status, run.countries == record.countries, run.candidates == record.candidates, run.assumed == record.assumed {
                runs[runs.count - 1].length += 1
            } else {
                runs.append(Run(first: record.day, length: 1, status: record.status, countries: record.countries, candidates: record.candidates, assumed: record.assumed))
            }
        }
    }

    /// The ledger again, extended to `today`: the days since the last record repeat the current country as inferred.
    /// After `longestInferredGap` days without evidence it is only a guess, as in the app, and the next days are to check.
    public func ledger(through today: Day) -> Ledger {
        var records: [DayRecord] = []
        /// The days without evidence at the end.
        var silent = 0
        var country = currentCountry
        for run in runs {
            for i in 0..<run.length where run.first.advanced(by: i) <= today {
                records.append(DayRecord(day: run.first.advanced(by: i), status: run.status, countries: run.countries, candidates: run.candidates, assumed: run.assumed))
            }
            let isEvidence = run.status == .observed || run.status == .manual
            silent = isEvidence ? 0 : silent + run.length
            if currentCountry == nil { country = run.countries.last ?? (isEvidence ? nil : run.candidates.last) }
        }
        guard let last = records.last?.day, last < today else { return Ledger(records: records) }
        for day in stride(from: last.advanced(by: 1), through: today, by: 1) {
            silent += 1
            if let country, silent <= longestInferredGap {
                records.append(DayRecord(day: day, status: .inferred, countries: [country]))
            } else {
                let guess = country.map { [$0] } ?? []
                records.append(DayRecord(day: day, status: .unresolved, countries: guess, candidates: guess, assumed: guess))
            }
        }
        return Ledger(records: records)
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey { case written, start, days, rules, colors, currentCountry, currentPlace, longestInferredGap }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        written = try c.decode(Date.self, forKey: .written)
        rules = try c.value(.rules, default: [])
        colors = try c.value(.colors, default: [:])
        currentCountry = try c.decodeIfPresent(CountryCode.self, forKey: .currentCountry)
        currentPlace = try c.decodeIfPresent(String.self, forKey: .currentPlace)
        longestInferredGap = try c.value(.longestInferredGap, default: 14)
        runs = []
        guard var day = try c.decodeIfPresent(Day.self, forKey: .start) else { return }
        for word in try c.decode(String.self, forKey: .days).split(separator: " ") {
            guard let run = Run(word, first: day) else { throw DecodingError.dataCorruptedError(forKey: .days, in: c, debugDescription: "not a run: \(word)") }
            runs.append(run)
            day = day.advanced(by: run.length)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(written, forKey: .written)
        try c.encodeIfPresent(runs.first?.first, forKey: .start)
        try c.encode(runs.map(\.word).joined(separator: " "), forKey: .days)
        try c.encode(rules, forKey: .rules)
        try c.encode(colors, forKey: .colors)
        try c.encodeIfPresent(currentCountry, forKey: .currentCountry)
        try c.encodeIfPresent(currentPlace, forKey: .currentPlace)
        try c.encode(longestInferredGap, forKey: .longestInferredGap)
    }
}

/// A run as a word, because a traveller has a run per day and JSON objects would not fit: "o12:CH", "o1:FR+CH", "u3:fr?FR+IT".
/// Small letters mark a country that no proof gives.
/// The runs of a snapshot follow each other, so one date is enough for all.
extension Snapshot.Run {
    private static let letters: [(DayStatus, Character)] = [(.manual, "m"), (.observed, "o"), (.inferred, "i"), (.unresolved, "u"), (.empty, "e")]

    fileprivate var word: String {
        let codes = { (list: [CountryCode]) in list.map(\.rawValue).joined(separator: "+") }
        let marked = countries.map { assumed.contains($0) ? $0.rawValue.lowercased() : $0.rawValue }.joined(separator: "+")
        return "\(Self.letters.first { $0.0 == status }!.1)\(length):\(marked)" + (candidates.isEmpty ? "" : "?" + codes(candidates))
    }

    fileprivate init?(_ word: Substring, first: Day) {
        let parts = word.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let status = Self.letters.first(where: { $0.1 == word.first })?.0, let length = Int(parts[0].dropFirst()), length > 0 else { return nil }
        let lists = parts[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.split(separator: "+").map(String.init) }
        self.init(first: first, length: length, status: status, countries: lists[0].map { CountryCode($0) }, candidates: lists.count > 1 ? lists[1].map { CountryCode($0) } : [],
                  assumed: lists[0].filter { $0 == $0.lowercased() }.map { CountryCode($0) })
    }
}
