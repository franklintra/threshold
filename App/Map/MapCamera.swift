import Observation
import SwiftUI
import UIKit

/// What part of the map is on the screen. Only the canvas reads `zoom` and `offset`, so that a pan redraws nothing else.
@MainActor @Observable
final class MapCamera {
    /// Points on the screen per unit of the map.
    fileprivate(set) var zoom: CGFloat = 1
    /// The screen's corner, in points, on the map at this zoom.
    fileprivate(set) var offset = CGPoint.zero
    @ObservationIgnored fileprivate weak var scroller: MapScroller?
    /// What the map was last asked to show, until the user moves it.
    @ObservationIgnored fileprivate var subject: CGRect?
    var isMovedByHand: Bool { subject == nil }

    /// Moves to show `subject` in the part of the screen that nothing covers.
    func show(_ subject: CGRect, animated: Bool) {
        self.subject = subject
        scroller?.showSubject(animated: animated)
    }
}

/// A scroll view with nothing in it: UIKit gives the pan, the pinch, the momentum and the limits, and the canvas draws what it says.
struct MapGestures: UIViewRepresentable {
    var camera: MapCamera
    var mapHeight: CGFloat
    /// What the bars and the panel cover.
    var covered: UIEdgeInsets
    /// A tap, in units of the map, and the zoom at that time.
    var onTap: (CGPoint, CGFloat) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> MapScroller {
        let view = MapScroller(camera: camera)
        camera.scroller = view
        return view
    }
    func updateUIView(_ view: MapScroller, context: Context) {
        view.onTap = onTap
        view.reduceMotion = reduceMotion
        if view.isLaidOut {
            // It changes the camera, which must not happen while SwiftUI updates its views.
            DispatchQueue.main.async { view.configure(mapHeight: mapHeight, covered: covered) }
        } else {
            view.configure(mapHeight: mapHeight, covered: covered)
        }
    }
}

final class MapScroller: UIScrollView, UIScrollViewDelegate {
    var onTap: (CGPoint, CGFloat) -> Void = { _, _ in }
    var reduceMotion = false
    private let camera: MapCamera
    private let content = UIView()
    private var covered = UIEdgeInsets.zero
    private var mapHeight = MapAtlas.height
    private var laidOut = CGSize.zero
    var isLaidOut: Bool { laidOut != .zero }
    private var isMoving = false
    private var flight: Flight?
    private var link: CADisplayLink?

    private struct Flight {
        var start: CFTimeInterval?
        var fromZoom: CGFloat, toZoom: CGFloat
        /// The unit of the map in the middle of the free part of the screen.
        var from: CGPoint, to: CGPoint
    }

    init(camera: MapCamera) {
        self.camera = camera
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .clear
        content.frame = CGRect(x: 0, y: 0, width: MapAtlas.width, height: mapHeight)
        content.isUserInteractionEnabled = false
        addSubview(content)
        contentSize = content.frame.size
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        scrollsToTop = false
        // UIKit animates this bounce without telling the delegate, so the canvas could not follow it.
        bouncesZoom = false
        // Some 200 km across an iPhone: beyond, the outlines look cut with scissors.
        maximumZoomScale = 57
        accessibilityElementsHidden = true

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let zoomIn = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        zoomIn.numberOfTapsRequired = 2
        let zoomOut = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwoFingers))
        zoomOut.numberOfTouchesRequired = 2
        tap.require(toFail: zoomIn)
        for recognizer in [tap, zoomIn, zoomOut] { addGestureRecognizer(recognizer) }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Layout

    /// The part of the screen that nothing covers.
    private var free: CGRect {
        let area = CGRect(origin: .zero, size: bounds.size).inset(by: covered)
        return area.width > 40 && area.height > 40 ? area : CGRect(origin: .zero, size: bounds.size)
    }

    func configure(mapHeight: CGFloat, covered: UIEdgeInsets) {
        guard mapHeight != self.mapHeight || covered != self.covered else { return }
        self.covered = covered
        if mapHeight != self.mapHeight {
            self.mapHeight = mapHeight
            content.bounds.size.height = mapHeight
            content.frame.origin = .zero
            contentSize = content.frame.size
        }
        guard isLaidOut else { return }
        updateLimits()
        if camera.subject != nil { showSubject(animated: true) } else { contentInset = insets(at: zoomScale) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, bounds.width > 0, bounds.height > 0 else { return }
        laidOut = bounds.size
        updateLimits()
        if camera.subject != nil { showSubject(animated: false) } else { apply(zoom: zoomScale, offset: clamped(contentOffset, at: zoomScale)) }
    }

    private func updateLimits() {
        minimumZoomScale = min(free.width / MapAtlas.width, free.height / mapHeight)
        if zoomScale < minimumZoomScale { apply(zoom: minimumZoomScale, offset: contentOffset) }
    }

    /// Lets every edge of the map come to the edge of the free part; a map smaller than it stays in its middle.
    private func insets(at zoom: CGFloat) -> UIEdgeInsets {
        let free = free, sideways = max(0, (free.width - MapAtlas.width * zoom) / 2), upright = max(0, (free.height - mapHeight * zoom) / 2)
        return UIEdgeInsets(top: free.minY + upright, left: free.minX + sideways,
                            bottom: bounds.height - free.maxY + upright, right: bounds.width - free.maxX + sideways)
    }
    private func clamped(_ offset: CGPoint, at zoom: CGFloat) -> CGPoint {
        let i = insets(at: zoom)
        return CGPoint(x: max(-i.left, min(offset.x, MapAtlas.width * zoom - bounds.width + i.right)),
                       y: max(-i.top, min(offset.y, mapHeight * zoom - bounds.height + i.bottom)))
    }

    // MARK: Moves

    private func apply(zoom: CGFloat, offset: CGPoint) {
        isMoving = true
        zoomScale = zoom
        contentInset = insets(at: zoom)
        contentOffset = offset
        isMoving = false
        publish()
    }
    private func publish() {
        if camera.zoom != zoomScale { camera.zoom = zoomScale }
        if camera.offset != contentOffset { camera.offset = contentOffset }
    }

    func showSubject(animated: Bool) {
        guard let subject = camera.subject, isLaidOut else { return }
        let free = free
        // A tiny country keeps its neighbours in sight.
        let zoom = min(30, max(minimumZoomScale, 0.86 * min(free.width / max(subject.width, 1), free.height / max(subject.height, 1))))
        move(to: zoom, offset: CGPoint(x: subject.midX * zoom - free.midX, y: subject.midY * zoom - free.midY), animated: animated)
    }

    private func move(to zoom: CGFloat, offset: CGPoint, animated: Bool) {
        land()
        setContentOffset(contentOffset, animated: false) // stops the momentum
        let offset = clamped(offset, at: zoom), middle = CGPoint(x: free.midX, y: free.midY)
        guard animated, !reduceMotion, window != nil else { return apply(zoom: zoom, offset: offset) }
        flight = Flight(fromZoom: zoomScale, toZoom: zoom,
                        from: CGPoint(x: (contentOffset.x + middle.x) / zoomScale, y: (contentOffset.y + middle.y) / zoomScale),
                        to: CGPoint(x: (offset.x + middle.x) / zoom, y: (offset.y + middle.y) / zoom))
        link = CADisplayLink(target: self, selector: #selector(fly))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func fly(_ link: CADisplayLink) {
        guard var flight else { return land() }
        let start = flight.start ?? link.timestamp
        flight.start = start
        self.flight = flight
        let time = min(1, (link.targetTimestamp - start) / 0.65), eased = time * time * time * (time * (time * 6 - 15) + 10)
        let zoom = flight.fromZoom * pow(flight.toZoom / flight.fromZoom, eased)
        // The middle moves with the width of the view, so that the eye follows one straight zoom.
        let same = abs(flight.toZoom / flight.fromZoom - 1) < 0.01
        let share = same ? eased : (1 / flight.fromZoom - 1 / zoom) / (1 / flight.fromZoom - 1 / flight.toZoom)
        let middle = CGPoint(x: flight.from.x + (flight.to.x - flight.from.x) * share, y: flight.from.y + (flight.to.y - flight.from.y) * share)
        apply(zoom: zoom, offset: CGPoint(x: middle.x * zoom - free.midX, y: middle.y * zoom - free.midY))
        if time >= 1 { land() }
    }
    private func land() {
        link?.invalidate()
        link = nil
        flight = nil
    }
    override func willMove(toWindow window: UIWindow?) {
        super.willMove(toWindow: window)
        guard window == nil, flight != nil else { return }
        // The display link holds this view: end the move at once when the screen goes away.
        land()
        showSubject(animated: false)
    }

    // MARK: The user's hands

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { if !isMoving { publish() } }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !isMoving else { return }
        contentInset = insets(at: zoomScale)
        publish()
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { takeOver() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { takeOver() }
    private func takeOver() { land(); camera.subject = nil }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        let point = tap.location(in: self)
        onTap(CGPoint(x: point.x / zoomScale, y: point.y / zoomScale), zoomScale)
    }
    @objc private func doubleTapped(_ tap: UITapGestureRecognizer) { zoom(by: 2.2, at: tap.location(in: self)) }
    @objc private func tappedWithTwoFingers(_ tap: UITapGestureRecognizer) { zoom(by: 1 / 2.2, at: tap.location(in: self)) }
    /// Keeps `point`, in points of the map, under the finger.
    private func zoom(by factor: CGFloat, at point: CGPoint) {
        takeOver()
        let zoom = min(maximumZoomScale, max(minimumZoomScale, zoomScale * factor)), ratio = zoom / zoomScale
        let onScreen = CGPoint(x: point.x - contentOffset.x, y: point.y - contentOffset.y)
        move(to: zoom, offset: CGPoint(x: point.x * ratio - onScreen.x, y: point.y * ratio - onScreen.y), animated: true)
    }
}
