import Observation
import SwiftUI
import ThresholdKit

/// Where the app is. Widgets, alerts and Shortcuts open a screen with a `threshold://` link.
@MainActor @Observable
final class Router {
    static let shared = Router()
    enum Tab: String { case home, calendar, map, limits }
    enum Sheet: Identifiable, Hashable {
        case day(Day), review, settings, ruleCatalog, ruleEditor(Rule), rule(UUID), export
        var id: Self { self }
    }
    var tab = Tab.home
    var sheet: Sheet?

    /// threshold://home, calendar, map, limits, review, settings, catalog, export, day/2026-10-14, rule/<uuid>
    func open(_ url: URL) {
        guard url.scheme == "threshold", let host = url.host() else { return }
        let argument = url.pathComponents.dropFirst().first
        switch host {
        case "review": sheet = .review
        case "settings": sheet = .settings
        case "catalog", "rule", "limits": if Features.limits { openLimits(host, argument) }
        case "export": sheet = .export
        case "day": if let day = argument.flatMap({ Day($0) }) { sheet = .day(day) }
        default: if let tab = Tab(rawValue: host) { self.tab = tab; sheet = nil }
        }
    }
    private func openLimits(_ host: String, _ argument: String?) {
        switch host {
        case "catalog": sheet = .ruleCatalog
        case "rule": if let id = argument.flatMap({ UUID(uuidString: $0) }) { tab = .limits; sheet = .rule(id) }
        default: tab = .limits; sheet = nil
        }
    }
}
