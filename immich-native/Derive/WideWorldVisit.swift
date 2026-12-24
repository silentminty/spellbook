import Foundation

/// The photos of one place from the same days. On All places they share one ring.
nonisolated struct WideWorldVisit: Identifiable, Equatable, Sendable {
    /// A photo joins a visit when it was taken at most this long before the visit's photo before it.
    static let maximumGap = 3.0 * 86_400
    static let maximumDistanceKm = 30.0

    /// Newest first, never empty.
    private(set) var photos: [Asset]

    var id: String { photos[0].id }
    var year: Int { LocalClock.year(photos[0].localDate) }

    /// `places` run newest first, and so do the visits.
    static func visits(in places: [Asset]) -> [WideWorldVisit] {
        var visits: [WideWorldVisit] = []
        for photo in places {
            // Two places can take turns within the same days, so not only the last visit counts.
            let index = visits.indices.reversed().prefix(6).first { visits[$0].takes(photo) }
            if let index { visits[index].photos.append(photo) } else { visits.append(.init(photos: [photo])) }
        }
        return visits
    }

    private func takes(_ photo: Asset) -> Bool {
        guard let last = photos.last, last.localDate.timeIntervalSince(photo.localDate) <= Self.maximumGap else { return false }
        if let here = Spells.geoPoint(photo), let there = Spells.geoPoint(last) {
            return here.distanceKm(to: there) <= Self.maximumDistanceKm
        }
        // Without locations only the same day tells.
        return Spells.geoPoint(photo) == nil && Spells.geoPoint(last) == nil && photo.city == last.city
            && LocalClock.dayKey(photo.localDate) == LocalClock.dayKey(last.localDate)
    }
}
