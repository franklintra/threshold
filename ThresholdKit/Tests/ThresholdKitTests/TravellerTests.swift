import Foundation
import Testing
@testable import ThresholdKit

/// A made-up traveller lives four months with the phone in the pocket, and others send photos of places where the traveller was not.
/// The evidence comes in the order in which the app would get it, and the ledger must be the truth.
@Suite struct TravellerTests {
    struct Event { var at: Date; var tracked: [Sighting] = []; var photos: [PhotoRules.Photo] = [] }
    let first = date("2026-01-01"), cities = ["AU", "CH", "FR", "GB", "IT", "US"]

    func zone(_ city: String) -> TimeZone { TimeZone(secondsFromGMT: Int((Make.places[city]!.1 / 15).rounded()) * 3_600)! }
    func place(_ city: String) -> Coordinate { Coordinate(latitude: Make.places[city]!.0, longitude: Make.places[city]!.1) }
    func seen(_ city: String, _ instant: Date, _ source: Sighting.Source) -> Sighting {
        Sighting(instant: instant, day: Day(instant, in: zone(city)), timeZoneID: "GMT", country: CountryCode(city), coordinate: place(city), source: source)
    }

    @Test(arguments: 0..<4) func theLedgerIsTheTruth(seed: Int) {
        var rng = Seeded(seed), truth: [Day: Set<CountryCode>] = [:], events: [Event] = []
        var city = "CH", arrival = first.noonUTC
        while arrival < first.advanced(by: 120).noonUTC {
            let departure = arrival + .random(in: 14_400...864_000, using: &rng)
            events.append(Event(at: arrival, tracked: [seen(city, arrival, .live)]))
            for _ in 0..<Int.random(in: 0...12, using: &rng) {
                let taken = Date(timeInterval: .random(in: 0..<departure.timeIntervalSince(arrival), using: &rng), since: arrival)
                events.append(Event(at: taken, photos: [PhotoRules.Photo(sighting: seen(city, taken, .photo), arrival: nil)]))
            }
            // The system tells of the visit when it is over.
            let visit = RawVisit(coordinate: place(city), accuracy: 50, arrival: arrival, departure: departure)
            let visits = VisitRules.instants(of: visit, in: zone(city), now: departure).map { seen(city, $0, .visit) }
            for s in visits { truth[s.day, default: []].insert(s.country) }
            events.append(Event(at: departure + 600, tracked: visits))
            let next = cities.filter { $0 != city }.randomElement(using: &rng)!
            arrival = departure + 1_200 + place(city).distance(to: place(next)) / 230
            city = next
        }
        for _ in 0..<50 {
            let taken = first.noonUTC + .random(in: 0..<10_000_000, using: &rng), sent = taken + .random(in: 1_000...400_000, using: &rng)
            let sighting = seen(cities.randomElement(using: &rng)!, taken, .photo)
            events.append(Event(at: sent, photos: [PhotoRules.Photo(sighting: sighting, arrival: PhotoRules.arrival(taken: taken, added: sent))]))
        }

        var kept: [Sighting] = [], unread: [PhotoRules.Photo] = []
        for event in events.sorted(by: { $0.at < $1.at }) {
            unread += event.photos
            let isScan = rng.chance(0.2)
            guard isScan || !event.tracked.isEmpty else { continue }
            kept = EvidenceReducer.reduce(kept + event.tracked + (isScan ? PhotoRules.sightings(of: unread) : []), borderDistance: { _ in .infinity })
            if isScan { unread = [] }
        }
        let last = truth.keys.max()!, ledger = LedgerBuilder.build(sightings: kept, overrides: [], through: last)
        #expect(truth.count > 110)
        for (day, countries) in truth {
            let record = ledger[day]
            #expect(Set(record.countries).subtracting(record.assumed) == countries && !record.isToCheck, "\(day)")
            // After a night in the air, the country without a proof is the one next door.
            let nextDoor = [-1, 1].reduce(into: Set<CountryCode>()) { $0.formUnion(truth[day.advanced(by: $1)] ?? []) }
            #expect(nextDoor.isSuperset(of: record.assumed), "\(day)")
        }
        // "Read all the photos again" changes nothing.
        let photos = PhotoRules.sightings(of: events.flatMap(\.photos)), again = EvidenceReducer.reduce(kept.filter { $0.source != .photo } + photos, borderDistance: { _ in .infinity })
        #expect(LedgerBuilder.build(sightings: again, overrides: [], through: last) == ledger)
    }
}
