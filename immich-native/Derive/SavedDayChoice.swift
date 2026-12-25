import CoreGraphics
import Foundation
import Observation

/// The photos picked for a saved day, always in clock order. Only the tiles and the panel observe it,
/// so a tap doesn't lay out the whole library again.
@MainActor @Observable final class SavedDayChoice {
    private(set) var photos: [Asset] = []
    private var ids: Set<String> = []
    /// The day before this edit. Its photos can still be on their way with the library.
    @ObservationIgnored private let original: [String]
    @ObservationIgnored private(set) var missing: Set<String>

    init(_ original: [String]) {
        self.original = original
        missing = Set(original)
    }

    var count: Int { photos.count }
    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Photos of the day that arrived with the library. One that was unchecked meanwhile stays out.
    func found(_ assets: [Asset]) {
        let new = assets.filter { missing.contains($0.id) }
        guard !new.isEmpty else { return }
        missing.subtract(new.map(\.id))
        ids.formUnion(new.map(\.id))
        photos = Self.sorted(photos + new)
    }

    func toggle(_ asset: Asset) {
        if ids.remove(asset.id) != nil {
            photos.removeAll { $0.id == asset.id }
        } else {
            missing.remove(asset.id)
            ids.insert(asset.id)
            photos = Self.sorted(photos + [asset])
        }
    }

    /// What to save. A photo this device hasn't found yet stays behind the one it followed.
    var ordered: [String] {
        var result = photos.map(\.id)
        for (index, id) in original.enumerated() where missing.contains(id) {
            let before = original[..<index].last { result.contains($0) }
            result.insert(id, at: before.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return result
    }

    private static func sorted(_ photos: [Asset]) -> [Asset] {
        photos.map { (minute: LocalClock.minuteOfDay($0.localDate), asset: $0) }
            .sorted { ($0.minute, $0.asset.localDate, $0.asset.id) < ($1.minute, $1.asset.localDate, $1.asset.id) }
            .map(\.asset)
    }

    /// "4:05 pm"
    static func time(_ asset: Asset) -> String {
        let minute = LocalClock.minuteOfDay(asset.localDate)
        return DaydreamTrack.time(minute) + (minute < 720 ? " am" : " pm")
    }

    /// Dots on the panel's sky line, with each photo above in the first of two rows that has room.
    nonisolated static func marks(_ minutes: [Int], width: CGFloat) -> [(dot: CGPoint, photo: CGPoint)] {
        var last: [CGFloat] = [-99, -99]
        return minutes.map { minute in
            let time = max(300, Double(minute))
            let x = 8 + DaydreamTrack.fraction(time) * (width - 16)
            let row = x - last[0] > 36 ? 0 : 1
            last[row] = x
            return (
                CGPoint(x: x, y: 156 - DaydreamTrack.altitude(time)),
                CGPoint(x: min(width - 25, max(25, x)), y: row == 0 ? 61 : 99)
            )
        }
    }
}
