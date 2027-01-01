import Foundation

/// What an export covers.
public struct ExportScope: Hashable, Sendable {
    public var range: ClosedRange<Day>
    /// nil: every country.
    public var countries: Set<CountryCode>?
    public init(range: ClosedRange<Day>, countries: Set<CountryCode>? = nil) { self.range = range; self.countries = countries }

    public func includes(_ country: CountryCode) -> Bool { countries?.contains(country) ?? true }

    /// The record without the countries left out. A day spent wholly in those is empty, so that the export does not say where it was.
    func limited(_ record: DayRecord) -> DayRecord {
        guard countries != nil else { return record }
        var new = record
        new.countries = record.countries.filter(includes)
        new.candidates = record.candidates.filter(includes)
        new.assumed = record.assumed.filter(includes)
        let isElsewhere = new.countries.isEmpty && new.candidates.isEmpty && !(record.countries.isEmpty && record.candidates.isEmpty)
        // A day that counts nowhere says nothing of the countries chosen. An unknown one may be in any of them.
        if isElsewhere || (record.countries.isEmpty && record.status == .manual) { new = DayRecord(day: record.day, status: .empty) }
        // Seen in a country left out, and perhaps in one of these: for this export, a day to check like the others.
        if new.countries.isEmpty, !new.candidates.isEmpty { new.status = .unresolved }
        return new
    }
}

/// How a day is known, in the detail an official asks for.
public enum DayBasis: String, Sendable, CaseIterable {
    case location, photo, locationAndPhoto, manual
    /// Nothing seen, between two days that are known.
    case inferred
    /// Nothing seen since the last day that is known.
    case continued
    case toCheck
}

/// The numbers, stays and days behind every export, counted once from the ledger.
public struct PresenceReport: Sendable {
    /// Days by how they are known. Their sum is `days`.
    public struct Count: Hashable, Sendable {
        public var seen = 0, inferred = 0, toCheck = 0, byHand = 0
        public var days: Int { seen + inferred + toCheck + byHand }
        public init(seen: Int = 0, inferred: Int = 0, toCheck: Int = 0, byHand: Int = 0) {
            self.seen = seen; self.inferred = inferred; self.toCheck = toCheck; self.byHand = byHand
        }
        mutating func add(_ record: DayRecord, in country: CountryCode) {
            switch record.status {
            case .observed: if record.isInferred(in: country) { inferred += 1 } else { seen += 1 }
            case .inferred: inferred += 1
            case .unresolved: toCheck += 1
            case .manual: byHand += 1
            case .empty: break
            }
        }
    }
    public struct Total: Hashable, Sendable, Identifiable {
        public var country: CountryCode
        public var count = Count()
        /// Days to check that may have been here but do not count here.
        public var possible = 0
        public var id: CountryCode { country }
    }
    public struct StayLine: Hashable, Sendable, Identifiable {
        public var stay: Stay
        public var count = Count()
        /// The stay goes on outside the period, where it is cut.
        public var startsBefore = false, endsAfter = false
        public var id: String { stay.id }
    }

    public let scope: ExportScope
    /// The days of the scope up to today.
    public let range: ClosedRange<Day>
    /// The days of `range`, with the countries of the scope only.
    public let ledger: Ledger
    /// The country with the most days first.
    public let totals: [Total]
    /// Oldest first, cut at the ends of the period.
    public let stays: [StayLine]
    /// The stays that touch the period, whole.
    public let wholeStays: [StayLine]
    /// Days with at least one country.
    public let counted: Int
    /// Days with more than one country: each one counts in all of them.
    public let crossings: Int
    /// Runs of days to check that count in no country, oldest first.
    public let gaps: [ClosedRange<Day>]
    /// Days that the user set to count in no country.
    public let nowhere: Int
    /// Days spent wholly in countries left out of the scope.
    public let elsewhere: Int
    /// Days with no information at all.
    public var unknown: Int { range.lowerBound.distance(to: range.upperBound) + 1 - counted - nowhere - elsewhere - toCheckNowhere }
    /// Days to check that count in no country.
    public var toCheckNowhere: Int { gaps.reduce(0) { $0 + $1.lowerBound.distance(to: $1.upperBound) + 1 } }
    /// Every day to check, whether it counts or not.
    public let toCheck: Int

    private let firstContinued: Day

    /// nil when the whole period is still to come.
    public init?(ledger whole: Ledger, scope: ExportScope, today: Day) {
        guard scope.range.lowerBound <= today else { return nil }
        self.scope = scope
        range = scope.range.lowerBound...min(scope.range.upperBound, today)
        let limited = Ledger(records: whole.records.map(scope.limited))
        ledger = Ledger(records: Array(limited.records(in: range)))

        var totals: [CountryCode: Total] = [:], counted = 0, crossings = 0, nowhere = 0, toCheck = 0, gaps: [ClosedRange<Day>] = []
        for record in ledger.records {
            for country in Set(record.countries) { totals[country, default: Total(country: country)].count.add(record, in: country) }
            if record.counts { counted += 1 }
            if Set(record.countries).count > 1 { crossings += 1 }
            if record.status == .manual, !record.counts { nowhere += 1 }
            guard record.isToCheck else { continue }
            toCheck += 1
            for country in record.alternatives { totals[country, default: Total(country: country)].possible += 1 }
            guard !record.counts else { continue }
            if let last = gaps.last, last.upperBound.distance(to: record.day) == 1 { gaps[gaps.count - 1] = last.lowerBound...record.day } else { gaps.append(record.day...record.day) }
        }
        self.totals = totals.values.sorted { ($1.count.days, $1.possible, $0.country) < ($0.count.days, $0.possible, $1.country) }
        self.counted = counted; self.crossings = crossings; self.nowhere = nowhere; self.toCheck = toCheck; self.gaps = gaps
        let known = whole.records(in: range)
        elsewhere = known.count { $0.status != .empty } - ledger.records.count { $0.status != .empty }

        func order(_ a: Stay, _ b: Stay) -> Bool { (a.first, a.last, a.country) < (b.first, b.last, b.country) }
        func line(_ stay: Stay, in ledger: Ledger) -> StayLine {
            var line = StayLine(stay: stay)
            for record in ledger.records(in: stay.first...stay.last) { line.count.add(record, in: stay.country) }
            return line
        }
        stays = ledger.stays().sorted(by: order).map { [range] stay in
            var line = line(stay, in: limited)
            line.startsBefore = stay.first == range.lowerBound && limited[stay.first.advanced(by: -1)].countries.contains(stay.country)
            line.endsAfter = stay.last == range.upperBound && stay.last < today && limited[stay.last.advanced(by: 1)].countries.contains(stay.country)
            return line
        }
        wholeStays = limited.stays().filter { [range] in $0.first <= range.upperBound && $0.last >= range.lowerBound }.sorted(by: order).map { line($0, in: limited) }
        firstContinued = whole.records.last { $0.status == .observed || $0.status == .manual }?.day ?? today
    }

    // MARK: Day by day

    public struct Proof: Hashable, Sendable {
        /// On the clocks of the place: "08:12".
        public var time: String
        public var place: String?
        public var position: String
        init(_ sighting: Sighting) {
            let zone = TimeZone(identifier: sighting.timeZoneID) ?? .gmt
            let minutes = Int((sighting.instant.timeIntervalSince1970 / 60).rounded(.down)) + zone.secondsFromGMT(for: sighting.instant) / 60
            let ofDay = (minutes % 1_440 + 1_440) % 1_440
            func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
            time = two(ofDay / 60) + ":" + two(ofDay % 60)
            place = sighting.place.flatMap { $0.isEmpty ? nil : $0 }
            position = Self.rounded(sighting.coordinate)
        }
        /// Two decimals, about a kilometre: enough for a town, not for an address.
        static func rounded(_ coordinate: Coordinate) -> String {
            [coordinate.latitude, coordinate.longitude].map {
                let hundredths = Int(($0 * 100).rounded()), size = abs(hundredths)
                return (hundredths < 0 ? "-" : "") + "\(size / 100)." + (size % 100 < 10 ? "0" : "") + "\(size % 100)"
            }.joined(separator: ", ")
        }
    }
    public struct DayLine: Hashable, Sendable {
        public var record: DayRecord
        public var basis: DayBasis
        /// The first and the last proof of the day in its countries; the same one when there is only one.
        public var first: Proof?, last: Proof?
        /// The towns, in order, without repeats.
        public var places: [String]
        public var positions: [String]
        /// What the user wrote about the day.
        public var note: String
        /// Other countries a day to check may have been in.
        public var alternatives: [CountryCode] { record.alternatives }
        /// The country of a day that was seen which only a journey explains.
        public var journey: [CountryCode] { record.countries.filter { record.status == .observed && record.assumed.contains($0) } }
    }

    /// One line per day that is known or to check, oldest first.
    public func days(sightings: [Sighting], overrides: [DayOverride]) -> [DayLine] {
        let proofs = Dictionary(grouping: sightings.lazy.filter { range.contains($0.day) }, by: \.day)
        let notes = Dictionary(overrides.map { ($0.day, $0.note) }, uniquingKeysWith: { first, _ in first })
        return ledger.records.filter { $0.status != .empty }.map { record in
            // A proof in another country than the day's, left out or corrected by hand, would contradict the line without a word.
            let seen = (proofs[record.day] ?? []).filter { record.countries.contains($0.country) && !record.assumed.contains($0.country) }.sorted { $0.instant < $1.instant }
            let isPhoto = Set(seen.map { $0.source == .photo })
            let basis: DayBasis = switch record.status {
            case .manual: .manual
            case .inferred: record.day > firstContinued ? .continued : .inferred
            case .unresolved, .empty: .toCheck
            case .observed: isPhoto.count == 2 ? .locationAndPhoto : isPhoto == [true] ? .photo : .location
            }
            func unique(_ texts: [String]) -> [String] { texts.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
            let all = seen.map(Proof.init)
            return DayLine(record: record, basis: basis, first: all.first, last: all.last, places: unique(all.compactMap(\.place)),
                           positions: unique([all.first, all.last].compactMap { $0?.position }), note: notes[record.day] ?? "")
        }
    }
}
