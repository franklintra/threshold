import SwiftUI
import ThresholdKit

/// Draws the map. Paths are never rebuilt: a move only changes the transform, and what is off the screen is skipped.
struct MapCanvas: View {
    var atlas: MapAtlas
    var camera: MapCamera
    /// The countries with days, and those visited without a date, in their colour.
    var filled: [CountryCode: Color]
    /// The countries with only days to check, in outline like the squares of the mosaic.
    var outlined: [CountryCode: Color]
    var selection: CountryCode?
    var dot: CGPoint?
    /// The colour of the country under the dot, which can hide it whole.
    var dotColor = Palette.ink

    /// Under this size on the screen, in points, a country with days becomes a small disc.
    static let smallest: CGFloat = 7

    var body: some View {
        // Read here, not in the closure: the body is what Observation follows.
        let zoom = camera.zoom, offset = camera.offset
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.ground))
            let view = CGRect(x: offset.x / zoom, y: offset.y / zoom, width: size.width / zoom, height: size.height / zoom)
            let level = atlas.levels[zoom < 2.7 ? 0 : zoom < 10.7 ? 1 : 2]
            var map = context
            map.translateBy(x: -offset.x, y: -offset.y)
            map.scaleBy(x: zoom, y: zoom)

            let pieces = level.pieces.filter { $0.box.intersects(view) && ($0.country != Self.antarctica || filled[$0.country] != nil) }
            for piece in pieces { map.fill(piece.path, with: .color(filled[piece.country] ?? Palette.empty)) }
            let hairline = StrokeStyle(lineWidth: (zoom < 1 ? 0.5 : 0.8) / zoom, lineJoin: .round)
            for line in level.borders where line.box.intersects(view) { map.stroke(line.path, with: .color(Palette.ground), style: hairline) }
            for piece in pieces {
                if let color = outlined[piece.country] { map.stroke(piece.path, with: .color(color), style: StrokeStyle(lineWidth: 1.2 / zoom, lineJoin: .round)) }
            }
            if let selection {
                // The colour goes over the inner half of the line, or a coast of small islands would be all ink.
                let chosen = pieces.filter { $0.country == selection }
                for piece in chosen { map.stroke(piece.path, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 3 / zoom, lineJoin: .round)) }
                for piece in chosen { map.fill(piece.path, with: .color(filled[piece.country] ?? Palette.empty)) }
            }

            func onScreen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * zoom - offset.x, y: point.y * zoom - offset.y) }
            func disc(_ center: CGPoint, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            }
            for (country, color) in filled {
                guard let center = Self.disc(of: country, atlas: atlas, zoom: zoom).map(onScreen) else { continue }
                context.fill(disc(center, 5), with: .color(country == selection ? Palette.ink : Palette.ground))
                context.fill(disc(center, 3.5), with: .color(color))
            }
            if let dot {
                let center = onScreen(dot)
                // The ring of today, as in the mosaic.
                context.fill(disc(center, 9), with: .color(Palette.ground))
                context.fill(disc(center, 7.5), with: .color(Palette.ink))
                context.fill(disc(center, 5.5), with: .color(Palette.ground))
                context.fill(disc(center, 4.5), with: .color(dotColor))
            }
        }
    }

    private static let antarctica = CountryCode("AQ")

    /// The place of a country's disc, when the country is too small to see at this zoom.
    static func disc(of country: CountryCode, atlas: MapAtlas, zoom: CGFloat) -> CGPoint? {
        guard let box = atlas.focus[country], max(box.width, box.height) * zoom < smallest else { return nil }
        return CGPoint(x: box.midX, y: box.midY)
    }
}
