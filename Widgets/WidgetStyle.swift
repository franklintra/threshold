import SwiftUI
import ThresholdKit
import WidgetKit

extension EnvironmentValues {
    /// Set by the widget gallery of the debug app, because nobody can set WidgetKit's own value.
    @Entry var drawnFamily: WidgetFamily?
    var family: WidgetFamily { drawnFamily ?? widgetFamily }
}

/// The colours of a widget in each rendering mode. In the tinted, clear and lock screen modes the system keeps only the opacity of a
/// colour, so the countries become steps of opacity: the longest stay is the strongest.
struct WidgetStyle {
    var isFullColor: Bool
    var colors: [String: Int]
    /// Countries by number of days.
    var order: [CountryCode]

    init(_ mode: WidgetRenderingMode, colors: [String: Int] = [:], order: [CountryCode] = []) {
        isFullColor = mode == .fullColor; self.colors = colors; self.order = order
    }

    var ink: Color { isFullColor ? Palette.ink : .primary }
    var secondary: Color { isFullColor ? Palette.secondary : .primary.opacity(0.7) }
    var line: Color { isFullColor ? Palette.line : .primary.opacity(0.2) }
    var empty: Color { isFullColor ? Palette.empty : .primary.opacity(0.12) }
    func country(_ code: CountryCode) -> Color {
        if isFullColor { return Palette.country(code, in: colors) }
        let steps = [1, 0.7, 0.5, 0.36, 0.27]
        return .primary.opacity(order.firstIndex(of: code).flatMap { $0 < steps.count ? steps[$0] : nil } ?? 0.2)
    }
    /// The bar of a limit: its country's colour, or ink for a group of countries, which has no colour of its own.
    func bar(_ rule: Rule) -> Color {
        guard isFullColor, rule.countries.count == 1, let country = rule.countries.first else { return ink }
        return country == .internationalWaters ? ink : Palette.country(country, in: colors)
    }
}

/// The number in large type. Digits have no descender, so the empty space of the line is taken back.
struct BigFigure: View {
    var value: Int
    var size: CGFloat = 54
    var color: Color

    var body: some View {
        Text(value, format: .number)
            .font(.system(size: size, weight: .bold)).monospacedDigit().kerning(-size * 0.02)
            .lineLimit(1).minimumScaleFactor(0.5)
            .foregroundStyle(color)
            .contentTransition(.numericText())
            .padding(.top, -size * 0.2).padding(.bottom, -size * 0.16)
    }
}

/// How much of a limit is used. The paler end is the days to check.
struct WidgetLimitBar: View {
    var limit: Overview.Limit
    var style: WidgetStyle

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            ZStack(alignment: .leading) {
                Capsule().fill(style.empty)
                if limit.evaluation.unchecked > 0 {
                    Capsule().fill(style.bar(limit.rule).opacity(0.4)).frame(width: max(height, width * limit.progress))
                }
                if limit.evaluation.used > limit.evaluation.unchecked {
                    Capsule().fill(style.bar(limit.rule)).frame(width: max(height, width * limit.checkedProgress))
                }
            }
        }
        .frame(height: 5)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

/// One limit and its bar. `isTall` gives the number large type and a line for the count, beside a limit that has its caption.
struct LimitRow: View {
    var limit: Overview.Limit
    var style: WidgetStyle
    var isTall = false

    var body: some View {
        Link(destination: AppLink.rule(limit.id)) {
            VStack(spacing: 5) {
                HStack(alignment: isTall ? .center : .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: limit.rule.displayName).fontWeight(.semibold).foregroundStyle(style.ink).lineLimit(isTall && limit.evaluation.unchecked == 0 ? 2 : 1).multilineTextAlignment(.leading)
                        if isTall { Text(verbatim: limit.count).monospacedDigit().foregroundStyle(style.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        if isTall { Text(verbatim: limit.shortFigure).font(.title2.bold()).foregroundStyle(style.ink) }
                        else { Text(verbatim: limit.summary).foregroundStyle(style.secondary) }
                    }
                    .monospacedDigit().layoutPriority(1)
                }
                .font(.footnote).lineLimit(1).minimumScaleFactor(0.85)
                WidgetLimitBar(limit: limit, style: style)
            }
        }
        .accessibilityLabel(Text(verbatim: limit.spoken))
    }
}

/// What a widget shows before the app has something for it.
struct EmptyState: View {
    var title: LocalizedStringResource
    var message: LocalizedStringResource
    var symbol = "square.grid.3x3.fill"
    @Environment(\.family) private var family
    @Environment(\.widgetRenderingMode) private var mode

    static let noHistory = EmptyState(title: "Open Threshold", message: "Your days will show here.")
    static let noLimit = EmptyState(title: "No limit yet", message: "Add one in Threshold.", symbol: "gauge.with.needle")
    static let noCountry = EmptyState(title: "Country not known", message: "Open Threshold to find it.", symbol: "location.slash")

    var body: some View {
        let style = WidgetStyle(mode)
        Group {
            switch family {
            case .accessoryInline: Label { Text(title) } icon: { Image(systemName: symbol) }
            case .accessoryCircular:
                ZStack { AccessoryWidgetBackground(); Image(systemName: symbol).font(.title3) }
                    .accessibilityElement(children: .ignore).accessibilityLabel(Text(title))
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(title).font(.headline)
                    Text(message).font(.footnote).opacity(0.7)
                }
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: symbol).font(.title2).foregroundStyle(style.secondary).widgetAccentable().accessibilityHidden(true)
                    Spacer(minLength: 4)
                    Text(title).font(.headline).foregroundStyle(style.ink)
                    Text(message).font(.footnote).foregroundStyle(style.secondary)
                }
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension View {
    /// What every widget shares: the ground, and a limit on the text size so that a number is never cut.
    func widgetGround() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxLarge).containerBackground(Palette.ground, for: .widget)
    }
}
