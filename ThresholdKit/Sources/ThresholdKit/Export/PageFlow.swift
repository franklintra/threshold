import Foundation

/// Puts blocks of known heights on pages. A block is never cut, a heading stays with what follows it, and a table repeats its header.
public enum PageFlow {
    public struct Item: Hashable, Sendable {
        public var height: CGFloat
        /// Space above, dropped at the top of a page.
        public var gap: CGFloat
        /// A heading must not be the last thing of a page.
        public var keepsWithNext: Bool
        /// The header of the table this row belongs to: an index in `headers`.
        public var header: Int?
        public init(height: CGFloat, gap: CGFloat = 0, keepsWithNext: Bool = false, header: Int? = nil) {
            self.height = height; self.gap = gap; self.keepsWithNext = keepsWithNext; self.header = header
        }
    }
    public struct Piece: Hashable, Sendable {
        public enum Content: Hashable, Sendable { case item(Int), header(Int) }
        public var content: Content
        /// From the top of the page's text area.
        public var y: CGFloat
        public init(_ content: Content, y: CGFloat) { self.content = content; self.y = y }
    }

    /// - Parameter headers: the height of the header of each table.
    public static func pages(_ items: [Item], headers: [CGFloat], height: CGFloat) -> [[Piece]] {
        var pages: [[Piece]] = [], page: [Piece] = [], y: CGFloat = 0, table: Int?

        func place(_ range: Range<Int>, after y: CGFloat, table: Int?) -> (pieces: [Piece], y: CGFloat, table: Int?) {
            var pieces: [Piece] = [], y = y, table = table
            for i in range {
                let item = items[i]
                if y > 0 { y += item.gap }
                if let header = item.header, header != table {
                    pieces.append(Piece(.header(header), y: y))
                    y += headers[header]
                }
                table = item.header
                pieces.append(Piece(.item(i), y: y))
                y += item.height
            }
            return (pieces, y, table)
        }

        var start = 0
        while start < items.count {
            var end = start
            while end < items.count - 1, items[end].keepsWithNext { end += 1 }
            var group = start..<end + 1
            // A group taller than a page cannot stay whole.
            if place(group, after: 0, table: nil).y > height { group = start..<start + 1 }
            var placed = place(group, after: y, table: table)
            if placed.y > height, !page.isEmpty {
                pages.append(page)
                page = []
                placed = place(group, after: 0, table: nil)
            }
            page += placed.pieces
            y = placed.y
            table = placed.table
            start = group.upperBound
        }
        if !page.isEmpty { pages.append(page) }
        return pages
    }
}

/// A year on paper: a line per month, a column per date, so that any square can be read without the app.
public struct YearGrid: Hashable, Sendable {
    public var year: Int
    public var width: CGFloat
    /// Room for the names of the months.
    public var margin: CGFloat
    /// Room for the dates above the squares.
    public var top: CGFloat
    public init(year: Int, width: CGFloat, margin: CGFloat, top: CGFloat) { self.year = year; self.width = width; self.margin = margin; self.top = top }

    /// From one square to the next.
    public var step: CGFloat { (width - margin) / (31 - Self.space) }
    public var side: CGFloat { step * (1 - Self.space) }
    public var height: CGFloat { top + step * (12 - Self.space) }
    /// The space between two squares, as a part of a step.
    private static let space: CGFloat = 0.14

    public func square(month: Int, dayOfMonth: Int) -> CGRect {
        // In small steps: as one expression, the type checker gives up.
        let x: CGFloat = margin + step * CGFloat(dayOfMonth - 1)
        let y: CGFloat = top + step * CGFloat(month - 1)
        return CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: side, height: side))
    }
    public func square(of day: Day) -> CGRect { square(month: day.month, dayOfMonth: day.dayOfMonth) }
    public var days: ClosedRange<Day> { .startOfYear(year) ... .endOfYear(year) }
}
