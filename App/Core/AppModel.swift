import Observation
import SwiftUI
import ThresholdKit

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

    var colors: [String: Int] { archive.settings.colors }
    var rules: [Rule] { archive.rules }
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
        for day in stride(from: days.lowerBound, through: days.upperBound, by: 1) {
            let old = override(on: day)?.note ?? ""
            archive.overrides.removeAll { $0.day == day }
            archive.overrides.append(DayOverride(day: day, countries: countries, note: note ?? old))
        }
        changed()
    }
    /// Goes back to what the evidence says.
    func clearOverrides(_ days: ClosedRange<Day>) { archive.overrides.removeAll { days.contains($0.day) }; changed() }

    // MARK: Rules

    /// Adds the rule, or replaces the one with the same id.
    func save(_ rule: Rule) {
        if let i = archive.rules.firstIndex(where: { $0.id == rule.id }) { archive.rules[i] = rule } else { archive.rules.append(rule) }
        if rule.isPinned { for i in archive.rules.indices where archive.rules[i].id != rule.id { archive.rules[i].isPinned = false } }
        changed()
    }
    func deleteRule(_ id: UUID) { archive.rules.removeAll { $0.id == id }; changed() }
    func moveRules(from: IndexSet, to: Int) { archive.rules.move(fromOffsets: from, toOffset: to); changed() }

    // MARK: Permissions and scans (services: platform agent)

    /// Asks for "While using", then at once for "Always".
    func requestLocation() async {}
    func requestPhotos() async {}
    func requestNotifications() async {}
    /// Reads the date and place of the photos. `full` reads the whole library again.
    func scanPhotos(full: Bool = false) async {}
    func setAlerts(_ on: Bool) { archive.settings.alertsEnabled = on; changed() }
    func setLongestInferredGap(_ days: Int) { archive.settings.ledger.longestInferredGap = days; changed() }
    func finishOnboarding() { archive.settings.onboarded = true; changed() }

    // MARK: Files

    func exportJSON() throws -> Data { try Export.json(archive) }
    func exportCSV(year: Int? = nil) -> String {
        Export.daysCSV(ledger: ledger, archive: archive, range: year.map { Day.startOfYear($0)...Day.endOfYear($0) })
    }
    /// Replaces everything with a backup.
    func restore(_ data: Data) throws { archive = try Export.archive(fromJSON: data); changed() }
    /// Adds the days of a CSV as the user's own. Returns how many.
    @discardableResult func importCSV(_ text: String) throws -> Int {
        let days = try Export.overrides(fromCSV: text), set = Set(days.map(\.day))
        archive.overrides.removeAll { set.contains($0.day) }
        archive.overrides += days
        changed()
        return days.count
    }
    /// Erases the evidence, the corrections and the rules.
    func eraseEverything() { let onboarded = isOnboarded; archive = Archive(); archive.settings.onboarded = onboarded; changed() }

    // MARK: Life

    /// Loads the archive and starts the services. Called once, also when iOS starts the app in the background for a location.
    func start() async {
        isLoaded = true
        changed()
    }
    /// The app is in front again, or the date changed.
    func refresh() { today = Day.today(); changed() }

    /// Fills the model with a made-up year, for previews and simulator pictures. It never saves.
    func loadDemo() {
        archive = SampleData.archive
        ledger = SampleData.ledger
        today = SampleData.today
        statuses = archive.rules.map { RuleStatus(rule: $0, evaluation: RuleEngine.evaluate($0, in: ledger, on: today)) }
        presence = Presence(country: CountryCode("CH"), place: "Zürich", seen: Date(), streak: 12)
        locationPermission = .always; photoPermission = .granted; notificationPermission = .granted
        isLoaded = true
    }

    /// Recomputes what depends on the archive. The platform agent adds: save, snapshot, widgets, alerts.
    private func changed() {
        ledger = LedgerBuilder.build(sightings: archive.sightings, overrides: archive.overrides, through: today, settings: archive.settings.ledger)
        statuses = archive.rules.map { RuleStatus(rule: $0, evaluation: RuleEngine.evaluate($0, in: ledger, on: today)) }
    }
}
