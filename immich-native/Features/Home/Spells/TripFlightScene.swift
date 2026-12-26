import SwiftUI
import UIKit

/// The pop-up map on its way between the Trips tile and its place among all trips.
final class TripFlightScene: UIView, TileScene {
    /// How the tile draws its map.
    struct Look {
        let scene: TripScene
        let days: Int
        let pinScale: CGFloat
        let corner: CGFloat
    }

    /// How the shelf draws every map.
    static let shelfPinScale: CGFloat = 1.55
    static let shelfDegrees = 8.0

    private let tile: SpellTile
    private let look: Look
    private let clip = UIView()
    private let map: UIView & TileScene
    private let words: UIImageView?
    /// The whole tile, in the window. It is remembered while the page covers it.
    private var outline: CGRect?

    init?(tile: SpellTile, session: Session, app: AppModel) {
        guard let look = tile.trip else { return nil }
        self.tile = tile
        self.look = look
        let scene = look.scene, last = scene.busiest(1), some = scene.busiest(look.days)
        let shown = some + last.filter { stand in !some.contains { $0.id == stand.id } }
        let stays = Set(last.map(\.id)), starts = Set(some.map(\.id))
        map = TileSceneHost { [weak tile] spread, start, end in
            let place = TileFlightPlace.mix(start, end, spread)
            let turn = tile?.turn ?? Self.shelfDegrees
            TripBoardView(
                scene: scene, width: max(1, place.width), degrees: turn + (Self.shelfDegrees - turn) * spread,
                shown: shown, pinScale: look.pinScale + (Self.shelfPinScale - look.pinScale) * spread,
                opacity: { stays.contains($0.id) ? (starts.contains($0.id) ? 1 : spread) : 1 - spread }
            )
            .position(x: place.midX, y: place.midY)
            .environment(session)
            .environment(app)
        }
        words = tile.cover.map { drawn($0, size: tile.outline.view?.bounds.size ?? .zero) }
        super.init(frame: .zero)
        clip.clipsToBounds = true
        clip.layer.cornerCurve = .continuous
        addSubview(clip)
        clip.addSubview(map)
        if let words { clip.addSubview(words) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    func draw(_ spread: Double, tile start: CGRect, page: CGRect) {
        if let view = tile.outline.view, let window = view.window { outline = view.convert(view.bounds, to: window) }
        let outline = outline ?? start
        // The tile cuts off what stands too high on the map.
        let opening = TileFlightPlace.mix(outline, bounds, spread)
        clip.frame = opening
        clip.layer.cornerRadius = look.corner * (1 - spread)
        map.frame = bounds.offsetBy(dx: -opening.minX, dy: -opening.minY)
        map.draw(spread, tile: start, page: page)
        words?.frame = outline.offsetBy(dx: -opening.minX, dy: -opening.minY)
        words?.alpha = 1 - TileFlightPlace.part(spread, from: 0, to: 0.35)
    }
}
