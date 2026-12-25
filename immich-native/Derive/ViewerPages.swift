import Foundation

/// Where the Viewer is in its photos, and the stretch around it that the pager gets.
nonisolated struct ViewerPages: Sendable {
    private(set) var photos: ViewerPhotos
    /// The position of the photo on screen.
    private(set) var index: Int
    /// The positions the pager knows about.
    private(set) var window: Range<Int>
    /// The photos in `window`.
    private(set) var nearby: [Asset]

    /// Photos on each side of the current one when the window moves.
    static let reach = 100
    /// The window moves when fewer photos than this are left on a side.
    static let margin = 50

    init(photos: ViewerPhotos, index: Int) {
        self.photos = photos
        self.index = min(max(0, index), max(0, photos.count - 1))
        window = Self.window(around: self.index, count: photos.count)
        nearby = photos[window]
    }

    var current: Asset? { photos[safe: index] }

    /// The window for a position: `old` for as long as it has enough photos on both sides, else a new one.
    static func window(around index: Int, count: Int, keeping old: Range<Int>? = nil) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        if let old, old.contains(index), old.upperBound <= count,
            old.lowerBound == 0 || index - old.lowerBound >= margin,
            old.upperBound == count || old.upperBound - 1 - index >= margin
        {
            return old
        }
        return max(0, index - reach)..<min(count, index + reach + 1)
    }

    mutating func select(_ position: Int) {
        guard position != index, position >= 0, position < photos.count else { return }
        index = position
        let moved = Self.window(around: index, count: photos.count, keeping: window)
        guard moved != window else { return }
        window = moved
        nearby = photos[window]
    }

    /// Goes to a photo the pager reported, so one of those in the window.
    mutating func select(id: String) {
        guard let found = photos.index(of: id, near: index, within: window.count) else { return }
        select(found)
    }

    /// Takes a photo out. If it was on screen, the next one takes its place, or the one before it at the end.
    mutating func remove(id: String) -> Bool {
        guard let removed = photos.index(of: id, near: index) else { return false }
        photos.remove(at: removed)
        if removed < index || index == photos.count { index = max(0, index - 1) }
        let lower = removed < window.lowerBound ? window.lowerBound - 1 : window.lowerBound
        let upper = removed < window.upperBound ? window.upperBound - 1 : window.upperBound
        window = Self.window(around: index, count: photos.count, keeping: lower..<upper)
        nearby = photos[window]
        return true
    }

    /// Takes several photos out in one go. If the current one is among them, the next one that stays takes its place, or the
    /// last one at the end.
    mutating func remove(_ ids: Set<String>) {
        guard let position = photos.remove(ids, countingTo: index) else { return }
        self = ViewerPages(photos: photos, index: position)
    }

    /// Takes over a longer list, staying on the same photo. False if that photo isn't in it.
    mutating func replace(with longer: ViewerPhotos) -> Bool {
        guard let current, let found = longer.index(of: current) else { return false }
        self = ViewerPages(photos: longer, index: found)
        return true
    }
}
