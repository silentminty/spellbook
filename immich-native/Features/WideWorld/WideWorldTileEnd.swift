import UIKit

/// The Home tile as one end of a Wide world journey.
@MainActor enum WideWorldTileEnd {
    /// A photo that leaves its tile.
    struct Leaving {
        let tile: SpellTile
        let asset: Asset
        let image: UIImage
    }

    /// Lets the photo leave the tile and bend into its ring on All places. The page then says where that is. False when
    /// it can't.
    static func leave(_ leaving: Leaving, router: Router) -> Bool {
        guard TileFlight.canFly(router), let window = leaving.tile.anchor.view?.window,
            let end = end(of: leaving.tile, for: leaving.asset, in: window), end.opening() != nil
        else { return false }
        let view = WideWorldPlaceView()
        view.show(leaving.asset)
        view.set(leaving.image)
        router.wideWorldJourney = .out(view, of: end, in: window) { [router] in
            view.release()
            router.wideWorldJourney = nil
        }
        return true
    }

    /// The tile for the photo `asset`, which it may not be showing: then its middle lands in the tile's middle.
    static func end(of tile: SpellTile, for asset: Asset, in window: UIWindow) -> WideWorldJourney.Tile? {
        guard let box = tile.anchor.view?.bounds, box.width > 1, box.height > 1 else { return nil }
        let turning = tile.drawing as? WideWorldTurningView
        let isShown = turning?.photo?.id == asset.id
        let wall = WideWorldWall(ratio: asset.ratio, isSphere: asset.isPhotoSphere)
        let sweep = wall.sweep * 180 / .pi
        let width =
            isShown ? turning?.motion?.photoWidth : nil
        let words = tile.cover.map { drawn($0, size: box.size) }
        return .init(
            opening: { [anchor = tile.anchor] in
                guard let view = anchor.view, view.window === window else { return nil }
                let frame = view.convert(view.bounds, to: window)
                return YearsAgoFlight.isOnScreen(frame, in: window.bounds) ? frame : nil
            },
            corner: tile.anchor.cornerRadius,
            pointsPerRadian: (width ?? usualWidth(of: asset, in: box.size)) / max(0.01, wall.sweep),
            yaw: { [weak turning] in isShown ? ((turning?.middle ?? 0.5) - 0.5) * sweep : 0 },
            words: words)
    }

    /// Large enough to fill the tile.
    private static func usualWidth(of asset: Asset, in size: CGSize) -> Double {
        WideWorldTile.Motion(
            size: .large, width: size.width, height: size.height, ratio: asset.ratio, isSphere: asset.isPhotoSphere
        ).photoWidth
    }
}
