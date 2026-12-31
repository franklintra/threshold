import Foundation

public struct LedgerSettings: Hashable, Codable, Sendable {
    /// The longest gap, in days, that the same country on both sides fills by itself.
    public var longestInferredGap = 14
    public init(longestInferredGap: Int = 14) { self.longestInferredGap = longestInferredGap }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        longestInferredGap = try c.value(.longestInferredGap, default: 14)
    }
}

public enum LedgerBuilder {
    /// Older evidence is a clock that was never set. One such photo would add a record for every day since.
    static let earliest = Day(1900, 1, 1)

    /// Turns the evidence into one record per day, up to `today`. See docs/design.md, "How a day is decided".
    public static func build(sightings: [Sighting], overrides: [DayOverride], through today: Day, settings: LedgerSettings = .init()) -> Ledger {
        guard today >= earliest else { return Ledger() }
        let usable = earliest...today
        var first = today.advanced(by: 1)
        for s in sightings where s.day < first && usable.contains(s.day) { first = s.day }
        for o in overrides where o.day < first && usable.contains(o.day) { first = o.day }
        guard first <= today else { return Ledger() }

        var proofs = [Proof](repeating: Proof(), count: first.distance(to: today) + 1)
        for s in sightings where usable.contains(s.day) { proofs[first.distance(to: s.day)].add(s) }
        for o in overrides where usable.contains(o.day) { proofs[first.distance(to: o.day)].override(o.countries) }

        var records: [DayRecord] = []
        records.reserveCapacity(proofs.count)
        var before: CountryCode?
        /// Adds the days without proof up to `end`, all of one kind.
        func fill(to end: Int, status: DayStatus, countries: [CountryCode] = [], candidates: [CountryCode] = []) {
            while records.count < end {
                records.append(DayRecord(day: first.advanced(by: records.count), status: status, countries: countries, candidates: candidates))
            }
        }
        for (i, proof) in proofs.enumerated() where proof.exists {
            if records.count < i {
                if let before, before == proof.first, i - records.count <= settings.longestInferredGap {
                    fill(to: i, status: .inferred, countries: [before])
                } else {
                    let sides = [before, proof.first].compactMap { $0 }
                    fill(to: i, status: .unresolved, candidates: before == proof.first ? Array(sides.prefix(1)) : sides)
                }
            }
            let countries = proof.countries
            records.append(DayRecord(day: first.advanced(by: i), status: proof.manual == nil ? .observed : .manual, countries: countries))
            before = countries.last
        }
        if let before {
            fill(to: min(proofs.count, records.count + max(0, settings.longestInferredGap)), status: .inferred, countries: [before])
        }
        fill(to: proofs.count, status: .unresolved, candidates: before.map { [$0] } ?? [])
        return Ledger(records: records)
    }

    /// What is known of one day, filled in any order: only the first sighting of the day and the last one in each country matter,
    /// so nothing has to be sorted.
    private struct Proof {
        var seen: [(country: CountryCode, last: Date)] = []
        var earliest: (country: CountryCode, instant: Date)?
        var manual: [CountryCode]?

        var exists: Bool { earliest != nil || manual != nil }
        /// The country the day began in. After CH, FR, CH the list is FR, CH, but the gap before that day touches CH.
        var first: CountryCode? { manual.map(\.first) ?? earliest?.country }
        var countries: [CountryCode] {
            if let manual { return manual.enumerated().filter { !manual[($0.offset + 1)...].contains($0.element) }.map(\.element) }
            if seen.count == 1 { return [seen[0].country] }
            return seen.sorted { ($0.last, $0.country) < ($1.last, $1.country) }.map(\.country)
        }
        mutating func add(_ s: Sighting) {
            if let e = earliest { if (s.instant, s.country) < (e.instant, e.country) { earliest = (s.country, s.instant) } } else { earliest = (s.country, s.instant) }
            if let i = seen.firstIndex(where: { $0.country == s.country }) { seen[i].last = max(seen[i].last, s.instant) } else { seen.append((s.country, s.instant)) }
        }
        /// The first override of a day wins, as in the app's day screen.
        mutating func override(_ countries: [CountryCode]) { if manual == nil { manual = countries } }
    }
}

extension Ledger {
    /// Days per country in `range`.
    public func tallies(in range: ClosedRange<Day>) -> [CountryCode: Tally] {
        var tallies: [CountryCode: Tally] = [:]
        for record in records(in: range) {
            for country in record.countries {
                tallies[country, default: Tally()].days += 1
                if record.status == .inferred { tallies[country]!.inferred += 1 }
            }
            if record.status == .unresolved { for country in record.candidates { tallies[country, default: Tally()].possible += 1 } }
        }
        return tallies
    }
    /// Stays, newest first. A day in two countries belongs to both stays.
    /// The newest is the one that ended last: a day trip does not hide the longer stay around it.
    public func stays(in range: ClosedRange<Day>? = nil) -> [Stay] {
        var open: [Stay] = [], closed: [Stay] = []
        for record in slice(range) {
            closed += open.filter { !record.countries.contains($0.country) }
            open = record.countries.map { country in
                var stay = open.first { $0.country == country } ?? Stay(country: country, first: record.day, last: record.day)
                stay.last = record.day
                return stay
            }
        }
        return (closed + open).reversed()
    }
    /// Runs of unresolved days, newest first: the list "To check".
    public func gaps(in range: ClosedRange<Day>? = nil) -> [ClosedRange<Day>] {
        var gaps: [ClosedRange<Day>] = []
        for record in slice(range) where record.status == .unresolved {
            if let last = gaps.last, last.upperBound.distance(to: record.day) == 1 {
                gaps[gaps.count - 1] = last.lowerBound...record.day
            } else {
                gaps.append(record.day...record.day)
            }
        }
        return gaps.reversed()
    }
    private func slice(_ range: ClosedRange<Day>?) -> ArraySlice<DayRecord> { range.map { records(in: $0) } ?? records[...] }
}
