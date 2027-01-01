import CoreGraphics
import CoreText
import Foundation

/// Text and shapes for a page, drawn with Core Text so that they stay real text and vectors, on any thread.
/// Points, from the top left corner of the page.
struct Ink: Hashable, Sendable {
    var red, green, blue: Double
    init(_ red: Double, _ green: Double, _ blue: Double) { self.red = red; self.green = green; self.blue = blue }
    init(gray: Double) { self.init(gray, gray, gray) }
    static let black = Ink(gray: 0.08), soft = Ink(gray: 0.38), line = Ink(gray: 0.82), empty = Ink(gray: 0.925), white = Ink(gray: 1)
    /// The colour on white paper at this opacity. Real transparency makes some printers turn the page into a picture.
    func paler(_ opacity: Double) -> Ink { Ink(1 - (1 - red) * opacity, 1 - (1 - green) * opacity, 1 - (1 - blue) * opacity) }
    var color: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

struct PrintStyle {
    enum Weight: String { case regular = "HelveticaNeue", medium = "HelveticaNeue-Medium", bold = "HelveticaNeue-Bold" }
    var size: CGFloat
    var weight = Weight.regular
    var ink = Ink.black
    var leading: CGFloat { (size * 1.36).rounded() }
    /// Its digits all have the same width. The system font needs a feature for that, and a PDF then cuts each number into single
    /// digits, which some readers copy in the wrong order.
    fileprivate var font: CTFont { CTFontCreateWithName(weight.rawValue as CFString, size, nil) }
}

/// A text set in lines of a given width.
struct TextBlock {
    enum Align { case left, right, center }
    private let lines: [CTLine]
    private let style: PrintStyle
    private let align: Align
    private let ascent: CGFloat
    let width: CGFloat
    var height: CGFloat { CGFloat(lines.count) * style.leading }
    /// The width of the longest line.
    let used: CGFloat

    init(_ text: String, _ typesetter: Typesetter, width: CGFloat = .greatestFiniteMagnitude, align: Align = .left) {
        style = typesetter.style
        self.width = width
        self.align = align
        ascent = typesetter.baseline
        let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: typesetter.attributes))
        var lines: [CTLine] = [], start = 0, used: CGFloat = 0
        let length = text.utf16.count
        while start < length {
            let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(min(width, 100_000))))
            let line = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
            used = max(used, CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            lines.append(line)
            start += count
        }
        self.lines = lines
        self.used = used
    }

    /// The context must be flipped, with its origin at the top left.
    func draw(in context: CGContext, x: CGFloat, y: CGFloat) {
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, line) in lines.enumerated() {
            let free = align == .left ? 0 : width - (CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            context.textPosition = CGPoint(x: x + (align == .center ? free / 2 : free), y: y + CGFloat(i) * style.leading + ascent)
            CTLineDraw(line, context)
        }
    }
}

/// A style with its font made once: a long report sets tens of thousands of texts.
struct Typesetter {
    let style: PrintStyle
    fileprivate let attributes: [NSAttributedString.Key: Any]
    fileprivate let baseline: CGFloat

    init(_ size: CGFloat, _ weight: PrintStyle.Weight = .regular, _ ink: Ink = .black) {
        style = PrintStyle(size: size, weight: weight, ink: ink)
        let font = style.font
        // No ligature: a PDF writes "fi" as one sign, and a search for "official" then finds nothing in some readers.
        attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.color,
                      NSAttributedString.Key(kCTLigatureAttributeName as String): 0]
        baseline = (style.leading + CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
    }
}

extension CGContext {
    func fill(_ rect: CGRect, radius: CGFloat = 0, _ ink: Ink) {
        setFillColor(ink.color)
        if radius > 0 { addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)); fillPath() } else { fill(rect) }
    }
    func outline(_ rect: CGRect, radius: CGFloat, width: CGFloat, _ ink: Ink) {
        setStrokeColor(ink.color)
        setLineWidth(width)
        addPath(CGPath(roundedRect: rect.insetBy(dx: width / 2, dy: width / 2), cornerWidth: radius, cornerHeight: radius, transform: nil))
        strokePath()
    }
}
