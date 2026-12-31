import Foundation
import Synchronization

/// Keeps the evidence small: a phone gives thousands of fixes and photos.
///
/// Reducing old evidence with new evidence gives the same days as reducing everything at once, in any split, as long as no sighting
/// is impossible. For impossible photos it holds when the new evidence is later than the old. A false photo that arrives after its
/// day was reduced has fewer sightings to contradict it, so it can stay; a real one is never lost that way.
public enum EvidenceReducer {
    /// Faster than any airliner, wind included.
    static let topSpeed = 1_100_000.0 / 3_600
    /// Metres that two sightings may differ without a journey: the position of a photo is not exact, and two can share a second.
    static let slack = 10_000.0
    /// A fix worse than this, in metres, does not add a country to a day.
    static let worstAccuracy = 5_000.0

    /// For each day and country, keeps the first and the last sighting of each source, plus every change of country, so that the order
    /// of the day is not lost. Drops impossible ones (see docs/design.md). The result does not depend on the order of the input.
    public static func reduce(_ sightings: [Sighting]) -> [Sighting] { reduce(sightings, borderDistance: BorderDistances.shared.distance) }

    static func reduce(_ sightings: [Sighting], borderDistance: (Coordinate) -> Double) -> [Sighting] {
        var sorted = sightings.sorted(by: precedes)
        dropRepeats(&sorted)
        sorted = dropImpossible(sorted)

        var days: [Day: [Int]] = [:]
        for (i, s) in sorted.enumerated() { days[s.day, default: []].append(i) }
        var kept = [Bool](repeating: false, count: sorted.count)
        for day in days.values {
            let vague = day.map { isVague(sorted[$0], borderDistance) }
            for i in thin(day.map { sorted[$0] }, vague: vague) { kept[day[i]] = true }
        }
        return zip(sorted, kept).filter(\.1).map(\.0)
    }

    // MARK: Order and repeats

    /// A total order, so that the input order never matters. A sighting with a town comes before its twin without one.
    private static func precedes(_ a: Sighting, _ b: Sighting) -> Bool {
        if a.instant != b.instant { return a.instant < b.instant }
        if a.country != b.country { return a.country < b.country }
        if a.source != b.source { return a.source.rawValue < b.source.rawValue }
        if a.day != b.day { return a.day < b.day }
        if (a.place == nil) != (b.place == nil) { return a.place != nil }
        return a.id.uuidString < b.id.uuidString
    }
    /// A second scan of the library gives the same photos with new identifiers.
    private static func dropRepeats(_ sorted: inout [Sighting]) {
        var result: [Sighting] = []
        result.reserveCapacity(sorted.count)
        for s in sorted {
            if let last = result.last, last.instant == s.instant, last.country == s.country, last.source == s.source, last.day == s.day { continue }
            result.append(s)
        }
        sorted = result
    }

    // MARK: Impossible photos

    /// Drops each photo that no journey joins to a sighting before it nor to one after it, when a journey does join these two.
    /// It looks at every sighting within reach and not at the two neighbours only: several false photos in a row would protect each
    /// other, and one pass would not be enough. Dropped photos still speak against others; a second run, with fewer witnesses, then
    /// drops nothing more.
    private static func dropImpossible(_ sorted: [Sighting]) -> [Sighting] {
        let points = sorted.map(Point.init)
        /// After this time the farthest place on Earth is within reach.
        let longest = Double.pi * Point.earth / topSpeed
        return sorted.indices.filter { i in
            guard sorted[i].source == .photo else { return true }
            var before: [Int] = [], after: [Int] = []
            var j = i - 1
            while j >= 0, points[i].time - points[j].time < longest {
                if !points[j].reaches(points[i]) { before.append(j) }
                j -= 1
            }
            guard !before.isEmpty else { return true }
            j = i + 1
            while j < points.count, points[j].time - points[i].time < longest {
                if !points[i].reaches(points[j]) { after.append(j) }
                j += 1
            }
            return !before.contains { b in after.contains { points[b].reaches(points[$0]) } }
        }.map { sorted[$0] }
    }

    /// A place on the unit sphere: a straight line between two costs far less than a great circle, and mostly decides.
    private struct Point {
        static let earth = 6_371_000.0
        let time: Double
        let position: SIMD3<Double>
        let error: Double

        init(_ s: Sighting) {
            let r = Double.pi / 180, latitude = s.coordinate.latitude * r, longitude = s.coordinate.longitude * r
            time = s.instant.timeIntervalSinceReferenceDate
            position = SIMD3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
            error = max(0, s.accuracy ?? 0)
        }
        func reaches(_ other: Point) -> Bool {
            let range = abs(other.time - time) * topSpeed + slack + error + other.error
            let d = position - other.position, line = (d * d).sum().squareRoot() * Self.earth
            if line > range { return false }
            if line * .pi / 2 <= range { return true }
            return 2 * Self.earth * asin(min(1, line / (2 * Self.earth))) <= range
        }
    }

    // MARK: Days

    private static func isVague(_ s: Sighting, _ borderDistance: (Coordinate) -> Double) -> Bool {
        guard s.source != .photo, let accuracy = s.accuracy else { return false }
        return accuracy < 0 || accuracy > worstAccuracy || borderDistance(s.coordinate) <= accuracy
    }

    /// The indices to keep of one day, which is in order of time.
    private static func thin(_ day: [Sighting], vague: [Bool]) -> [Int] {
        var indices = Array(day.indices)
        // A vague fix cannot tell on which side of a border it is. In a day of several countries it says nothing, not even the order.
        // With vague fixes alone, the first one names the country.
        if Set(day.map(\.country)).count > 1 {
            indices = vague.contains(false) ? indices.filter { !vague[$0] } : indices.filter { day[$0].country == day[0].country }
        }
        struct Group: Hashable { var country: CountryCode; var source: Sighting.Source; var vague: Bool }
        var first: [Group: Int] = [:], last: [Group: Int] = [:], kept = Set<Int>()
        for (n, i) in indices.enumerated() {
            // Apart, because the clear fixes of a day must survive until another country makes the vague ones useless.
            let group = Group(country: day[i].country, source: day[i].source, vague: vague[i])
            if first[group] == nil { first[group] = i }
            last[group] = i
            if n > 0, day[indices[n - 1]].country != day[i].country { kept.formUnion([indices[n - 1], i]) }
        }
        return Array(kept.union(first.values).union(last.values))
    }
}

/// Remembers the distances: a reduction asks again for the fixes that it kept the last time.
private final class BorderDistances: Sendable {
    static let shared = BorderDistances()
    private let known = Mutex<[Coordinate: Double]>([:])

    func distance(_ coordinate: Coordinate) -> Double {
        if let distance = known.withLock({ $0[coordinate] }) { return distance }
        let distance = CountryIndex.shared.match(coordinate).borderDistance
        known.withLock {
            if $0.count >= 50_000 { $0.removeAll() }
            $0[coordinate] = distance
        }
        return distance
    }
}
