import SwiftUI

/// The little worlds on All places: which are on screen, and the scenes they take turns using. Scrolling turns them
/// without redrawing SwiftUI, and while the page stands still nothing is drawn at all.
@MainActor final class WideWorldShelf {
    /// The longest side of a little world's picture, in pixels.
    static let maxPixel = 2048
    /// How far a ring turns, in degrees, on its way from the bottom to the top of the screen.
    private static let turn = 90.0

    var pipeline: ImagePipeline?
    /// Under Reduce Motion they don't turn.
    var stands = false { didSet { if stands != oldValue { update() } } }

    fileprivate weak var backdrop: WideWorldBackdropView?
    private let rings = NSHashTable<WideWorldRingView>.weakObjects()
    private var spare: [WideWorldPlaceView] = []

    func ring(for id: String) -> WideWorldRingView? { rings.allObjects.first { $0.asset?.id == id && $0.window != nil } }

    /// The page has scrolled.
    func update() {
        for ring in rings.allObjects { ring.draw() }
        paint()
    }

    /// The page takes the colors of the photos on screen, most of all of the one in the middle.
    fileprivate func paint() {
        guard let backdrop else { return }
        let height = backdrop.bounds.height
        let near = rings.allObjects.compactMap { ring -> (colors: WideWorldColors, distance: Double)? in
            guard let colors = ring.colors, let landing = ring.landing else { return nil }
            return (colors, landing.ring.center.y - height / 2)
        }
        if let colors = WideWorldColors.blend(near, reach: height * 0.6) { backdrop.show(colors) }
    }

    func yaw(at midY: Double, height: Double) -> Double {
        stands || height <= 0 ? 0 : (midY / height - 0.5) * Self.turn
    }

    fileprivate func add(_ ring: WideWorldRingView) { rings.add(ring) }

    fileprivate func takeView() -> WideWorldPlaceView { spare.popLast() ?? WideWorldPlaceView() }

    fileprivate func put(_ view: WideWorldPlaceView) {
        view.release()
        view.removeFromSuperview()
        if spare.count < 4 { spare.append(view) }
    }
}

/// One photo as a ring with the small figure in it.
final class WideWorldRingView: UIView {
    private let shelf: WideWorldShelf
    private(set) var asset: Asset?
    private(set) var colors: WideWorldColors?
    private var view: WideWorldPlaceView?
    /// Empty while its photo is on the way here. Not quite: it is drawn unseen, so that it can take over in one frame.
    var waits = false { didSet { view?.alpha = waits ? 0.011 : 1 } }

    init(shelf: WideWorldShelf) {
        self.shelf = shelf
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        shelf.add(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ asset: Asset) {
        guard self.asset?.id != asset.id else { return }
        self.asset = asset
        colors = asset.thumbhash.flatMap { Thumbhash.decode(base64: $0) }
            .flatMap { WideWorldColors(rgba: $0.pixels, width: $0.width, height: $0.height) }
        if window != nil { fill() }
    }

    /// Only a ring on screen has a scene and a picture.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            fill()
        } else if let view {
            self.view = nil
            shelf.put(view)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        view?.frame = stage
        draw()
        shelf.paint()
    }

    private func fill() {
        guard let asset, let pipeline = shelf.pipeline else { return }
        let view = view ?? shelf.takeView()
        self.view = view
        view.show(asset)
        view.alpha = waits ? 0.011 : 1
        view.frame = stage
        addSubview(view)
        let sharp = pipeline.cached(asset.id, .preview, maxPixel: WideWorldShelf.maxPixel)
        if let image = sharp ?? WideWorldImages.cached(asset, pipeline: pipeline) { view.set(image) }
        draw()
        guard sharp == nil else { return }
        view.load = Task { [weak view] in
            for delay in [0, 500, 2000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                if Task.isCancelled { return }
                guard let image = try? await pipeline.image(asset.id, .preview, maxPixel: WideWorldShelf.maxPixel) else { continue }
                guard !Task.isCancelled, let view, view.asset?.id == asset.id else { return }
                view.set(image)
                return
            }
        }
    }

    /// The light on the floor reaches farther down than the ring, behind the words.
    private var stage: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height + 60) }

    private var ring: WideWorldCamera.Ring {
        // A full ring reaches about as far above its middle as its radius, and a quarter farther below.
        WideWorldCamera.Ring(center: CGPoint(x: bounds.midX, y: bounds.height * 0.45),
                             radius: min(bounds.height * 0.42, bounds.width * 0.38))
    }

    private var yaw: Double {
        guard let window else { return 0 }
        return shelf.yaw(at: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: window).y, height: window.bounds.height)
    }

    func draw() {
        guard let view, window != nil, !bounds.isEmpty else { return }
        view.look(progress: 0, yaw: yaw, pitch: 0, size: stage.size, ring: ring)
    }

    /// Where the ring is in the window, for a photo coming here.
    var landing: WideWorldJourney.Landing? {
        guard let window, !bounds.isEmpty else { return nil }
        var ring = ring
        ring.center = convert(ring.center, to: window)
        return .init(ring: ring, yaw: yaw)
    }

    /// Gives its scene away for the journey inside; `backToShelf` returns it.
    func lend() -> (view: WideWorldPlaceView, from: WideWorldJourney.Landing, backToShelf: () -> Void)? {
        guard let landing, let view, view.picture != nil else { return nil }
        self.view = nil
        return (view, landing, { [shelf] in shelf.put(view) })
    }
}

struct WideWorldRing: UIViewRepresentable {
    let asset: Asset
    let shelf: WideWorldShelf

    func makeUIView(context: Context) -> WideWorldRingView {
        let view = WideWorldRingView(shelf: shelf)
        view.show(asset)
        return view
    }

    func updateUIView(_ view: WideWorldRingView, context: Context) { view.show(asset) }
}

/// The page's background, in the colors `WideWorldShelf` mixes from the photos on screen.
final class WideWorldBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    fileprivate func show(_ colors: WideWorldColors) {
        func color(_ c: SIMD3<Double>) -> CGColor { UIColor(red: c.x, green: c.y, blue: c.z, alpha: 1).cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (layer as? CAGradientLayer)?.colors = [color(colors.sky), color(colors.ground), color(colors.ground * 0.4)]
        CATransaction.commit()
    }
}

struct WideWorldBackdrop: UIViewRepresentable {
    let shelf: WideWorldShelf

    func makeUIView(context: Context) -> WideWorldBackdropView {
        let view = WideWorldBackdropView()
        view.show(.night)
        shelf.backdrop = view
        return view
    }

    func updateUIView(_ view: WideWorldBackdropView, context: Context) {}
}
