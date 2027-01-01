import AppIntents
import ThresholdKit

/// A limit of the user, as widgets and Shortcuts offer it.
struct LimitEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Limit") }
    static let defaultQuery = LimitQuery()

    /// The rule's id, or "headline".
    var id: String
    var name: String
    var detail: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }

    init(_ limit: Overview.Limit) { id = limit.id.uuidString; name = limit.rule.displayName; detail = limit.count }
    private init(id: String, name: String, detail: String) { self.id = id; self.name = name; self.detail = detail }

    /// Follows the limit that Home shows in large type.
    static var headline: LimitEntity {
        LimitEntity(id: "headline", name: String(localized: "Main limit"), detail: String(localized: "The pinned one, or the closest"))
    }
}

struct LimitQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [LimitEntity] { [.headline] + (Overview.current()?.limits ?? []).map(LimitEntity.init) }
    func entities(for identifiers: [String]) async throws -> [LimitEntity] { try await suggestedEntities().filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [LimitEntity] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
    }
    func defaultResult() async -> LimitEntity? { .headline }
}

struct CountryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Country") }
    static let defaultQuery = CountryQuery()

    /// The ISO code.
    var id: String
    var country: CountryCode { CountryCode(id) }
    var displayRepresentation: DisplayRepresentation {
        let name = country.localizedName, flag = country.flag
        return DisplayRepresentation(title: "\(name)", subtitle: "\(flag)")
    }
    init(_ country: CountryCode) { id = country.rawValue }
}

struct CountryQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [CountryEntity] { identifiers.map { CountryEntity(CountryCode($0)) } }
    /// The countries of the user's history, the most visited first.
    func suggestedEntities() async throws -> [CountryEntity] {
        guard let overview = Overview.current(), let first = overview.ledger.first else { return [] }
        return overview.countries(in: min(first, overview.today)...overview.today).map { CountryEntity($0.country) }
    }
    /// Every country by name, from the system's list: `CountryIndex` is too heavy for the widget extension.
    func entities(matching string: String) async throws -> [CountryEntity] {
        // In steps: as one chain, the type checker gives up on a slow Mac.
        let codes: [String] = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        let wanted = string.uppercased()
        var found: [CountryCode] = codes.map { CountryCode($0) }
        found.removeAll { $0.rawValue != wanted && !$0.localizedName.localizedStandardContains(string) }
        found.sort { $0.localizedName.localizedStandardCompare($1.localizedName) == .orderedAscending }
        return found.map { CountryEntity($0) }
    }
}

enum CountPeriod: String, AppEnum {
    case thisYear, last180Days, last12Months
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Period") }
    static let caseDisplayRepresentations: [CountPeriod: DisplayRepresentation] = [
        .thisYear: "This year", .last180Days: "Last 180 days", .last12Months: "Last 12 months",
    ]

    func range(on today: Day) -> ClosedRange<Day> {
        switch self {
        case .thisYear: Day.startOfYear(today.year)...today
        case .last180Days: today.advanced(by: -179)...today
        case .last12Months: today.adding(months: -12).advanced(by: 1)...today
        }
    }
    func sentence(_ name: String, _ days: String) -> String {
        switch self {
        case .thisYear: String(localized: "\(name): \(days) this year.")
        case .last180Days: String(localized: "\(name): \(days) in the last 180 days.")
        case .last12Months: String(localized: "\(name): \(days) in the last 12 months.")
        }
    }
}

enum AppScreen: String, AppEnum {
    case today, home, calendar, map, review
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Screen") }
    static let caseDisplayRepresentations: [AppScreen: DisplayRepresentation] = [
        .today: "Today", .home: "Home", .calendar: "Calendar", .map: "Map", .review: "Days to check",
    ]
    var url: URL { self == .today ? AppLink.day(.today()) : AppLink.screen(rawValue) }
}

/// The links that `Router` reads.
enum AppLink {
    static func screen(_ name: String) -> URL { URL(string: "threshold://\(name)")! }
    static func day(_ day: Day) -> URL { screen("day/\(day)") }
    static func rule(_ id: UUID) -> URL { screen("rule/\(id.uuidString)") }
}
