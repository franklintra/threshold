import Foundation
import Testing
@testable import ThresholdKit

@Suite struct VaultTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("threshold-\(UUID().uuidString)")
    var file: URL { folder.appendingPathComponent("archive.json") }
    var previous: URL { folder.appendingPathComponent("archive.json.previous") }

    func archive(_ country: String) -> Archive {
        var archive = Archive()
        archive.overrides = [DayOverride(day: date("2026-05-01"), countries: [CountryCode(country)], note: "é, \"x\"")]
        return archive
    }

    @Test func firstUseIsEmpty() async throws {
        #expect(try await Vault(url: file).load() == Archive())
    }
    @Test func readsBackWhatItWrote() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = SampleData.archive
        try await Vault(url: file).save(archive)
        #expect(try await Vault(url: file).load() == archive)
    }
    @Test func keepsTheLastGoodCopy() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = Vault(url: file)
        try await vault.save(archive("CH"))
        try await vault.save(archive("FR"))
        try Data("{\"version\":1,\"sigh".utf8).write(to: file)
        let next = Vault(url: file)
        #expect(try await next.load() == archive("CH"))
        // The damaged file must not take the place of the good copy, and it stays for a repair.
        try await next.save(archive("IT"))
        #expect(try Export.archive(fromJSON: Data(contentsOf: previous)) == archive("CH"))
        #expect(FileManager.default.fileExists(atPath: file.path + ".damaged"))
        #expect(try await Vault(url: file).load() == archive("IT"))
    }
    @Test func savingWithoutLoadingChecksTheFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await Vault(url: file).save(archive("CH"))
        try await Vault(url: file).save(archive("FR"))
        try Data().write(to: file)
        try await Vault(url: file).save(archive("IT"))
        #expect(try Export.archive(fromJSON: Data(contentsOf: previous)) == archive("CH"))
    }
    @Test func aMissingFileFallsBackToTheCopy() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = Vault(url: file)
        try await vault.save(archive("CH"))
        try await vault.save(archive("FR"))
        try FileManager.default.removeItem(at: file)
        #expect(try await Vault(url: file).load() == archive("CH"))
    }
    @Test func twoDamagedFilesAreAnError() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        await #expect(throws: ArchiveError.damaged) { try await Vault(url: file).load() }
    }
    @Test func aNewerFileIsNeitherReadNorOverwritten() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = Vault(url: file), newer = Data(#"{"version":2,"sightings":"somewhere else"}"#.utf8)
        try await vault.save(archive("CH"))
        try await vault.save(archive("FR"))
        try newer.write(to: file)
        await #expect(throws: ArchiveError.newerVersion) { try await Vault(url: file).load() }
        await #expect(throws: ArchiveError.newerVersion) { try await Vault(url: file).save(Archive()) }
        #expect(try Data(contentsOf: file) == newer)
    }
    @Test func aFileThatCannotBeOpenedIsNotDamaged() async throws {
        // A folder in its place: it exists and cannot be read, like a file on a phone that was not unlocked yet.
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        try Export.json(archive("CH")).write(to: previous)
        await #expect(throws: (any Error).self) { try await Vault(url: file).load() }
        await #expect(throws: (any Error).self) { try await Vault(url: file).save(Archive()) }
    }
}

@Suite struct ArchiveTests {
    @Test func missingFieldsGetTheirDefaults() throws {
        let archive = try Export.archive(fromJSON: Data("""
            {"version": 1, "sightings": [{"instant": 0, "day": "2001-01-01", "country": "ch", "coordinate": {"latitude": 47, "longitude": 8}, "source": "live"}],
             "overrides": [{"day": "2001-01-02", "countries": []}],
             "rules": [{"countries": ["CH"], "window": {"rolling": {"days": 180}}, "limit": 90}], "settings": {"onboarded": true, "ledger": {}}, "later": 1}
            """.utf8))
        #expect(archive.sightings.first?.timeZoneID == "GMT")
        #expect(archive.sightings.first?.isReceived == nil)
        #expect(archive.sightings.first?.country == "CH")
        #expect(archive.overrides == [DayOverride(day: date("2001-01-02"), countries: [])])
        #expect(archive.rules.first?.alerts == [30, 7, 0])
        #expect(archive.settings.onboarded)
        #expect(archive.settings.ledger.longestInferredGap == 14)
        #expect(archive.settings.visited.isEmpty)
    }
    @Test func onlyABackupIsABackup() {
        for text in ["{}", "[]", "", #"{"version": 1}"#, #"{"version": "1.2.0", "name": "x"}"#, "date,countries"] {
            #expect(throws: ArchiveError.notABackup, "\(text)") { try Export.archive(fromJSON: Data(text.utf8)) }
        }
        #expect(throws: ArchiveError.newerVersion) { try Export.archive(fromJSON: Data(#"{"version": 9}"#.utf8)) }
    }
    @Test func everyWindowSurvivesJSON() throws {
        var archive = Archive()
        archive.sightings = [Make.received(date("2026-05-01"), "CH")]
        archive.rules = [.year(startMonth: 4, startDay: 6), .rolling(days: 180), .rollingMonths(count: 12), .since(date("2024-02-29")), .substantialPresence]
            .map { Rule(countries: ["CH"], window: $0, limit: 1, goal: .reach, counting: .midnight, alerts: [], isPinned: true) }
        archive.settings.photosReadUntil = Date(timeIntervalSince1970: 1_767_225_000.123)
        archive.settings.visited = ["VA", "SG"]
        archive.settings.cloudID = UUID()
        #expect(try Export.archive(fromJSON: Export.json(archive)) == archive)
    }
}

@Suite struct SnapshotTests {
    func coded(_ snapshot: Snapshot) throws -> (Snapshot, bytes: Int) {
        let data = try JSONEncoder().encode(snapshot)
        return (try JSONDecoder().decode(Snapshot.self, from: data), data.count)
    }
    func snapshot(_ ledger: Ledger, _ rules: [Rule] = [], current: CountryCode? = nil) -> Snapshot {
        Snapshot(ledger: ledger, rules: rules, colors: [:], currentCountry: current, currentPlace: nil, now: Date(timeIntervalSince1970: 0))
    }

    @Test func givesTheLedgerBack() throws {
        let ledger = Make.ledger(from: date("2026-05-01"), "CH CH ch+FR FR ~FR FR?FR+IT FR+IT?FR+IT . - IT IT!US IT+fr"), snapshot = snapshot(ledger, SampleData.rules, current: "IT")
        #expect(snapshot.runs.count == 11)
        #expect(snapshot.ledger(through: date("2026-05-12")) == ledger)
        #expect(try coded(snapshot).0 == snapshot)
        #expect(try coded(self.snapshot(Ledger())).0.ledger(through: date("2026-05-09")) == Ledger())
    }
    @Test func theWordOfAnOlderAppStillReads() throws {
        let old = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"written":0,"start":"2026-05-01","days":"o1:CH u2:?CH+FR o1:FR"}"#.utf8))
        #expect(old.ledger(through: date("2026-05-04")) == Make.ledger(from: date("2026-05-01"), "CH ?CH+FR ?CH+FR FR"))
        let record = try JSONDecoder().decode(DayRecord.self, from: Data(#"{"day":"2026-05-01","status":"observed","countries":["CH"],"candidates":[]}"#.utf8))
        #expect(record == DayRecord(day: date("2026-05-01"), status: .observed, countries: ["CH"]))
    }
    @Test func aDamagedRunIsAnError() {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Snapshot.self, from: Data(#"{"written":0,"start":"2026-05-01","days":"o1:CH x2:FR"}"#.utf8)) }
    }
    /// The widget alone, days after the app, must say what the app would say.
    @Test func goesOnLikeTheApp() {
        // A journey overnight, a gap between two countries, a lone photo, then nothing more.
        let days = [("IT", 1, 20), ("FR", 2, 18), ("CH", 5, 12)].map { Make.seen(Day(2026, 5, $0.1), $0.0, at: $0.2) }
        let sightings = days + [Make.seen(date("2026-05-06"), "US", .photo), Make.seen(date("2026-05-07"), "CH")]
        for (overrides, gap) in [([], 14), ([], 3), ([], 0), ([DayOverride(day: date("2026-05-08"), countries: [])], 14), ([DayOverride(day: date("2026-05-08"), countries: ["CH", "IT"])], 3)] {
            for written in 8...29 {
                func app(_ today: Day) -> Ledger { LedgerBuilder.build(sightings: sightings, overrides: overrides, through: today, settings: .init(longestInferredGap: gap)) }
                let ledger = app(Day(2026, 5, written))
                var snapshot = snapshot(ledger, current: ledger.records.last.flatMap { $0.status == .unresolved ? nil : $0.countries.last })
                snapshot.longestInferredGap = gap
                for later in 0...20 { #expect(snapshot.ledger(through: Day(2026, 5, written).advanced(by: later)) == app(Day(2026, 5, written).advanced(by: later))) }
            }
        }
    }
    @Test func repeatsTheCurrentCountryForTwoWeeks() {
        let ledger = snapshot(Make.ledger(from: date("2026-05-01"), "CH ~CH"), current: "CH").ledger(through: date("2026-05-20"))
        #expect(ledger.tallies(in: date("2026-05-01")...date("2026-05-20")) == ["CH": Tally(days: 20, inferred: 14, unchecked: 5)])
        var patient = snapshot(Make.ledger(from: date("2026-05-01"), "CH"), current: "CH")
        patient.longestInferredGap = 30
        #expect(patient.ledger(through: date("2026-05-20")).gaps().isEmpty)
    }
    @Test func aPhoneThatWentWestStopsAtItsToday() {
        #expect(snapshot(Make.ledger(from: date("2026-05-01"), "CH CH")).ledger(through: date("2026-05-01")).last == date("2026-05-01"))
    }
    @Test func keepsWhatTheRulesNeed() {
        var rng = Seeded(5)
        let ledger = Make.randomLedger(from: date("2010-01-01"), days: 6_209, &rng), today = ledger.last!
        #expect(today == date("2026-12-31"))
        #expect(snapshot(ledger).runs.first?.first == date("2023-12-31"))
        var rules = SampleData.rules + [Rule(countries: ["IT"], window: .substantialPresence, limit: 183)]
        #expect(snapshot(ledger, rules).runs.first?.first == date("2023-12-31"))
        rules += [Rule(countries: ["CH"], window: .since(date("2015-03-01")), limit: 3_650, goal: .reach), Rule(countries: ["FR"], window: .rollingMonths(count: 60), limit: 900)]
        let short = snapshot(ledger, rules).ledger(through: today)
        #expect(short.first == date("2015-03-01"))
        for rule in rules { #expect(RuleEngine.evaluate(rule, in: short, on: today) == RuleEngine.evaluate(rule, in: ledger, on: today)) }
    }
    @Test func theWorstCaseIsSmall() throws {
        // Another country every other day, with a border crossed in between: no two days are alike. Ten years of it, for a citizenship.
        let codes = CSVReader.codes.sorted()
        let records = (0..<3_650).map { i -> DayRecord in
            let here = codes[i / 2 % codes.count], next = codes[(i / 2 + 1) % codes.count], isGuess = i % 20 == 1
            return DayRecord(day: Day(2017, 1, 1).advanced(by: i), status: isGuess ? .unresolved : .observed, countries: i % 2 == 0 ? [here] : [here, next],
                             candidates: isGuess ? [here, next] : [], assumed: isGuess ? [here, next] : i % 2 == 0 ? [] : [here])
        }
        let rules = (0..<20).map { _ in Rule(name: "A name that somebody typed", countries: Array(codes.prefix(29)), window: .since(date("2017-01-01")), limit: 3_650) }
        let worst = Snapshot(ledger: Ledger(records: records), rules: rules, colors: Dictionary(uniqueKeysWithValues: codes.map { ($0.rawValue, 11) }), currentCountry: "CH", currentPlace: "Zürich")
        let (back, bytes) = try coded(worst)
        #expect(back.ledger(through: records.last!.day).records == records)
        #expect(bytes < 60_000, "\(bytes)")
    }
}
