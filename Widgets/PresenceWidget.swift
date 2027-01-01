import SwiftUI
import ThresholdKit
import WidgetKit

struct PresenceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "presence", provider: PlainProvider()) { entry in
            PresenceWidgetView(entry: entry).widgetGround()
        }
        .configurationDisplayName("Where I am")
        .description("The country you are in, and for how many days.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct PresenceWidgetView: View {
    var entry: OverviewEntry<Bool>

    var body: some View {
        if let overview = entry.overview {
            if let country = overview.country {
                PresenceContent(overview: overview, country: country)
                    .privacySensitive()
                    .widgetURL(AppLink.day(overview.today))
            } else {
                EmptyState.noCountry.widgetURL(AppLink.screen("home"))
            }
        } else {
            EmptyState.noHistory.widgetURL(AppLink.screen("home"))
        }
    }
}

private struct PresenceContent: View {
    var overview: Overview
    var country: CountryCode
    @Environment(\.family) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var isAtSea: Bool { country == .internationalWaters }

    var body: some View {
        let style = WidgetStyle(mode), name = country.localizedName, streak = overview.streak
        Group {
            switch family {
            case .accessoryInline:
                Label {
                    if let streak, streak <= 1_000 { Text("\(name), day \(streak)") } else { Text(verbatim: name) }
                } icon: { Image(systemName: "location.fill") }
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        mark(size: 20).widgetAccentable()
                        if let streak, streak <= 1_000 { Text(verbatim: Phrases.streak(streak)).font(.caption2).lineLimit(1) }
                    }
                    .padding(4)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).font(.headline).widgetAccentable()
                    if let streak { Text(verbatim: Phrases.streak(streak)).font(.subheadline).monospacedDigit() }
                    if let place = overview.place { Text(verbatim: place).font(.subheadline).foregroundStyle(style.secondary) }
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 2) {
                    if style.isFullColor { Text(verbatim: country.flag).font(.system(size: 38)).padding(.top, -4)
                        // The two square flags stand in the middle of a wide glyph: back to the edge of the words.
                        .offset(x: ["CH", "VA"].contains(country.rawValue) ? -9.5 : -1) } else { mark(size: 32).foregroundStyle(style.ink).widgetAccentable() }
                    Spacer(minLength: 2)
                    Text(verbatim: name).font(.title3.bold()).foregroundStyle(style.ink).lineLimit(2).minimumScaleFactor(0.7)
                    if let streak {
                        Text(verbatim: Phrases.streak(streak)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(style.ink)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    if let place = overview.place {
                        Text(verbatim: place).font(.footnote).foregroundStyle(style.secondary).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Phrases.presence(overview) ?? name))
    }

    /// Without colours a flag is a white rectangle, so the country's code replaces it.
    @ViewBuilder private func mark(size: CGFloat) -> some View {
        if isAtSea { Image(systemName: "water.waves").font(.system(size: size * 0.9, weight: .bold)) } else {
            Text(verbatim: country.rawValue).font(.system(size: size, weight: .bold))
        }
    }
}
