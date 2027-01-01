import Foundation

/// The time-zone places of zones.bin: those of the tz database, and towns in the countries that have several zones.
struct Zones: Sendable {
    private struct Place { var zone: Int, latitude: Double, longitude: Double }
    private let names: [String]
    private let places: [CountryCode: [Place]]

    init(data: Data) {
        var reader = ByteReader(data)
        reader.expect("THZ1")
        names = (0..<reader.int()).map { _ in reader.text(reader.int()) }
        var places: [CountryCode: [Place]] = [:]
        for _ in 0..<reader.int() {
            let code = CountryCode(reader.text(2))
            places[code] = (0..<reader.int()).map { _ in
                let zone = reader.int(), latitude = reader.signed()
                return Place(zone: zone, latitude: Double(latitude) / 100, longitude: Double(reader.signed()) / 100)
            }
        }
        self.places = places
    }

    func nearest(to coordinate: Coordinate, in country: CountryCode) -> TimeZone? {
        guard let places = places[country] else { return nil }
        // On the unit sphere the nearest point has the largest dot product: no wrap at 180 degrees to care about.
        let r = Double.pi / 180
        let z = sin(coordinate.latitude * r), flat = cos(coordinate.latitude * r), longitude = coordinate.longitude * r
        func closeness(_ p: Place) -> Double { z * sin(p.latitude * r) + flat * cos(p.latitude * r) * cos(p.longitude * r - longitude) }
        let best = places.count == 1 ? places.first : places.max { closeness($0) < closeness($1) }
        return best.flatMap { TimeZone(identifier: names[$0.zone]) }
    }
}
