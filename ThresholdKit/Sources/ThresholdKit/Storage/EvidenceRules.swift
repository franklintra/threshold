import Foundation

// What a raw fix, a visit or a photo is worth. Plain functions on plain values, so that they can be read and tested alone.

/// A position as the system gives it, before its country is known.
public struct RawFix: Hashable, Sendable {
    public var instant: Date
    public var coordinate: Coordinate
    /// Metres; negative when the position is not valid.
    public var accuracy: Double
    public var altitude: Double?
    /// Metres per second; negative when unknown.
    public var speed: Double?
    public init(instant: Date, coordinate: Coordinate, accuracy: Double, altitude: Double? = nil, speed: Double? = nil) {
        self.instant = instant; self.coordinate = coordinate; self.accuracy = accuracy; self.altitude = altitude; self.speed = speed
    }
}

/// A place where the phone stayed. The system uses the distant past and the distant future for an end it does not know.
public struct RawVisit: Hashable, Sendable {
    public var coordinate: Coordinate
    public var accuracy: Double
    public var arrival: Date
    public var departure: Date
    public init(coordinate: Coordinate, accuracy: Double, arrival: Date, departure: Date) {
        self.coordinate = coordinate; self.accuracy = accuracy; self.arrival = arrival; self.departure = departure
    }
}

public enum FixRules {
    /// A position from a plane belongs to no country: the traveller did not enter it.
    static func isInFlight(speed: Double?, altitude: Double?) -> Bool { (speed ?? 0) > 100 || (altitude ?? 0) > 6_000 }

    /// `newest`: the instant of the last fix kept. The system often repeats an old one first. One from the future was made while the
    /// clock was wrong: it must not keep every fix out until its date comes.
    public static func isUsable(_ fix: RawFix, after newest: Date?, now: Date) -> Bool {
        let latest = now.addingTimeInterval(300)
        return fix.accuracy >= 0 && !isInFlight(speed: fix.speed, altitude: fix.altitude)
            && fix.instant < latest && (newest.map { fix.instant > $0 || $0 >= latest } ?? true)
    }
}

public enum VisitRules {
    /// One instant for each day the visit covers: its arrival, noon of the days between, its departure. A visit that still lasts gives
    /// its arrival only: the days after it are not over yet, and the next event will tell.
    public static func instants(of visit: RawVisit, in zone: TimeZone, now: Date) -> [Date] {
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

public enum PhotoRules {
    public struct Photo: Sendable {
        public var sighting: Sighting
        /// The date on which it reached the library, when that was long after it was taken. nil: the camera put it there.
        public var arrival: Day?
        public init(sighting: Sighting, arrival: Day?) { self.sighting = sighting; self.arrival = arrival }
    }

    public static func isUsable(taken: Date, coordinate: Coordinate, speed: Double?, altitude: Double?, now: Date) -> Bool {
        // Before phones had GPS, a place comes from a scan or a wrong clock. (0, 0) is what broken software writes.
        taken > oldest && taken < now.addingTimeInterval(86_400) && !FixRules.isInFlight(speed: speed, altitude: altitude)
            && !(abs(coordinate.latitude) < 0.001 && abs(coordinate.longitude) < 0.001)
    }
    private static let oldest = Day(2007, 1, 1).noonUTC

    /// The camera adds its photo at once, and a video when it ends: `taken` is then its end.
    public static func arrival(taken: Date, added: Date?) -> Day? { added.flatMap { $0.timeIntervalSince(taken) > 600 ? Day($0, in: .gmt) : nil } }

    /// More days than a person sends at once.
    static let movedDays = 100

    /// Marks the late photos as received, so that the reducer weighs them against the phone's own evidence. The library of an older phone
    /// is late too, but it brings the photos of many days on one date: these are the user's own.
    /// `own`: photos already known as the user's. PhotoKit reports one again when it changes, without the library it came with.
    public static func sightings(of photos: [Photo], own: Set<String> = []) -> [Sighting] {
        var days: [Day: Set<Day>] = [:]
        for photo in photos { if let arrival = photo.arrival { days[arrival, default: []].insert(photo.sighting.day) } }
        return photos.map { photo in
            var sighting = photo.sighting
            guard let arrival = photo.arrival else { return sighting }
            // A large library takes more than a day to arrive, and the last date may bring a few photos only.
            let isMoved = (-1...1).contains { days[arrival.advanced(by: $0)].map { $0.count >= movedDays } ?? false }
            if !isMoved, !(sighting.assetID.map(own.contains) ?? false) { sighting.isReceived = true }
            return sighting
        }
    }
}
