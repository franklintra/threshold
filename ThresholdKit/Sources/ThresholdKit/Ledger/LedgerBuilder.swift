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
        for (i, s) in sightings.enumerated() where usable.contains(s.day) { proofs[first.distance(to: s.day)].add(s, at: i) }
        for o in overrides where usable.contains(o.day) { proofs[first.distance(to: o.day)].override(o.countries) }
        let doubts = setLonePhotosApart(&proofs, sightings, first: first)

        var records = fill(proofs, from: first, longestInferredGap: settings.longestInferredGap)
        for (i, countries) in doubts { records[i].addDoubt(countries) }
        for i in records.indices.dropLast() { placeJourney(after: i, &records, proofs, sightings) }
        return Ledger(records: records)
    }

    /// The days with a proof as they are, and the days without one from the days around them.
    private static func fill(_ proofs: [Proof], from first: Day, longestInferredGap: Int) -> [DayRecord] {
        var records: [DayRecord] = []
        records.reserveCapacity(proofs.count)
        func add(_ status: DayStatus, _ countries: [CountryCode] = [], candidates: [CountryCode] = []) {
            records.append(DayRecord(day: first.advanced(by: records.count), status: status, countries: countries, candidates: candidates,
                                     assumed: status == .unresolved ? countries : []))
        }
        var before: CountryCode?
        for (i, proof) in proofs.enumerated() where proof.exists {
            let start = records.count, length = i - start
            switch (before, proof.first) {
            case (let a?, let b?) where a == b:
                for _ in 0..<length { if length <= longestInferredGap { add(.inferred, [a]) } else { add(.unresolved, [a], candidates: [a]) } }
            case (let a?, let b?):
                // Each half takes the country on its side, and the day in the middle holds both: the change was on one day.
                for n in 0..<length { add(.unresolved, n < length / 2 ? [a] : n == length / 2 ? [a, b] : [b], candidates: [a, b]) }
            case (let a, let b):
                // Next to a day that counts nowhere, one side alone says too little for a guess.
                for _ in 0..<length { add(.unresolved, candidates: [a, b].compactMap { $0 }) }
            }
            let countries = proof.countries
            add(proof.manual == nil ? .observed : .manual, countries)
            before = countries.last
        }
        for silent in 0..<(proofs.count - records.count) {
            if let before {
                if silent < longestInferredGap { add(.inferred, [before]) } else { add(.unresolved, [before], candidates: [before]) }
            } else {
                add(.unresolved)
            }
        }
        return records
    }

    // MARK: Journeys

    /// Two days in a row with proofs, the first ends in A, and the second knows nothing of A: the journey was on one of them, and that day had
    /// a part in both countries. The day with more room for a journey gets the country that its proofs miss.
    private static func placeJourney(after i: Int, _ records: inout [DayRecord], _ proofs: [Proof], _ sightings: [Sighting]) {
        let here = proofs[i], next = proofs[i + 1]
        guard let a = here.last, let b = next.first, a != b, a != .internationalWaters, b != .internationalWaters,
              !next.countries.contains(a), here.manual == nil || next.manual == nil else { return }
        // What the user says of a day holds for the whole day, so the journey was on the other one.
        let isSecond = here.manual != nil || (next.manual == nil && roomAfter(sightings[here.lastTrace]) <= roomBefore(sightings[next.firstTrace]))
        if isSecond { records[i + 1].assume(a, atEnd: false) } else if !here.countries.contains(b) { records[i].assume(b, atEnd: true) }
    }
    /// Hours that are likely for a journey: nobody counts on those before six in the morning.
    private static let morning = 21_600.0
    private static func roomAfter(_ s: Sighting) -> Double { 86_400 - max(morning, timeOfDay(s)) }
    private static func roomBefore(_ s: Sighting) -> Double { max(0, timeOfDay(s) - morning) }
    /// Seconds since midnight, on the clocks of the place.
    private static func timeOfDay(_ s: Sighting) -> Double {
        let zone = TimeZone(identifier: s.timeZoneID) ?? .gmt
        return min(86_400, max(0, s.instant.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: s.instant)) - Double(s.day.number) * 86_400))
    }

    // MARK: Lone photos

    /// Two photos at most, that close to each other, count as one.
    private static let loneSpan = 3_600.0
    /// How many days around a lone photo must show the other country.
    private static let loneDays = 3
    /// Nearer, in metres, it may be a day trip over a border.
    private static let loneDistance = 300_000.0
    /// Within this distance, in metres, two other days make a place one where the user goes: a single photo is enough there.
    private static let knownDistance = 50_000.0

    /// Takes out of the proofs each country that one photo alone gives, far from where the user was just before and just after: someone may
    /// have sent it. Returns these countries for each day, by its index. The evidence itself stays, so that the user can judge it.
    private static func setLonePhotosApart(_ proofs: inout [Proof], _ sightings: [Sighting], first: Day) -> [Int: [CountryCode]] {
        struct Photo { var country: CountryCode; var days: ClosedRange<Int>; var first: Int; var last: Int }
        var photos: [Photo] = []
        func trace(_ country: CountryCode, _ i: Int) -> Proof.Trace? { proofs.indices.contains(i) ? proofs[i].trace(country) : nil }
        /// Whether the country is seen on the next days in that direction, before any other one.
        func goesOn(_ country: CountryCode, from i: Int, by step: Int) -> Bool {
            for n in 1...loneDays where proofs.indices.contains(i + n * step) && proofs[i + n * step].exists { return proofs[i + n * step].isIn(country) }
            return false
        }
        for (i, proof) in proofs.enumerated() where proof.manual == nil {
            for start in proof.seen where start.isPhotoOnly && start.count <= 2 {
                // A second photo after midnight still belongs to the first.
                var end = start, last = i
                if let next = trace(start.country, i + 1), proofs[i + 1].manual == nil, next.isPhotoOnly, start.count + next.count == 2 { end = next; last = i + 1 }
                guard end.last.timeIntervalSince(start.first) <= loneSpan, !goesOn(start.country, from: i, by: -1), !goesOn(start.country, from: last, by: 1) else { continue }
                photos.append(Photo(country: start.country, days: i...last, first: start.firstIndex, last: end.lastIndex))
            }
        }
        guard !photos.isEmpty else { return [:] }

        var around: [Int: [Int]] = [:]
        for photo in photos { for i in photo.days.lowerBound - loneDays...photo.days.upperBound + loneDays { around[i] = [] } }
        for (n, s) in sightings.enumerated() {
            let i = first.distance(to: s.day)
            // A proof that the user corrected says nothing.
            if around[i] != nil, proofs.indices.contains(i), proofs[i].isIn(s.country) { around[i]!.append(n) }
        }
        // Lone photos do not vouch for each other: a friend may send several.
        let alone = Set(photos.flatMap(\.days))
        func isKnownPlace(_ photo: Photo) -> Bool {
            let place = sightings[photo.first].coordinate
            var days: Set<Day> = []
            for s in sightings where s.country == photo.country && !days.contains(s.day) && !alone.contains(first.distance(to: s.day))
                && abs(s.coordinate.latitude - place.latitude) < 0.5 && s.coordinate.distance(to: place) <= knownDistance {
                days.insert(s.day)
                if days.count == 2 { return true }
            }
            return false
        }
        let lone = photos.filter { photo in
            let others = (photo.days.lowerBound - loneDays...photo.days.upperBound + loneDays).flatMap { around[$0] ?? [] }.map { sightings[$0] }
                .filter { $0.country != photo.country && $0.country != .internationalWaters }
            let before = Set(others.filter { $0.instant < sightings[photo.first].instant && first.distance(to: $0.day) <= photo.days.lowerBound }.map(\.country))
            let both = before.intersection(others.filter { $0.instant > sightings[photo.last].instant && first.distance(to: $0.day) >= photo.days.upperBound }.map(\.country))
            return !both.isEmpty && !others.contains { other in
                both.contains(other.country) && [photo.first, photo.last].contains { sightings[$0].coordinate.distance(to: other.coordinate) <= loneDistance }
            } && !isKnownPlace(photo)
        }
        var doubts: [Int: [CountryCode]] = [:]
        for photo in lone {
            for i in photo.days {
                proofs[i].seen.removeAll { $0.country == photo.country }
                doubts[i, default: []].append(photo.country)
            }
        }
        return doubts.mapValues { $0.sorted() }
    }

    // MARK: Proofs

    /// What is known of one day, filled in any order: only the first and the last sighting in each country matter, so nothing has to be
    /// sorted.
    private struct Proof {
        struct Trace {
            var country: CountryCode
            var first: Date, last: Date
            /// Where these two are in the list of sightings.
            var firstIndex: Int, lastIndex: Int
            var count = 1
            var isPhotoOnly: Bool
        }
        var seen: [Trace] = []
        var manual: [CountryCode]?

        var exists: Bool { manual != nil || !seen.isEmpty }
        /// The country the day began in. After CH, FR, CH the list is FR, CH, but the gap before that day touches CH.
        var first: CountryCode? { if let manual { manual.first } else { start?.country } }
        var last: CountryCode? { if let manual { manual.last } else { end?.country } }
        /// The sightings at the two ends of a day that was seen.
        var firstTrace: Int { start!.firstIndex }
        var lastTrace: Int { end!.lastIndex }
        private var start: Trace? { seen.min { ($0.first, $0.country) < ($1.first, $1.country) } }
        private var end: Trace? { seen.max { ($0.last, $0.country) < ($1.last, $1.country) } }
        var countries: [CountryCode] {
            if let manual { return manual.enumerated().filter { !manual[($0.offset + 1)...].contains($0.element) }.map(\.element) }
            if seen.count == 1 { return [seen[0].country] }
            return seen.sorted { ($0.last, $0.country) < ($1.last, $1.country) }.map(\.country)
        }
        func trace(_ country: CountryCode) -> Trace? { seen.first { $0.country == country } }
        func isIn(_ country: CountryCode) -> Bool { manual?.contains(country) ?? seen.contains { $0.country == country } }

        mutating func add(_ s: Sighting, at index: Int) {
            guard let i = seen.firstIndex(where: { $0.country == s.country }) else {
                return seen.append(Trace(country: s.country, first: s.instant, last: s.instant, firstIndex: index, lastIndex: index, isPhotoOnly: s.source == .photo))
            }
            if s.instant < seen[i].first { seen[i].first = s.instant; seen[i].firstIndex = index }
            if s.instant > seen[i].last { seen[i].last = s.instant; seen[i].lastIndex = index }
            seen[i].count += 1
            if s.source != .photo { seen[i].isPhotoOnly = false }
        }
        /// The first override of a day wins, as in the app's day screen.
        mutating func override(_ countries: [CountryCode]) { if manual == nil { manual = countries } }
    }
}

extension DayRecord {
    /// Adds a country that a journey must have touched, at the start or at the end of the day.
    fileprivate mutating func assume(_ country: CountryCode, atEnd: Bool) {
        // There and back: the day ends where it began, and the last position stays, as for proofs.
        if let i = countries.firstIndex(of: country) {
            guard atEnd else { return }
            countries.remove(at: i)
        } else {
            assumed.append(country)
        }
        countries.insert(country, at: atEnd ? countries.count : 0)
    }
    /// A lone photo says that the day was elsewhere. The day keeps its country, and it is to check.
    fileprivate mutating func addDoubt(_ others: [CountryCode]) {
        if status == .inferred { status = .unresolved; assumed = countries }
        candidates = (candidates.isEmpty ? countries : candidates) + others.filter { !countries.contains($0) && !candidates.contains($0) }
    }
}

extension Ledger {
    /// Days per country in `range`.
    public func tallies(in range: ClosedRange<Day>) -> [CountryCode: Tally] {
        var tallies: [CountryCode: Tally] = [:]
        for record in records(in: range) {
            for country in record.countries {
                tallies[country, default: Tally()].days += 1
                if record.status == .unresolved { tallies[country]!.unchecked += 1 } else if record.isInferred(in: country) { tallies[country]!.inferred += 1 }
            }
            for country in record.alternatives { tallies[country, default: Tally()].possible += 1 }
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
    /// Runs of days to check with the same answers to choose from, newest first: the list "To check".
    public func gaps(in range: ClosedRange<Day>? = nil) -> [ClosedRange<Day>] {
        var gaps: [ClosedRange<Day>] = []
        for record in slice(range) where record.isToCheck {
            if let last = gaps.last, last.upperBound.distance(to: record.day) == 1, self[last.upperBound].status == record.status, self[last.upperBound].candidates == record.candidates {
                gaps[gaps.count - 1] = last.lowerBound...record.day
            } else {
                gaps.append(record.day...record.day)
            }
        }
        return gaps.reversed()
    }
    private func slice(_ range: ClosedRange<Day>?) -> ArraySlice<DayRecord> { range.map { records(in: $0) } ?? records[...] }
}
