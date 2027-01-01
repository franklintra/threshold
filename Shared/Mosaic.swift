import SwiftUI
import ThresholdKit

/// The signature of the app: one square per day, in the colour of its country. Drawn in one Canvas, so a year costs one view.
/// Seen or set by hand: a full square. No proof: the same colour, paler. To check: paler too, with an outline. Two countries: cut on the
/// diagonal, each half with its own strength.
struct Mosaic: View, Animatable {
    var ledger: Ledger
    var range: ClosedRange<Day>
    var colors: [String: Int]
    var columns: Int
    var spacing: CGFloat = 3
    var today: Day?
    /// Countries to keep in colour; nil keeps them all.
    var highlighted: Set<CountryCode>?
    /// The day under the finger: drawn larger, above the others.
    var selected: Day?
    /// 0 shows the empty year, 1 the full one. In between, the days pop in one after the other.
    var reveal: Double = 1

    nonisolated var animatableData: Double {
        get { reveal }
        set { reveal = newValue }
    }

    static func aspectRatio(days: Int, columns: Int) -> CGFloat { CGFloat(columns) / CGFloat(max(1, (days + columns - 1) / columns)) }
    private var count: Int { range.lowerBound.distance(to: range.upperBound) + 1 }
    /// Room around the grid for today's ring and the enlarged square, which a Canvas would clip.
    private static let bleed: CGFloat = 8

    /// The square of a day, in a mosaic `width` points wide.
    func rect(of day: Day, width: CGFloat) -> CGRect {
        let side = side(width), i = range.lowerBound.distance(to: day)
        return CGRect(x: CGFloat(i % columns) * (side + spacing), y: CGFloat(i / columns) * (side + spacing), width: side, height: side)
    }
    /// The day under a point, held to the grid; nil after the last square.
    func day(at point: CGPoint, width: CGFloat) -> Day? {
        let step = side(width) + spacing
        let column = min(columns - 1, max(0, Int(point.x / step))), row = max(0, Int(point.y / step))
        let i = row * columns + column
        return i < count ? range.lowerBound.advanced(by: i) : nil
    }
    private func side(_ width: CGFloat) -> CGFloat { max(1, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)) }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: Self.bleed, y: Self.bleed)
            let width = size.width - 2 * Self.bleed
            for i in 0..<count {
                let day = range.lowerBound.advanced(by: i), rect = rect(of: day, width: width)
                let shown = shown(i)
                if shown < 1 { context.fill(square(rect), with: .color(Palette.empty)) }
                if shown > 0 {
                    var layer = context
                    layer.opacity = shown
                    draw(ledger[day], in: rect.insetBy(dx: rect.width * (1 - shown) * 0.4, dy: rect.height * (1 - shown) * 0.4), context: &layer)
                }
                if day == today, reveal >= 1 { ring(rect, context: &context) }
            }
            if let selected, range.contains(selected) {
                let rect = rect(of: selected, width: width)
                let large = rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.25)
                context.fill(Path(roundedRect: large.insetBy(dx: -3, dy: -3), cornerRadius: large.width * 0.34), with: .color(Palette.ground))
                context.fill(square(large), with: .color(Palette.ground))
                draw(ledger[selected], in: large, context: &context)
                ring(large, context: &context)
            }
        }
        .padding(-Self.bleed)
        .aspectRatio(Self.aspectRatio(days: count, columns: columns), contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// How far square `i` is in the reveal. Each one takes a fifth of the time, and they start in order.
    private func shown(_ i: Int) -> CGFloat {
        guard reveal < 1 else { return 1 }
        let start = 0.8 * Double(i) / Double(max(1, count))
        return min(1, max(0, (reveal - start) / 0.2))
    }

    private func square(_ rect: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: rect.width * 0.24) }

    private func ring(_ rect: CGRect, context: inout GraphicsContext) {
        context.stroke(Path(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5), cornerRadius: rect.width * 0.32), with: .color(Palette.ink), lineWidth: 2)
    }

    private func draw(_ record: DayRecord, in rect: CGRect, context: inout GraphicsContext) {
        let square = square(rect)
        func isShown(_ country: CountryCode) -> Bool { highlighted?.contains(country) ?? true }
        guard let last = record.countries.last, record.countries.contains(where: isShown) else {
            if record.isToCheck, record.candidates.isEmpty ? highlighted == nil : record.candidates.contains(where: isShown) {
                context.stroke(Path(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: rect.width * 0.2), with: .color(Palette.secondary), lineWidth: 1.2)
            } else {
                context.fill(square, with: .color(Palette.empty))
            }
            return
        }
        func color(_ country: CountryCode) -> Color { isShown(country) ? Palette.country(country, in: colors) : Palette.empty }
        let first = record.countries.first ?? last, morning = Path { p in
            p.move(to: rect.origin); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); p.closeSubpath()
        }
        guard record.isToCheck || !record.isCertain(in: first) || !record.isCertain(in: last) else {
            context.fill(square, with: .color(color(last)))
            if first != last {
                var inner = context
                inner.clip(to: square)
                inner.fill(morning, with: .color(color(first)))
            }
            return
        }
        // Drawn in full, then thinned out: two pale colours one over the other would mix.
        context.drawLayer { layer in
            layer.clip(to: square)
            layer.fill(square, with: .color(color(last)))
            if first != last { layer.fill(morning, with: .color(color(first))) }
            layer.blendMode = .destinationOut
            let half = GraphicsContext.Shading.color(.black.opacity(0.5))
            if record.isToCheck {
                let line = min(1.6, max(0.8, rect.width * 0.115))
                layer.fill(Path(roundedRect: rect.insetBy(dx: line, dy: line), cornerRadius: max(0, rect.width * 0.24 - line)), with: half)
            } else if !record.isCertain(in: last), !record.isCertain(in: first) {
                layer.fill(square, with: half)
            } else if !record.isCertain(in: first) {
                layer.fill(morning, with: half)
            } else {
                var evening = layer
                evening.clip(to: morning, options: .inverse)
                evening.fill(square, with: half)
            }
        }
    }
}

/// What a pale square and an outlined one mean. Only the signs that are in the days shown.
struct MarkLegend: View {
    var hasInferred: Bool
    var hasOpen: Bool
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 11

    init(_ records: some Sequence<DayRecord>) {
        hasInferred = false; hasOpen = false
        for record in records {
            if record.isToCheck { hasOpen = true } else if record.countries.contains(where: { !record.isCertain(in: $0) }) { hasInferred = true }
        }
    }

    var body: some View {
        if hasInferred || hasOpen {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { entries }
                VStack(alignment: .leading, spacing: 4) { entries }
            }
            .font(.footnote).foregroundStyle(Palette.secondary)
        }
    }
    @ViewBuilder private var entries: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.24)
        if hasInferred { entry("Filled in") { shape.fill(Palette.secondary.opacity(0.5)) } }
        if hasOpen { entry("To check") { shape.fill(Palette.secondary.opacity(0.5)).overlay { shape.strokeBorder(Palette.secondary, lineWidth: 1.4) } } }
    }
    private func entry(_ title: LocalizedStringKey, @ViewBuilder sign: () -> some View) -> some View {
        HStack(spacing: 6) {
            sign().frame(width: side, height: side).accessibilityHidden(true)
            Text(title)
        }
    }
}
