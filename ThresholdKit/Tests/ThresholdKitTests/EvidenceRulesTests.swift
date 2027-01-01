import Foundation
import Testing
@testable import ThresholdKit

@Suite struct EvidenceRulesTests {
    let day = date("2026-07-01"), place = Coordinate(latitude: 47.37, longitude: 8.54)
    func at(_ day: Day, _ hour: Double) -> Date { day.noonUTC.addingTimeInterval((hour - 12) * 3_600) }

    // MARK: Fixes

    @Test func usableFixes() {
        let now = at(day, 12), fix = RawFix(instant: now, coordinate: place, accuracy: 100, altitude: 500, speed: -1)
        #expect(FixRules.isUsable(fix, after: nil, now: now))
        #expect(FixRules.isUsable(fix, after: at(day, 11), now: now))
        #expect(!FixRules.isUsable(fix, after: now, now: now))
        for (accuracy, altitude, speed) in [(-1.0, 500.0, 0.0), (100, 10_000, 0), (100, 500, 230)] {
            #expect(!FixRules.isUsable(RawFix(instant: now, coordinate: place, accuracy: accuracy, altitude: altitude, speed: speed), after: nil, now: now))
        }
    }
    @Test func aFixFromTheFutureDoesNotStopTheNextOnes() {
        // The clock was a month ahead for a moment, then it was set right.
        let now = at(day, 12), fix = RawFix(instant: now, coordinate: place, accuracy: 100)
        #expect(FixRules.isUsable(fix, after: at(day.advanced(by: 30), 12), now: now))
        #expect(!FixRules.isUsable(RawFix(instant: at(day, 13), coordinate: place, accuracy: 100), after: nil, now: now))
    }

    // MARK: Visits

    @Test func aVisitGivesOneInstantForEachDay() {
        let zone = TimeZone(identifier: "Europe/Zurich")!, now = at(day.advanced(by: 20), 12)
        func instants(_ arrival: Date, _ departure: Date, in zone: TimeZone = zone, accuracy: Double = 50) -> [Date] {
            VisitRules.instants(of: RawVisit(coordinate: place, accuracy: accuracy, arrival: arrival, departure: departure), in: zone, now: now)
        }
        #expect(instants(at(day, 18), at(day.advanced(by: 3), 6)) == [at(day, 18), at(day.advanced(by: 1), 10), at(day.advanced(by: 2), 10), at(day.advanced(by: 3), 6)])
        #expect(instants(at(day, 8), at(day, 9)) == [at(day, 8)])
        #expect(instants(at(day, 18), .distantFuture) == [at(day, 18)])
        #expect(instants(.distantPast, at(day, 6)) == [at(day, 6)])
        #expect(instants(.distantPast, .distantFuture).isEmpty)
        #expect(instants(at(day, 8), at(day, 9), accuracy: -1).isEmpty)
        // Thirteen hours ahead of UTC.
        let apia = TimeZone(identifier: "Pacific/Apia")!, far = instants(at(day, 18), at(day.advanced(by: 3), 18), in: apia)
        #expect(far.map { Day($0, in: apia) } == (1...4).map { day.advanced(by: $0) })
    }

    // MARK: Photos

    func photo(_ offset: Int, _ country: String, at hour: Double, arrival: Day?) -> PhotoRules.Photo {
        var sighting = Make.seen(day.advanced(by: offset), country, at: hour, .photo)
        sighting.assetID = "\(country) \(offset)"
        return PhotoRules.Photo(sighting: sighting, arrival: arrival)
    }

    @Test func usablePhotos() {
        #expect(PhotoRules.isUsable(taken: at(day, 0), coordinate: place, speed: nil, altitude: nil, now: at(day, 12)))
        #expect(!PhotoRules.isUsable(taken: at(Day(1970, 1, 1), 0), coordinate: place, speed: nil, altitude: nil, now: at(day, 12)))
        #expect(!PhotoRules.isUsable(taken: at(day, 0), coordinate: Coordinate(latitude: 0, longitude: 0), speed: nil, altitude: nil, now: at(day, 12)))
    }
    @Test func aLatePhotoIsReceived() {
        #expect(PhotoRules.arrival(taken: at(day, 12), added: at(day, 12.1)) == nil)
        #expect(PhotoRules.arrival(taken: at(day, 12), added: nil) == nil)
        #expect(PhotoRules.arrival(taken: at(day, 12), added: at(day.advanced(by: 2), 12)) == day.advanced(by: 2))
        #expect(PhotoRules.sightings(of: [photo(0, "FR", at: 12, arrival: day), photo(0, "CH", at: 8, arrival: nil)]).map(\.isReceived) == [true, nil])
    }
    @Test func theLibraryOfAnOlderPhoneIsTheUsersOwn() {
        // Two phones for a year. The photos of one came to the other in two days, and the day trips are on that one only.
        let moved = (0..<400).map { photo($0, $0 % 50 == 7 ? "FR" : "CH", at: 15, arrival: day.advanced(by: 500 + $0 / 399)) }
        let other = (0..<400).map { photo($0, "CH", at: 8, arrival: nil) }
        let sightings = EvidenceReducer.reduce(PhotoRules.sightings(of: moved + other), borderDistance: { _ in .infinity })
        #expect(sightings.filter { $0.country == "FR" }.count == 8)
        // A trip that someone sent is no library.
        let sent = (0..<14).map { photo($0, "FR", at: 15, arrival: day.advanced(by: 20)) }
        #expect(EvidenceReducer.reduce(PhotoRules.sightings(of: sent + other), borderDistance: { _ in .infinity }).allSatisfy { $0.country == "CH" })
    }
    @Test func aPhotoReadAgainStaysTheUsersOwn() {
        // A favourite makes PhotoKit report one photo of that library, alone this time.
        let trip = photo(7, "FR", at: 15, arrival: day.advanced(by: 500))
        #expect(PhotoRules.sightings(of: [trip], own: ["FR 7"]).first?.isReceived == nil)
        #expect(PhotoRules.sightings(of: [trip], own: ["CH 7"]).first?.isReceived == true)
    }
}
