#if DEBUG
import SwiftUI
import ThresholdKit
import WidgetKit

extension OverviewEntry where Configuration == LimitConfiguration {
    static var sample: Self { .init(date: .now, overview: .sample, configuration: LimitConfiguration()) }
    static var empty: Self { .init(date: .now, overview: nil, configuration: LimitConfiguration()) }
    static var noLimit: Self { var entry = sample; entry.overview?.rules = []; return entry }
    static var oneLimit: Self { var entry = sample; entry.overview?.rules = Array(SampleData.rules.prefix(1)); return entry }
}
extension OverviewEntry where Configuration == YearConfiguration {
    static var sample: Self { .init(date: .now, overview: .sample, configuration: YearConfiguration()) }
    static var empty: Self { .init(date: .now, overview: nil, configuration: YearConfiguration()) }
}
extension OverviewEntry where Configuration == Bool {
    static var sample: Self { .init(date: .now, overview: .sample, configuration: true) }
    static var empty: Self { .init(date: .now, overview: nil, configuration: true) }
}

#Preview("Limit, small", as: .systemSmall) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.noLimit; OverviewEntry<LimitConfiguration>.empty }
#Preview("Limit, medium", as: .systemMedium) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.oneLimit }
#Preview("Limit, large", as: .systemLarge) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.oneLimit }
#Preview("Limit, circular", as: .accessoryCircular) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.empty }
#Preview("Limit, rectangular", as: .accessoryRectangular) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.empty }
#Preview("Limit, inline", as: .accessoryInline) { LimitWidget() } timeline: { OverviewEntry<LimitConfiguration>.sample; OverviewEntry<LimitConfiguration>.empty }

#Preview("Year, small", as: .systemSmall) { YearWidget() } timeline: { OverviewEntry<YearConfiguration>.sample; OverviewEntry<YearConfiguration>.empty }
#Preview("Year, medium", as: .systemMedium) { YearWidget() } timeline: { OverviewEntry<YearConfiguration>.sample }
#Preview("Year, large", as: .systemLarge) { YearWidget() } timeline: { OverviewEntry<YearConfiguration>.sample }
#Preview("Year, extra large", as: .systemExtraLarge) { YearWidget() } timeline: { OverviewEntry<YearConfiguration>.sample }

#Preview("Where I am, small", as: .systemSmall) { PresenceWidget() } timeline: { OverviewEntry<Bool>.sample; OverviewEntry<Bool>.empty }
#Preview("Where I am, circular", as: .accessoryCircular) { PresenceWidget() } timeline: { OverviewEntry<Bool>.sample }
#Preview("Where I am, rectangular", as: .accessoryRectangular) { PresenceWidget() } timeline: { OverviewEntry<Bool>.sample }
#Preview("Where I am, inline", as: .accessoryInline) { PresenceWidget() } timeline: { OverviewEntry<Bool>.sample }
#endif
