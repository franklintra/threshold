import Foundation
import Testing
@testable import ThresholdKit

@Suite struct PresenceReportTests {
    typealias Count = PresenceReport.Count
    let start = date("2026-05-01")

    func report(_ text: String, countries: Set<CountryCode>? = nil, from: Int = 0, to: Int = 400, today: Int? = nil) throws -> PresenceReport {
        let ledger = Make.ledger(from: start, text)
        return try #require(PresenceReport(ledger: ledger, scope: ExportScope(range: start.advanced(by: from)...start.advanced(by: to), countries: countries),
                                           today: today.map { start.advanced(by: $0) } ?? ledger.last!))
    }
    func total(_ report: PresenceReport, _ country: CountryCode) -> PresenceReport.Total? { report.totals.first { $0.country == country } }

    @Test func countsEachDayByHowItIsKnown() throws {
        let r = try report("CH CH ~CH CH+FR FR ?FR+IT .")
        #expect(r.totals.map(\.country) == ["CH", "FR", "IT"])
        #expect(total(r, "CH")?.count == Count(seen: 3, inferred: 1))
        #expect(total(r, "FR")?.count == Count(seen: 2))
        #expect(total(r, "FR")?.possible == 1)
        #expect(total(r, "IT")?.count.days == 0 && total(r, "IT")?.possible == 1)
        #expect(r.counted == 5 && r.crossings == 1 && r.nowhere == 1 && r.toCheck == 1)
        #expect(r.toCheckNowhere == 1 && r.elsewhere == 0 && r.unknown == 0)
        #expect(r.gaps == [date("2026-05-06")...date("2026-05-06")])
    }
    /// An unresolved day may carry its most likely country: it counts, and it stays marked.
    @Test func aDayToCheckThatCountsStaysToCheck() throws {
        var records = Make.ledger(from: start, "FR FR FR IT").records
        records[2] = DayRecord(day: records[2].day, status: .unresolved, countries: ["FR"], candidates: ["FR", "IT"], assumed: ["FR"])
        let r = try #require(PresenceReport(ledger: Ledger(records: records), scope: ExportScope(range: start...start.advanced(by: 3)), today: start.advanced(by: 3)))
        #expect(total(r, "FR")?.count == Count(seen: 2, toCheck: 1))
        #expect(total(r, "FR")?.possible == 0 && total(r, "IT")?.possible == 1)
        #expect(r.toCheck == 1 && r.toCheckNowhere == 0 && r.gaps.isEmpty)
        #expect(r.stays.map(\.count) == [Count(seen: 2, toCheck: 1), Count(seen: 1)])
        let line = r.days(sightings: [Make.seen(start, "FR")], overrides: [])[2]
        #expect(line.basis == .toCheck && line.alternatives == ["IT"] && line.first == nil)
    }
    /// A journey overnight: the country without a proof counts as inferred, and the proofs of the day stay those of the other one.
    @Test func aJourneyIsInferredInOneCountry() throws {
        let r = try report("CH ch+FR FR")
        #expect(total(r, "CH")?.count == Count(seen: 1, inferred: 1) && total(r, "FR")?.count == Count(seen: 2))
        #expect(r.stays.map(\.count) == [Count(seen: 1, inferred: 1), Count(seen: 2)] && r.toCheck == 0 && r.crossings == 1)
        let line = r.days(sightings: [Make.seen(start.advanced(by: 1), "FR")], overrides: [])[1]
        #expect(line.basis == .location && line.record.assumed == ["CH"] && line.alternatives.isEmpty)
        #expect(try report("CH ch+FR FR", countries: ["FR"]).ledger.records[1].assumed.isEmpty)
    }
    @Test func aLonePhotoAddsAPossibility() throws {
        let r = try report("FR FR!US FR FR?FR+US FR")
        #expect(total(r, "FR")?.count == Count(seen: 4, toCheck: 1) && total(r, "US")?.possible == 2 && total(r, "US")?.count.days == 0)
        #expect(r.toCheck == 2 && r.counted == 5 && r.gaps.isEmpty)
        let other = try report("FR FR!US FR FR?FR+US FR", countries: ["US"])
        #expect(other.toCheck == 2 && other.gaps.count == 2 && other.elsewhere == 3 && other.unknown == 0)
        #expect(other.days(sightings: [], overrides: []).map(\.basis) == [.toCheck, .toCheck])
    }
    @Test func thePeriodEndsToday() throws {
        let r = try report("CH CH CH", from: -10, to: 200)
        #expect(r.range == start.advanced(by: -10)...start.advanced(by: 2))
        #expect(r.unknown == 10)
        #expect(PresenceReport(ledger: Ledger(), scope: ExportScope(range: start...start), today: start.advanced(by: -1)) == nil)
        #expect(PresenceReport(ledger: Ledger(), scope: ExportScope(range: start...start), today: start)?.unknown == 1)
    }
    @Test func staysAreCutAtThePeriodAndWholeForACalendar() throws {
        let r = try report("FR FR FR+CH CH CH CH", from: 1, to: 3)
        #expect(r.stays.map(\.stay) == [Stay(country: "FR", first: start.advanced(by: 1), last: start.advanced(by: 2)), Stay(country: "CH", first: start.advanced(by: 2), last: start.advanced(by: 3))])
        #expect(r.stays.map(\.startsBefore) == [true, false] && r.stays.map(\.endsAfter) == [false, true])
        #expect(r.stays.map(\.count.days) == [2, 2])
        #expect(r.wholeStays.map(\.stay) == [Stay(country: "FR", first: start, last: start.advanced(by: 2)), Stay(country: "CH", first: start.advanced(by: 2), last: start.advanced(by: 5))])
        // A stay that lasts until today does not "go on".
        #expect(try report("CH CH").stays.map(\.endsAfter) == [false])
    }
    @Test func someCountriesSayNothingOfTheOthers() throws {
        let r = try report("US US+CH CH ?US+IT ?CH+US - .", countries: ["CH"])
        #expect(r.totals.map(\.country) == ["CH"])
        #expect(total(r, "CH")?.count == Count(seen: 2) && total(r, "CH")?.possible == 1)
        #expect(r.crossings == 0 && r.elsewhere == 3 && r.toCheck == 2 && r.unknown == 0 && r.nowhere == 0)
        let lines = r.days(sightings: [Make.seen(start.advanced(by: 1), "US", at: 8), Make.seen(start.advanced(by: 1), "CH", at: 20)], overrides: [])
        #expect(lines.map(\.record.day) == [1, 2, 4, 5].map { start.advanced(by: $0) })
        #expect(lines[0].first?.time == "20:00" && lines[0].last?.time == "20:00")
        #expect(!lines.contains { ($0.record.countries + $0.record.candidates).contains("US") })
    }
    @Test func basisAndProofs() throws {
        var archive = Archive()
        var late = Make.seen(date("2026-05-01"), "US", at: 12, .photo)
        late.instant = Date(timeIntervalSince1970: 1_777_693_500) // 2026-05-02 03:45 UTC, the evening before in New York
        late.timeZoneID = "America/New_York"; late.place = "New York"
        archive.sightings = [late, Make.seen(date("2026-05-02"), "US", at: 9, .photo), Make.seen(date("2026-05-02"), "US", at: 7), Make.seen(date("2026-05-04"), "US", .visit),
                             Make.seen(date("2026-05-05"), "US")]
        archive.overrides = [DayOverride(day: date("2026-05-05"), countries: ["FR"], note: "Flight, \"late\"")]
        let today = date("2026-05-07")
        let ledger = LedgerBuilder.build(sightings: archive.sightings, overrides: archive.overrides, through: today)
        let r = try #require(PresenceReport(ledger: ledger, scope: ExportScope(range: date("2026-05-01")...today), today: today))
        let lines = r.days(sightings: archive.sightings.shuffled(), overrides: archive.overrides)
        #expect(lines.map(\.basis) == [.photo, .locationAndPhoto, .inferred, .location, .manual, .continued, .continued])
        #expect(lines[0].first?.time == "23:45" && lines[0].places == ["New York"] && lines[0].positions == ["40.71, -74.01"])
        #expect(lines[1].first?.time == "07:00" && lines[1].last?.time == "09:00")
        // The user said France: the proof in the United States is not shown as a proof of it.
        #expect(lines[4].first == nil && lines[4].note == "Flight, \"late\"")
    }
    @Test func positionsAreRounded() {
        func text(_ a: Double, _ b: Double) -> String { PresenceReport.Proof.rounded(Coordinate(latitude: a, longitude: b)) }
        #expect(text(47.37689, 8.541694) == "47.38, 8.54")
        #expect(text(-33.8688, -0.004) == "-33.87, 0.00")
        #expect(text(-0.05, 151.2) == "-0.05, 151.20")
    }
    @Test func agreesWithTheLedgerOnRandomDays() throws {
        var rng = Seeded(7)
        for _ in 0..<30 {
            let ledger = Make.randomLedger(from: start, days: 200, &rng), range = start.advanced(by: 20)...start.advanced(by: 150)
            let r = try #require(PresenceReport(ledger: ledger, scope: ExportScope(range: range), today: ledger.last!))
            let tallies = ledger.tallies(in: range)
            for total in r.totals {
                #expect(total.count.days == tallies[total.country]?.days && total.count.inferred == tallies[total.country]?.inferred)
                #expect(total.count.toCheck == tallies[total.country]?.unchecked && total.possible == tallies[total.country]?.possible)
                #expect(r.stays.filter { $0.stay.country == total.country }.reduce(0) { $0 + $1.count.days } == total.count.days)
            }
            #expect(r.stays.allSatisfy { $0.count.days == $0.stay.length })
            #expect(r.counted + r.toCheckNowhere + r.nowhere + r.elsewhere + r.unknown == 131)
        }
    }
}
