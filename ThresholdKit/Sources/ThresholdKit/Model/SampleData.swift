import Foundation

/// A made-up year for previews, the simulator pictures and tests. Nobody's real life.
public enum SampleData {
    public static let today = Day(2026, 10, 14)
    static let plan = "FR20 CH35 US14 CH22 FR31 IT9 FR12 GB18 CH25 FR20 IT12 US14 CH18 FR13 GB12 CH12"

    /// 287 days: CH 112, FR 96, GB 30, US 28, IT 21 before the travel days, which count twice; four inferred, three unresolved.
    public static let ledger: Ledger = {
        var records: [DayRecord] = [], day = Day(2026, 1, 1), before: CountryCode?
        for part in plan.split(separator: " ") {
            let country = CountryCode(String(part.prefix(2)))
            for i in 0..<(Int(part.dropFirst(2)) ?? 0) {
                records.append(DayRecord(day: day, status: .observed, countries: i == 0 && before != nil ? [before!, country] : [country]))
                day = day.advanced(by: 1)
            }
            before = country
        }
        for i in 40...43 { records[i].status = .inferred }
        for (i, guess) in zip(120...122, [["FR"], ["FR", "IT"], ["IT"]].map { $0.map { CountryCode($0) } }) {
            records[i] = DayRecord(day: records[i].day, status: .unresolved, countries: guess, candidates: [CountryCode("FR"), CountryCode("IT")], assumed: guess)
        }
        return Ledger(records: records)
    }()

    public static let rules: [Rule] = [
        Rule(name: "", countries: [CountryCode("CH")], window: .year(startMonth: 1, startDay: 1), limit: 183, isPinned: true),
        Rule(name: "", countries: [CountryCode("FR")], window: .year(startMonth: 1, startDay: 1), limit: 183),
        Rule(name: "", countries: [CountryCode("GB")], window: .rolling(days: 180), limit: 90),
    ]

    public static let colors = ["CH": 0, "FR": 1, "IT": 2, "GB": 3, "US": 4]

    /// Sightings that give a ledger like `ledger`, for tests of the whole path and the demo app.
    public static let archive: Archive = {
        let places: [String: (Double, Double, String)] = ["CH": (47.37, 8.54, "Zürich"), "FR": (48.86, 2.35, "Paris"), "IT": (45.46, 9.19, "Milano"),
                                                          "GB": (51.51, -0.13, "London"), "US": (40.71, -74.01, "New York")]
        var archive = Archive()
        for record in ledger.records where record.status == .observed {
            for (i, country) in record.countries.enumerated() {
                let p = places[country.rawValue]!
                archive.sightings.append(Sighting(instant: record.day.noonUTC.addingTimeInterval(Double(i) * 10_800), day: record.day, timeZoneID: "GMT",
                    country: country, coordinate: Coordinate(latitude: p.0, longitude: p.1), source: record.day.number % 3 == 0 ? .photo : .live, accuracy: 65, place: p.2))
            }
        }
        archive.rules = rules
        archive.settings.colors = colors
        archive.settings.onboarded = true
        archive.settings.visited = ["JP", "NO", "VA"].map { CountryCode($0) }
        return archive
    }()
}
