import SwiftUI

@Observable final class ViewerModel {
    var assets: [Asset]
    var currentID: String?
    var chromeVisible = true
    var zoomed = false
    var details: [String: AssetDTO] = [:]
    var faces: [String: [FaceDTO]] = [:]
    var stackAssets: [String: [Asset]] = [:]
    var faceTag: (personId: String, name: String, point: CGPoint)?
    let source: ViewerSource
    let followsTimeline: Bool

    private let session: Session

    init(request: ViewerRequest, session: Session) {
        self.session = session
        assets = request.assets
        currentID = request.assets[safe: request.index]?.id
        source = request.source
        followsTimeline = request.followsTimeline
    }

    var index: Int { assets.firstIndex { $0.id == currentID } ?? 0 }
    var current: Asset? { assets.first { $0.id == currentID } }
    var currentDetail: AssetDTO? { currentID.flatMap { details[$0] } }

    func go(_ delta: Int) {
        let i = index + delta
        guard assets.indices.contains(i) else { return }
        currentID = assets[i].id
    }

    func select(_ id: String) { currentID = id }

    /// Loads detail + faces for the current asset; prefetches neighbors' previews.
    func onCurrentChanged() async {
        guard let a = current else { return }
        session.ambient.focus(thumbhash: a.thumbhash, key: "viewer-\(a.id)")
        let neighbors = [index - 1, index + 1, index + 2].compactMap { assets[safe: $0]?.id }
        session.pipeline.prefetch(neighbors, .preview)
        extendIfNeeded()
        if details[a.id] == nil, let d = try? await session.client.asset(a.id) {
            details[a.id] = d
            // RAW / filename knowledge comes from detail.
            if let i = assets.firstIndex(where: { $0.id == a.id }) {
                assets[i].originalFileName = d.originalFileName
                assets[i].mimeType = d.originalMimeType
                if assets[i].city == nil { assets[i].city = d.exifInfo?.city }
            }
        }
        if faces[a.id] == nil, session.features.facialRecognition, let f = try? await session.client.faces(assetId: a.id) {
            faces[a.id] = f
        }
    }

    func loadStack(_ a: Asset) async {
        guard let sid = a.stackId, stackAssets[sid] == nil, let s = try? await session.client.stack(sid) else { return }
        stackAssets[sid] = s.assets.map(Asset.init(dto:))
    }

    /// When following the timeline, pull in neighboring buckets near the edges.
    private func extendIfNeeded() {
        guard followsTimeline else { return }
        let i = index
        guard i < 5 || i > assets.count - 6 else { return }
        let store = session.timeline
        if let id = currentID, let b = store.bucket(containing: id), let bi = store.index(of: b.id) {
            store.ensureLoaded(around: bi, radius: 1)
        }
        let all = store.loadedAssets
        if all.count > assets.count { assets = all }
    }

    /// Removes an asset from the pager; if it was showing, moves to its neighbor.
    @discardableResult func remove(_ id: String) -> Bool {
        guard let i = assets.firstIndex(where: { $0.id == id }) else { return false }
        assets.remove(at: i)
        if currentID == id { currentID = assets[safe: i]?.id ?? assets[safe: i - 1]?.id }
        return true
    }

    func face(at unit: CGPoint, assetID: String) -> FaceDTO? {
        faces[assetID]?.first { $0.person != nil && $0.unitRect.insetBy(dx: -0.03, dy: -0.03).contains(unit) }
    }
}
