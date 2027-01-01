import Foundation
@testable import ThresholdKit

extension CountryCode: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self.init(value) }
}
/// Not a literal of `Day`: that would take over `Day("2026-02-29")`, which must stay nil.
func date(_ text: String) -> Day { Day(text)! }

/// SplitMix64: the same numbers on every run.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed) }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
}

enum Make {
    static let places: [String: (Double, Double)] = ["CH": (47.37, 8.54), "FR": (48.86, 2.35), "IT": (45.46, 9.19), "GB": (51.51, -0.13),
                                                     "US": (40.71, -74.01), "AU": (-33.87, 151.21), "DE": (52.52, 13.40)]

    /// A sighting in the main city of a country, on a UTC clock.
    static func seen(_ day: Day, _ country: String, at hour: Double = 12, _ source: Sighting.Source = .live, accuracy: Double? = nil) -> Sighting {
        let p = places[country] ?? (0, -140)
        return Sighting(instant: day.noonUTC.addingTimeInterval((hour - 12) * 3_600), day: day, timeZoneID: "GMT", country: CountryCode(country),
                        coordinate: Coordinate(latitude: p.0, longitude: p.1), source: source, accuracy: accuracy)
    }
    /// A photo that someone sent, or that came with the library of another phone.
    static func received(_ day: Day, _ country: String, at hour: Double = 12) -> Sighting {
        var photo = seen(day, country, at: hour, .photo)
        photo.isReceived = true
        return photo
    }

    /// "CH FR+ch ~CH =IT . FR?FR+IT FR!US ?FR+IT -": observed, observed with an assumed country in small letters, inferred, set by hand,
    /// counted nowhere, guessed among candidates, observed with a doubt, unresolved without a guess, unresolved with nothing to say.
    static func ledger(from first: Day, _ text: String) -> Ledger {
        Ledger(records: text.split(separator: " ").enumerated().map { i, word in
            let day = first.advanced(by: i)
            func list(_ s: Substring) -> [CountryCode] { s.split(separator: "+").map { CountryCode(String($0)) } }
            switch word.first {
            case ".": return DayRecord(day: day, status: .manual)
            case "-": return DayRecord(day: day, status: .unresolved)
            case "?": return DayRecord(day: day, status: .unresolved, candidates: list(word.dropFirst()))
            case "~": return DayRecord(day: day, status: .inferred, countries: list(word.dropFirst()))
            case "=": return DayRecord(day: day, status: .manual, countries: list(word.dropFirst()))
            default: break
            }
            if let i = word.firstIndex(of: "?") {
                let guess = list(word[..<i])
                return DayRecord(day: day, status: .unresolved, countries: guess, candidates: list(word[i...].dropFirst()), assumed: guess)
            }
            let parts = word.split(separator: "!"), countries = list(parts[0])
            return DayRecord(day: day, status: .observed, countries: countries, candidates: parts.count > 1 ? countries + list(parts[1]) : [],
                             assumed: list(Substring(parts[0].split(separator: "+").filter { $0 == $0.lowercased() }.joined(separator: "+"))))
        })
    }
    /// The same country on every day of the ranges, and another country between them.
    static func ledger(from first: Day, through last: Day, _ country: CountryCode, on ranges: [ClosedRange<Day>], elsewhere: CountryCode = "AU") -> Ledger {
        Ledger(records: stride(from: first, through: last, by: 1).map { day in
            DayRecord(day: day, status: .observed, countries: [ranges.contains { $0.contains(day) } ? country : elsewhere])
        })
    }
    static func randomLedger(from first: Day, days: Int, _ rng: inout Seeded) -> Ledger {
        let pool: [CountryCode] = ["CH", "FR", "IT", "XZ"]
        var words: [DayRecord] = [], here = pool[0]
        for i in 0..<days {
            let day = first.advanced(by: i)
            if rng.chance(0.1) {
                let before = here
                here = pool.randomElement(using: &rng)!
                words.append(DayRecord(day: day, status: .observed, countries: before == here ? [here] : [before, here], assumed: before != here && rng.chance(0.5) ? [before] : []))
            } else if rng.chance(0.15) {
                let other = pool.filter { $0 != here }.randomElement(using: &rng)!
                let guess = [[], [here], [here], [here, other]].randomElement(using: &rng)!
                words.append(DayRecord(day: day, status: .unresolved, countries: guess, candidates: [here, other], assumed: guess))
            } else if rng.chance(0.03) {
                words.append(DayRecord(day: day, status: .observed, countries: [here], candidates: [here, "US"]))
            } else {
                words.append(DayRecord(day: day, status: rng.chance(0.2) ? .inferred : .observed, countries: [here]))
            }
        }
        return Ledger(records: words)
    }

    /// A journey that a person could make: sightings every few hours, and between two cities the time a plane needs.
    static func journey(from first: Day, days: Int, vague: Double = 0, _ rng: inout Seeded) -> [Sighting] {
        var result: [Sighting] = [], city = "CH", time = first.noonUTC
        let end = first.advanced(by: days).noonUTC
        while time < end {
            let p = places[city]!, zone = TimeZone(secondsFromGMT: Int((p.1 / 15).rounded()) * 3_600)!
            let source = Sighting.Source.allCases.randomElement(using: &rng)!, isVague = source != .photo && rng.chance(vague)
            result.append(Sighting(instant: time, day: Day(time, in: zone), timeZoneID: zone.identifier,
                                   country: isVague && rng.chance(0.5) ? "LI" : CountryCode(city),
                                   coordinate: Coordinate(latitude: p.0 + .random(in: -0.01...0.01, using: &rng), longitude: p.1), source: source,
                                   accuracy: source == .photo ? nil : isVague ? 9_000 : 65))
            time += .random(in: 600...30_000, using: &rng)
            if rng.chance(0.2) {
                let next = places.keys.sorted().randomElement(using: &rng)!, q = places[next]!
                time += Coordinate(latitude: p.0, longitude: p.1).distance(to: Coordinate(latitude: q.0, longitude: q.1)) / 230
                city = next
            }
        }
        return result
    }
}
