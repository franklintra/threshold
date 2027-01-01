import Foundation

public struct Coordinate: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
    /// Great-circle distance in metres.
    public func distance(to other: Coordinate) -> Double {
        let r = Double.pi / 180
        let a = pow(sin((other.latitude - latitude) * r / 2), 2)
            + cos(latitude * r) * cos(other.latitude * r) * pow(sin((other.longitude - longitude) * r / 2), 2)
        return 2 * 6_371_000 * asin(min(1, a.squareRoot()))
    }
}

/// One proof that the phone was in a country at an instant.
public struct Sighting: Identifiable, Hashable, Codable, Sendable {
    public enum Source: String, Codable, Sendable, CaseIterable { case live, visit, photo }

    public var id: UUID
    public var instant: Date
    /// The civil date at the place itself, not where the phone is now.
    public var day: Day
    public var timeZoneID: String
    public var country: CountryCode
    public var coordinate: Coordinate
    public var source: Source
    /// Horizontal accuracy in metres, when the source gives one.
    public var accuracy: Double?
    /// A town, when known. Never needed for a count.
    public var place: String?
    /// PhotoKit's local identifier of the photo.
    public var assetID: String?
    /// True for a photo that someone may have sent, because it reached the library long after it was taken. nil: the phone's own.
    public var isReceived: Bool?

    public init(id: UUID = UUID(), instant: Date, day: Day, timeZoneID: String, country: CountryCode, coordinate: Coordinate,
                source: Source, accuracy: Double? = nil, place: String? = nil, assetID: String? = nil, isReceived: Bool? = nil) {
        self.id = id; self.instant = instant; self.day = day; self.timeZoneID = timeZoneID; self.country = country
        self.coordinate = coordinate; self.source = source; self.accuracy = accuracy; self.place = place; self.assetID = assetID
        self.isReceived = isReceived
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.value(.id, default: UUID()), instant: try c.decode(Date.self, forKey: .instant), day: try c.decode(Day.self, forKey: .day),
                  timeZoneID: try c.value(.timeZoneID, default: "GMT"), country: try c.decode(CountryCode.self, forKey: .country),
                  coordinate: try c.decode(Coordinate.self, forKey: .coordinate), source: try c.decode(Source.self, forKey: .source),
                  accuracy: try c.decodeIfPresent(Double.self, forKey: .accuracy), place: try c.decodeIfPresent(String.self, forKey: .place),
                  assetID: try c.decodeIfPresent(String.self, forKey: .assetID), isReceived: try c.decodeIfPresent(Bool.self, forKey: .isReceived))
    }
}

/// What the user says about a day. It wins over every sighting.
public struct DayOverride: Hashable, Codable, Sendable {
    public var day: Day
    /// In the order of the day. Empty: the user says the day counts nowhere.
    public var countries: [CountryCode]
    public var note: String
    public init(day: Day, countries: [CountryCode], note: String = "") { self.day = day; self.countries = countries; self.note = note }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(day: try c.decode(Day.self, forKey: .day), countries: try c.decode([CountryCode].self, forKey: .countries),
                  note: try c.value(.note, default: ""))
    }
}

extension KeyedDecodingContainer {
    /// For fields that older files do not have. Synthesized decoders throw on them.
    func value<T: Decodable>(_ key: Key, default fallback: T) throws -> T { try decodeIfPresent(T.self, forKey: key) ?? fallback }
}
