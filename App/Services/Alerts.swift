import Foundation
import ThresholdKit
import UserNotifications

/// Local notifications. The plan is made ahead, so an alert comes even when the app does not run.
@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    private var center: UNUserNotificationCenter { .current() }

    /// Before the launch ends, or a tap that starts the app is lost.
    func listen() { center.delegate = self }

    func permission() async -> AppModel.Permission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .granted
        }
    }
    func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }

    /// Replaces the plan. An empty one takes every pending alert away.
    func schedule(_ alerts: [PlannedAlert], today: Day) async {
        let before = DeviceState.alertPlan, hourNow = Calendar.current.component(.hour, from: Date())
        // iOS refuses every alert before the user says yes, so none of them may count as sent.
        let isAllowed = await permission() == .granted
        DeviceState.alertPlan = isAllowed ? Dictionary(alerts.map { ($0.id, $0.day) }) { first, _ in first } : [:]
        let wanted = Set(alerts.map(\.id))
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("limit.") && !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for alert in alerts {
            let trigger: UNNotificationTrigger?
            switch AlertPlan.delivery(of: alert, planned: before[alert.id], today: today, hourNow: hourNow) {
            case .done: continue
            case .now: trigger = nil
            case .at(let day): trigger = UNCalendarNotificationTrigger(dateMatching: Self.components(day), repeats: false)
            }
            await add(alert.id, title: alert.rule.displayName, body: Self.text(alert), link: "threshold://rule/\(alert.rule.id.uuidString)", trigger: trigger)
        }
    }

    /// "France, day 97 of 183", at most once a day for each country.
    func crossed(into country: CountryCode, rule: (rule: Rule, evaluation: RuleEvaluation)?, daysThisYear: Int, today: Day) async {
        guard country != .internationalWaters, DeviceState.borderAlerts[country.rawValue] != today else { return }
        DeviceState.borderAlerts[country.rawValue] = today
        let name = country.localizedName
        let title = rule.map { String(localized: "\(name), day \($0.evaluation.used) of \($0.evaluation.limit)") } ?? String(localized: "\(name), day \(daysThisYear) this year")
        await add("border.\(country.rawValue)", title: title, body: String(localized: "You crossed a border. Tap to see your days."),
                  link: rule.map { "threshold://rule/\($0.rule.id.uuidString)" } ?? "threshold://day/\(today)", trigger: nil)
    }

    private func add(_ id: String, title: String, body: String, link: String, trigger: UNNotificationTrigger?) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["link": link]
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// 10:00 local. The calendar is named, because the phone may use a Buddhist or a Japanese one.
    private static func components(_ day: Day) -> DateComponents {
        let (year, month, dayOfMonth) = day.ymd
        return DateComponents(calendar: Calendar(identifier: .gregorian), year: year, month: month, day: dayOfMonth, hour: AlertPlan.hour)
    }

    private static func text(_ alert: PlannedAlert) -> String {
        switch (alert.rule.goal, alert.daysLeft) {
        case (.stayWithin, 0): String(localized: "You reach the limit today if you are still there. One more day goes over it.")
        case (.stayWithin, let days): String(localized: "\(days) days left before the limit if you are still there.")
        case (.reach, 0): String(localized: "You reach your goal today if you are still there.")
        case (.reach, let days): String(localized: "\(days) days to go to your goal if you are still there.")
        }
    }

    // MARK: UNUserNotificationCenterDelegate. The versions with a completion handler: the async ones finish off the main thread, where UIKit stops the app.

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let link = (response.notification.request.content.userInfo["link"] as? String).flatMap { URL(string: $0) }
        if let link { Task { @MainActor in Router.shared.open(link) } }
        done()
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }
}
