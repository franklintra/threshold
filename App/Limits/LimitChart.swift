import Charts
import SwiftUI
import ThresholdKit

/// The days used through the window, the limit, and a dashed line for an unbroken stay from today.
struct LimitChart: View {
    var rule: Rule
    var evaluation: RuleEvaluation
    @Environment(AppModel.self) private var model
    @State private var touched: Date?

    private struct Point: Identifiable {
        var day: Day
        var used: Int
        var id: Int { day.number }
    }
    private struct Curve {
        var past: [Point]
        var stay: [Point]
        var range: ClosedRange<Day>
    }

    private var curve: Curve {
        let today = model.today, range = range(today)
        let past = RuleTimeline(rule: rule, ledger: model.ledger, through: today)
        // Five years hold 1,800 days: the line needs far fewer points.
        let step = max(1, range.lowerBound.distance(to: today) / 180)
        var points = stride(from: range.lowerBound, to: today, by: step).map { Point(day: $0, used: past.used(on: $0)) }
        points.append(Point(day: today, used: past.used(on: today)))
        var stay: [Point] = []
        if today < range.upperBound, past.used(on: today) < rule.limit {
            let future = RuleTimeline(rule: rule, ledger: model.ledger, planned: today...range.upperBound, through: range.upperBound)
            for day in today...range.upperBound {
                stay.append(Point(day: day, used: future.used(on: day)))
                if stay[stay.count - 1].used >= rule.limit { break }
            }
        }
        return Curve(past: points, stay: stay, range: range)
    }

    /// The year of the rule, or the moving window with enough room on the right to see where a stay leads.
    private func range(_ today: Day) -> ClosedRange<Day> {
        let window = evaluation.window
        switch rule.window {
        case .year: return window
        case .substantialPresence: return Day.startOfYear(today.year)...Day.endOfYear(today.year)
        case .rolling, .rollingMonths, .since:
            let length = max(30, window.lowerBound.distance(to: today))
            let meeting = evaluation.horizon.map { today.distance(to: $0) + 7 } ?? 0
            let first = min(window.lowerBound, today.advanced(by: -30))
            return first...today.advanced(by: min(length, max(length / 4, meeting)))
        }
    }

    var body: some View {
        let curve = curve, color = rule.color(in: model)
        let highest = max(rule.limit, (curve.past + curve.stay).map(\.used).max() ?? 0)
        let point = touched.flatMap { date in (curve.past + curve.stay).min { abs($0.day.noonUTC.timeIntervalSince(date)) < abs($1.day.noonUTC.timeIntervalSince(date)) } }
        Chart {
            ForEach(curve.past) { point in
                AreaMark(x: .value("Day", point.day.noonUTC), y: .value("Days used", point.used)).foregroundStyle(color.opacity(0.16))
                LineMark(x: .value("Day", point.day.noonUTC), y: .value("Days used", point.used), series: .value("Line", "past"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(curve.stay) { point in
                LineMark(x: .value("Day", point.day.noonUTC), y: .value("Days used", point.used), series: .value("Line", "stay"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
            }
            RuleMark(y: .value("Limit", rule.limit))
                .foregroundStyle(Palette.ink)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    Text(rule.limitText).font(.caption).foregroundStyle(Palette.ink)
                }
            if let point {
                RuleMark(x: .value("Day", point.day.noonUTC)).foregroundStyle(Palette.secondary).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .overlay, alignment: .bottom, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text("\(point.day.dated(from: model.today)): \(point.used)")
                            .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Palette.ground, in: .capsule)
                    }
            } else if let last = curve.past.last {
                PointMark(x: .value("Day", last.day.noonUTC), y: .value("Days used", last.used)).foregroundStyle(color).symbolSize(70)
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: curve.range.lowerBound.noonUTC...curve.range.upperBound.noonUTC)
        .chartYScale(domain: 0...max(1, highest + highest / 6))
        .chartXSelection(value: $touched)
        .chartXAxis {
            AxisMarks(values: ticks(curve.range).map(\.noonUTC)) { value in
                AxisGridLine().foregroundStyle(Palette.line)
                // The civil date itself: the axis would write it in the time zone of the phone.
                if let date = value.as(Date.self) { AxisValueLabel { Text(label(Day(date, in: .gmt), in: curve.range)).foregroundStyle(Palette.secondary) } }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel().foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 220)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Days used over the period"))
        .accessibilityValue(Text("\(evaluation.used) of \(evaluation.limit)"))
    }

    /// At most six first days of a month.
    private func ticks(_ range: ClosedRange<Day>) -> [Day] {
        let months = (range.upperBound.year - range.lowerBound.year) * 12 + range.upperBound.month - range.lowerBound.month + 1
        let step = [1, 2, 3, 6, 12, 24, 60, 120].first { months / $0 <= 6 } ?? 240
        let first = Day(range.lowerBound.year, 1, 1)
        return (0...(months + 12) / step).map { first.adding(months: $0 * step) }.filter { range.contains($0) }
    }
    private func label(_ day: Day, in range: ClosedRange<Day>) -> String {
        range.lowerBound.distance(to: range.upperBound) > 731 ? day.formatted(.init().year()) : day.formatted(.init().month(.abbreviated))
    }
}
