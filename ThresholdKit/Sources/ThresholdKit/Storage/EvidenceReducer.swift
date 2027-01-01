import Foundation
import Synchronization

/// Keeps the evidence small: a phone gives thousands of fixes and photos.
///
/// Reducing old evidence with new evidence gives each day the same proven countries as reducing everything at once, in any split, as long
/// as no sighting is impossible. For impossible photos it holds when the new evidence is later than the old. A false photo that arrives
/// after its day was reduced meets one sighting for every three hours of it, so it can stay when its place is less than some 3,000 km
/// away; a real one is never lost that way.
public enum EvidenceReducer {
    /// Faster than any airliner, wind included.
    static let topSpeed = 1_100_000.0 / 3_600
    /// Metres that two sightings may differ without a journey: the position of a photo is not exact, and two can share a second.
    static let slack = 10_000.0
    /// A fix worse than this, in metres, does not add a country to a day.
    static let worstAccuracy = 5_000.0
    /// A photo worse than this, in metres, was taken in a plane or far from any antenna: its place is the last one the phone knew.
    static let worstPhotoAccuracy = 25_000.0
    /// The first sighting of each such part of the day stays, in seconds: a false photo that comes later must still meet a witness.
    static let witnessInterval = 10_800.0

    /// For each day and country, keeps the first and the last sighting of each source, plus every change of country, so that the order
    /// of the day is not lost. Drops impossible and contradicted ones (see docs/design.md). The result does not depend on the order of
    /// the input.
    public static func reduce(_ sightings: [Sighting]) -> [Sighting] { reduce(sightings, borderDistance: BorderDistances.shared.distance) }

    static func reduce(_ sightings: [Sighting], borderDistance: (Coordinate) -> Double) -> [Sighting] {
        var sorted = sightings.filter { !isUseless($0) }.sorted(by: precedes)
        dropRepeats(&sorted)
        // The phone's own evidence first: a photo that someone sent says nothing against it.
        var kept = dropImpossible(sorted.filter { !isReceived($0) }) { $0.source == .photo }
        kept = eachDay(kept) { withoutVague($0, $0.map { isVague($0, borderDistance) }) }
        let received = notContradicted(sorted.filter(isReceived), by: kept)
        if !received.isEmpty { kept = dropImpossible((kept + received).sorted(by: precedes), judging: isReceived) }
        return eachDay(kept) { thin($0, vague: $0.map { isVague($0, borderDistance) }) }
    }
    /// Whether a fix may come from the other side of a border, so that a better one is worth asking for.
    public static func isVague(_ fix: Sighting) -> Bool { isVague(fix, BorderDistances.shared.distance) }

    /// A photo that the next reduction drops, whatever the other evidence says.
    public static func isUseless(_ s: Sighting) -> Bool { s.source == .photo && (s.accuracy ?? 0) > worstPhotoAccuracy }

    private static func isReceived(_ s: Sighting) -> Bool { s.isReceived == true }
    /// Keeps of each day the indices that `choose` gives, in the same order.
    private static func eachDay(_ sorted: [Sighting], _ choose: ([Sighting]) -> [Int]) -> [Sighting] {
        var days: [Day: [Int]] = [:]
        for (i, s) in sorted.enumerated() { days[s.day, default: []].append(i) }
        var kept = [Bool](repeating: false, count: sorted.count)
        for day in days.values { for i in choose(day.map { sorted[$0] }) { kept[day[i]] = true } }
        return zip(sorted, kept).filter(\.1).map(\.0)
    }

    // MARK: Order and repeats

    /// A total order, so that the input order never matters. The phone's own photo comes before a copy that someone sent back, and a
    /// sighting with a town before its twin without one.
    private static func precedes(_ a: Sighting, _ b: Sighting) -> Bool {
        if a.instant != b.instant { return a.instant < b.instant }
        if a.country != b.country { return a.country < b.country }
        if a.source != b.source { return a.source.rawValue < b.source.rawValue }
        if a.day != b.day { return a.day < b.day }
        if isReceived(a) != isReceived(b) { return isReceived(b) }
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
    private static func dropImpossible(_ sorted: [Sighting], judging isJudged: (Sighting) -> Bool) -> [Sighting] {
        let points = sorted.map(Point.init)
        /// After this time the farthest place on Earth is within reach.
        let longest = Double.pi * Point.earth / topSpeed
        return sorted.indices.filter { i in
            guard isJudged(sorted[i]) else { return true }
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

    /// Drops the received photos that the phone itself contradicts: it has evidence of its own that day, and none in that country from
    /// the day before to the day after. With a visit that day the days around it do not help: the phone was followed, and someone who
    /// stays one day longer sends photos too. They are judged at each reduction, because the evidence of a day can come after the photo.
    private static func notContradicted(_ received: [Sighting], by own: [Sighting]) -> [Sighting] {
        guard !received.isEmpty else { return [] }
        var countries: [Day: Set<CountryCode>] = [:]
        for s in own { countries[s.day, default: []].insert(s.country) }
        let followed = Set(own.lazy.filter { $0.source == .visit }.map(\.day))
        return received.filter { s in
            let around = followed.contains(s.day) ? 0...0 : -1...1
            return countries[s.day] == nil || around.contains { countries[s.day.advanced(by: $0)]?.contains(s.country) == true }
        }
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

    /// A vague fix cannot tell on which side of a border it is. In a day of several countries it says nothing, not even the order.
    /// With vague fixes alone, the first one names the country.
    private static func withoutVague(_ day: [Sighting], _ vague: [Bool]) -> [Int] {
        guard Set(day.map(\.country)).count > 1 else { return Array(day.indices) }
        return vague.contains(false) ? day.indices.filter { !vague[$0] } : day.indices.filter { day[$0].country == day[0].country }
    }

    /// The indices to keep of one day, which is in order of time.
    private static func thin(_ day: [Sighting], vague: [Bool]) -> [Int] {
        struct Group: Hashable { var country: CountryCode; var source: Sighting.Source; var vague: Bool; var received: Bool }
        var first: [Group: Int] = [:], last: [Group: Int] = [:], witnesses: [Int: Int] = [:], kept = Set<Int>()
        for (i, s) in day.enumerated() {
            // Apart, because the clear fixes of a day must survive until another country makes the vague ones useless, and the phone's own
            // photos until they contradict one that it received.
            let group = Group(country: s.country, source: s.source, vague: vague[i], received: isReceived(s))
            if first[group] == nil { first[group] = i }
            last[group] = i
            let part = Int((s.instant.timeIntervalSinceReferenceDate / witnessInterval).rounded(.down))
            if !group.received, witnesses[part] == nil { witnesses[part] = i }
            if i > 0, day[i - 1].country != s.country { kept.formUnion([i - 1, i]) }
        }
        return Array(kept.union(first.values).union(last.values).union(witnesses.values))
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
