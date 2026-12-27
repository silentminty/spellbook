/// A 2×2 cover followed by the remaining photos, in their original order.
nonisolated struct PhotoMosaic: Sendable {
    let cover: Asset
    let tiles: [Asset]

    init(cover: Asset, assets: [Asset]) {
        self.cover = cover
        tiles = assets.filter { $0.id != cover.id }
    }

    var pageOrder: [Asset] { [cover] + tiles }

    /// Fill both rows beside the cover before starting a full-width row.
    func split(columns: Int) -> (beside: ArraySlice<Asset>, below: ArraySlice<Asset>) {
        let split = (columns - 2) * 2
        return (tiles.prefix(split), tiles.dropFirst(split))
    }
}
