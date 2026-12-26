import SwiftUI

@Observable final class ViewerModel {
    /// The whole list, the position in it and the photos the pager gets.
    private(set) var pages: ViewerPages
    /// The pager has yet to go to the current photo, because it's new or `placePager()` was called. It only finds a page
    /// once the pages are laid out, so the view turns this off right after that.
    var pagerNeedsPlacing = true
    /// A finger or a swipe's momentum moves the pager.
    @ObservationIgnored var pagerIsMoving = false {
        didSet { if oldValue, !pagerIsMoving { pagerCameToRest() } }
    }
    @ObservationIgnored private var placesPagerAtRest = false
    var chromeVisible = true
    var zoomed = false
    private(set) var details: [String: AssetDTO] = [:]
    var faces: [String: [FaceDTO]] = [:]
    var stackAssets: [String: [Asset]] = [:]
    var faceTag: (personId: String, name: String, point: CGPoint)?
    /// The photos of a stack that are shown in place of its cover, by the cover's ID.
    var stackOverride: [String: Asset] = [:]
    let followsTimeline: Bool
    let spells = PhotoPageSpells()
    /// The spell the photos were opened from, which isn't offered again.
    private let origin: SpellID?

    private let session: Session

    init(request: ViewerRequest, session: Session) {
        self.session = session
        pages = ViewerPages(photos: request.photos, index: request.index)
        followsTimeline = request.followsTimeline
        origin = request.spell
    }

    /// The page opens again after a spell, with the photos that are still there.
    func resume(photos: ViewerPhotos, index: Int) {
        if photos != pages.photos || index != pages.index { pages = ViewerPages(photos: photos, index: index) }
        pagerIsMoving = false
        placesPagerAtRest = false
        pagerNeedsPlacing = true
        chromeVisible = true
        zoomed = false
        faceTag = nil
    }

    // MARK: Spells

    /// Keeps `spells` right for the photo on the page. It asks again when the photo or what is known about it changes, not
    /// while a swipe moves.
    func followSpells() async {
        for await found in Observations({ [weak self] in self?.foundSpells() }) {
            guard !Task.isCancelled else { return }
            if let found { spells.take(found) }
        }
    }

    private func foundSpells() -> PhotoPageSpells.Found? {
        guard let photo = pages.current else { return nil }
        guard !photo.isOnlyOnPhone else { return .init(photoID: photo.id, spells: [], knowsPeople: true) }
        let people = PhotoSpells.people(listed: details[photo.id]?.people ?? [], faces: faces[photo.id] ?? [])
        return .init(
            photoID: photo.id,
            spells: session.photoSpells.spells(for: photo, people: people, today: SpellDeckView.today(), from: origin),
            knowsPeople: details[photo.id] != nil)
    }

    var photos: ViewerPhotos { pages.photos }
    var index: Int { pages.index }
    var current: Asset? { pages.current.map(described) }
    var currentDetail: AssetDTO? { currentID.flatMap { details[$0] } }

    /// The pager reads and sets this. While its pages change it can report that it shows none; that isn't a move.
    var currentID: String? {
        get { pages.current?.id }
        set { if let newValue, newValue != currentID { pages.select(id: newValue) } }
    }

    func go(_ delta: Int) { select(index + delta) }

    func select(_ position: Int) { pages.select(position) }

    /// The photo with what only its details know: file name, type and, if the timeline has none, the city.
    func described(_ photo: Asset) -> Asset {
        guard let detail = details[photo.id] else { return photo }
        var photo = photo
        photo.originalFileName = detail.originalFileName
        photo.mimeType = detail.originalMimeType
        if photo.city == nil { photo.city = detail.exifInfo?.city }
        return photo
    }

    /// Loads detail + faces for the current asset; prefetches neighbors' previews.
    func onCurrentChanged() async {
        guard let a = current else { return }
        session.ambient.focus(thumbhash: a.thumbhash, key: "viewer-\(a.id)")
        let neighbors = [index - 1, index + 1, index + 2].compactMap { photos[safe: $0]?.id }
        session.pipeline.prefetch(neighbors, .preview)
        extendIfNeeded()
        // The server knows nothing about a photo it doesn't have.
        guard !a.isOnlyOnPhone else { return }
        if details[a.id] == nil, let d = try? await session.client.asset(a.id) {
            details[a.id] = d
        }
        if faces[a.id] == nil, session.features.facialRecognition,
            let f = try? await session.client.faces(assetId: a.id)
        {
            faces[a.id] = f
        }
    }

    func loadStack(_ a: Asset) async {
        guard let sid = a.stackId, stackAssets[sid] == nil, let s = try? await session.client.stack(sid) else { return }
        stackAssets[sid] = s.assets.map(Asset.init(dto:))
    }

    /// When following the timeline, pull in neighboring buckets near the edges. A moving pager would lose its page when
    /// its length changes, so this waits until it rests.
    private func extendIfNeeded() {
        guard followsTimeline, !pagerIsMoving, let id = currentID else { return }
        let isNearEnd = index > photos.count - 6
        guard index < 5 || isNearEnd else { return }
        let store = session.timeline
        // Start at the end the photo is near, so this doesn't go through the whole library.
        func holdsCurrent(_ bucket: TimelineBucket) -> Bool { bucket.shown?.contains { $0.id == id } == true }
        let month =
            isNearEnd
            ? store.shownBuckets.lastIndex(where: holdsCurrent) : store.shownBuckets.firstIndex(where: holdsCurrent)
        if let month { store.ensureLoaded(around: month, radius: 1) }
        let months = store.shownMonths
        guard months.reduce(0, { $0 + $1.count }) > photos.count else { return }
        if pages.replace(with: ViewerPhotos(months: months)) { placePager() }
    }

    private func pagerCameToRest() {
        if placesPagerAtRest { placePager() }
        extendIfNeeded()
    }

    /// Call this when the list got longer or shorter, or the pages wider or narrower. SwiftUI then moves the pager as if
    /// the empty space before the window weren't there, and lands on another page. Waits for a finger to let go.
    func placePager() {
        placesPagerAtRest = pagerIsMoving
        if !pagerIsMoving { pagerNeedsPlacing = true }
    }

    /// Removes an asset from the pager; if it was showing, moves to its neighbor.
    @discardableResult func remove(_ id: String) -> Bool {
        guard pages.remove(id: id) else { return false }
        placePager()
        return true
    }

    func face(at unit: CGPoint, assetID: String) -> FaceDTO? {
        faces[assetID]?.first { $0.person != nil && $0.unitRect.insetBy(dx: -0.03, dy: -0.03).contains(unit) }
    }
}
