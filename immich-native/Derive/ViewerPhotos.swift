import Foundation

/// The photos the Viewer pages through, in the order of the page that opened it.
///
/// Two lists are equal when they are the same edition. SwiftUI compares the values it hands to views, and going through
/// 100,000 photos on each page would stop the app. The photos stay in the timeline's own months, so opening the Viewer
/// or deleting a photo doesn't build one long array.
nonisolated struct ViewerPhotos: Equatable, Sendable {
    private var months: [[Asset]]
    /// The position of each month's first photo.
    private var starts: [Int] = []
    private(set) var count = 0
    private var edition = UUID()

    init(_ photos: [Asset]) { self.init(months: [photos]) }

    init(months: [[Asset]]) {
        self.months = months
        countMonths()
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.edition == rhs.edition }

    var isEmpty: Bool { count == 0 }

    subscript(safe index: Int) -> Asset? {
        place(of: index).map { months[$0.month][$0.item] }
    }

    subscript(range: Range<Int>) -> [Asset] {
        range.compactMap { self[safe: $0] }
    }

    /// The position of the photo with this ID, looking at the nearest photos first.
    func index(of id: String, near start: Int, within distance: Int = .max) -> Int? {
        guard count > 0 else { return nil }
        let start = min(max(0, start), count - 1)
        let furthest = min(distance, max(start, count - 1 - start))
        for step in 0...furthest {
            if self.id(at: start + step) == id { return start + step }
            if self.id(at: start - step) == id { return start - step }
        }
        return nil
    }

    /// The position of a photo that can be anywhere. Months that include its time are searched first.
    func index(of photo: Asset) -> Int? {
        func position(in month: Int) -> Int? {
            months[month].firstIndex { $0.id == photo.id }.map { starts[month] + $0 }
        }
        func isLikely(_ month: Int) -> Bool {
            guard let newest = months[month].first, let oldest = months[month].last else { return false }
            return newest.fileCreatedAt >= photo.fileCreatedAt && oldest.fileCreatedAt <= photo.fileCreatedAt
        }
        let likely = months.indices.filter(isLikely)
        for month in likely {
            if let found = position(in: month) { return found }
        }
        for month in months.indices where !likely.contains(month) {
            if let found = position(in: month) { return found }
        }
        return nil
    }

    mutating func remove(at index: Int) {
        guard let place = place(of: index) else { return }
        months[place.month].remove(at: place.item)
        countMonths()
        edition = UUID()
    }

    /// Takes all of `ids` out and returns how many photos are left before `index`. Nil when none of them is here.
    mutating func remove(_ ids: Set<String>, countingTo index: Int) -> Int? {
        guard !ids.isEmpty else { return nil }
        var position = 0
        var before = 0
        var isChanged = false
        for month in months.indices {
            let kept = months[month].filter { photo in
                let stays = !ids.contains(photo.id)
                if stays, position < index { before += 1 }
                position += 1
                return stays
            }
            guard kept.count < months[month].count else { continue }
            months[month] = kept
            isChanged = true
        }
        guard isChanged else { return nil }
        countMonths()
        edition = UUID()
        return before
    }

    private mutating func countMonths() {
        starts = []
        count = 0
        for month in months {
            starts.append(count)
            count += month.count
        }
    }

    private func id(at index: Int) -> String? {
        place(of: index).map { months[$0.month][$0.item].id }
    }

    /// Finds the last month that starts at or before `index`, by halving.
    private func place(of index: Int) -> (month: Int, item: Int)? {
        guard index >= 0, index < count else { return nil }
        var low = 0
        var high = starts.count
        while high - low > 1 {
            let middle = (low + high) / 2
            if starts[middle] <= index { low = middle } else { high = middle }
        }
        return (low, index - starts[low])
    }
}
