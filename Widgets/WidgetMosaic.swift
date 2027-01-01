import SwiftUI
import ThresholdKit
import WidgetKit

/// The mosaic of the app for a widget: it picks its columns to fill the space, and it stays readable without colours.
/// Squares with the same look are one path, so a year is a few drawing commands in the archived timeline.
struct WidgetMosaic: View {
    var overview: Overview
    var range: ClosedRange<Day>
    var style: WidgetStyle
    /// nil: as many as it takes to fill the width without passing the height.
    var columns: Int?
    @Environment(\.redactionReasons) private var redaction

    /// The space between two squares, as a part of the distance between their centres.
    private static let gap: CGFloat = 0.2
    /// Room around the grid for the ring of today, which would be cut at the edge.
    private static let margin: CGFloat = 3
    private struct Look: Hashable { var country: CountryCode?; var isPale = false }

    static func columns(for count: Int, in size: CGSize) -> Int {
        guard size.width > 0, size.height > 0 else { return 1 }
        return (1...count).first { columns in
            let pitch = size.width / (CGFloat(columns) - gap), rows = CGFloat((count + columns - 1) / columns)
            return (rows - gap) * pitch <= size.height
        } ?? count
    }

    var body: some View {
        Canvas { context, size in
            draw(in: CGRect(origin: .zero, size: size).insetBy(dx: Self.margin, dy: Self.margin), context: context)
        }
        .padding(-Self.margin)
        .widgetAccentable()
        .accessibilityHidden(true)
    }

    private func draw(in area: CGRect, context: GraphicsContext) {
        let count = range.lowerBound.distance(to: range.upperBound) + 1
        let columns = columns ?? Self.columns(for: count, in: area.size)
        let rows = CGFloat((count + columns - 1) / columns) - Self.gap
        let pitch = min(area.width / (CGFloat(columns) - Self.gap), area.height / rows), side = pitch * (1 - Self.gap)
        // What is left under the last row is shared between the top and the bottom.
        let top = area.minY + (area.height - rows * pitch) / 2
        guard side > 0 else { return }
        var fills: [Look: Path] = [:], outlines = Path(), ring: Path?

        for i in 0..<count {
            let day = range.lowerBound.advanced(by: i), record = overview.ledger[day]
            var rect = CGRect(x: area.minX + CGFloat(i % columns) * pitch, y: top + CGFloat(i / columns) * pitch, width: side, height: side)
            if redaction.isEmpty, day == overview.today {
                ring = Path(roundedRect: rect.insetBy(dx: -1, dy: -1), cornerRadius: side * 0.3 + 1)
                // Without colours the ring and the square are the same white: a space keeps them apart.
                if !style.isFullColor { rect = rect.insetBy(dx: side * 0.16, dy: side * 0.16) }
            }
            guard redaction.isEmpty, let last = record.countries.last else {
                if redaction.isEmpty, record.isToCheck {
                    outlines.addPath(Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: side * 0.24))
                } else {
                    fills[Look(), default: Path()].addPath(Path(roundedRect: rect, cornerRadius: side * 0.28))
                }
                continue
            }
            let line = max(1, side * 0.13), first = record.countries.first ?? last
            let edge = Path(roundedRect: rect.insetBy(dx: line / 2, dy: line / 2), cornerRadius: max(0, rect.width * 0.28 - line / 2))
            let halves: [(CountryCode, Path?)] = first == last ? [(last, nil)] : [(first, Self.triangle(rect, upper: true)), (last, Self.triangle(rect, upper: false))]
            for (country, half) in halves {
                func add(_ path: Path, _ look: Look) { fills[look, default: Path()].addPath(half.map { path.intersection($0) } ?? path) }
                let isPale = record.isToCheck || !record.isCertain(in: country)
                // Opacity already tells the countries apart in the modes without colours, so a day without a proof is a smaller square there.
                let inset = isPale && !style.isFullColor ? side * (record.isToCheck ? 0.27 : 0.18) : 0, inner = rect.insetBy(dx: inset, dy: inset)
                add(Path(roundedRect: inner, cornerRadius: inner.width * 0.28), Look(country: country, isPale: isPale))
                if record.isToCheck, style.isFullColor { add(edge.strokedPath(StrokeStyle(lineWidth: line)), Look(country: country)) }
            }
            if record.isToCheck, !style.isFullColor { outlines.addPath(edge) }
        }

        for (look, path) in fills {
            let color = look.country.map(style.country) ?? style.empty
            context.fill(path, with: .color(look.isPale && style.isFullColor ? color.opacity(0.5) : color))
        }
        context.stroke(outlines, with: .color(style.secondary), lineWidth: 1)
        if let ring { context.stroke(ring, with: .color(style.ink), lineWidth: style.isFullColor ? 2 : 1.2) }
    }

    /// Half of a square cut on the diagonal: the morning in the upper left, the evening in the lower right.
    private static func triangle(_ r: CGRect, upper: Bool) -> Path {
        Path { path in
            path.move(to: CGPoint(x: r.maxX, y: r.minY))
            path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            path.addLine(to: upper ? r.origin : CGPoint(x: r.maxX, y: r.maxY))
            path.closeSubpath()
        }
    }
}

/// The countries of a mosaic with their days, in one or two columns.
struct MosaicLegend: View {
    var countries: [(country: CountryCode, days: Int)]
    /// Days to check in the mosaic: the outlined squares.
    var open = 0
    var style: WidgetStyle
    var columns = 2
    var limit = 6

    var body: some View {
        // The last place says how many countries are left out, so that the list never looks complete when it is not. The sign of the days to
        // check has the place after it.
        let limit = open > 0 ? limit - 1 : limit, shown = countries.count > limit ? Array(countries.prefix(limit - 1)) : countries
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), alignment: .leading, spacing: 5) {
            ForEach(shown, id: \.country) { item in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(style.country(item.country)).frame(width: 11, height: 11).widgetAccentable()
                    Text(verbatim: item.country.localizedName).foregroundStyle(style.ink)
                    Text(item.days, format: .number).fontWeight(.bold).monospacedDigit().foregroundStyle(style.ink).layoutPriority(1)
                    Spacer(minLength: 0)
                }
            }
            if shown.count < countries.count {
                Text("\(countries.count - shown.count) other countries").foregroundStyle(style.secondary)
            }
            if open > 0 {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(style.secondary, lineWidth: 1.4).frame(width: 11, height: 11).widgetAccentable()
                    Text("To check").foregroundStyle(style.secondary)
                    Text(open, format: .number).fontWeight(.bold).monospacedDigit().foregroundStyle(style.secondary).layoutPriority(1)
                    Spacer(minLength: 0)
                }
            }
        }
        .font(.footnote).lineLimit(1).minimumScaleFactor(0.85)
        .accessibilityHidden(true)
    }
}
