import Foundation
import ThresholdKit

// What a raw fix, a visit or a photo is worth. Plain functions on plain values, so that they can be read and tested alone.

/// A position as the system gives it, before its country is known.
struct RawFix: Hashable, Sendable {
    var instant: Date
    var coordinate: Coordinate
    /// Metres; negative when the position is not valid.
    var accuracy: Double
    var altitude: Double?
    /// Metres per second; negative when unknown.
    var speed: Double?
}

/// A place where the phone stayed. The system uses the distant past and the distant future for an end it does not know.
struct RawVisit: Hashable, Sendable {
    var coordinate: Coordinate
    var accuracy: Double
    var arrival: Date
    var departure: Date
}

enum FixRules {
    /// A position from a plane belongs to no country: the traveller did not enter it.
    static func isInFlight(speed: Double?, altitude: Double?) -> Bool { (speed ?? 0) > 100 || (altitude ?? 0) > 6_000 }

    /// `newest`: the instant of the last fix kept. The system often repeats an old one first.
    static func isUsable(_ fix: RawFix, after newest: Date?, now: Date) -> Bool {
        fix.accuracy >= 0 && !isInFlight(speed: fix.speed, altitude: fix.altitude)
            && fix.instant > (newest ?? .distantPast) && fix.instant < now.addingTimeInterval(300)
    }

    /// A doubtful position (near a border, or over 5 km wide) can confirm a day or start one, but not add a country to it.
    static func isWelcome(_ sighting: Sighting, isCertain: Bool, among known: [Sighting]) -> Bool {
        if isCertain, (sighting.accuracy ?? 0) <= 5_000 { return true }
        let countries = Set(known.lazy.filter { $0.day == sighting.day }.map(\.country))
        return countries.isEmpty || countries.contains(sighting.country)
    }
}

enum VisitRules {
    /// One instant for each day the visit covers: its arrival, noon of the days between, its departure. A visit that still lasts gives
    /// its arrival only: the days after it are not over yet, and the next event will tell.
    static func instants(of visit: RawVisit, in zone: TimeZone, now: Date) -> [Date] {
        guard visit.accuracy >= 0 else { return [] }
        let latest = now.addingTimeInterval(300)
        let arrival = visit.arrival > .distantPast && visit.arrival < latest ? visit.arrival : nil
        let departure = visit.departure < latest ? visit.departure : nil
        guard let arrival else { return departure.map { [$0] } ?? [] }
        guard let departure, departure > arrival else { return [arrival] }
        let first = Day(arrival, in: zone), last = Day(departure, in: zone)
        guard first < last else { return [arrival] }
        let between = first.distance(to: last) > 1 ? Array(stride(from: first.advanced(by: 1), to: last, by: 1)) : []
        return [arrival] + between.map { $0.noonUTC.addingTimeInterval(-Double(zone.secondsFromGMT(for: $0.noonUTC))) } + [departure]
    }
}

enum PhotoRules {
    struct Photo: Sendable {
        var sighting: Sighting
        /// It reached the library long after it was taken: someone sent it, or it was imported.
        var isLate: Bool
    }

    static func isUsable(taken: Date, coordinate: Coordinate, speed: Double?, altitude: Double?, now: Date) -> Bool {
        // Before phones had GPS, a place comes from a scan or a wrong clock. (0, 0) is what broken software writes.
        taken > oldest && taken < now.addingTimeInterval(86_400) && !FixRules.isInFlight(speed: speed, altitude: altitude)
            && !(abs(coordinate.latitude) < 0.001 && abs(coordinate.longitude) < 0.001)
    }
    private static let oldest = Day(2007, 1, 1).noonUTC

    /// The camera adds its photo at once. A synced one keeps that date.
    static func isLate(taken: Date, added: Date?) -> Bool { added.map { $0.timeIntervalSince(taken) > 600 } ?? false }

    /// Drops the late photos that the phone itself contradicts: it has evidence of its own that day, and none in that country from the
    /// day before to the day after. A library imported as a whole has only late photos, so it stays.
    static func trusted(_ photos: [Photo], known: [Sighting]) -> [Sighting] {
        var own: [Day: Set<CountryCode>] = [:]
        for sighting in known { own[sighting.day, default: []].insert(sighting.country) }
        for photo in photos where !photo.isLate { own[photo.sighting.day, default: []].insert(photo.sighting.country) }
        return photos.compactMap { photo in
            let day = photo.sighting.day
            let contradicted = photo.isLate && own[day] != nil && !(-1...1).contains { own[day.advanced(by: $0)]?.contains(photo.sighting.country) == true }
            return contradicted ? nil : photo.sighting
        }
    }
}
