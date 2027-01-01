import AppIntents
import SwiftUI
import ThresholdKit
import WidgetKit

struct LimitConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Limit"
    static let description = IntentDescription("Choose the limit to show.")
    @Parameter(title: "Limit") var limit: LimitEntity?
}

struct LimitWidget: Widget {
    /// Smart Stacks bring the widget up when a limit is close.
    private static let provider = ConfiguredProvider<LimitConfiguration> { overview, configuration in
        switch overview.limits.chosen(configuration.limit)?.evaluation.state {
        case .exceeded, .reached: 80
        case .near: 50
        default: 10
        }
    }

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "limit", intent: LimitConfiguration.self, provider: Self.provider) { entry in
            LimitWidgetView(entry: entry).widgetGround()
        }
        .configurationDisplayName("Limit")
        .description("The days left before a limit.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LimitWidgetView: View {
    var entry: OverviewEntry<LimitConfiguration>

    var body: some View {
        if let overview = entry.overview {
            let limits = overview.limits
            if let main = limits.chosen(entry.configuration.limit) {
                LimitContent(overview: overview, main: main, others: limits.filter { $0.id != main.id })
                    .privacySensitive()
                    .widgetURL(AppLink.rule(main.id))
            } else {
                EmptyState.noLimit.widgetURL(AppLink.screen("catalog"))
            }
        } else {
            EmptyState.noHistory.widgetURL(AppLink.screen("home"))
        }
    }
}

private struct LimitContent: View {
    var overview: Overview
    var main: Overview.Limit
    var others: [Overview.Limit]
    @Environment(\.family) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var year: ClosedRange<Day> { Day.startOfYear(overview.today.year)...Day.endOfYear(overview.today.year) }

    var body: some View {
        let countries = family == .systemMedium || family == .systemLarge ? overview.countries(in: year) : []
        let style = WidgetStyle(mode, colors: overview.colors, order: countries.map(\.country))
        switch family {
        case .accessoryInline:
            Label { Text(verbatim: Phrases.pair(main.rule.displayName, main.summary)) } icon: { Image(systemName: "gauge.with.needle") }
                .accessibilityLabel(Text(verbatim: main.spoken))
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular(style)
        case .systemMedium: medium(style)
        case .systemLarge: large(style, countries)
        default: summary(style, hasBar: true).accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: main.spoken))
        }
    }

    private func summary(_ style: WidgetStyle, hasBar: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BigFigure(value: main.figure, color: style.ink)
            Text(verbatim: main.caption).font(.subheadline.weight(.semibold)).foregroundStyle(style.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.top, 4)
            Spacer(minLength: 2)
            // The days to check make the count longer, in French above all: it then takes the second line of the name.
            Text(verbatim: main.rule.displayName).lineLimit(main.evaluation.unchecked > 0 ? 1 : 2).font(.footnote).foregroundStyle(style.secondary).minimumScaleFactor(0.85)
            Text(verbatim: main.count).lineLimit(2).font(.footnote).monospacedDigit().foregroundStyle(style.secondary).minimumScaleFactor(0.85)
            if hasBar { WidgetLimitBar(limit: main, style: style).padding(.top, 6) }
        }
        .multilineTextAlignment(.leading) // A link centres its text.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ style: WidgetStyle) -> some View {
        HStack(spacing: 20) {
            Link(destination: AppLink.rule(main.id)) { summary(style, hasBar: true) }
                .frame(maxWidth: 126)
                .accessibilityLabel(Text(verbatim: main.spoken))
            if others.isEmpty {
                WidgetMosaic(overview: overview, range: overview.today.advanced(by: -153)...overview.today, style: style, columns: 14)
            } else {
                // Two more limits: the first at the top, the second on the bar of the main one.
                VStack(spacing: 0) {
                    LimitRow(limit: others[0], style: style, isTall: true)
                    Spacer(minLength: 6)
                    if others.count > 1 { LimitRow(limit: others[1], style: style, isTall: true) }
                }
            }
        }
    }

    private func large(_ style: WidgetStyle, _ countries: [(country: CountryCode, days: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Link(destination: AppLink.rule(main.id)) {
                HStack(spacing: 12) {
                    BigFigure(value: main.figure, size: 58, color: style.ink).layoutPriority(1)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: main.caption).font(.headline).foregroundStyle(style.ink).frame(maxWidth: .infinity, alignment: .leading)
                            if main.evaluation.unchecked == 0 { Text(verbatim: main.count).font(.footnote).monospacedDigit().foregroundStyle(style.secondary) }
                        }
                        // Alone on its line, because the name of a preset is long.
                        Text(verbatim: main.rule.displayName).font(.footnote).foregroundStyle(style.secondary)
                        if main.evaluation.unchecked > 0 { Text(verbatim: main.count).font(.footnote).monospacedDigit().foregroundStyle(style.secondary) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .accessibilityLabel(Text(verbatim: main.spoken))
            WidgetMosaic(overview: overview, range: year, style: style)
            if others.isEmpty {
                MosaicLegend(countries: countries, open: overview.ledger.records(in: year).count(where: \.isToCheck), style: style)
            } else {
                VStack(spacing: 9) { ForEach(others.prefix(3)) { LimitRow(limit: $0, style: style) } }
            }
        }
    }

    private var circular: some View {
        Gauge(value: main.progress) {
            // One country: its code. A group has no short name.
            if main.rule.countries.count == 1, let country = main.rule.countries.first, country != .internationalWaters {
                Text(verbatim: country.rawValue)
            } else {
                Image(systemName: "calendar")
            }
        } currentValueLabel: {
            Text(verbatim: main.shortFigure).monospacedDigit().minimumScaleFactor(0.6)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: main.spoken))
    }

    private func rectangular(_ style: WidgetStyle) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: main.summary).font(.headline).monospacedDigit().widgetAccentable()
            Text(verbatim: main.rule.displayName).font(.subheadline).foregroundStyle(style.secondary)
            WidgetLimitBar(limit: main, style: style).padding(.top, 5)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: main.spoken))
    }
}
