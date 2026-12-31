import Foundation

/// Finds the country of a coordinate with borders kept in the app: nothing leaves the phone.
public final class CountryIndex: Sendable {
    public struct Match: Hashable, Sendable {
        public var country: CountryCode
        /// Metres to the nearest border of another country; `.infinity` when it is far (over 50 km).
        public var borderDistance: Double
        /// False when a fix this inaccurate could as well be on the other side.
        public func isCertain(accuracy: Double) -> Bool { borderDistance > accuracy }
    }
    /// A country's outline for the map: rings of longitude and latitude, simplified.
    public struct Shape: Sendable, Identifiable {
        public var country: CountryCode
        public var polygons: [[[Coordinate]]]
        public var id: CountryCode { country }
    }

    /// Loads its data once, on first use. Safe from any thread.
    public static let shared = CountryIndex()

    /// Under 25 km from a coast it gives that country; further, `.internationalWaters`.
    public func match(_ coordinate: Coordinate) -> Match {
        Match(country: .internationalWaters, borderDistance: .infinity) // STUB: geo
    }
    /// Simplified outlines of every country, for drawing.
    public var shapes: [Shape] { [] } // STUB: geo
    /// Every country the index knows, sorted by code.
    public var countries: [CountryCode] { [] } // STUB: geo
    /// The time zone at a coordinate: the nearest tz-database place of the same country, else the nautical zone.
    public func timeZone(at coordinate: Coordinate, in country: CountryCode) -> TimeZone {
        TimeZone(secondsFromGMT: Int((coordinate.longitude / 15).rounded()) * 3_600) ?? .gmt // STUB: geo
    }
}

extension Sighting {
    /// Makes a sighting from a raw fix: finds its country, its time zone and its civil date.
    public init(instant: Date, coordinate: Coordinate, source: Source, accuracy: Double? = nil, place: String? = nil, assetID: String? = nil,
                index: CountryIndex = .shared) {
        let country = index.match(coordinate).country
        let zone = index.timeZone(at: coordinate, in: country)
        self.init(instant: instant, day: Day(instant, in: zone), timeZoneID: zone.identifier, country: country, coordinate: coordinate,
                  source: source, accuracy: accuracy, place: place, assetID: assetID)
    }
}
