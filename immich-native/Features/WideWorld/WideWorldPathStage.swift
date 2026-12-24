import SceneKit
import SwiftUI

/// What All places knows about its path (`WideWorldPathStage`), and what it can ask of it.
@Observable @MainActor final class WideWorldPathController {
    /// The visit in front.
    fileprivate(set) var front = 0
    /// Where the path stands between the visits; it changes with every frame of a scroll.
    fileprivate(set) var position = 0.0

    @ObservationIgnored fileprivate weak var stage: WideWorldPathStage?
    @ObservationIgnored var pipeline: ImagePipeline?
    @ObservationIgnored var name: (Asset) -> WideWorldName? = { _ in nil }
    @ObservationIgnored var onOpen: (Asset) -> Void = { _ in }
    /// The photo the path opens on, or is to stand at when it comes back on screen.
    @ObservationIgnored fileprivate var destination: String?

    /// The photo on its way back to its ring, which stays empty until then.
    @ObservationIgnored var awaited: String? { didSet { stage?.showAwaited() } }

    func ring(for id: String) -> WideWorldPathRing? { stage?.ring(for: id) }

    /// Stands at this photo at once.
    func stand(at id: String) {
        destination = id
        stage?.standAtDestination()
    }

    func walk(to visit: Int) { stage?.walk(to: visit) }

    /// Follows the finger on the month strip.
    func follow(_ position: Double) { stage?.follow(position) }
}

/// The visits as rings along a path of light. A clear scroll view on top gives the movement; the rings only ever move,
/// scale and fade, and just the nearest are live scenes, so that a long path stays smooth.
final class WideWorldPathStage: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let controller: WideWorldPathController
    private let backdrop = WideWorldBackdropView()
    private let light = CAShapeLayer()
    private let haze = CAGradientLayer()
    private let world = UIView()
    private let title = UILabel()
    private let subtitle = UILabel()
    private let dots = UIPageControl()
    private let scroll = UIScrollView()
    private let sideways = UIPanGestureRecognizer()

    private var visits: [WideWorldVisit] = []
    private var path = WideWorldPath(size: .zero, count: 0)
    private var rings: [String: WideWorldPathRing] = [:]
    private var names: [String: UILabel] = [:]
    private var years: [Int: UILabel] = [:]
    /// Which of a visit's photos its ring shows.
    private var pages: [String: Int] = [:]
    /// How far the front ring is pushed aside, in points, and where it is going by itself.
    private var aside = 0.0
    private var asideGoal: Double?
    private var spare: [WideWorldPlaceView] = []
    private let printer = WideWorldRingPrinter()

    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    /// Seconds the front ring has been turning by itself.
    private var clock = 0.0
    /// Whether the page is on top and the app active.
    var isActive = false { didSet { if isActive != oldValue { updateLink() } } }
    /// Under Reduce Motion nothing turns, and jumps are immediate.
    var stands = false { didSet { if stands != oldValue { setNeedsLayout(); updateLink() } } }

    init(controller: WideWorldPathController) {
        self.controller = controller
        super.init(frame: .zero)
        controller.stage = self
        clipsToBounds = true
        backdrop.show(.night)
        light.fillColor = UIColor(red: 1, green: 240 / 255, blue: 214 / 255, alpha: 0.5).cgColor
        haze.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        haze.startPoint = CGPoint(x: 0.5, y: 0.2)
        haze.endPoint = CGPoint(x: 0.5, y: 0.5)
        light.mask = haze
        for view in [backdrop, world] { addSubview(view) }
        layer.insertSublayer(light, below: world.layer)

        title.font = .systemFont(ofSize: 44, weight: .ultraLight)
        subtitle.font = .systemFont(ofSize: 15, weight: .semibold)
        subtitle.textColor = .white.withAlphaComponent(0.9)
        title.textColor = .white
        for label in [title, subtitle] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.5
            addSubview(label)
        }

        dots.isUserInteractionEnabled = false
        dots.hidesForSinglePage = true
        dots.pageIndicatorTintColor = .white.withAlphaComponent(0.4)
        dots.currentPageIndicatorTintColor = .white
        addSubview(dots)

        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.scrollsToTop = false
        scroll.alwaysBounceVertical = true
        addSubview(scroll)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        sideways.addTarget(self, action: #selector(pushedAside(_:)))
        sideways.delegate = self
        scroll.addGestureRecognizer(sideways)
        scroll.panGestureRecognizer.require(toFail: sideways)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: What it shows

    func show(_ visits: [WideWorldVisit]) {
        defer { setNeedsLayout() }
        guard visits != self.visits else { return }
        // Stay at the photo in front when others come or go.
        if controller.destination == nil, !self.visits.isEmpty { controller.destination = frontPhoto?.id }
        self.visits = visits
        for visit in visits { pages[visit.id] = min(pages[visit.id] ?? 0, visit.photos.count - 1) }
        measure()
    }

    private var position: Double { path.position(offset: scroll.contentOffset.y) }

    private var front: Int { min(max(0, visits.count - 1), max(0, Int(position.rounded()))) }

    private var frontPhoto: Asset? { visits.indices.contains(front) ? photo(front) : nil }

    private func page(_ index: Int) -> Int { min(pages[visits[index].id] ?? 0, visits[index].photos.count - 1) }

    private func photo(_ index: Int) -> Asset { visits[index].photos[page(index)] }

    func ring(for id: String) -> WideWorldPathRing? { window == nil ? nil : rings[id] }

    func showAwaited() {
        for (id, ring) in rings { ring.waits = id == controller.awaited }
    }

    // MARK: Going somewhere

    /// Fits the scroll view to the path, keeping the position.
    private func measure() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let next = WideWorldPath(size: bounds.size, count: visits.count)
        if next != path {
            let position = path.count == 0 ? 0 : position
            path = next
            scroll.frame = bounds
            scroll.contentSize = CGSize(width: bounds.width, height: bounds.height + path.offset(position: 0))
            scroll.contentOffset.y = path.resting(offset: path.offset(position: position))
        }
        standAtDestination()
    }

    func standAtDestination() {
        guard path.count > 0, path.count == visits.count, let id = controller.destination,
              let index = visits.firstIndex(where: { $0.photos.contains { $0.id == id } }) else { return }
        controller.destination = nil
        pages[visits[index].id] = visits[index].photos.firstIndex { $0.id == id }
        aside = 0
        asideGoal = nil
        scroll.setContentOffset(CGPoint(x: 0, y: path.offset(position: Double(index))), animated: false)
        setNeedsLayout()
    }

    func follow(_ position: Double) {
        guard path.count > 0 else { return }
        settleAside()
        scroll.setContentOffset(CGPoint(x: 0, y: path.offset(position: position)), animated: false)
        setNeedsLayout()
    }

    func walk(to index: Int) {
        guard visits.indices.contains(index) else { return }
        settleAside()
        // Of a long way only the last part is walked.
        let distance = Double(index) - position, longest = 8.0
        if abs(distance) > longest, !stands {
            scroll.setContentOffset(CGPoint(x: 0, y: path.offset(position: Double(index) - (distance > 0 ? longest : -longest))), animated: false)
        }
        scroll.setContentOffset(CGPoint(x: 0, y: path.offset(position: Double(index))), animated: !stands)
        setNeedsLayout()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { setNeedsLayout() }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { settleAside() }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.y = path.resting(offset: targetContentOffset.pointee.y)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        let point = tap.location(in: self)
        if let step = sideRing(at: point) {
            Haptics.tick()
            asideGoal = step > 0 ? -path.sideStep : path.sideStep
            if stands { settleAside() }
            setNeedsLayout()
            return updateLink()
        }
        let hit = path.visible(position: position).first { index in
            guard Double(index) - position > -0.4 else { return false }
            let ring = path.ring(index, position: position)
            return abs(point.x - ring.center.x) < max(24, ring.radius * 1.15) && abs(point.y - ring.center.y) < max(24, ring.radius)
        }
        // The words belong to the ring above them.
        let index = hit ?? (title.frame.union(subtitle.frame).contains(point) ? front : nil)
        guard let index else { return }
        controller.onOpen(photo(index))
    }

    // MARK: The other photos of a visit

    /// Whether `point` is on the next (1) or previous (-1) photo of the visit in front, standing beside it.
    private func sideRing(at point: CGPoint) -> Int? {
        guard !visits.isEmpty, aside == 0, asideGoal == nil, abs(Double(front) - position) < 0.05 else { return nil }
        let ring = path.ring(front, position: position), x = point.x - ring.center.x
        guard abs(point.y - ring.center.y) < ring.radius, abs(x) > ring.radius * 1.05 else { return nil }
        let step = x > 0 ? 1 : -1
        return visits[front].photos.indices.contains(page(front) + step) ? step : nil
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === sideways else { return super.gestureRecognizerShouldBegin(gesture) }
        guard !visits.isEmpty, !scroll.isDecelerating, abs(Double(front) - position) < 0.05 else { return false }
        let velocity = sideways.velocity(in: self), count = visits[front].photos.count
        guard count > 1, abs(velocity.x) > abs(velocity.y) else { return false }
        // From the first photo, and from the screen's edge, a swipe to the right goes back as everywhere.
        return velocity.x < 0 || page(front) > 0 && sideways.location(in: self).x > 28
    }

    @objc private func pushedAside(_ pan: UIPanGestureRecognizer) {
        guard !visits.isEmpty else { return }
        let count = visits[front].photos.count, page = page(front)
        switch pan.state {
        case .began:
            settleAside()
        case .changed:
            let x = pan.translation(in: self).x
            let isEnd = x > 0 ? page == 0 : page == count - 1
            aside = isEnd ? x * 0.3 : x
        case .ended, .cancelled, .failed:
            let end = aside + pan.velocity(in: self).x * 0.15
            let goes = pan.state == .ended && abs(end) > path.sideStep * 0.4 && (end > 0 ? page > 0 : page < count - 1)
            asideGoal = goes ? (end > 0 ? path.sideStep : -path.sideStep) : 0
            if goes { Haptics.tick() }
            if stands { settleAside() }
        default: break
        }
        setNeedsLayout()
        updateLink()
    }

    /// The front ring arrives where it was going.
    private func settleAside() {
        if let goal = asideGoal, goal != 0, visits.indices.contains(front) {
            let count = visits[front].photos.count
            pages[visits[front].id] = min(count - 1, max(0, page(front) + (goal > 0 ? -1 : 1)))
        }
        aside = 0
        asideGoal = nil
    }

    // MARK: Frames

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            // The page is covered: only the small pictures stay.
            for ring in rings.values { remove(ring) }
            rings = [:]
            spare = []
        } else {
            setNeedsLayout()
        }
        updateLink()
    }

    private func updateLink() {
        let runs = window != nil && (isActive && !stands || asideGoal != nil || printer.isBusy)
        if runs, link == nil {
            lastFrame = nil
            link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
        } else if !runs {
            link?.invalidate()
            link = nil
        }
    }

    @objc private func frame(_ link: CADisplayLink) {
        let seconds = min(0.05, link.timestamp - (lastFrame ?? link.timestamp))
        lastFrame = link.timestamp
        if isActive { clock += seconds }
        if let goal = asideGoal {
            aside = goal + (aside - goal) * pow(0.0002, seconds)
            if abs(aside - goal) < 1 { settleAside() }
        }
        if printer.printNext() { setNeedsLayout() }
        setNeedsLayout()
        updateLink()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for view in [backdrop, world] { view.frame = bounds }
        light.frame = bounds
        haze.frame = bounds
        measure()
        place()
        updateLink()
    }

    private func place() {
        guard window != nil, path.count > 0, path.count == visits.count else { return }
        let position = position, front = front
        if controller.front != front { Task { [controller] in controller.front = front } }
        if controller.position != position { Task { [controller] in controller.position = position } }

        var needed: Set<String> = [], neededNames: Set<String> = [], neededYears: Set<Int> = []
        var colors: [(colors: WideWorldColors, distance: Double)] = []
        for index in path.visible(position: position) {
            let ahead = Double(index) - position, visit = visits[index]
            var ring = path.ring(index, position: position)
            // The front ring turns slowly by itself.
            let swing = stands ? 0 : max(0, 1 - abs(ahead)) * sin(clock * 0.25)
            func put(_ photo: Asset, x: Double, opacity: Double = 1) {
                let beside = min(1, abs(x) / max(1, path.sideStep))
                needed.insert(photo.id)
                var ring = ring
                ring.center.x += x
                let view = self.ring(showing: photo)
                // Beside the front ring, too, stands only a picture, turned as those far ahead are.
                let yaw = WideWorldPath.yaw(ahead) * (1 - beside) + WideWorldPath.yaw(WideWorldPath.liveReach) * beside
                view.place(ring, yaw: (stands ? 0 : yaw) + swing * (1 - beside) * (photo.isPhotoSphere ? 40 : 14),
                           opacity: WideWorldPath.opacity(ahead) * opacity * (1 - 0.5 * beside),
                           isLive: ahead < WideWorldPath.liveReach && beside < 0.99)
                view.layer.zPosition = -ahead * 10
                if let own = view.colors { colors.append((own, abs(ahead) + beside)) }
            }
            let shown = photo(index)
            put(shown, x: index == front ? aside : 0)
            let near = WideWorldPath.wordsOpacity(ahead)
            if index == front, near > 0 {
                for (other, photo) in visit.photos.enumerated() where other != page(index) {
                    let x = aside + Double(other - page(index)) * path.sideStep
                    if abs(x) < bounds.width / 2 + ring.radius * 1.5 { put(photo, x: x, opacity: near) }
                }
            }

            let scale = WideWorldPath.scale(ahead)
            if WideWorldPath.nameOpacity(ahead) > 0, let name = controller.name(shown)?.title {
                neededNames.insert(visit.id)
                let label = names[visit.id] ?? Self.label(size: 13, weight: .bold, in: world)
                label.layer.shadowOpacity = 0.6
                label.layer.shadowRadius = 3
                label.layer.shadowOffset = .zero
                names[visit.id] = label
                label.text = name
                label.sizeToFit()
                label.center = CGPoint(x: ring.center.x, y: ring.center.y + ring.radius * 0.87 + 10)
                label.alpha = WideWorldPath.nameOpacity(ahead)
                label.layer.zPosition = -ahead * 10 + 1
            }
            if index > 0, visits[index - 1].year != visit.year, WideWorldPath.yearOpacity(ahead) > 0 {
                neededYears.insert(visit.year)
                let label = years[visit.year] ?? Self.label(size: 46, weight: .ultraLight, in: world)
                years[visit.year] = label
                label.text = String(visit.year)
                label.sizeToFit()
                ring.center.x += (ring.center.x > bounds.midX ? -1 : 1) * ring.radius * 1.5
                label.center = CGPoint(x: ring.center.x, y: ring.center.y + ring.radius * 0.13)
                label.transform = CGAffineTransform(scaleX: scale, y: scale)
                label.alpha = WideWorldPath.yearOpacity(ahead)
                label.layer.zPosition = -ahead * 10 + 1
            }
        }
        for (id, ring) in rings where !needed.contains(id) {
            remove(ring)
            rings[id] = nil
        }
        for (id, label) in names where !neededNames.contains(id) { label.removeFromSuperview(); names[id] = nil }
        for (year, label) in years where !neededYears.contains(year) { label.removeFromSuperview(); years[year] = nil }

        if let mixed = WideWorldColors.blend(colors, reach: 1.2) { backdrop.show(mixed) }
        let spots = CGMutablePath()
        for spot in path.spots(position: position) { spots.addEllipse(in: spot) }
        light.path = spots
        words(front, position: position)
    }

    private func words(_ index: Int, position: Double) {
        let count = visits[index].photos.count
        // Halfway through a swipe the words are the next photo's.
        let turned = abs(aside) > path.sideStep / 2 ? (aside > 0 ? -1 : 1) : 0
        let page = min(count - 1, max(0, page(index) + turned)), photo = visits[index].photos[page]
        let month = LocalClock.string(photo.localDate, .monthLongYear), name = controller.name(photo)
        title.text = name?.title ?? month
        subtitle.text = [name?.region, name == nil ? nil : month, photo.isPhotoSphere ? "360°" : nil].compactMap { $0 }.joined(separator: " · ")
        let width = bounds.width - 40, top = bounds.height * 640 / 844
        title.frame = CGRect(x: 20, y: top, width: width, height: 54)
        subtitle.frame = CGRect(x: 20, y: top + 55, width: width, height: 20)
        dots.numberOfPages = count
        dots.currentPage = page
        dots.frame = CGRect(x: 20, y: top + 76, width: width, height: 20)
        for label in [title, subtitle, dots] { label.alpha = WideWorldPath.wordsOpacity(Double(index) - position) }
    }

    private static func label(size: Double, weight: UIFont.Weight, in view: UIView) -> UILabel {
        let label = UILabel()
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = .white
        view.addSubview(label)
        return label
    }

    // MARK: Rings

    private func ring(showing photo: Asset) -> WideWorldPathRing {
        if let ring = rings[photo.id] { return ring }
        let ring = WideWorldPathRing(photo, radius: path.radius, pipeline: controller.pipeline, printer: printer,
                                     take: { [weak self] in self?.spare.popLast() ?? WideWorldPlaceView() },
                                     put: { [weak self] in self?.put($0) })
        ring.waits = photo.id == controller.awaited
        rings[photo.id] = ring
        world.addSubview(ring)
        return ring
    }

    private func remove(_ ring: WideWorldPathRing) {
        ring.clear()
        ring.removeFromSuperview()
    }

    private func put(_ view: WideWorldPlaceView) {
        view.release()
        view.removeFromSuperview()
        view.alpha = 1
        if spare.count < 3 { spare.append(view) }
    }
}

/// One photo as a ring with the small figure in it. Its size never changes: it is moved and scaled as a layer.
final class WideWorldPathRing: UIView {
    let asset: Asset
    let colors: WideWorldColors?
    private let radius: Double
    private let pipeline: ImagePipeline?
    private let printer: WideWorldRingPrinter
    private let take: () -> WideWorldPlaceView
    private let put: (WideWorldPlaceView) -> Void

    private let glow = CAGradientLayer()
    private let print = UIImageView()
    private var live: WideWorldPlaceView?
    /// The live scene has been drawn at least once, so it can take over from the picture.
    private(set) var isLiveReady = false
    private var place: WideWorldCamera.Ring?
    private var yaw = 0.0
    private var load: Task<Void, Never>?
    private var swap: Task<Void, Never>?
    /// Empty while its photo is on the way here. Not quite: it is drawn unseen, so that it can take over in one frame.
    fileprivate(set) var waits = false { didSet { if waits != oldValue { showWhatIsReady() } } }

    private static var colorsByHash: [String: WideWorldColors] = [:]

    fileprivate init(_ asset: Asset, radius: Double, pipeline: ImagePipeline?, printer: WideWorldRingPrinter,
                     take: @escaping () -> WideWorldPlaceView, put: @escaping (WideWorldPlaceView) -> Void) {
        self.asset = asset
        self.radius = radius
        self.pipeline = pipeline
        self.printer = printer
        self.take = take
        self.put = put
        colors = asset.thumbhash.flatMap { hash in
            if let known = Self.colorsByHash[hash] { return known }
            let made = Thumbhash.decode(base64: hash).flatMap { WideWorldColors(rgba: $0.pixels, width: $0.width, height: $0.height) }
            Self.colorsByHash[hash] = made
            return made
        }
        let size = WideWorldRingPrinter.size(radius: radius)
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        let ring = WideWorldRingPrinter.ring(radius: radius)
        layer.anchorPoint = CGPoint(x: ring.center.x / size.width, y: ring.center.y / size.height)
        WideWorldPlaceView.style(glow, for: asset)
        WideWorldPlaceView.place(glow, around: ring)
        glow.opacity = 0.5
        glow.isHidden = true
        layer.addSublayer(glow)
        print.frame = bounds
        addSubview(print)
        fetchPicture()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The best picture at once, then a sharp small one.
    private func fetchPicture() {
        let sharp = printer.finished(asset.id)
        if let sharp { show(sharp); return }
        guard let pipeline else { return }
        let cached = pipeline.cached(asset.id, .preview, maxPixel: WideWorldRingPrinter.maxPixel)
        if let image = cached ?? WideWorldImages.cached(asset, pipeline: pipeline) {
            ask(for: image, isFinal: cached != nil)
        }
        guard cached == nil else { return }
        load = Task { [weak self, asset] in
            // Not for rings that only fly by.
            for delay in [150, 700, 2000] {
                try? await Task.sleep(for: .milliseconds(delay))
                if Task.isCancelled { return }
                guard let image = try? await pipeline.image(asset.id, .preview, maxPixel: WideWorldRingPrinter.maxPixel) else { continue }
                if !Task.isCancelled { self?.ask(for: image, isFinal: true) }
                return
            }
        }
    }

    private func ask(for image: UIImage, isFinal: Bool) {
        printer.add(asset, image: image, radius: radius, isFinal: isFinal) { [weak self] in self?.show($0) }
    }

    private func show(_ picture: UIImage) {
        print.image = picture
        showWhatIsReady()
    }

    func place(_ ring: WideWorldCamera.Ring, yaw: Double, opacity: Double, isLive: Bool) {
        place = ring
        self.yaw = yaw
        center = ring.center
        let scale = ring.radius / radius
        transform = CGAffineTransform(scaleX: scale, y: scale)
        alpha = opacity
        if isLive {
            let view = live ?? goLive()
            view.look(progress: 0, yaw: yaw, pitch: 0, size: bounds.size, ring: WideWorldRingPrinter.ring(radius: radius))
        } else if live != nil {
            endLive()
        }
    }

    private func goLive() -> WideWorldPlaceView {
        let view = makeView()
        live = view
        isLiveReady = false
        addSubview(view)
        showWhatIsReady()
        swap = Task { [weak self] in
            // Until its photo has been drawn. A scene that stands still may draw only once, so not forever.
            var waited = 0
            while waited < 60 {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self, let live = self.live else { return }
                if live.hasDrawnPicture { break }
                if live.picture != nil { waited += 1 }
            }
            self?.isLiveReady = true
            self?.showWhatIsReady()
        }
        return view
    }

    private func endLive() {
        swap?.cancel()
        if let live { put(live) }
        live = nil
        isLiveReady = false
        showWhatIsReady()
    }

    private func showWhatIsReady() {
        let isLive = live != nil && isLiveReady
        live?.alpha = waits || !isLive ? 0.011 : 1
        print.alpha = waits || isLive ? 0 : 1
        glow.isHidden = waits || isLive || print.image == nil
    }

    private func makeView() -> WideWorldPlaceView {
        let view = take()
        view.show(asset)
        view.frame = bounds
        guard let pipeline else { return view }
        let maxPixel = 2048
        let sharp = pipeline.cached(asset.id, .preview, maxPixel: maxPixel)
        if let image = sharp ?? WideWorldImages.cached(asset, pipeline: pipeline) { view.set(image) }
        guard sharp == nil else { return view }
        view.load = Task { [weak view, asset] in
            for delay in [0, 500, 2000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                if Task.isCancelled { return }
                guard let image = try? await pipeline.image(asset.id, .preview, maxPixel: maxPixel) else { continue }
                guard !Task.isCancelled, let view, view.asset?.id == asset.id else { return }
                view.set(image)
                return
            }
        }
        return view
    }

    /// Lets go of everything that is loading or live.
    func clear() {
        load?.cancel()
        printer.cancel(asset.id)
        endLive()
    }

    /// Where the ring is in the window, for a photo coming here.
    var landing: WideWorldJourney.Landing? {
        guard let window, let superview, var ring = place else { return nil }
        ring.center = superview.convert(ring.center, to: window)
        return .init(ring: ring, yaw: yaw)
    }

    /// Gives its scene away for the journey inside; `backToShelf` returns it.
    func lend() -> (view: WideWorldPlaceView, from: WideWorldJourney.Landing, backToShelf: () -> Void)? {
        guard let landing else { return nil }
        // A ring far ahead is only a picture so far.
        let view = live ?? makeView()
        guard view.picture != nil else {
            if live == nil { put(view) }
            return nil
        }
        swap?.cancel()
        live = nil
        isLiveReady = false
        view.alpha = 1
        showWhatIsReady()
        return (view, landing, { [put] in put(view) })
    }
}

/// Makes the small pictures of rings far ahead, one in a frame, from the same scene as the live ones.
@MainActor final class WideWorldRingPrinter {
    static let maxPixel = 1024
    /// How much smaller than the front ring the largest of these pictures is shown.
    private static let scale = WideWorldPath.scale(WideWorldPath.liveReach)

    private struct Job {
        let asset: Asset
        let image: UIImage
        let radius: Double
        let isFinal: Bool
        let done: (UIImage) -> Void
    }

    private let view = WideWorldPlaceView()
    private var jobs: [Job] = []
    private let prints = NSCache<NSString, UIImage>()

    init() { prints.countLimit = 60 }

    var isBusy: Bool { !jobs.isEmpty }

    /// Room for the ring, the light on the floor and the glow.
    static func size(radius: Double) -> CGSize { CGSize(width: radius * 3.6, height: radius * 3.6) }
    static func ring(radius: Double) -> WideWorldCamera.Ring {
        .init(center: CGPoint(x: radius * 1.8, y: radius * 1.7), radius: radius)
    }

    func finished(_ id: String) -> UIImage? { prints.object(forKey: id as NSString) }

    func add(_ asset: Asset, image: UIImage, radius: Double, isFinal: Bool, done: @escaping (UIImage) -> Void) {
        jobs.removeAll { $0.asset.id == asset.id }
        jobs.append(Job(asset: asset, image: image, radius: radius, isFinal: isFinal, done: done))
    }

    func cancel(_ id: String) { jobs.removeAll { $0.asset.id == id } }

    /// Whether there was one to make.
    func printNext() -> Bool {
        guard !jobs.isEmpty else { return false }
        let job = jobs.removeFirst()
        view.show(job.asset)
        view.set(job.image)
        view.look(progress: 0, yaw: WideWorldPath.yaw(WideWorldPath.liveReach), pitch: 0, size: Self.size(radius: job.radius),
                  ring: Self.ring(radius: job.radius))
        let side = job.radius * 3.6 * Self.scale * 3
        if let picture = view.picture(of: CGSize(width: side, height: side)) {
            if job.isFinal { prints.setObject(picture, forKey: job.asset.id as NSString) }
            job.done(picture)
        }
        view.release()
        return true
    }
}

struct WideWorldPathView: UIViewRepresentable {
    let controller: WideWorldPathController
    let visits: [WideWorldVisit]
    let isActive: Bool
    let stands: Bool

    func makeUIView(context: Context) -> WideWorldPathStage { WideWorldPathStage(controller: controller) }

    func updateUIView(_ stage: WideWorldPathStage, context: Context) {
        stage.stands = stands
        stage.isActive = isActive
        stage.show(visits)
    }
}

/// The page's background, in the colors mixed from the photos nearby.
final class WideWorldBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    func show(_ colors: WideWorldColors) {
        func color(_ c: SIMD3<Double>) -> CGColor { UIColor(red: c.x, green: c.y, blue: c.z, alpha: 1).cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (layer as? CAGradientLayer)?.colors = [color(colors.sky), color(colors.ground), color(colors.ground * 0.4)]
        CATransaction.commit()
    }
}
