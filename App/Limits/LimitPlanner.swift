import SwiftUI
import ThresholdKit

/// "What if": a stay to come, and what it does to the count. It reads a copy of the days and saves nothing.
struct LimitPlanner: View {
    var rule: Rule
    @Environment(AppModel.self) private var model
    @State private var first: Day?
    @State private var last: Day?

    private struct Result {
        var used: Int
        /// The day the count goes over, or the day the goal is met.
        var turning: Day?
        /// The last day within the limit for a stay with the same start and no end. nil: no such day, or none in two years.
        var longest: Day?
    }

    private var start: Day { max(model.today, first ?? model.today.advanced(by: 1)) }
    private var end: Day { max(start, last ?? start.advanced(by: 13)) }

    private var result: Result {
        let plan = RuleTimeline(rule: rule, ledger: model.ledger, planned: start...end, through: end)
        if rule.goal == .reach { return Result(used: plan.used(on: end), turning: plan.firstDayReached(in: start...end)) }
        let over = plan.firstDayOver(in: start...end)
        let far = start.advanced(by: 731)
        let open = RuleTimeline(rule: rule, ledger: model.ledger, planned: start...far, through: far)
        let limit = open.firstDayOver(in: start...far)
        return Result(used: plan.used(on: over ?? end), turning: over, longest: limit.flatMap { $0 > start ? $0.advanced(by: -1) : nil })
    }

    var body: some View {
        let result = result
        Section {
            picker("First day", day: start, from: model.today) { day in
                // The stay keeps its length when its start moves.
                let length = start.distance(to: end)
                first = day; last = day.advanced(by: length)
            }
            picker("Last day", day: end, from: start) { first = start; last = $0 }
            VStack(alignment: .leading, spacing: 8) {
                Text(answer(result)).font(.headline).foregroundStyle(Palette.ink)
                LimitBar(used: result.used, limit: rule.limit, color: rule.color(in: model))
                if let detail = detail(result) { Text(detail).font(.subheadline).foregroundStyle(Palette.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        } header: { Text("What if you go there?") } footer: {
            Text("Nothing is saved. Between today and the first day, you are counted as elsewhere.").foregroundStyle(Palette.secondary)
        }
    }

    private func answer(_ result: Result) -> String {
        if rule.goal == .reach {
            if let day = result.turning { return String(localized: "You would reach your goal on \(day.dated(from: model.today)).") }
            return String(localized: "\(rule.limit - result.used) days would still be missing at the end.")
        }
        if let day = result.turning {
            return day == start ? String(localized: "You would be over the limit from the first day.")
                : String(localized: "You would go over the limit on \(day.dated(from: model.today)).")
        }
        return String(localized: "You would have \(rule.limit - result.used) days left at the end.")
    }
    private func detail(_ result: Result) -> String? {
        guard rule.goal == .stayWithin, let longest = result.longest else { return nil }
        return String(localized: "Arriving on \(start.dated(from: model.today)), you could stay until \(longest.dated(from: model.today)).")
    }

    private func picker(_ title: LocalizedStringKey, day: Day, from: Day, set: @escaping (Day) -> Void) -> some View {
        LimitDayPicker(title: title, day: Binding(get: { day }, set: { set($0) }), range: from...from.adding(months: 240))
    }
}

/// A date picker for a civil date: it works in GMT, or the phone's time zone could move the day by one.
struct LimitDayPicker: View {
    var title: LocalizedStringKey
    @Binding var day: Day
    var range: ClosedRange<Day>

    private var calendar: Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.timeZone = .gmt
        return calendar
    }
    var body: some View {
        DatePicker(selection: Binding(get: { day.noonUTC }, set: { day = min(range.upperBound, max(range.lowerBound, Day($0, in: .gmt))) }),
                   in: range.lowerBound.noonUTC...range.upperBound.noonUTC, displayedComponents: .date) { Text(title) }
            .tint(Palette.control)
            .environment(\.timeZone, .gmt)
            .environment(\.calendar, calendar)
    }
}
