import CoreGraphics

/// The current People timeline's picks, hung in the same oldest-first order.
nonisolated struct PeopleWallGallery: Sendable {
    let photos: [PersonAsset]
    let layout: LivePortraitWall
    let maxZoom: CGFloat
    let scrub: LivePortraitScrubMap

    init(timeline: PersonTimeline, height: CGFloat) {
        // PersonTimeline has already removed trashed assets, so indices match the layout.
        photos = timeline.picks.map(\.photo)
        let assets = photos.map(\.asset)
        layout = LivePortraitWall.layout(assets: assets, height: height)
        maxZoom = layout.maxZoom(height: height)
        scrub = LivePortraitScrubMap(wall: layout, assets: assets)
    }

    /// The page and the ruler both measure the center in the unzoomed layout.
    func frontPhoto(at centerX: CGFloat) -> PersonAsset? {
        layout.frontFrameIndex(at: centerX).map { photos[$0] }
    }
}
