import SwiftUI
import ThresholdKit

/// Where the days of a month sit. Weeks start on the day of the user's region.
struct MonthLayout: Equatable {
    var first: Day
    var length: Int
    var offset: Int
    var rows: Int { (offset + length + 6) / 7 }

    init(first: Day, firstWeekday: Int = Calendar.current.firstWeekday) {
        self.first = first
        length = first.distance(to: first.adding(months: 1))
        // Calendar counts from Sunday = 1, Day from Monday = 0.
        offset = (first.weekday - (firstWeekday + 5) % 7 + 7) % 7
    }
    func day(row: Int, column: Int) -> Day? {
        let i = row * 7 + column - offset
        return (0..<length).contains(i) ? first.advanced(by: i) : nil
    }
    func day(at point: CGPoint, in size: CGSize) -> Day? {
        guard size.width > 0, size.height > 0 else { return nil }
        return day(row: min(rows - 1, max(0, Int(point.y / size.height * CGFloat(rows)))), column: min(6, max(0, Int(point.x / size.width * 7))))
    }
}

/// A month: every day filled in the colours of its countries, the days of a stay joined into a band, a flag where a stay starts.
/// One Canvas per month keeps fifteen years light.
struct MonthGrid: View {
    var layout: MonthLayout
    var ledger: Ledger
    var colors: [String: Int]
    var today: Day
    var selected: ClosedRange<Day>?
    var open: (Day) -> Void

    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17

    /// A cell is a seventh of the screen, whatever the text size: past this the digits would touch.
    private var digits: CGFloat { min(textSize, 24) }
    private var band: CGFloat { digits * 2.3 }
    private var rowHeight: CGFloat { band + 15 }

    var body: some View {
        Canvas { context, size in
            let scale = context.environment.displayScale
            let x = { (column: Int) in (size.width * CGFloat(column) / 7 * scale).rounded() / scale }
            var flags: [(String, CGPoint)] = []
            for row in 0..<layout.rows {
                let top = CGFloat(row) * rowHeight + 15
                for column in 0..<7 {
                    guard let day = layout.day(row: row, column: column) else { continue }
                    let cell = CGRect(x: x(column), y: top, width: x(column + 1) - x(column), height: band)
                    fill(ledger[day], in: cell, column: column, context: &context, flags: &flags)
                }
                outline(row: row, top: top, x: x, inset: 1, context: &context) { ledger[$0].isToCheck } style: { path, days, context in
                    for column in days {
                        guard let day = layout.day(row: row, column: column) else { continue }
                        let cell = CGRect(x: x(column), y: top, width: x(column + 1) - x(column), height: band)
                        var part = context
                        part.clip(to: Path(cell))
                        if !ledger[day].counts { part.stroke(path, with: .color(Palette.secondary), lineWidth: 1.5) }
                        for piece in pieces(ledger[day], in: cell) {
                            let color = Palette.country(piece.country, in: colors)
                            var inside = part
                            inside.clip(to: path)
                            inside.fill(piece.path, with: .color(color.opacity(0.5)))
                            var edge = part
                            edge.clip(to: piece.path)
                            edge.stroke(path, with: .color(color), lineWidth: 2)
                        }
                    }
                }
                outline(row: row, top: top, x: x, context: &context) { selected?.contains($0) ?? false } style: { path, _, context in
                    context.fill(path, with: .color(Palette.ink.opacity(0.18)))
                    context.stroke(path, with: .color(Palette.ink), lineWidth: 2.5)
                }
                for column in 0..<7 {
                    guard let day = layout.day(row: row, column: column) else { continue }
                    let cell = CGRect(x: x(column), y: top, width: x(column + 1) - x(column), height: band)
                    if day == today { context.stroke(Path(roundedRect: cell.insetBy(dx: 0.5, dy: -0.5), cornerRadius: 12), with: .color(Palette.ink), lineWidth: 2) }
                    context.draw(Text(verbatim: String(day.dayOfMonth)).font(.system(size: digits, weight: day == today ? .bold : .medium)).monospacedDigit()
                        .foregroundStyle(textColor(day, in: context.environment)), at: CGPoint(x: cell.midX, y: cell.midY))
                }
            }
            for (flag, point) in flags { context.draw(Text(verbatim: flag).font(.system(size: 15)), at: point) }
        }
        .frame(height: CGFloat(layout.rows) * rowHeight)
        .accessibilityChildren {
            VStack(spacing: 0) {
                ForEach(0..<layout.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            if let day = layout.day(row: row, column: column) {
                                Rectangle()
                                    .accessibilityLabel(Text(day.formatted(.init().weekday(.wide).day().month(.wide))))
                                    .accessibilityValue(Text(ledger[day].spoken(today: today)))
                                    .accessibilityAddTraits(day > today ? [] : selected?.contains(day) == true ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityAction { open(day) }
                            } else {
                                Color.clear.accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Drawing

    private func fill(_ record: DayRecord, in cell: CGRect, column: Int, context: inout GraphicsContext, flags: inout [(String, CGPoint)]) {
        let day = record.day
        guard let first = record.countries.first, let last = record.countries.last else {
            if record.status == .manual { context.fill(Path(roundedRect: cell.insetBy(dx: 1.5, dy: 0), cornerRadius: 11), with: .color(Palette.empty)) }
            return
        }
        let before = ledger[day.advanced(by: -1)].countries, after = ledger[day.advanced(by: 1)].countries
        let joinsBefore = before.last == first, joinsAfter = after.first == last
        // At the end of a line or of a month, a stay that goes on is cut almost square; a real end is round.
        let left = joinsBefore && column > 0 && day != layout.first, right = joinsAfter && column < 6 && day != layout.first.advanced(by: layout.length - 1)
        let leading: CGFloat = left ? 0 : joinsBefore ? 3 : 11, trailing: CGFloat = right ? 0 : joinsAfter ? 3 : 11
        let frame = CGRect(x: cell.minX + (left ? 0 : 1.5), y: cell.minY, width: cell.width - (left ? 0 : 1.5) - (right ? 0 : 1.5), height: cell.height)
        let shape = Path(roundedRect: frame, cornerRadii: RectangleCornerRadii(topLeading: leading, bottomLeading: leading, bottomTrailing: trailing, topTrailing: trailing))

        var inner = context
        inner.clip(to: shape)
        // A run of days to check has a shape of its own, drawn with its outline.
        for piece in record.isToCheck ? [] : pieces(record, in: cell) {
            inner.fill(piece.path, with: .color(Palette.country(piece.country, in: colors).opacity(isPale(record, in: piece.country) ? 0.5 : 1)))
        }
        for (i, country) in record.countries.enumerated() where !before.contains(country) {
            let x = cell.minX + (i == 0 ? 0 : cut(i, of: record.countries.count, in: cell))
            flags.append((country.flag, CGPoint(x: x + (i == 0 ? 11 : 15), y: cell.minY - 1)))
        }
    }

    /// No proof, or a question: paler than the days that are known.
    private func isPale(_ record: DayRecord, in country: CountryCode) -> Bool { record.isToCheck || !record.isCertain(in: country) }

    /// The part of a cell that each country of the day takes, from the morning on the left to the evening.
    private func pieces(_ record: DayRecord, in cell: CGRect) -> [(country: CountryCode, path: Path)] {
        let count = record.countries.count
        guard count > 1 else { return record.countries.map { ($0, Path(cell)) } }
        // A cut near the edge of the cell stands straighter, to stay inside it.
        let slant = min(cell.height * 0.18, cut(1, of: count, in: cell) - 1)
        return record.countries.enumerated().map { i, country in
            let start = i == 0 ? cell.minX - slant : cell.minX + cut(i, of: count, in: cell) + 0.75
            let end = i == count - 1 ? cell.maxX + slant : cell.minX + cut(i + 1, of: count, in: cell) - 0.75
            return (country, Path { p in
                p.move(to: CGPoint(x: start + slant, y: cell.minY)); p.addLine(to: CGPoint(x: end + slant, y: cell.minY))
                p.addLine(to: CGPoint(x: end - slant, y: cell.maxY)); p.addLine(to: CGPoint(x: start - slant, y: cell.maxY)); p.closeSubpath()
            })
        }
    }

    /// Where the country `i` of a day starts, from the left of its cell. The cuts pass beside the digits, never through them.
    private func cut(_ i: Int, of count: Int, in cell: CGRect) -> CGFloat {
        let side = max(5, cell.width / 2 - digits * 0.87)
        switch count {
        case 2: return side
        case 3: return i == 1 ? side : cell.width - side
        default: return cell.width * CGFloat(i) / CGFloat(count)
        }
    }

    /// Draws one shape around each run of days of a line that pass `test`.
    private func outline(row: Int, top: CGFloat, x: (Int) -> CGFloat, inset: CGFloat = 2, context: inout GraphicsContext, test: (Day) -> Bool, style: (Path, Range<Int>, inout GraphicsContext) -> Void) {
        var start: Int?
        for column in 0...7 {
            let inside = column < 7 && (layout.day(row: row, column: column).map(test) ?? false)
            if inside, start == nil { start = column }
            if !inside, let from = start {
                let rect = CGRect(x: x(from) + inset, y: top + 0.6, width: x(column) - x(from) - 2 * inset, height: band - 1.2)
                style(Path(roundedRect: rect, cornerRadius: 10.5), from..<column, &context)
                start = nil
            }
        }
    }

    private func textColor(_ day: Day, in environment: EnvironmentValues) -> Color {
        let record = ledger[day]
        guard !record.countries.isEmpty else { return Palette.secondary }
        // White on the dark colours, black on the light ones, by their luminance. On a border day the digits lie on the second country.
        let country = record.countries[record.countries.count / 2]
        if isPale(record, in: country) { return Palette.ink }
        let c = Palette.country(country, in: colors).resolve(in: environment)
        return 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue < 0.19 ? .white : .black
    }
}
