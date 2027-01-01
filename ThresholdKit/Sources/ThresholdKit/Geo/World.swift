import Foundation

/// The borders of world.bin (Tools/build-geo.py). They are arcs with a country on each side, so two neighbours share the same line.
/// Coordinates are in steps of 0.00001 degree.
struct World: Sendable {
    static let unit = 100_000.0
    static let full = 36_000_000
    /// Metres per step along a meridian.
    static let metres = 6_371_000 * Double.pi / 180 / unit
    /// The points of a chunk, at most.
    private static let chunkLength = 24
    private static let cellSize = 50_000 // half a degree
    private static let columns = 720, rows = 361

    /// A run of consecutive points of one arc, with its box.
    struct Chunk {
        var first: Int32, last: Int32
        var minX: Int32, maxX: Int32, minY: Int32, maxY: Int32
        /// Positions in `codes` plus one; 0 is the sea.
        var left: UInt16, right: UInt16
    }
    struct Nearest {
        var metres: Double
        var left: Int, right: Int
    }
    struct Arc {
        var points: Range<Int>
        var left: Int, right: Int
        /// The edge of the map at 180 degrees or at the pole, not a border.
        var isSeam: Bool
    }

    let codes: [CountryCode]
    let xs: [Int32], ys: [Int32]
    /// The coarsest level that needs the point: 0, 1, 2 for the map, 3 for the lookup only.
    let levels: [UInt8]
    let arcs: [Arc]
    /// For each country, its polygons as rings of arcs: `i + 1` along the arc, `-(i + 1)` against it.
    let polygons: [[[[Int]]]]
    private let chunks: [Chunk]
    /// The chunks that touch each row of half a degree, for the ray; and each cell, for the distances.
    private let rowIndex: Buckets, cellIndex: Buckets

    /// Lists of chunk numbers, end to end.
    private struct Buckets {
        var starts: [Int32], items: [Int32]
        /// `visit` calls its argument with every pair of bucket and item, in the same order each time.
        init(count: Int, visit: ((Int, Int32) -> Void) -> Void) {
            var sizes = [Int32](repeating: 0, count: count + 1)
            visit { bucket, _ in sizes[bucket + 1] += 1 }
            for i in 0..<count { sizes[i + 1] += sizes[i] }
            var next = sizes, all = [Int32](repeating: 0, count: Int(sizes[count]))
            visit { bucket, item in all[Int(next[bucket])] = item; next[bucket] += 1 }
            starts = sizes; items = all
        }
        subscript(bucket: Int) -> Range<Int> { Int(starts[bucket])..<Int(starts[bucket + 1]) }
    }

    init(data: Data) {
        var reader = ByteReader(data)
        reader.expect("THW1")
        codes = (0..<reader.int()).map { _ in CountryCode(reader.text(2)) }
        let total = reader.int()
        var xs = [Int32](repeating: 0, count: total), ys = xs, levels = [UInt8](repeating: 0, count: total)
        var arcs: [Arc] = [], chunks: [Chunk] = []
        let arcCount = reader.int()
        arcs.reserveCapacity(arcCount)
        chunks.reserveCapacity(total / Self.chunkLength + arcCount)
        var x = 0, y = 0, at = 0
        for _ in 0..<arcCount {
            let left = reader.int(), right = reader.int(), seam = reader.int() == 1, end = at + reader.int()
            arcs.append(Arc(points: at..<end, left: left, right: right, isSeam: seam))
            var chunk: Chunk?
            for i in at..<end {
                let word = reader.int()
                x += ByteReader.signed(word >> 2)
                y += reader.signed()
                let px = Int32(x), py = Int32(y)
                xs[i] = px; ys[i] = py; levels[i] = UInt8(word & 3)
                if chunk != nil {
                    chunk!.last = Int32(i)
                    chunk!.minX = min(chunk!.minX, px); chunk!.maxX = max(chunk!.maxX, px)
                    chunk!.minY = min(chunk!.minY, py); chunk!.maxY = max(chunk!.maxY, py)
                    if Int(chunk!.last - chunk!.first) == Self.chunkLength || i == end - 1 { chunks.append(chunk!); chunk = nil }
                }
                if chunk == nil, i < end - 1 {
                    chunk = Chunk(first: Int32(i), last: Int32(i), minX: px, maxX: px, minY: py, maxY: py, left: UInt16(left), right: UInt16(right))
                }
            }
            at = end
        }
        polygons = codes.map { _ in
            (0..<reader.int()).map { _ in (0..<reader.int()).map { _ in (0..<reader.int()).map { _ in reader.signed() } } }
        }
        self.xs = xs; self.ys = ys; self.levels = levels; self.arcs = arcs; self.chunks = chunks
        rowIndex = Buckets(count: Self.rows) { add in
            for (i, c) in chunks.enumerated() where c.minY != c.maxY {
                for row in Self.row(Int(c.minY))...Self.row(Int(c.maxY)) { add(row, Int32(i)) }
            }
        }
        cellIndex = Buckets(count: Self.rows * Self.columns) { add in
            for (i, c) in chunks.enumerated() where !(c.minX == c.maxX && abs(c.minX) == 18_000_000) && c.maxY != -9_000_000 {
                for row in Self.row(Int(c.minY))...Self.row(Int(c.maxY)) {
                    for column in Self.column(Int(c.minX))...Self.column(Int(c.maxX)) { add(row * Self.columns + column, Int32(i)) }
                }
            }
        }
    }

    private static func row(_ y: Int) -> Int { (y + 9_000_000) / cellSize }
    /// 180 degrees east shares the last column.
    private static func column(_ x: Int) -> Int { min((x + 18_000_000) / cellSize, columns - 1) }

    /// The country at a point, as a position in `codes` plus one, or 0 at sea. A ray to the east counts, for each country, how often it
    /// goes out minus how often it comes in; simplified coasts may overlap a little, and the count stays right where they do.
    func country(x: Double, y: Double) -> Int {
        let y = y.rounded(.down) + 0.5 // between two steps, so the ray never meets the end of a line
        guard y > -9_000_000, y < 9_000_000 else { return 0 }
        let slots = rowIndex[Self.row(Int(y.rounded(.down)))]
        return withUnsafeTemporaryAllocation(of: Int32.self, capacity: codes.count + 1) { turns in
            turns.initialize(repeating: 0)
            xs.withUnsafeBufferPointer { xs in ys.withUnsafeBufferPointer { ys in chunks.withUnsafeBufferPointer { chunks in
                rowIndex.items.withUnsafeBufferPointer { items in
                    for slot in slots {
                        let c = chunks[Int(items[slot])]
                        guard Double(c.maxX) >= x, Double(c.minY) < y, Double(c.maxY) > y else { continue }
                        var up: Int32 = 0
                        if Double(c.minX) > x {
                            up = (Double(ys[Int(c.last)]) > y ? 1 : 0) - (Double(ys[Int(c.first)]) > y ? 1 : 0)
                        } else {
                            var y0 = Double(ys[Int(c.first)])
                            for i in Int(c.first) + 1...Int(c.last) {
                                let y1 = Double(ys[i])
                                if (y0 > y) != (y1 > y) {
                                    let x0 = Double(xs[i - 1])
                                    if x0 + (y - y0) / (y1 - y0) * (Double(xs[i]) - x0) >= x { up += y1 > y0 ? 1 : -1 }
                                }
                                y0 = y1
                            }
                        }
                        turns[Int(c.left)] += up
                        turns[Int(c.right)] -= up
                    }
                }
            } } }
            return turns.indices.dropFirst().first { turns[$0] > 0 } ?? 0
        }
    }

    /// The nearest line within `limit` metres that has a country other than `own` on one side. Lines wrap at 180 degrees.
    func nearest(x: Double, y: Double, limit: Double, excluding own: Int = 0) -> Nearest? {
        let shrink = max(cos(y / Self.unit * .pi / 180), 1e-6), metresX = Self.metres * shrink
        let reachY = limit / Self.metres, reachX = min(reachY / shrink * 1.1, Double(Self.full / 2 - 1))
        let firstColumn = Int(((x - reachX + 18_000_000) / Double(Self.cellSize)).rounded(.down))
        let lastColumn = Int(((x + reachX + 18_000_000) / Double(Self.cellSize)).rounded(.down))
        let firstRow = max(0, Self.row(Int(max(-9_000_000, y - reachY)))), lastRow = min(Self.rows - 1, Self.row(Int(min(9_000_000, y + reachY))))
        var best = limit * limit, found: (x: Double, y: Double, chunk: Int)?
        xs.withUnsafeBufferPointer { xs in ys.withUnsafeBufferPointer { ys in chunks.withUnsafeBufferPointer { chunks in
            for row in firstRow...lastRow {
                for unwrapped in firstColumn...lastColumn {
                    let column = ((unwrapped % Self.columns) + Self.columns) % Self.columns
                    let shift = Double((unwrapped - column) / Self.columns * Self.full)
                    for slot in cellIndex[row * Self.columns + column] {
                        let number = Int(cellIndex.items[slot]), c = chunks[number]
                        guard (c.left != 0 && Int(c.left) != own) || (c.right != 0 && Int(c.right) != own) else { continue }
                        // A chunk sits in several cells: measure it in the first one only.
                        guard unwrapped == max(firstColumn, Self.column(Int(c.minX)) + unwrapped - column), row == max(firstRow, Self.row(Int(c.minY))) else { continue }
                        let gapX = max(0, Double(c.minX) + shift - x, x - Double(c.maxX) - shift) * metresX
                        let gapY = max(0, Double(c.minY) - y, y - Double(c.maxY)) * Self.metres
                        guard gapX * gapX + gapY * gapY < best else { continue }
                        var ax = (Double(xs[Int(c.first)]) + shift - x) * metresX, ay = (Double(ys[Int(c.first)]) - y) * Self.metres
                        for i in Int(c.first) + 1...Int(c.last) {
                            let bx = (Double(xs[i]) + shift - x) * metresX, by = (Double(ys[i]) - y) * Self.metres
                            let dx = bx - ax, dy = by - ay, length = dx * dx + dy * dy
                            let t = length > 0 ? min(1, max(0, -(ax * dx + ay * dy) / length)) : 0
                            let px = ax + t * dx, py = ay + t * dy, d = px * px + py * py
                            if d < best { best = d; found = (px / metresX + x, py / Self.metres + y, number) }
                            ax = bx; ay = by
                        }
                    }
                }
            }
        } } }
        guard let found else { return nil }
        // The flat plane above is good enough to choose the line; the distance itself follows the globe.
        let distance = Coordinate(latitude: y / Self.unit, longitude: x / Self.unit)
            .distance(to: Coordinate(latitude: found.y / Self.unit, longitude: found.x / Self.unit))
        return Nearest(metres: distance, left: Int(chunks[found.chunk].left), right: Int(chunks[found.chunk].right))
    }

    private func coordinate(_ i: Int) -> Coordinate { Coordinate(latitude: Double(ys[i]) / Self.unit, longitude: Double(xs[i]) / Self.unit) }

    /// The outline of each country at a level. A tiny country keeps the finest outline it has.
    func shapes(level: Int) -> [CountryIndex.Shape] {
        zip(codes, polygons).map { code, polygons in
            for detail in level...3 {
                let kept = polygons.compactMap { polygon -> [[Coordinate]]? in
                    let rings = polygon.map { ring(of: $0, level: detail) }
                    guard let outer = rings.first, outer.count > 2 else { return nil }
                    return [outer] + rings.dropFirst().filter { $0.count > 2 }
                }
                if !kept.isEmpty { return CountryIndex.Shape(country: code, polygons: kept) }
            }
            return CountryIndex.Shape(country: code, polygons: [])
        }
    }

    private func ring(of refs: [Int], level: Int) -> [Coordinate] {
        var out: [Coordinate] = []
        for ref in refs {
            let points = arcs[abs(ref) - 1].points
            // The last point of an arc is the first of the next one.
            if ref > 0 { for i in points.dropLast() where levels[i] <= level { out.append(coordinate(i)) } }
            else { for i in points.dropFirst().reversed() where levels[i] <= level { out.append(coordinate(i)) } }
        }
        return out
    }

    /// The land borders at a level, each one once.
    func borders(level: Int) -> [[Coordinate]] {
        arcs.compactMap { arc in
            guard arc.left != 0, arc.right != 0, !arc.isSeam else { return nil }
            return arc.points.filter { levels[$0] <= level }.map(coordinate)
        }
    }
}

/// Reads the numbers of build-geo.py: seven bits per byte, least significant first; signed ones in zigzag.
struct ByteReader {
    private let bytes: [UInt8]
    private var at = 0
    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func int() -> Int {
        var value = 0, shift = 0
        while true {
            let byte = bytes[at]
            at += 1
            value |= Int(byte & 127) << shift
            if byte < 128 { return value }
            shift += 7
        }
    }
    mutating func signed() -> Int { Self.signed(int()) }
    static func signed(_ n: Int) -> Int { n & 1 == 0 ? n >> 1 : -(n >> 1) - 1 }
    mutating func text(_ count: Int) -> String {
        defer { at += count }
        return String(decoding: bytes[at..<at + count], as: UTF8.self)
    }
    mutating func expect(_ tag: String) { precondition(text(tag.utf8.count) == tag, "damaged resource") }
}
