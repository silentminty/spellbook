import Foundation

/// A snapshot in clock order. People are a caption, never a query to run again.
nonisolated struct SavedDay: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let savedAt: Date
    var name: String?
    let people: [String]
    let only: Bool
    var photoIDs: [String]
    var changedAt: Date

    init(
        id: UUID = UUID(), savedAt: Date = Date(), name: String? = nil,
        people: [String] = [], only: Bool = false, photoIDs: [String]
    ) {
        self.id = id
        self.savedAt = savedAt
        self.name = name
        self.people = people
        self.only = only
        self.photoIDs = photoIDs
        changedAt = savedAt
    }

    var valid: Bool { !photoIDs.isEmpty && Set(photoIDs).count == photoIDs.count }

    static func newestFirst(_ a: Self, _ b: Self) -> Bool {
        a.savedAt == b.savedAt ? a.id.uuidString < b.id.uuidString : a.savedAt > b.savedAt
    }

    static func byYear(_ days: [Self], calendar: Calendar = .current) -> [Int: [Self]] {
        Dictionary(grouping: days.sorted(by: newestFirst)) { calendar.component(.year, from: $0.savedAt) }
    }

    /// Sample across the entire day, including both ends.
    var strip: [String] {
        guard photoIDs.count > 6 else { return photoIDs }
        return (0..<6).map { photoIDs[$0 * (photoIDs.count - 1) / 5] }
    }

    /// `completeAsOf` is when the server was asked for a library that has arrived in full, or nil for a partial one.
    /// A day changed after that can hold photos this device hasn't heard of yet, so nothing is dropped from it.
    @concurrent static func resolve(
        _ days: [Self], library: [Asset], completeAsOf: Date?,
        removed: Set<String>, favorites: [String: Bool]
    ) async
        -> (days: [Self], photos: [UUID: [Asset]])
    {
        let wanted = Set(days.flatMap(\.photoIDs))
        var found: [String: Asset] = [:]
        for var asset in library where wanted.contains(asset.id) && !removed.contains(asset.id) {
            if let favorite = favorites[asset.id] { asset.isFavorite = favorite }
            found[asset.id] = asset
        }
        var photos: [UUID: [Asset]] = [:]
        let retained = days.compactMap { day -> Self? in
            var next = day
            let complete = completeAsOf.map { $0 > day.changedAt } ?? false
            next.photoIDs.removeAll { removed.contains($0) || (complete && found[$0] == nil) }
            guard !next.photoIDs.isEmpty else { return nil }
            if next.photoIDs != day.photoIDs { next.changedAt = Date() }
            photos[day.id] = next.photoIDs.compactMap { found[$0] }
            return next
        }
        return (retained, photos)
    }
}
