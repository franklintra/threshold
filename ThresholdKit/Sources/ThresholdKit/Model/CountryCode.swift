import Foundation

/// An ISO 3166-1 alpha-2 code ("CH"), or `internationalWaters`.
public struct CountryCode: RawRepresentable, Hashable, Sendable, Comparable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue.uppercased() }
    public init(_ code: String) { self.init(rawValue: code) }

    /// At sea or in the air, far from every coast. It is a presence outside every country.
    public static let internationalWaters = CountryCode("XZ")

    public static func < (a: CountryCode, b: CountryCode) -> Bool { a.rawValue < b.rawValue }

    /// The flag emoji; a wave for international waters.
    public var flag: String {
        guard self != .internationalWaters, rawValue.count == 2 else { return "🌊" }
        return String(String.UnicodeScalarView(rawValue.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
    }

    /// The country's name in `locale`. The app localizes international waters itself.
    public func name(in locale: Locale = .current) -> String {
        locale.localizedString(forRegionCode: rawValue) ?? rawValue
    }
}

extension CountryCode: Codable {
    public init(from decoder: Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }
}
