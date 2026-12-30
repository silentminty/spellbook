import SwiftUI
import UIKit

/// The pace of everything that travels between Home and a page, and whether it does.
enum TileMotion {
    static let key = "home.tileMotion"
    /// Seconds from one end to the other. Shorter on iPad, where the same time feels slower.
    static let duration = UIDevice.current.userInterfaceIdiom == .pad ? 0.22 : 0.3
    /// Seconds in which the traveling picture gives way to what is under it.
    static let fade = 0.12

    /// The switch in Settings. Off, pages open and close as anywhere else in iOS.
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// A Bento tile, as the flight to its page and back sees it. The card owns it and keeps it up to date while it draws. Its
/// views hold no reference to the card.
@MainActor final class SpellTile {
    /// Where the tile and its photo are.
    let anchor = PhotoFlightAnchor()
    /// The whole tile, where `anchor` is only the part of it that travels.
    let outline = PhotoFlightAnchor()
    /// The view that draws a tile without a single photo.
    weak var drawing: UIView?
    /// How Trips draws its map. Nil when it shows a photo.
    var trip: TripFlightScene.Look?
    /// How far Trips' map is turned right now, in degrees.
    var turn = 0.0
    /// The photo a page was left on, which the tile is about to show.
    var awaited: String?
    /// The shade and the words over the photo, as big as the tile. Nil when the photo is only a part of the tile.
    var cover: AnyView?
    /// What stays on the tile in front of the photo and fades as that leaves or lands, drawn in `anchor.companion`'s shape.
    var companion: AnyView?
}

/// The photo on its way between a Home tile and the page the tile opens. Spec: `docs/spells/tile-flight.md`.
///
/// A picture of the photo travels in a layer over the window while the pages change underneath without a slide. The
/// layer takes the touches until the photo has landed. Both ends say where their photo is with a `PhotoFlightAnchor`.
@MainActor final class TileFlight {
    private static let duration = TileMotion.duration
    /// How long a page may take to show the photo, in seconds.
    private static let patience = 1.2
    private static let plateColor = Color(hex: 0x0E0C12)

    private let router: Router
    private let window: UIWindow
    private let stage: UIView
    private let photo: TileFlightPhoto
    private let from: TileFlightPlace
    private let assetID: String
    /// The way in: the page's route. Nil on the way back.
    private let route: Route?
    /// Where it lands: the page's photo once the page has appeared, or the tile.
    private var target: PhotoFlightAnchor?
    /// Follows the target softly, when its crop changes on the way.
    private var aim: TileFlightPlace?
    /// A picture of the page being left.
    private var page: UIView?
    private var plate: UIView?
    /// On the way back: the tile shows another photo, so this one dissolves into it.
    private var dissolves = false
    private let tile: SpellTile
    private let fit: ((CGSize) -> CGRect)?

    private var link: CADisplayLink?
    private var frames = 0
    private var started: CFTimeInterval?
    private var began: CFTimeInterval?
    private var ticked: CFTimeInterval?
    private var steadyFrames = 0
    private var framesSinceLanding: Int?
    private var isOver = false

    private init(
        _ pose: PhotoFlightPose, at place: TileFlightPlace, tile: SpellTile, route: Route?, router: Router,
        fit: ((CGSize) -> CGRect)?, window: UIWindow
    ) {
        self.fit = fit
        self.router = router
        self.window = window
        self.tile = tile
        self.route = route
        assetID = pose.assetID
        from = place
        stage = UIView(frame: window.bounds)
        stage.accessibilityElementsHidden = true
        photo = TileFlightPhoto(image: pose.image, start: place, bounds: window.bounds)
        photo.frame = stage.bounds
        // The page or tile as it looks now, with everything that is drawn over the photo.
        // A tile's companion would travel along in it; that tile is drawn again instead.
        if route == nil || tile.companion == nil,
            let old = window.resizableSnapshotView(
                from: place.opening, afterScreenUpdates: false, withCapInsets: .zero)
        {
            photo.keep(old)
        }
        stage.addSubview(photo)
    }

    /// Where a photo is in its window. Nil when it isn't on a page in a window, or has no picture yet.
    static func place(of anchor: PhotoFlightAnchor)
        -> (window: UIWindow, place: TileFlightPlace, pose: PhotoFlightPose)?
    {
        anchor.refresh?()
        guard let pose = anchor.pose, let view = anchor.view, let window = view.window,
            view.bounds.width > 1, view.bounds.height > 1, pose.image.size.width > 0, pose.image.size.height > 0
        else { return nil }
        let opening = (pose.opening ?? view.bounds).intersection(pose.frame)
        guard opening.width > 1, opening.height > 1 else { return nil }
        let place = TileFlightPlace(
            opening: view.convert(opening, to: window), picture: view.convert(pose.frame, to: window),
            corner: anchor.cornerRadius, melt: anchor.melt)
        return (window, place, pose)
    }

    static func canFly(_ router: Router, padBentoFan: Bool = false) -> Bool {
        let idiom = UIDevice.current.userInterfaceIdiom
        let supported = idiom == .phone || (idiom == .pad && padBentoFan)
        return supported && TileMotion.isOn && router.tileFlight == nil && router.tileSceneFlight == nil
            && router.fanFlight == nil
            && router.yearsAgoFlight == nil
            && router.wideWorldJourney == nil && router.section == .home
            && !UIAccessibility.isReduceMotionEnabled
    }

    // MARK: Starting

    /// The photo leaves the tile while `route` is pushed on Home. False when it can't, and the page should open as usual.
    static func open(_ route: Route, from tile: SpellTile, router: Router) -> Bool {
        guard canFly(router), let (window, place, pose) = place(of: tile.anchor),
            YearsAgoFlight.isOnScreen(place.opening, in: window.bounds),
            let home = window.snapshotView(afterScreenUpdates: false)
        else { return false }
        let flight = TileFlight(pose, at: place, tile: tile, route: route, router: router, fit: nil, window: window)
        flight.drawTile(at: place)
        // Where the photo was stays dark while it is away.
        home.addSubview(plate(place))
        flight.page = home
        flight.stage.insertSubview(home, at: 0)
        flight.draw(0, end: place)
        window.addSubview(flight.stage)
        router.tileFlight = flight
        router.tilePhotoAway = pose.assetID
        router.swapPages(in: .home) { $0.append(route) }
        flight.run()
        return true
    }

    /// The page is there and will say at `anchor` where its photo is.
    func arrive(at anchor: PhotoFlightAnchor) {
        guard route != nil, target == nil else { return }
        target = anchor
    }

    /// The page's photo goes back into the tile. False when it can't, and the page should leave as usual.
    static func close(to tile: SpellTile, from anchor: PhotoFlightAnchor, router: Router) -> Bool {
        guard canFly(router), let (window, place, pose) = place(of: anchor),
            YearsAgoFlight.isOnScreen(place.opening, in: window.bounds)
        else { return false }
        let flight = TileFlight(
            pose, at: place, tile: tile, route: nil, router: router, fit: anchor.fit, window: window)
        flight.target = tile.anchor
        flight.draw(0, end: place)
        window.addSubview(flight.stage)
        router.tileFlight = flight
        // The page's own photo goes before the page is pictured.
        router.tilePhotoAway = pose.assetID
        flight.run()
        return true
    }

    private func run() {
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    // MARK: Moving

    @objc private func frame(_ link: CADisplayLink) {
        frames += 1
        if let landed = framesSinceLanding {
            // The page draws its own photo under this one before this one goes.
            framesSinceLanding = landed + 1
            if landed >= 2 { finish() }
            return
        }
        // Something else took the page away meanwhile.
        if let route, router.paths[.home]?.last != route { return finish() }
        let start = started ?? link.timestamp
        started = start
        // A late frame, with a page being built, holds the flight back instead of skipping part of it.
        if let start = began, let ticked { began = start + max(0, link.timestamp - ticked - 1 / 30) }
        ticked = link.timestamp
        guard let began else { return seek(link.timestamp, waited: link.timestamp - start) }

        let t = min(1, (link.timestamp - began) / Self.duration)
        if let end = target.flatMap(Self.place(of:)) {
            // The page can have a sharper picture by now.
            if route != nil, end.pose.assetID == assetID { photo.sharpen(with: end.pose.image) }
            let place = dissolves ? filled(end.place) : end.place
            aim = t < 1 ? aim?.moved(0.25, to: place) ?? place : place
        }
        draw(t, end: aim ?? from)
        guard t >= 1 else { return }
        if route == nil {
            // The tile is under the photo; nothing dark may show through as that fades.
            plate?.removeFromSuperview()
            finish()
        } else {
            router.tilePhotoAway = nil
            framesSinceLanding = 0
        }
    }

    /// Waits for the other end to be on screen and to stand still.
    private func seek(_ now: CFTimeInterval, waited: Double) {
        if route == nil, page == nil {
            guard frames >= 2 else { return }
            let picture = window.rootViewController?.view.snapshotView(afterScreenUpdates: false)
            if let picture {
                page = picture
                stage.insertSubview(picture, at: 0)
            }
            router.swapPages(in: .home) { _ = $0.popLast() }
            if picture == nil { finish() }
            return
        }
        if let target, let end = Self.place(of: target), end.window === window,
            YearsAgoFlight.isOnScreen(end.place.opening, in: window.bounds)
        {
            let isSame = end.pose.assetID == assetID
            // The page opened on something else: that photo is gone.
            if route != nil, !isSame { return finish() }
            // The tile is just changing to this photo.
            if route == nil, !isSame, tile.awaited == assetID, waited < 0.4 { return }
            dissolves = !isSame
            let place = dissolves ? filled(end.place) : end.place
            steadyFrames = place == aim ? steadyFrames + 1 : 0
            aim = place
            guard steadyFrames >= 2 else { return }
            if route == nil, !dissolves {
                let plate = Self.plate(place)
                stage.insertSubview(plate, at: 0)
                self.plate = plate
                drawTile(at: place)
            }
            began = now
            return
        }
        steadyFrames = 0
        if route != nil {
            if waited > Self.patience { finish() }
        } else if waited > 0.5 {
            slideAway()
        }
    }

    /// What the tile, which is at `place`, has in front of its photo.
    private func drawTile(at place: TileFlightPlace) {
        if let cover = tile.cover { photo.cover = drawn(cover, size: place.opening.size) }
        if let companion = tile.companion, let frame = tile.anchor.companion {
            photo.keep(drawn(companion, size: SpinProjector.traySize), at: frame, on: place)
        }
    }

    /// This photo in the opening of a tile that shows another one.
    private func filled(_ place: TileFlightPlace) -> TileFlightPlace {
        var place = place
        place.picture =
            fit.map { $0(place.opening.size).offsetBy(dx: place.opening.minX, dy: place.opening.minY) }
            ?? SpinProjector.fillRect(image: photo.imageSize, in: place.opening)
        return place
    }

    /// Everything as it is `t` of the way to `end`.
    private func draw(_ t: Double, end: TileFlightPlace) {
        let eased = TileFlightPlace.eased(t)
        photo.place(from.moved(eased, to: end), spread: route == nil ? 1 - eased : eased)
        page?.alpha = max(0, 1 - 1.8 * eased)
        let covered =
            route == nil
            ? TileFlightPlace.part(t, from: 0.55, to: 0.95) : 1 - TileFlightPlace.part(t, from: 0, to: 0.35)
        // What the photo carries from where it was goes before it has moved far.
        photo.fade(old: 1 - TileFlightPlace.part(t, from: 0, to: 0.22), cover: covered)
        photo.alpha = dissolves ? 1 - TileFlightPlace.part(t, from: 0.6, to: 1) : 1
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

    // MARK: Ending

    /// Ends it, wherever it is. What is over the photo on the page or the tile appears as the traveling picture fades.
    private func finish() {
        guard !isOver else { return }
        stop()
        stage.isUserInteractionEnabled = false
        router.tilePhotoAway = nil
        router.tileFlight = nil
        UIView.animate(withDuration: TileMotion.fade) {
            self.stage.alpha = 0
        } completion: { _ in
            self.stage.removeFromSuperview()
        }
    }

    private func stop() {
        isOver = true
        tile.awaited = nil
        // A page only answers while its photo is on the way in; a tile always does.
        if route != nil { target?.refresh = nil }
        link?.invalidate()
        link = nil
    }

    private func leave() {
        stage.removeFromSuperview()
        router.tilePhotoAway = nil
        router.tileFlight = nil
    }

    private static func plate(_ place: TileFlightPlace) -> UIView {
        let view = UIView(frame: place.opening)
        view.backgroundColor = UIColor(plateColor)
        view.layer.cornerCurve = .continuous
        view.layer.cornerRadius = place.corner
        return view
    }
}

/// The picture of a view that is `size` big, in the app's dark look and the text size in use.
@MainActor func drawn(_ view: AnyView, size: CGSize) -> UIImageView {
    let traits = UITraitCollection.current
    let content =
        view
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
        .environment(
            \.dynamicTypeSize,
            DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large)
    let renderer = ImageRenderer(content: content)
    renderer.scale = traits.displayScale > 0 ? traits.displayScale : 3
    return UIImageView(image: renderer.uiImage)
}

/// The picture that travels, as big as the window, with what is drawn over it at either end.
final class TileFlightPhoto: UIView {
    private let shadow = UIView()
    private let clip = UIView()
    private let picture: UIImageView
    private let mist = CAGradientLayer()
    private let start: TileFlightPlace
    /// The shadow it has at both ends.
    var restingShadow = 0.0
    /// What it looked like where it started. It sticks to the picture.
    private var old: UIView?
    /// The tile's companion shows through this, which stays where the tile is and cuts it off at the edge.
    private let companionClip = UIView()

    /// The tile's shade and words. They stay at the bottom and are as wide as the opening.
    var cover: UIImageView? {
        didSet {
            oldValue?.removeFromSuperview()
            guard let cover else { return }
            cover.alpha = 0
            clip.insertSubview(cover, aboveSubview: picture)
        }
    }
    var imageSize: CGSize { picture.image?.size ?? CGSize(width: 1, height: 1) }

    init(image: UIImage, start: TileFlightPlace, bounds: CGRect) {
        picture = UIImageView(image: image)
        self.start = start
        super.init(frame: bounds)
        clip.clipsToBounds = true
        clip.layer.cornerCurve = .continuous
        clip.addSubview(picture)
        companionClip.clipsToBounds = true
        companionClip.layer.cornerCurve = .continuous
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowRadius = 25
        shadow.layer.shadowOffset = CGSize(width: 0, height: 20)
        for view in [shadow, clip, companionClip] { addSubview(view) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    func keep(_ view: UIView) {
        old = view
        clip.addSubview(view)
    }

    /// `companion` at `frame` in the tile, which is at `place`.
    func keep(_ companion: UIView, at frame: CGRect, on place: TileFlightPlace) {
        companionClip.frame = place.opening
        companionClip.layer.cornerRadius = place.corner
        companionClip.alpha = 0
        companion.frame = frame
        companionClip.addSubview(companion)
    }

    /// A sharper copy of the same photo.
    func sharpen(with image: UIImage) {
        guard let current = picture.image, current !== image,
            image.size.width * image.scale > current.size.width * current.scale
        else { return }
        picture.image = image
    }

    /// `spread`: 0 at the tile, 1 on the page.
    func place(_ place: TileFlightPlace, spread: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let opening = place.opening
        clip.frame = opening
        clip.layer.cornerRadius = place.corner
        picture.frame = place.picture.offsetBy(dx: -opening.minX, dy: -opening.minY)
        old?.frame = start.carry(start.opening, to: place).offsetBy(dx: -opening.minX, dy: -opening.minY)
        if let cover, let size = cover.image?.size, size.width > 0 {
            let height = size.height * opening.width / size.width
            cover.frame = CGRect(x: 0, y: opening.height - height, width: opening.width, height: height)
        }
        shadow.frame = opening
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: place.corner).cgPath
        // It lifts off, and lies flat again at the end.
        shadow.layer.shadowOpacity = Float(max(restingShadow, 2 * spread * (1 - spread)))
        placeMist(place)
        CATransaction.commit()
    }

    /// Lets the bottom of the photo melt, as Daydream's page draws it.
    private func placeMist(_ place: TileFlightPlace) {
        guard place.melt > 0.5, place.opening.height > 1 else {
            clip.layer.mask = nil
            return
        }
        // How thin the photo gets there: all the way once it melts as far as the page wants.
        let amount = min(1, place.melt / 120)
        mist.frame = clip.bounds
        mist.colors = [1, 1 - 0.72 * amount, 1 - amount].map { UIColor(white: 1, alpha: $0).cgColor }
        let height = place.opening.height
        mist.startPoint = CGPoint(x: 0.5, y: max(0, (height - place.melt) / height))
        mist.endPoint = CGPoint(x: 0.5, y: 1)
        mist.locations = [0, 0.68, 1]
        clip.layer.mask = mist
    }

    func fade(old: Double, cover: Double) {
        self.old?.alpha = old
        self.cover?.alpha = cover
        companionClip.alpha = cover
    }
}

// MARK: - The two ends

extension Router {
    /// Opens `route` on Home's stack out of the tile's photo, or with an ordinary push.
    func open(_ route: Route, from tile: SpellTile?) {
        if let tile, TileFlight.open(route, from: tile, router: self) { return }
        push(route, in: .home)
    }

    /// The tile of `spell` on Home, while the Bento layout shows it on iPhone.
    func tile(of spell: SpellID, part: String? = nil) -> SpellTile? {
        spellTiles.object(forKey: Self.tileKey(spell, part))
    }

    /// `part` tells apart what a tile with several photos opens, such as the people on People over time.
    func register(_ tile: SpellTile, of spell: SpellID, part: String? = nil) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        spellTiles.setObject(tile, forKey: Self.tileKey(spell, part))
    }

    private static func tileKey(_ spell: SpellID, _ part: String?) -> NSString {
        (part.map { "\(spell.rawValue)/\($0)" } ?? spell.rawValue) as NSString
    }

    /// Back from a spell's page to Home: its photo returns into the tile when both are there, otherwise the page leaves
    /// as usual.
    func leave(_ spell: SpellID, from anchor: PhotoFlightAnchor?, reduceMotion: Bool) {
        leave(tile(of: spell), from: anchor, reduceMotion: reduceMotion)
    }

    func leave(_ tile: SpellTile?, from anchor: PhotoFlightAnchor?, reduceMotion: Bool) {
        // Leaving already.
        guard tileFlight == nil, tileSceneFlight == nil else { return }
        if let anchor, paths[.home]?.count == 1, let tile,
            TileFlight.close(to: tile, from: anchor, router: self)
        {
            return
        }
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { pop(in: .home) }
    }
}

extension View {
    /// Marks this view as the tile a spell's page opens from.
    /// With `isWhole` false only its outline is marked; the card then says itself where `anchor` is.
    func spellTile(_ tile: SpellTile, of spell: SpellID, part: String? = nil, isWhole: Bool = true) -> some View {
        modifier(SpellTilePlace(tile: tile, spell: spell, part: part, isWhole: isWhole))
    }
}

private struct SpellTilePlace: ViewModifier {
    let tile: SpellTile
    let spell: SpellID
    let part: String?
    let isWhole: Bool
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content
            .background { PhotoFlightAnchorView(anchor: isWhole ? tile.anchor : tile.outline) }
            .onAppear { router.register(tile, of: spell, part: part) }
    }
}
