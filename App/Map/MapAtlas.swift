import SwiftUI
import ThresholdKit

/// The world as paths, built once per level of detail. Mercator, 1,000 units wide, cut in the Bering Strait so that Russia stays whole.
struct MapAtlas: Sendable {
    /// Polygons of one country that are near each other, so that what is off the screen costs nothing.
    struct Piece: Sendable {
        var country: CountryCode
        var box: CGRect
        var path: Path
    }
    struct Line: Sendable {
        var box: CGRect
        var path: Path
    }
    struct Level: Sendable {
        var pieces: [Piece] = []
        var borders: [Line] = []
    }

    static let width: CGFloat = 1_000
    /// Down to Cape Horn; down to the ice when the user went to Antarctica.
    static let height = y(-58), heightWithAntarctica = y(-82)
    private static let top = 84.0, cut = -168.4

    let levels: [Level]
    /// The part of a country to show when it is chosen: its main land and the islands around, not the territories far away.
    let focus: [CountryCode: CGRect]

    static func load() async -> MapAtlas { await cache.value }
    private static let cache = Task.detached(priority: .userInitiated) { MapAtlas() }

    private init() {
        let index = CountryIndex.shared
        let tiles: [CGFloat] = [1_000, 110, 35]
        var focus: [CountryCode: CGRect] = [:], levels: [Level] = []
        for (detail, tile) in zip(CountryIndex.Detail.allCases, tiles) {
            var level = Level()
            for shape in index.shapes(detail) {
                var groups: [SIMD2<Int>: Path] = [:], boxes: [CGRect] = []
                for polygon in shape.polygons {
                    let path = Self.path(polygon), box = path.boundingRect
                    boxes.append(box)
                    groups[SIMD2(Int(box.midX / tile), Int(box.midY / tile)), default: Path()].addPath(path)
                }
                level.pieces += groups.values.map { Piece(country: shape.country, box: $0.boundingRect, path: $0) }
                if detail == .continent { focus[shape.country] = Self.main(boxes) }
            }
            var lines: [SIMD2<Int>: Path] = [:]
            for border in index.borders(detail) {
                let path = Path { $0.addLines(border.map(Self.project)) }, box = path.boundingRect
                lines[SIMD2(Int(box.midX / tile), Int(box.midY / tile)), default: Path()].addPath(path)
            }
            level.borders = lines.values.map { Line(box: $0.boundingRect, path: $0) }
            levels.append(level)
        }
        self.levels = levels
        self.focus = focus
    }

    private static func path(_ rings: [[Coordinate]]) -> Path {
        // A polygon that lies wholly west of the cut goes to the east end of the map.
        let shift = (rings[0].map(\.longitude).max() ?? 0) < cut ? 360.0 : 0
        return Path { path in
            for ring in rings {
                path.addLines(ring.map { CGPoint(x: x($0.longitude + shift), y: y($0.latitude)) })
                path.closeSubpath()
            }
        }
    }

    /// The largest box, and the other large ones whose middle is in it or close to it. Mercator makes the north large, hence the weight.
    private static func main(_ boxes: [CGRect]) -> CGRect {
        func size(_ box: CGRect) -> CGFloat { let c = cos(coordinate(at: CGPoint(x: box.midX, y: box.midY)).latitude * .pi / 180); return box.width * box.height * c * c }
        guard let largest = boxes.max(by: { size($0) < size($1) }) else { return .null }
        let around = largest.insetBy(dx: -largest.width * 0.3, dy: -largest.height * 0.3)
        return boxes.filter { size($0) >= size(largest) * 0.1 && around.contains(CGPoint(x: $0.midX, y: $0.midY)) }.reduce(largest) { $0.union($1) }
    }

    private static func x(_ longitude: Double) -> CGFloat { (longitude - cut) / 360 * width }
    private static func y(_ latitude: Double) -> CGFloat {
        func mercator(_ latitude: Double) -> Double { log(tan(.pi / 4 + latitude * .pi / 360)) / (2 * .pi) }
        return (mercator(top) - mercator(min(85, max(-85, latitude)))) * width
    }
    static func project(_ coordinate: Coordinate) -> CGPoint {
        CGPoint(x: x(coordinate.longitude < cut ? coordinate.longitude + 360 : coordinate.longitude), y: y(coordinate.latitude))
    }
    static func coordinate(at point: CGPoint) -> Coordinate {
        let longitude = point.x / width * 360 + cut
        let mercator = log(tan(.pi / 4 + top * .pi / 360)) - point.y / width * 2 * .pi
        return Coordinate(latitude: (2 * atan(exp(mercator)) - .pi / 2) * 180 / .pi, longitude: longitude > 180 ? longitude - 360 : longitude)
    }
}
