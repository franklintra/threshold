import SwiftUI
import ThresholdKit

/// The signature of the app: one square per day, in the colour of its country. Drawn in one Canvas, so a year costs one view.
/// Observed or manual: a full square. Inferred: the same colour, paler. Unresolved: an outline. Two countries: cut on the diagonal.
struct Mosaic: View {
    var ledger: Ledger
    var range: ClosedRange<Day>
    var colors: [String: Int]
    var columns: Int
    var spacing: CGFloat = 3
    var today: Day?
    /// Countries to keep in colour; nil keeps them all.
    var highlighted: Set<CountryCode>?

    static func aspectRatio(days: Int, columns: Int) -> CGFloat { CGFloat(columns) / CGFloat(max(1, (days + columns - 1) / columns)) }
    private var count: Int { range.lowerBound.distance(to: range.upperBound) + 1 }

    var body: some View {
        Canvas { context, size in
            let side = (size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
            for i in 0..<count {
                let day = range.lowerBound.advanced(by: i)
                let rect = CGRect(x: CGFloat(i % columns) * (side + spacing), y: CGFloat(i / columns) * (side + spacing), width: side, height: side)
                draw(ledger[day], in: rect, context: &context)
                if day == today {
                    context.stroke(Path(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5), cornerRadius: side * 0.32), with: .color(Palette.ink), lineWidth: 2)
                }
            }
        }
        .aspectRatio(Self.aspectRatio(days: count, columns: columns), contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(_ record: DayRecord, in rect: CGRect, context: inout GraphicsContext) {
        let square = Path(roundedRect: rect, cornerRadius: rect.width * 0.24)
        guard let last = record.countries.last else {
            if record.status == .unresolved {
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
