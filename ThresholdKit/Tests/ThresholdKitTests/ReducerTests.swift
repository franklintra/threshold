import Foundation
import Testing
@testable import ThresholdKit

@Suite struct ReducerTests {
    let day = date("2026-05-01")
    func reduce(_ sightings: [Sighting]) -> [Sighting] { EvidenceReducer.reduce(sightings, borderDistance: { _ in .infinity }) }
    func ledger(_ sightings: [Sighting]) -> Ledger {
        LedgerBuilder.build(sightings: sightings, overrides: [], through: sightings.map(\.day).max() ?? day, settings: .init(longestInferredGap: 3))
    }

    @Test func keepsTheEndsOfEachSource() {
        let sightings = [6, 9, 12, 15, 18].map { Make.seen(day, "CH", at: $0) } + [7, 10, 13].map { Make.seen(day, "CH", at: $0, .photo) }
        #expect(reduce(sightings) == [sightings[0], sightings[5], sightings[7], sightings[4]])
    }
    @Test func keepsEveryChangeOfCountry() {
        let sightings = zip([6, 9, 12, 15, 18, 20, 21], ["CH", "CH", "FR", "FR", "FR", "CH", "CH"]).map { Make.seen(day, $1, at: $0) }
        #expect(reduce(sightings) == [0, 1, 2, 4, 5, 6].map { sightings[$0] })
    }
    @Test func aSecondScanAddsNothing() {
        let photo = Make.seen(day, "CH", .photo)
        var again = photo
        again.id = UUID()
        again.place = "Zürich"
        #expect(reduce([photo, again]) == [again])
    }

    // MARK: Impossible photos

    @Test func dropsAPhotoSomeoneSent() {
        let home = [10, 14].map { Make.seen(day, "CH", at: $0) }
        #expect(reduce(home + [Make.seen(day, "AU", at: 12, .photo)]) == home)
        // Several of them do not protect each other.
        #expect(reduce(home + [11, 12, 13].map { Make.seen(day, "AU", at: $0, .photo) }) == home)
    }
    @Test func keepsWhatAPlaneCanDo() {
        let trip = [Make.seen(day, "CH", at: 8, .photo), Make.seen(day, "FR", at: 10, .photo), Make.seen(day, "CH", at: 12, .photo)]
        #expect(reduce(trip) == trip)
    }
    @Test func neverDropsAFix() {
        let sightings = [Make.seen(day, "CH", at: 10), Make.seen(day, "AU", at: 12), Make.seen(day, "CH", at: 14)]
        #expect(reduce(sightings) == sightings)
    }
    @Test func keepsAPhotoWhenTheOthersDisagree() {
        // Nobody can go from CH to US in four hours, so there is no telling which of the three is wrong.
        let sightings = [Make.seen(day, "CH", at: 10), Make.seen(day, "AU", at: 12, .photo), Make.seen(day, "US", at: 14)]
        #expect(reduce(sightings) == sightings)
    }
    @Test func keepsThePhotoAtTheEnd() {
        let sightings = [Make.seen(day, "CH", at: 10), Make.seen(day, "AU", at: 12, .photo)]
        #expect(reduce(sightings) == sightings)
        #expect(reduce(sightings + [Make.seen(day, "CH", at: 13)]).map(\.country) == ["CH", "CH"])
    }

    // MARK: Vague fixes

    @Test func aVagueFixAddsNoCountry() {
        let clear = Make.seen(day, "CH", at: 8, accuracy: 65), vague = Make.seen(day, "FR", at: 12, accuracy: 6_000)
        #expect(reduce([clear, vague]) == [clear])
        #expect(reduce([vague]) == [vague])
    }
    @Test func aFixOnTheBorderAddsNoCountry() {
        let clear = Make.seen(day, "CH", at: 8, accuracy: 65), border = Make.seen(day, "FR", at: 12, accuracy: 900)
        let near = { (c: Coordinate) in c == border.coordinate ? 800.0 : .infinity }
        #expect(EvidenceReducer.reduce([clear, border], borderDistance: near) == [clear])
        var exact = border
        exact.accuracy = 700
        #expect(EvidenceReducer.reduce([clear, exact], borderDistance: near) == [clear, exact])
    }
    @Test func onlyVagueFixesGiveOneCountry() {
        let sightings = [Make.seen(day, "CH", at: 8, accuracy: 6_000), Make.seen(day, "FR", at: 12, accuracy: 6_000), Make.seen(day, "CH", at: 14, accuracy: 6_000)]
        #expect(reduce(sightings) == [sightings[0], sightings[2]])
    }
    @Test func aClearFixSurvivesBetweenVagueOnes() {
        // Without it, the photo of the afternoon would leave FR alone.
        let morning = [Make.seen(day, "CH", at: 6, accuracy: 6_000), Make.seen(day, "CH", at: 8, accuracy: 65), Make.seen(day, "CH", at: 10, accuracy: 6_000)]
        let photo = Make.seen(day, "FR", at: 16, .photo)
        #expect(ledger(reduce(reduce(morning) + [photo]))[day].countries == ["CH", "FR"])
    }

    // MARK: Properties

    /// A journey with a false photo from the other side of the Earth now and then.
    func withFalsePhotos(_ rng: inout Seeded) -> [Sighting] {
        let first = date("2025-12-01")
        return Make.journey(from: first, days: 60, &rng) + stride(from: 2, to: 58, by: 4).map {
            Make.seen(first.advanced(by: $0), ["AU", "US"].randomElement(using: &rng)!, at: .random(in: 0..<24, using: &rng), .photo)
        }
    }

    @Test(arguments: 0..<20) func orderDoesNotMatterAndTwiceIsOnce(seed: Int) {
        var rng = Seeded(seed)
        let sightings = withFalsePhotos(&rng) + Make.journey(from: date("2026-02-10"), days: 40, vague: 0.4, &rng), once = reduce(sightings)
        #expect(once.count < sightings.count)
        #expect(reduce(once) == once)
        #expect(reduce(sightings.shuffled(using: &rng)) == once)
    }
    @Test(arguments: 0..<20) func reducingKeepsTheDays(seed: Int) {
        var rng = Seeded(seed)
        let sightings = Make.journey(from: date("2025-12-01"), days: 60, &rng)
        #expect(ledger(reduce(sightings)) == ledger(sightings))
    }
    @Test(arguments: 0..<40) func anySplitGivesTheSameDays(seed: Int) {
        var rng = Seeded(seed)
        let sightings = Make.journey(from: date("2025-12-01"), days: 60, vague: 0.4, &rng), whole = ledger(reduce(sightings))
        let share = Double.random(in: 0.1...0.9, using: &rng), side = sightings.map { _ in rng.chance(share) }
        let old = zip(sightings, side).filter(\.1).map(\.0), new = zip(sightings, side).filter { !$0.1 }.map(\.0)
        #expect(ledger(reduce(reduce(old) + new)) == whole)
    }
    @Test(arguments: 0..<40) func laterEvidenceGivesTheSameDays(seed: Int) {
        var rng = Seeded(seed)
        let sightings = withFalsePhotos(&rng).sorted { $0.instant < $1.instant }, whole = ledger(reduce(sightings))
        // As the phone does it: some more sightings, then a reduction, again and again.
        var kept: [Sighting] = [], rest = sightings[...]
        while !rest.isEmpty {
            let count = Int.random(in: 1...20, using: &rng)
            kept = reduce(kept + rest.prefix(count))
            rest = rest.dropFirst(count)
        }
        #expect(ledger(kept) == whole)
    }
}
