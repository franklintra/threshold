import CoreLocation
import Observation
import SwiftUI
import ThresholdKit
import WidgetKit

/// The one source of truth of the app. Views read its properties and call its methods; they never touch a service or the vault.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    struct RuleStatus: Identifiable, Hashable {
        var rule: Rule
        var evaluation: RuleEvaluation
        var id: UUID { rule.id }
    }
    enum Permission: Sendable { case notAsked, denied, whenInUse, always, limited, granted }
    struct Presence: Hashable {
        var country: CountryCode
        var place: String?
        /// When the last fix came.
        var seen: Date
        /// Consecutive days in this country, today included.
        var streak: Int
    }
    enum PhotoScan: Equatable {
        case idle
        case running(done: Int, total: Int)
        case finished(photos: Int, days: Int, countries: Int)
        case failed(String)
    }

    // MARK: State

    private(set) var archive = Archive()
    private(set) var ledger = Ledger()
    /// In the order of the rules.
    private(set) var statuses: [RuleStatus] = []
    private(set) var today = Day.today()
    private(set) var presence: Presence?
    private(set) var locationPermission = Permission.notAsked
    private(set) var photoPermission = Permission.notAsked
    private(set) var notificationPermission = Permission.notAsked
    private(set) var photoScan = PhotoScan.idle
    /// False until the archive is read. Views show nothing that looks like an empty history before that.
    private(set) var isLoaded = false
    /// Something the user must know: the vault cannot be read or written.
    private(set) var problem: String?

    /// The copy in iCloud; nil when there is none, or while iCloud has not answered.
    private(set) var cloudCopy: CloudStore.Copy?
    /// The archive is larger than what iCloud takes.
    private(set) var isCloudFull = false

    /// Every country of the ledger. The archive holds only those of the first ones.
    private(set) var colors: [String: Int] = [:]
    /// None while the limits are hidden; the archive keeps those of the user.
    var rules: [Rule] { Features.limits ? archive.rules : [] }
    var isOnboarded: Bool { archive.settings.onboarded }
    /// The rule in large type on Home: the first pinned one, else the one with the fewest days left.
    var headline: RuleStatus? {
        statuses.first { $0.rule.isPinned } ?? statuses.filter { $0.rule.goal == .stayWithin }.min { $0.evaluation.remaining < $1.evaluation.remaining } ?? statuses.first
    }
    /// The years that hold at least one day, newest first.
    var years: [Int] {
        guard let first = ledger.first else { return [today.year] }
        return Array((min(first.year, today.year)...today.year).reversed())
    }
    func color(_ country: CountryCode) -> Color { Palette.country(country, in: colors) }
    /// The proofs of a day, in order.
    func sightings(on day: Day) -> [Sighting] { archive.sightings.filter { $0.day == day }.sorted { $0.instant < $1.instant } }
    func override(on day: Day) -> DayOverride? { archive.overrides.first { $0.day == day } }

    // MARK: Days

    /// Says where the user was on these days. It wins over the evidence.
    func setDays(_ days: ClosedRange<Day>, to countries: [CountryCode], note: String? = nil) {
        let old = Dictionary(archive.overrides.lazy.filter { days.contains($0.day) }.map { ($0.day, $0.note) }) { first, _ in first }
        replaceOverrides(days, with: stride(from: days.lowerBound, through: days.upperBound, by: 1).map {
            DayOverride(day: $0, countries: countries, note: note ?? old[$0] ?? "")
        })
    }
    /// Goes back to what the evidence says.
    func clearOverrides(_ days: ClosedRange<Day>) { replaceOverrides(days, with: []) }
    /// All at once: each change counts every day again.
    func replaceOverrides(_ days: ClosedRange<Day>, with new: [DayOverride]) {
        archive.overrides.removeAll { days.contains($0.day) }
        archive.overrides += new
        changed()
    }

    // MARK: Map

    /// Puts a country on the map without a date, or takes it away. No day counts there.
    func setVisited(_ country: CountryCode, _ isVisited: Bool) {
        guard country != .internationalWaters, archive.settings.visited.contains(country) != isVisited else { return }
        if isVisited { archive.settings.visited.append(country) } else { archive.settings.visited.removeAll { $0 == country } }
        changed()
    }

    // MARK: Rules

    /// Adds the rule, or replaces the one with the same id.
    func save(_ rule: Rule) {
        if let i = archive.rules.firstIndex(where: { $0.id == rule.id }) { archive.rules[i] = rule } else { archive.rules.append(rule) }
        if rule.isPinned { for i in archive.rules.indices where archive.rules[i].id != rule.id { archive.rules[i].isPinned = false } }
        changed()
    }
    func deleteRule(_ id: UUID) { archive.rules.removeAll { $0.id == id }; changed() }
    func moveRules(from: IndexSet, to: Int) { archive.rules.move(fromOffsets: from, toOffset: to); changed() }

    // MARK: Permissions and scans

    /// Asks for "While using", then at once for "Always".
    func requestLocation() async {
        guard !isDemo else { return }
        prepare()
        await location?.ask()
        updatePermissions()
        Task { await locate() }
    }
    func requestPhotos() async {
        guard !isDemo else { return }
        await PhotoScanner.ask()
        updatePermissions()
    }
    /// A user who says yes to the system wants the alerts, so it also turns them on.
    func requestNotifications() async {
        guard !isDemo else { return }
        let before = await alerts.permission()
        await alerts.ask()
        notificationPermission = await alerts.permission()
        if before == .notAsked, notificationPermission == .granted { setAlerts(true) }
    }
    /// Reads the date and place of the photos. `full` reads the whole library again.
    func scanPhotos(full: Bool = false) async {
        guard !isDemo else { return }
        await start()
        await scan(full: full, isQuiet: false)
    }
    /// Stops the scan. What the archive knew before stays.
    func cancelPhotoScan() { scanning?.cancel() }
    func setAlerts(_ on: Bool) { archive.settings.alertsEnabled = on; changed() }
    func setLongestInferredGap(_ days: Int) { archive.settings.ledger.longestInferredGap = days; changed() }
    func finishOnboarding() { archive.settings.onboarded = true; changed() }

    // MARK: iCloud

    var hasCloud: Bool { CloudStore.isAvailable || isDemo }
    var isCloudOn: Bool { archive.settings.cloudID != nil }
    /// Another device wrote the copy after this one: a newer phone that got its days from it.
    var isCloudElsewhere: Bool { if let cloudCopy, let id = archive.settings.cloudID { cloudCopy.owner != id && !isClaimingCloud } else { false } }

    /// Keeps a copy in iCloud from now on, in the place of any other, or deletes it.
    func setCloud(_ on: Bool) {
        if !on, !isCloudElsewhere { CloudStore.remove(); cloudCopy = nil }
        archive.settings.cloudID = on ? UUID() : nil
        isClaimingCloud = on
        isCloudFull = false
        changed()
    }
    /// Replaces everything with the copy, and writes it from here from now on. The welcome still asks for the permissions.
    func restoreFromCloud() async throws {
        var copy = try await CloudStore.archive()
        copy.settings.cloudID = UUID()
        copy.settings.onboarded = isOnboarded
        isClaimingCloud = true
        replaceArchive(with: copy, folder: storage == .unreadable ? .setAside : .keep)
    }

    // MARK: Files

    func exportJSON() throws -> Data { try Export.json(archive) }
    /// Replaces everything with a backup.
    func restore(_ data: Data) throws {
        var backup = try Export.archive(fromJSON: data)
        // Whether this device keeps a copy in iCloud is not part of the history.
        backup.settings.cloudID = archive.settings.cloudID
        replaceArchive(with: backup, folder: storage == .unreadable ? .setAside : .keep)
        Task { if await dropUselessPhotos() { changed() } }
    }
    /// Adds the days of a CSV as the user's own. Returns how many.
    @discardableResult func importCSV(_ text: String) throws -> Int {
        let days = try Export.overrides(fromCSV: text), set = Set(days.map(\.day))
        archive.overrides.removeAll { set.contains($0.day) }
        archive.overrides += days
        changed()
        return days.count
    }
    /// Erases the evidence, the corrections and the rules.
    func eraseEverything() {
        if isCloudOn, !isCloudElsewhere { CloudStore.remove(); cloudCopy = nil }
        var empty = Archive()
        empty.settings.onboarded = isOnboarded
        if !isDemo { DeviceState.erase() }
        replaceArchive(with: empty, folder: .erase)
    }

    // MARK: Life

    /// What must exist before the launch ends: iOS then hands over the location, the notification or the background task it started the app for.
    func prepare() {
        guard !isDemo, location == nil else { return }
        alerts.listen()
        BackgroundRefresh.register()
        location = LocationService { [weak self] in self?.received($0) }
        observe(UIApplication.significantTimeChangeNotification) { $0.refreshDay() }
        observe(UIApplication.protectedDataDidBecomeAvailableNotification) { model in Task { await model.reload() } }
        CloudStore.start { [weak self] in self?.cloudCopy = CloudStore.copy() }
        observe(UIApplication.didEnterBackgroundNotification) { _ in Task { await BackgroundRefresh.schedule() } }
    }
    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor @Sendable (AppModel) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }

    /// Loads the archive and starts the services, also when iOS starts the app in the background for a location. Later calls wait for the first.
    func start() async {
        guard !isDemo else { return }
        prepare()
        if starting == nil {
            starting = Task {
                let time = BackgroundTime("start")
                await load()
                await dropUselessPhotos()
                updatePermissions()
                isLoaded = true
                cloudCopy = CloudStore.copy()
                let owner = archive.settings.cloudID
                Task { await CloudStore.report(owner: owner) }
                refreshDay()
                await BackgroundRefresh.schedule()
                if UIApplication.shared.applicationState == .active { Task { await catchUp() } }
                await saving?.value
                time.end()
            }
        }
        await starting?.value
    }
    /// The app is in front again, or the date changed.
    func refresh() {
        guard !isDemo, isLoaded else { return }
        refreshDay()
        Task { await catchUp() }
    }

    /// Fills the model with a made-up year, for previews and simulator pictures. It never saves.
    func loadDemo(_ demo: Demonstration = .year) {
        storage = .demo
        archive = SampleData.archive
        ledger = SampleData.ledger
        colors = CountryColors.all(SampleData.colors, for: ledger, visited: archive.settings.visited)
        today = SampleData.today
        statuses = rules.map { RuleStatus(rule: $0, evaluation: RuleEngine.evaluate($0, in: ledger, on: today)) }
        presence = Presence(country: CountryCode("CH"), place: "Zürich", seen: Date(), streak: 12)
        locationPermission = .always; photoPermission = .granted; notificationPermission = .granted
        let cloudID = UUID()
        archive.settings.cloudID = cloudID
        cloudCopy = CloudStore.Copy(owner: cloudID, saved: Date())
        isLoaded = true
        guard demo != .year else { return }
        if demo == .threeYears {
            archive.sightings += [365, 730].flatMap { back in
                SampleData.archive.sightings.map { old in
                    var new = old
                    new.id = UUID(); new.day = old.day.advanced(by: -back); new.instant = old.instant.addingTimeInterval(-86_400 * Double(back))
                    return new
                }
            }
            return changed()
        }
        if demo == .doubts {
            let day = Self.lonePhotoDay
            archive.sightings.removeAll { $0.day == day || ($0.day == Day(2026, 10, 3) && $0.country == CountryCode("GB")) }
            archive.sightings.append(Sighting(instant: day.noonUTC, day: day, timeZoneID: "America/Los_Angeles", country: CountryCode("US"),
                                              coordinate: Coordinate(latitude: 37.77, longitude: -122.42), source: .photo, place: "San Francisco"))
            return changed()
        }
        archive.rules = []; statuses = []
        locationPermission = .notAsked; photoPermission = .notAsked
        switch demo {
        case .year, .threeYears, .doubts: break
        case .firstDay: archive.sightings = []; ledger = Ledger(); presence = nil
        case .welcome: archive.settings.onboarded = false
        case .photosRead:
            archive.settings.onboarded = false
            photoPermission = .granted
            photoScan = .finished(photos: 1_284, days: ledger.records.count { $0.counts }, countries: 5)
        }
    }
    /// As if another device had taken over the copy in iCloud.
    func loseCloud() { cloudCopy = CloudStore.Copy(owner: UUID(), saved: Date()) }
    enum Demonstration { case year, threeYears, doubts, firstDay, welcome, photosRead }
    static let lonePhotoDay = Day(2026, 9, 12)

    // MARK: Private state

    private enum Storage { case notLoaded, ready, unreadable, demo }
    /// What to do with the files on disk before the next write.
    private enum FolderChange { case keep, setAside, erase }

    @ObservationIgnored private var storage = Storage.notLoaded
    @ObservationIgnored private var folderChange = FolderChange.keep
    @ObservationIgnored private var vault = AppModel.newVault()
    @ObservationIgnored private var location: LocationService?
    @ObservationIgnored private let alerts = Alerts()
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var needsSave = false
    @ObservationIgnored private var saved: Archive?
    @ObservationIgnored private var snapshot: Snapshot?
    /// The archive of the copy in iCloud, and whether the next copy takes the place of another device's.
    @ObservationIgnored private var uploaded: Archive?
    private var isClaimingCloud = false
    @ObservationIgnored private var scanning: Task<Void, Never>?
    @ObservationIgnored private var isCatchingUp = false
    @ObservationIgnored private var lastQuietScan = Date.distantPast
    /// Evidence that came while the vault could not be read, for example before the first unlock after a restart.
    @ObservationIgnored private var parked: [Sighting] = []
    /// Changes when the whole archive is replaced, so that a scan begun before does not write into the new one.
    @ObservationIgnored private var generation = 0

    private var isDemo: Bool { storage == .demo }
    private static let folder = URL.applicationSupportDirectory.appending(path: "Threshold", directoryHint: .isDirectory)
    private static func newVault() -> Vault { Vault(url: folder.appending(path: "archive.json")) }

    // MARK: Changes

    /// Recomputes what depends on the archive, then saves it and tells the widgets and the alerts.
    private func changed() {
        ledger = LedgerBuilder.build(sightings: archive.sightings, overrides: archive.overrides, through: today, settings: archive.settings.ledger)
        let main = CountryColors.main(archive.settings.colors, for: ledger)
        if main != archive.settings.colors { archive.settings.colors = main }
        colors = CountryColors.all(main, for: ledger, visited: archive.settings.visited)
        statuses = rules.map { RuleStatus(rule: $0, evaluation: RuleEngine.evaluate($0, in: ledger, on: today)) }
        guard !isDemo else { return }
        presence = Derived.presence(ledger: ledger, sightings: archive.sightings, today: today)
        save()
    }
    private func refreshDay() {
        guard isLoaded, !isDemo else { return }
        today = Day.today()
        changed()
    }
    private func add(_ sightings: [Sighting]) async {
        guard !sightings.isEmpty else { return }
        guard storage == .ready else { parked += sightings; return }
        guard await reduce({ $0 + sightings }) else { return }
        today = Day.today()
        changed()
    }
    /// Changes the evidence and lets the reducer keep what matters, off the main actor: it looks up the borders. False when the archive
    /// was replaced meanwhile.
    private func reduce(_ change: @escaping @Sendable ([Sighting]) -> [Sighting]) async -> Bool {
        while true {
            let base = archive.sightings, begun = generation
            let reduced = await Task.detached { EvidenceReducer.reduce(change(base)) }.value
            guard begun == generation, !Task.isCancelled else { return false }
            // Other evidence may have come during the work: start again with it.
            if archive.sightings == base { archive.sightings = reduced; return true }
        }
    }
    /// An older version kept photos that the reducer now refuses, and without new evidence nothing would reduce them.
    @discardableResult private func dropUselessPhotos() async -> Bool {
        guard archive.sightings.contains(where: EvidenceReducer.isUseless) else { return false }
        return await reduce { $0 }
    }
    private func replaceArchive(with new: Archive, folder change: FolderChange) {
        generation += 1
        scanning?.cancel()
        archive = new
        if !isDemo {
            // The user chose what the archive holds, so the file that could not be read no longer stands in the way.
            storage = .ready
            parked = []
            problem = nil
            if change != .keep { folderChange = change }
        }
        changed()
    }

    // MARK: Vault

    private func load() async {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let start = generation
        do {
            let loaded = try await vault.load()
            guard generation == start, storage != .ready else { return } // A backup or another reload came first.
            archive = loaded
            saved = loaded
            storage = .ready
            problem = nil
        } catch {
            guard generation == start, storage != .ready else { return }
            // Home must show the problem, not the welcome screens of a new user. Nothing is written in this state.
            storage = .unreadable
            archive.settings.onboarded = true
            problem = (error as? any LocalizedError)?.errorDescription
                ?? String(localized: "Threshold cannot read its data. It keeps the file as it is and saves nothing for now. Restart your iPhone, or restore a backup.")
        }
    }
    /// The file cannot be read between a restart of the phone and its first unlock, so try again.
    private func reload() async {
        guard storage == .unreadable else { return }
        await load()
        guard storage == .ready else { return }
        await dropUselessPhotos()
        let late = parked
        parked = []
        if late.isEmpty { refreshDay() } else { await add(late) }
    }

    /// One write at a time. Changes that come during a write go together in the next one.
    private func save() {
        guard storage == .ready else { return }
        needsSave = true
        guard saving == nil else { return }
        saving = Task {
            let time = BackgroundTime("save")
            while needsSave {
                needsSave = false
                await write()
            }
            saving = nil
            time.end()
        }
    }
    private func write() async {
        let archive = archive, rules = rules, ledger = ledger, colors = colors, today = today, country = presence?.country, place = presence?.place, old = snapshot
        let change = folderChange
        if archive != saved || change != .keep {
            folderChange = .keep
            if change != .keep {
                await Self.apply(change, to: Self.folder)
                vault = Self.newVault() // The old one may remember the files that were there.
            }
            do {
                try await vault.save(archive)
                saved = archive
                problem = nil
            } catch {
                problem = (error as? any LocalizedError)?.errorDescription
                    ?? String(localized: "Threshold cannot save your days. Check that your iPhone has free storage.")
            }
        }
        await upload(archive)
        let (new, isNew) = await Task.detached { () -> (Snapshot?, Bool) in
            var new = Snapshot(ledger: ledger, rules: rules, colors: colors, currentCountry: country, currentPlace: place)
            new.longestInferredGap = archive.settings.ledger.longestInferredGap
            guard Derived.needsReload(old: old ?? SnapshotStore.read(), new: new) else { return (new, false) }
            return SnapshotStore.write(new) ? (new, true) : (old, false)
        }.value
        snapshot = new
        if isNew {
            WidgetCenter.shared.reloadAllTimelines()
            ThresholdShortcuts.updateAppShortcutParameters() // Siri learns the names of the limits and countries.
        }

        let plan = archive.settings.alertsEnabled
            ? await Task.detached { AlertPlan.plan(rules: rules, ledger: ledger, country: country, today: today) }.value : []
        await alerts.schedule(plan, today: today)
    }
    private func upload(_ archive: Archive) async {
        guard CloudStore.isAvailable, let id = archive.settings.cloudID, archive != uploaded, !isCloudElsewhere else { return }
        do {
            let copy = try await CloudStore.save(archive, owner: id)
            uploaded = archive
            // Turned off during the write: the copy must not come back.
            guard self.archive.settings.cloudID == id else { if !isCloudOn { CloudStore.remove() }; return }
            cloudCopy = copy
            isClaimingCloud = false
            isCloudFull = false
        } catch { isCloudFull = error as? CloudStore.Failure == .tooLarge }
    }
    @concurrent private static func apply(_ change: FolderChange, to folder: URL) async {
        let files = FileManager.default
        switch change {
        case .keep: return
        case .setAside: try? files.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: "Threshold unreadable \(Int(Date().timeIntervalSince1970))"))
        case .erase:
            // The vault keeps its last good copy, and an unreadable folder may lie next to it: "erase" means these too.
            for item in (try? files.contentsOfDirectory(at: folder.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
            where item.lastPathComponent.hasPrefix("Threshold") { try? files.removeItem(at: item) }
        }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: Permissions

    private func updatePermissions() {
        if let location { locationPermission = location.permission }
        photoPermission = PhotoScanner.permission
        Task { notificationPermission = await alerts.permission() }
    }

    // MARK: Location

    private func received(_ event: LocationService.Event) {
        if case .permission = event { return updatePermissions() }
        let time = BackgroundTime("location")
        Task {
            await start()
            await reload() // The app may have started before the first unlock, and nothing else wakes it in the background.
            let before = presence?.country
            switch event {
            case .fixes(let fixes): for fix in fixes { await take(fix, mayImprove: fix == fixes.last) }
            case .visit(let visit): await add(Self.sightings(of: visit))
            case .permission: break
            }
            await announceBorder(from: before)
            await saving?.value
            time.end()
        }
    }
    /// One fix now, unless there is a fresh one.
    private func locate() async {
        if let newest = newestFix, abs(Date().timeIntervalSince(newest)) < 300 { return }
        let before = presence?.country
        guard let fix = await location?.fix(accuracy: kCLLocationAccuracyKilometer, within: 15) else { return }
        await take(fix, mayImprove: true)
        await announceBorder(from: before)
    }
    private var newestFix: Date? { archive.sightings.lazy.filter { $0.source == .live }.map(\.instant).max() }

    private func take(_ fix: RawFix, mayImprove: Bool) async {
        guard FixRules.isUsable(fix, after: newestFix, now: Date()) else { return }
        let (first, isCertain) = await Self.sighting(of: fix)
        var sighting = first
        if !isCertain, mayImprove, let better = await location?.fix(accuracy: kCLLocationAccuracyHundredMeters, within: 10),
           FixRules.isUsable(better, after: newestFix, now: Date()), better.accuracy < fix.accuracy {
            sighting = await Self.sighting(of: better).0
        }
        // Still doubtful? The reducer lets it name the country of an empty day, but not add one to a day that has evidence.
        await add([sighting])
    }
    /// The borders take a moment to load, so the lookup stays off the main actor.
    @concurrent private static func sighting(of fix: RawFix) async -> (Sighting, Bool) {
        let sighting = Sighting(instant: fix.instant, coordinate: fix.coordinate, source: .live, accuracy: fix.accuracy)
        return (sighting, !EvidenceReducer.isVague(sighting))
    }
    @concurrent private static func sightings(of visit: RawVisit) async -> [Sighting] {
        let country = CountryIndex.shared.match(visit.coordinate).country, zone = CountryIndex.shared.timeZone(at: visit.coordinate, in: country)
        return VisitRules.instants(of: visit, in: zone, now: Date()).map {
            Sighting(instant: $0, day: Day($0, in: zone), timeZoneID: zone.identifier, country: country, coordinate: visit.coordinate,
                     source: .visit, accuracy: visit.accuracy)
        }
    }
    /// Only when the app is not on the screen: there, Home says it already.
    private func announceBorder(from before: CountryCode?) async {
        guard let before, let country = presence?.country, country != before, archive.settings.alertsEnabled,
              UIApplication.shared.applicationState != .active else { return }
        let year = Day.startOfYear(today.year)...today
        await alerts.crossed(into: country, rule: AlertPlan.rule(for: country, among: statuses.map { ($0.rule, $0.evaluation) }),
                             daysThisYear: ledger.tallies(in: year)[country]?.days ?? 1, today: today)
    }

    /// The app is in front: what may have changed while it was not there.
    private func catchUp() async {
        guard !isCatchingUp else { return }
        isCatchingUp = true
        updatePermissions()
        await reload()
        await locate()
        isCatchingUp = false
        guard scanning == nil else { return }
        if DeviceState.isScanUnfinished {
            await scan(full: false, isQuiet: false)
        } else if archive.settings.photosReadUntil != nil, Date().timeIntervalSince(lastQuietScan) > 900 {
            await scan(full: false, isQuiet: true)
        }
    }

    // MARK: Background tasks

    func refreshInBackground() async {
        await start()
        await reload()
        refreshDay()
        await locate()
        await saving?.value
    }
    func scanPhotosInBackground() async {
        await start()
        await reload()
        refreshDay()
        if archive.settings.photosReadUntil != nil {
            await withTaskCancellationHandler { await scan(full: false, isQuiet: true) } onCancel: { Task { @MainActor in self.cancelPhotoScan() } }
        }
        await saving?.value
    }

    // MARK: Photos

    /// One scan at a time. A quiet one, which the user did not ask for, leaves `photoScan` alone.
    private func scan(full: Bool, isQuiet: Bool) async {
        while let scanning { await scanning.value }
        let task = Task {
            await readPhotos(full: full, isQuiet: isQuiet)
            scanning = nil
        }
        scanning = task
        await task.value
    }
    private func readPhotos(full: Bool, isQuiet: Bool) async {
        updatePermissions()
        guard storage == .ready, photoPermission == .granted || photoPermission == .limited else {
            if !isQuiet { photoScan = .failed(String(localized: "Threshold has no access to your photos. You can allow it in the Settings app.")) }
            return
        }
        let time = BackgroundTime("photos")
        defer { time.end() }
        if isQuiet { lastQuietScan = Date() } else { DeviceState.isScanUnfinished = true; photoScan = .running(done: 0, total: 0) }

        let isLimited = photoPermission == .limited, mark = DeviceState.photoMark, token = PhotoScanner.token(), begun = generation
        let reach: PhotoScanner.Reach
        // A limited access that changed shows older photos, and no token tells which.
        if let until = archive.settings.photosReadUntil, !full, !isLimited, mark?.wasLimited != true {
            // The archive may keep whole seconds only.
            let isSame = mark.map { abs($0.readUntil.timeIntervalSince(until)) < 1 } ?? false
            reach = .changes(since: isSame ? mark.flatMap { PhotoScanner.token(from: $0.token) } : nil, orAfter: until)
        } else {
            reach = .everything
        }
        do {
            let found = try await PhotoScanner.scan(reach) { [weak self] done, total in
                guard !isQuiet else { return }
                Task { @MainActor in self?.showProgress(done: done, total: total) }
            }
            // An empty library where there were photos is a library that does not answer.
            if !found.read.isEmpty {
                // A few chosen photos never replace what the whole library gave before.
                let isWhole = full && !isLimited
                let isMerged = await reduce { base in
                    let own = Set(base.lazy.filter { $0.source == .photo && $0.isReceived != true }.compactMap(\.assetID))
                    let kept = base.filter { $0.source != .photo || !(isWhole || $0.assetID.map(found.read.contains) == true) }
                    return kept + PhotoRules.sightings(of: found.photos, own: isWhole ? [] : own)
                }
                guard isMerged else { throw CancellationError() }
            }
            guard begun == generation else { throw CancellationError() }
            let until = max(archive.settings.photosReadUntil ?? .distantPast, found.newest ?? .distantPast)
            archive.settings.photosReadUntil = until == .distantPast ? Date() : until
            changed()
            if !isQuiet {
                let kept = archive.sightings.filter { $0.source == .photo }
                photoScan = .finished(photos: found.photos.count, days: Set(kept.map(\.day)).count, countries: Set(kept.map(\.country)).subtracting([.internationalWaters]).count)
                DeviceState.isScanUnfinished = false
            }
            await saving?.value
            // Only once the archive is safe, or a crash here would lose these photos until a full scan.
            if problem == nil, begun == generation, let token, let until = archive.settings.photosReadUntil {
                DeviceState.photoMark = .init(token: token, readUntil: until, wasLimited: isLimited)
            }
        } catch {
            guard !isQuiet else { return }
            DeviceState.isScanUnfinished = false
            photoScan = error is CancellationError ? .idle : .failed(String(localized: "The photos could not be read. Try again."))
        }
    }
    private func showProgress(done: Int, total: Int) {
        if case .running(let before, _) = photoScan, done >= before { photoScan = .running(done: done, total: total) }
    }
}
