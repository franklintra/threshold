import AppIntents
import SwiftUI
import ThresholdKit
import WidgetKit

enum YearSpan: String, AppEnum {
    case calendarYear, last12Months
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Days to show") }
    static let caseDisplayRepresentations: [YearSpan: DisplayRepresentation] = [.calendarYear: "This year", .last12Months: "Last 12 months"]

    func range(on today: Day) -> ClosedRange<Day> {
        switch self {
        case .calendarYear: Day.startOfYear(today.year)...Day.endOfYear(today.year)
        case .last12Months: today.adding(months: -12).advanced(by: 1)...today
        }
    }
}

struct YearConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Year"
    static let description = IntentDescription("Choose the days to show. The small size always shows the last five months.")
    @Parameter(title: "Days to show", default: .calendarYear) var span: YearSpan
}

struct YearWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "year", intent: YearConfiguration.self, provider: ConfiguredProvider<YearConfiguration>()) { entry in
            YearWidgetView(entry: entry).widgetGround()
        }
        .configurationDisplayName("Year")
        .description("One square per day, one colour per country.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct YearWidgetView: View {
    var entry: OverviewEntry<YearConfiguration>

    var body: some View {
        if let overview = entry.overview {
            YearContent(overview: overview, span: entry.configuration.span).privacySensitive().widgetURL(AppLink.screen("calendar"))
        } else {
            EmptyState.noHistory.widgetURL(AppLink.screen("home"))
        }
    }
}

private struct YearContent: View {
    var overview: Overview
    var span: YearSpan
    @Environment(\.family) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var title: String { span == .calendarYear ? String(overview.today.year) : String(localized: "Last 12 months") }

    var body: some View {
        // Twelve by twelve squares, today in the corner.
        let range = family == .systemSmall ? overview.today.advanced(by: -143)...overview.today : span.range(on: overview.today)
        let countries = overview.countries(in: range), open = overview.ledger.records(in: range).count(where: \.isToCheck)
        let style = WidgetStyle(mode, colors: overview.colors, order: countries.map(\.country))
        switch family {
        case .systemSmall:
            WidgetMosaic(overview: overview, range: range, style: style, columns: 12)
                .aspectRatio(1, contentMode: .fit)
                .modifier(Spoken(title: String(localized: "Last five months"), countries: countries, open: open))
        case .systemMedium:
            WidgetMosaic(overview: overview, range: range, style: style).modifier(Spoken(title: title, countries: countries, open: open))
        case .systemExtraLarge: extraLarge(range, style, countries, open)
        default:
            VStack(alignment: .leading, spacing: 12) {
                heading(style)
                WidgetMosaic(overview: overview, range: range, style: style)
                MosaicLegend(countries: countries, open: open, style: style)
            }
            .modifier(Spoken(title: title, countries: countries, open: open))
        }
    }

    private func heading(_ style: WidgetStyle) -> some View {
        Text(verbatim: title).font(.title2.bold()).monospacedDigit().foregroundStyle(style.ink).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func extraLarge(_ range: ClosedRange<Day>, _ style: WidgetStyle, _ countries: [(country: CountryCode, days: Int)], _ open: Int) -> some View {
        let limits = overview.limits, main = limits.headline
        let shown = [main].compactMap { $0 } + limits.filter { $0.id != main?.id }
        return HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                heading(style)
                WidgetMosaic(overview: overview, range: range, style: style)
            }
            .modifier(Spoken(title: title, countries: countries, open: open))
            VStack(alignment: .leading, spacing: 14) {
                MosaicLegend(countries: countries, open: open, style: style, columns: 1, limit: shown.isEmpty ? 10 : 5)
                if !shown.isEmpty {
                    Rectangle().fill(style.line).frame(height: 1)
                    ForEach(shown.prefix(3)) { LimitRow(limit: $0, style: style) }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 6)
            .frame(width: 230)
        }
    }

    /// VoiceOver reads the counts: "2026. Switzerland: 112 days. France: 96 days."
    private struct Spoken: ViewModifier {
        var title: String
        var countries: [(country: CountryCode, days: Int)]
        var open: Int
        func body(content: Content) -> some View {
            let lines = [title] + countries.map { Phrases.pair($0.country.localizedName, Phrases.days($0.days)) }
                + (open > 0 ? [Phrases.pair(String(localized: "To check"), Phrases.days(open))] : [])
            content.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: lines.map { $0 + "." }.joined(separator: " ")))
        }
    }
}
