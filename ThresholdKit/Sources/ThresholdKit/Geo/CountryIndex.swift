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

    /// How far from a coast a position still counts for its country.
    static let coastLimit = 25_000.0
    private static let borderLimit = 50_000.0
    private let world: World
    private let zones: Zones

    init() {
        func load(_ name: String) -> Data {
            guard let url = Bundle.module.url(forResource: name, withExtension: "bin"), let data = try? Data(contentsOf: url) else {
                fatalError("\(name).bin is missing from the app")
            }
            return data
        }
        world = World(data: load("world"))
        zones = Zones(data: load("zones"))
    }

    /// Under 25 km from a coast it gives that country; further, `.internationalWaters`.
    public func match(_ coordinate: Coordinate) -> Match {
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite else { return Match(country: .internationalWaters, borderDistance: .infinity) }
        let x = coordinate.longitude.wrapped * World.unit, y = min(90, max(-90, coordinate.latitude)) * World.unit
        var country = world.country(x: x, y: y)
        if country == 0 {
            guard let coast = world.nearest(x: x, y: y, limit: Self.borderLimit) else { return Match(country: .internationalWaters, borderDistance: .infinity) }
            guard coast.metres <= Self.coastLimit else { return Match(country: .internationalWaters, borderDistance: coast.metres) }
            country = coast.left != 0 ? coast.left : coast.right
        }
        let border = world.nearest(x: x, y: y, limit: Self.borderLimit, excluding: country)
        return Match(country: world.codes[country - 1], borderDistance: border?.metres ?? .infinity)
    }

    /// How fine an outline is. The levels are made together: each one is a part of the next, and neighbours always share their border.
    public enum Detail: Int, Sendable, CaseIterable {
        /// For the whole world, a continent, and a country on the screen.
        case world, continent, country
    }
    /// Simplified outlines of every country, for drawing. Keep the result: each call builds it again.
    public var shapes: [Shape] { shapes(.continent) }
    public func shapes(_ detail: Detail) -> [Shape] { world.shapes(level: detail.rawValue) }
    /// The borders between two countries, each line once, simplified like the outlines.
    public func borders(_ detail: Detail) -> [[Coordinate]] { world.borders(level: detail.rawValue) }

    /// Every country the index knows, sorted by code.
    public var countries: [CountryCode] { world.codes }

    /// The time zone at a coordinate: the nearest tz-database place of the same country, else the nautical zone.
    public func timeZone(at coordinate: Coordinate, in country: CountryCode) -> TimeZone {
        if let zone = zones.nearest(to: coordinate, in: country) { return zone }
        let hours = coordinate.longitude.isFinite ? Int((coordinate.longitude.wrapped / 15).rounded()) : 0
        return TimeZone(secondsFromGMT: hours * 3_600) ?? .gmt
    }
}

extension Double {
    /// A longitude between -180 and 180.
    fileprivate var wrapped: Double { (-180...180).contains(self) ? self : self - (self / 360).rounded() * 360 }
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
