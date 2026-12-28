import SwiftUI
import UIKit

/// The Years ago today tile on iPhone, as the page it opens and the flight between them see it. The card owns it.
@Observable final class YearsAgoTodayTile {
    /// The year that fills the tile; nil is the newest.
    var frontYear: Int?
    /// By year: the photo that was on its way to or from the corridor. The tile keeps showing that one.
    private(set) var pinned: [Int: String] = [:]
    let motion = YearsDepthMotion()
    /// Where the tile is on screen.
    @ObservationIgnored let anchor = PhotoFlightAnchor()
    // What the card draws now.
    @ObservationIgnored var dayKey = 0
    @ObservationIgnored var groups: [Spells.YearGroup] = []
    @ObservationIgnored var cornerRadius: CGFloat = 0

    /// Puts `year` in front with that photo, at once. False when the tile hasn't got it.
    @discardableResult func show(year: Int, assetID: String, dayKey: Int) -> Bool {
        guard dayKey == self.dayKey, let index = groups.firstIndex(where: { $0.year == year }),
            groups[index].assets.contains(where: { $0.id == assetID })
        else { return false }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if pinned[year] != assetID { pinned[year] = assetID }
            if frontYear != year { frontYear = year }
            if motion.position != Double(index) { motion.position = Double(index) }
        }
        return true
    }

    /// Another day has begun.
    func reset() {
        frontYear = nil
        pinned = [:]
        motion.position = 0
    }
}

/// What the tile hands the corridor it opens.
struct YearsCorridorOpening {
    let year: Int
    /// The photo on the tile, which hangs in that year.
    let assetID: String
    /// The people in the photos, when the tile already knows them for every year the corridor asks about first.
    let people: YearsAgoTodayPeopleStore.PeopleByAssetID?
}

/// The front photo on its way between the Home tile and the corridor.
///
/// A picture of the photo travels in a layer over the window while the pages change underneath without a slide. The
/// layer takes the touches until it is gone.
@MainActor final class YearsAgoFlight {
    private static let duration = TileMotion.duration
    private static let plateColor = Color(hex: 0x0E0C12)

    private let assetID: String
    private let router: Router
    private let section: AppSection
    private let window: UIWindow
    private let stage: UIView
    private let photo: FlyingPhoto
    /// A picture of the page being left.
    private var page: UIView?
    private var link: CADisplayLink?
    private var frames = 0
    private var began: CFTimeInterval?
    private var ticked: CFTimeInterval?
    private var from = (frame: CGRect.zero, corner: CGFloat.zero)
    private var seen: CGRect?
    private var steadyFrames = 0
    private var isOver = false

    /// The way in: the corridor's route, and where its front photo is once the page knows.
    private var route: Route?
    private var corridor: PhotoFlightAnchor?
    private var words: YearsCorridorPhoto?
    private var isSharp = false
    private var sharpening: Task<Void, Never>?
    private var framesSinceLanding: Int?

    /// The way back: the year and photo the tile has to show.
    private var back: (year: Int, dayKey: Int)?

    private var isBack: Bool { back != nil }

    private init(
        assetID: String, image: UIImage, router: Router, section: AppSection, window: UIWindow, frame: CGRect,
        corner: CGFloat
    ) {
        self.assetID = assetID
        self.router = router
        self.section = section
        self.window = window
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        photo = FlyingPhoto(image: image)
        photo.place(frame, corner: corner)
        from = (frame, corner)
        stage.addSubview(photo)
    }

    /// Whether enough of the tile is on screen to fly from or to.
    nonisolated static func isOnScreen(_ frame: CGRect, in bounds: CGRect) -> Bool {
        let shown = frame.intersection(bounds)
        return !shown.isNull && frame.width > 1 && frame.height > 1
            && shown.width * shown.height >= frame.width * frame.height / 4
    }

    private static func place(of anchor: PhotoFlightAnchor) -> (window: UIWindow, frame: CGRect)? {
        guard let view = anchor.view, let window = view.window, view.bounds.width > 1, view.bounds.height > 1
        else { return nil }
        return (window, view.convert(view.bounds, to: window))
    }

    // MARK: In

    /// The photo on the tile grows into the corridor's front photo while `route` is pushed. False when it can't, and
    /// the page should open as usual.
    static func open(
        _ route: Route, from tile: YearsAgoTodayTile, asset: Asset, router: Router, section: AppSection,
        pipeline: ImagePipeline
    ) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, TileMotion.isOn, router.yearsAgoFlight == nil,
            let (window, frame) = place(of: tile.anchor),
            isOnScreen(frame, in: window.bounds),
            let image = pipeline.cached(asset.id, .preview) ?? pipeline.cached(asset.id, .thumbnail)
                ?? pipeline.bestCached(asset.id),
            let home = window.snapshotView(afterScreenUpdates: false)
        else { return false }
        // The tile as it looks now, with its windows and words.
        let overlay = window.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero)
        let flight = YearsAgoFlight(
            assetID: asset.id, image: image, router: router, section: section, window: window, frame: frame,
            corner: tile.cornerRadius)
        flight.route = route
        flight.page = home
        // Where the tile was stays dark while the photo is away from it.
        home.addSubview(plate(frame, corner: tile.cornerRadius))
        flight.stage.insertSubview(home, at: 0)
        if let overlay { flight.photo.cover(with: overlay, size: frame.size, motion: tile.motion, in: window) }
        window.addSubview(flight.stage)
        router.yearsAgoFlight = flight
        router.yearsAgoPhotoIsAway = true
        router.swapPages(in: section) { $0.append(route) }
        flight.sharpen(with: pipeline)
        flight.run()
        return true
    }

    /// The corridor has its photos: the flight may land on `anchor`, where the front one is.
    func arrive(_ front: YearsCorridorPhoto, at anchor: PhotoFlightAnchor) {
        guard !isBack, !isOver, began == nil else { return }
        // It opened on something else: that year or photo is gone.
        guard front.asset.id == assetID else { return finish() }
        words = front
        corridor = anchor
    }

    /// The corridor's photo takes over from the picture at full size, so it is decoded before the landing.
    private func sharpen(with pipeline: ImagePipeline) {
        if let image = pipeline.cached(assetID, .preview) {
            photo.picture.image = image
            isSharp = true
            return
        }
        sharpening = Task { [weak self, assetID] in
            let image = try? await pipeline.image(assetID, .preview)
            guard !Task.isCancelled, let self else { return }
            if let image { photo.show(image) }
            isSharp = true
        }
    }

    // MARK: Out

    /// The front photo shrinks back into the tile, which shows its year. False when it can't, and the page should
    /// leave as usual.
    static func close(
        _ front: YearsCorridorPhoto, from anchor: PhotoFlightAnchor, dayKey: Int, router: Router, section: AppSection,
        pipeline: ImagePipeline
    ) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, TileMotion.isOn, router.yearsAgoFlight == nil,
            router.yearsAgoTile != nil,
            let (window, frame) = place(of: anchor),
            let image = pipeline.cached(front.asset.id, .preview) ?? pipeline.cached(front.asset.id, .thumbnail)
        else { return false }
        let flight = YearsAgoFlight(
            assetID: front.asset.id, image: image, router: router, section: section, window: window, frame: frame,
            corner: 22 * frame.width / 300)
        flight.back = (front.year, dayKey)
        flight.photo.write(front, width: frame.width)
        flight.photo.fade(words: 1, shadow: 1)
        window.addSubview(flight.stage)
        router.yearsAgoFlight = flight
        // The page's own photo goes before the page is pictured.
        router.yearsAgoPhotoIsAway = true
        flight.run()
        return true
    }

    /// Waits for Home to be there again and for its tile to stand still.
    private func seekTile() {
        guard let back else { return }
        if page == nil {
            guard frames >= 2 else { return }
            guard let picture = window.rootViewController?.view.snapshotView(afterScreenUpdates: false) else {
                router.swapPages(in: section) { _ = $0.popLast() }
                return finish()
            }
            page = picture
            stage.insertSubview(picture, at: 0)
            router.swapPages(in: section) { _ = $0.popLast() }
            return
        }
        if let tile = router.yearsAgoTile, tile.show(year: back.year, assetID: assetID, dayKey: back.dayKey),
            let (window, frame) = Self.place(of: tile.anchor), window === self.window,
            Self.isOnScreen(frame, in: window.bounds)
        {
            steadyFrames = frame == seen ? steadyFrames + 1 : 0
            seen = frame
            // A few frames for the tile to draw what it was just given.
            guard steadyFrames >= 3 else { return }
            stage.insertSubview(Self.plate(frame, corner: tile.cornerRadius), at: 0)
            if let root = window.rootViewController?.view,
                let overlay = root.resizableSnapshotView(
                    from: window.convert(frame, to: root), afterScreenUpdates: false, withCapInsets: .zero)
            {
                photo.cover(with: overlay, size: frame.size, motion: tile.motion, in: window)
                // Unseen until the photo is nearly the tile's again.
                photo.fade(words: 1, shadow: 1)
            }
            began = link?.timestamp
        } else if frames > 60 {
            slideAway()
        }
    }

    /// The tile isn't there to fly into: the page leaves to the right, as usual.
    private func slideAway() {
        stop()
        let away = CGAffineTransform(translationX: window.bounds.width, y: 0)
        UIView.animate(withDuration: 0.35, delay: 0, options: .curveEaseOut) { [page, photo] in
            page?.transform = away
            photo.transform = away
        } completion: { _ in
            self.leave()
        }
    }

    // MARK: Moving

    private func run() {
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func frame(_ link: CADisplayLink) {
        frames += 1
        if let landed = framesSinceLanding {
            // The page draws its own photo under this one before this one goes.
            framesSinceLanding = landed + 1
            if landed >= 2 {
                stop()
                leave()
            }
            return
        }
        // Something else took the page away meanwhile.
        if !isBack, router.paths[section]?.last != route { return finish() }
        // A late frame, with a page being built, holds the flight back instead of skipping part of it.
        if let start = began, let ticked { began = start + max(0, link.timestamp - ticked - 1 / 30) }
        ticked = link.timestamp
        guard let began else {
            if isBack { return seekTile() }
            return awaitCorridor(link.timestamp)
        }
        let t = min(1, (link.timestamp - began) / Self.duration)
        draw(t)
        guard t >= 1 else { return }
        if isBack {
            stop()
            leave()
        } else {
            router.yearsAgoPhotoIsAway = false
            framesSinceLanding = 0
        }
    }

    private func awaitCorridor(_ now: CFTimeInterval) {
        if let words, let corridor, let (_, frame) = Self.place(of: corridor) {
            steadyFrames = frame == seen ? steadyFrames + 1 : 0
            seen = frame
            if steadyFrames >= 2, isSharp || frames > 45 {
                photo.write(words, width: frame.width)
                began = now
                return
            }
        }
        // The page never got its photos.
        if frames > 240 { finish() }
    }

    /// Everything as it is `t` of the way there.
    private func draw(_ t: Double) {
        let eased = t * t * (3 - 2 * t)
        let target: (window: UIWindow, frame: CGRect)?
        let corner: CGFloat
        if isBack {
            target = router.yearsAgoTile.flatMap { Self.place(of: $0.anchor) }
            corner = router.yearsAgoTile?.cornerRadius ?? from.corner
        } else {
            target = corridor.flatMap(Self.place(of:))
            corner = 22 * (target?.frame.width ?? 0) / 300
        }
        let end = target?.frame ?? seen ?? from.frame
        seen = end
        photo.place(
            CGRect(
                x: from.frame.minX + (end.minX - from.frame.minX) * eased,
                y: from.frame.minY + (end.minY - from.frame.minY) * eased,
                width: from.frame.width + (end.width - from.frame.width) * eased,
                height: from.frame.height + (end.height - from.frame.height) * eased),
            corner: from.corner + (corner - from.corner) * eased)
        page?.alpha = max(0, 1 - 1.8 * eased)
        if isBack {
            photo.fade(words: Self.part(0.35 - t, of: 0.35), tile: Self.part(t - 0.55, of: 0.4), shadow: 1 - eased)
        } else {
            photo.fade(words: Self.part(t - 0.45, of: 0.45), tile: Self.part(0.35 - t, of: 0.35), shadow: eased)
        }
    }

    private static func part(_ value: Double, of whole: Double) -> Double { min(1, max(0, value / whole)) }

    // MARK: Ending

    /// Ends it at once, wherever it is, with a short fade.
    private func finish() {
        guard !isOver else { return }
        stop()
        router.yearsAgoPhotoIsAway = false
        UIView.animate(withDuration: TileMotion.fade) {
            self.stage.alpha = 0
        } completion: { _ in
            self.leave()
        }
    }

    private func stop() {
        isOver = true
        link?.invalidate()
        link = nil
        sharpening?.cancel()
    }

    private func leave() {
        stage.removeFromSuperview()
        router.yearsAgoPhotoIsAway = false
        router.yearsAgoFlight = nil
    }

    private static func plate(_ frame: CGRect, corner: CGFloat) -> UIView {
        let view = UIView(frame: frame)
        view.backgroundColor = UIColor(plateColor)
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = corner
        return view
    }
}

/// The picture that travels, with what is written on it at either end. The photo's crop, its corners and its shadow
/// follow its frame; the words only fade and keep their shape.
private final class FlyingPhoto: UIView {
    let picture: UIImageView
    private let clip = UIView()
    private var year: UIImageView?
    private var caption: UIImageView?
    /// The tile as it looks, in three layers: the dark under its words, its picture with the words' corner cut
    /// out, and the words drawn again, which keep their shape however tall the photo gets.
    private var tile: (shade: UIView, picture: UIView, words: UIImageView)?
    private var tileSize = CGSize.zero
    private var wordsWidth: CGFloat = 1

    init(image: UIImage) {
        picture = UIImageView(image: image)
        super.init(frame: .zero)
        clip.clipsToBounds = true
        clip.layer.cornerCurve = .continuous
        clip.backgroundColor = .black
        clip.addSubview(picture)
        addSubview(clip)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 25
        layer.shadowOffset = CGSize(width: 0, height: 24)
        layer.shadowOpacity = 0
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    func place(_ frame: CGRect, corner: CGFloat) {
        self.frame = frame
        clip.frame = bounds
        clip.layer.cornerRadius = corner
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: corner).cgPath
        layoutPicture()
        layoutTile()
        layoutWords()
    }

    /// A sharper copy of the same photo.
    func show(_ image: UIImage) {
        picture.image = image
        layoutPicture()
    }

    /// Lays a picture of the tile over the photo.
    func cover(with picture: UIView, size: CGSize, motion: YearsDepthMotion, in window: UIWindow) {
        tileSize = size
        let shade = GradientView(YearsDepthShade(motion.size))
        // The picture without the words' corner.
        let holder = UIView(frame: CGRect(origin: .zero, size: size))
        picture.frame = holder.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(picture)
        holder.mask = UIImageView(image: Self.cutout(size, corner: motion.wordsSize))
        let index = min(max(0, Int(motion.position.rounded())), motion.kickers.count - 1)
        let title = YearsDepthTitle(size: motion.size, tileWidth: size.width) {
            Text(index >= 0 ? motion.kickers[index] : "")
        }
        .frame(width: size.width, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, DynamicTypeSize(window.traitCollection.preferredContentSizeCategory) ?? .large)
        let words = drawn(title)
        for view in [shade, holder, words] { clip.addSubview(view) }
        tile = (shade, holder, words)
        layoutTile()
    }

    /// All of `size` but its bottom leading `corner`, with soft edges.
    private static func cutout(_ size: CGSize, corner: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.setBlendMode(.destinationOut)
            context.cgContext.setShadow(offset: .zero, blur: 12, color: UIColor.black.cgColor)
            context.cgContext.fill(
                CGRect(x: -24, y: size.height - corner.height, width: corner.width + 24, height: corner.height + 24))
        }
    }

    private func layoutTile() {
        guard let tile else { return }
        tile.shade.frame = bounds
        tile.picture.frame = SpinProjector.fillRect(image: tileSize, in: bounds)
        tile.picture.mask?.frame = tile.picture.bounds
        let height = tile.words.image.map { $0.size.height * bounds.width / max(1, $0.size.width) } ?? 0
        tile.words.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
    }

    /// The corridor's words for this photo, as they are on one `width` wide. They start out invisible.
    func write(_ photo: YearsCorridorPhoto, width: CGFloat) {
        let unit = width / 300
        wordsWidth = width
        year = words(YearsCorridorTopWords(photo: photo, unit: unit).frame(width: width))
        caption = words(YearsCorridorCaption(photo: photo, unit: unit).frame(width: width))
        clip.layer.borderWidth = 1
        clip.layer.borderColor = UIColor.clear.cgColor
        layoutWords()
    }

    func fade(words: Double, tile: Double = 0, shadow: Double) {
        year?.alpha = words
        caption?.alpha = words
        clip.layer.borderColor = UIColor.white.withAlphaComponent(0.25 * words).cgColor
        for view in self.tile.map({ [$0.shade, $0.picture, $0.words] }) ?? [] { view.alpha = tile }
        layer.shadowOpacity = Float(0.55 * shadow)
    }

    private func words(_ view: some View) -> UIImageView {
        let image = drawn(view)
        image.alpha = 0
        clip.addSubview(image)
        return image
    }

    private func drawn(_ view: some View) -> UIImageView {
        let renderer = ImageRenderer(content: view)
        renderer.scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        return UIImageView(image: renderer.uiImage)
    }

    private func layoutPicture() {
        guard let size = picture.image?.size, size.width > 0, size.height > 0 else { return }
        picture.frame = SpinProjector.fillRect(image: size, in: bounds)
    }

    private func layoutWords() {
        let scale = bounds.width / max(1, wordsWidth)
        if let year, let size = year.image?.size {
            year.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        }
        if let caption, let size = caption.image?.size {
            caption.frame = CGRect(
                x: 0, y: bounds.height - size.height * scale, width: size.width * scale, height: size.height * scale)
        }
    }
}

/// The tile's shade, on a layer that can be any size.
private final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    init(_ shade: YearsDepthShade) {
        super.init(frame: .zero)
        guard let layer = layer as? CAGradientLayer else { return }
        let dark = UIColor(Color(hex: YearsDepthShade.color))
        layer.colors = [dark.withAlphaComponent(0).cgColor, dark.withAlphaComponent(shade.darkest).cgColor]
        layer.locations = [NSNumber(value: shade.clear), NSNumber(value: shade.dark)]
        layer.startPoint = CGPoint(x: shade.start.x, y: shade.start.y)
        layer.endPoint = CGPoint(x: shade.end.x, y: shade.end.y)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }
}
