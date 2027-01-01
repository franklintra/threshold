import SwiftUI
import ThresholdKit

/// The signature of the app: one square per day, in the colour of its country. Drawn in one Canvas, so a year costs one view.
/// Observed or manual: a full square. Inferred: the same colour, paler. Unresolved: an outline. Two countries: cut on the diagonal.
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
        guard let last = record.countries.last else {
            if record.status == .unresolved, highlighted.map({ !$0.isDisjoint(with: record.candidates) }) ?? true {
                context.stroke(Path(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: rect.width * 0.2), with: .color(Palette.secondary), lineWidth: 1.2)
            } else {
                context.fill(square, with: .color(Palette.empty))
            }
            return
        }
        func color(_ country: CountryCode) -> Color {
            let base = Palette.country(country, in: colors)
            if let highlighted, !highlighted.contains(country) { return Palette.empty }
            return record.status == .inferred ? base.opacity(0.5) : base
        }
        context.fill(square, with: .color(color(last)))
        if let first = record.countries.first, first != last {
            var inner = context
            inner.clip(to: square)
            inner.fill(Path { p in
                p.move(to: rect.origin); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); p.closeSubpath()
            }, with: .color(color(first)))
        }
    }
}
