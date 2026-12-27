import Foundation

nonisolated struct DaydreamTrack {
    /// Position counts photos, while the horizon measures minutes. Empty parts of the day
    /// stretch the clock between neighbors without making the swipe any longer.
    let minutes: [Int]

    var end: Double { Double(max(0, minutes.count - 1)) }

    func clamp(_ position: Double) -> Double { min(end, max(0, position)) }

    func minute(at position: Double) -> Double {
        let p = clamp(position)
        let left = Int(p)
        guard left < minutes.count else { return 720 }
        let right = min(left + 1, minutes.count - 1)
        return Double(minutes[left]) + (p - Double(left)) * Double(minutes[right] - minutes[left])
    }

    func position(at minute: Double) -> Double {
        // A photo chosen by hand can be from before 5 AM. It sits at the start of the line.
        let minutes = minutes.map { max(300, $0) }
        guard let right = minutes.firstIndex(where: { Double($0) >= minute }) else { return end }
        guard right > 0 else { return 0 }
        let left = right - 1
        let span = max(1, minutes[right] - minutes[left])
        return Double(left) + (minute - Double(minutes[left])) / Double(span)
    }

    static func fraction(_ minute: Double) -> Double { (minute - 300) / 1140 }
    static func altitude(_ minute: Double) -> Double { 26 * cos((minute - 750) / 720 * .pi) }

    static func time(_ minute: Int) -> String {
        let hour = minute / 60 % 12
        return String(format: "%d:%02d", hour == 0 ? 12 : hour, minute % 60)
    }

    /// Count additions from the first person's existing list. Only can add a person
    /// when that person is the sole extra name in the photo.
    static func additions(to pick: PersonTimeline.Together, entries: [PersonAsset], cameraIDs: Set<String>) -> Set<
        String
    > {
        guard let anchor = pick.ids.first else { return [] }
        var wanted = Set(pick.ids)
        wanted.remove(anchor)
        var counts: [String: Int] = [:]
        for entry in entries where cameraIDs.contains(entry.id) && DaydreamRules.eligible(entry.asset) {
            let others = entry.otherNamedPersonIDs
            guard wanted.isSubset(of: others), !pick.only || others.count == wanted.count + 1,
                LocalClock.minuteOfDay(entry.asset.localDate) >= DaydreamRules.start
            else { continue }
            for id in others where !wanted.contains(id) { counts[id, default: 0] += 1 }
        }
        return Set(counts.compactMap { $0.value >= 3 ? $0.key : nil })
    }

    /// Sky colors for a minute of the day: night → dawn → noon → dusk → night.
    static func sky(minute: Int) -> (top: UInt32, bottom: UInt32) {
        let stops: [(Int, UInt32, UInt32)] = [
            (0, 0x050816, 0x0B1030), (300, 0x0B1030, 0x241A45), (360, 0x3A2A6B, 0xF08A5D),
            (450, 0x4A7BD0, 0xF6C28B), (720, 0x2F8FE0, 0x9FD3F5), (1020, 0x3C6FB8, 0xF2B26B),
            (1110, 0x4B2A6E, 0xF0675B), (1200, 0x141A3C, 0x4A2B5C), (1440, 0x050816, 0x0B1030),
        ]
        var i = 0
        while i + 1 < stops.count && stops[i + 1].0 <= minute { i += 1 }
        let a = stops[i], b = stops[min(i + 1, stops.count - 1)]
        let t = b.0 == a.0 ? 0 : Double(minute - a.0) / Double(b.0 - a.0)
        func mix(_ x: UInt32, _ y: UInt32) -> UInt32 {
            func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
            let r = UInt32(ch(x, 16) + (ch(y, 16) - ch(x, 16)) * t), g = UInt32(ch(x, 8) + (ch(y, 8) - ch(x, 8)) * t),
                bl = UInt32(ch(x, 0) + (ch(y, 0) - ch(x, 0)) * t)
            return (r << 16) | (g << 8) | bl
        }
        return (mix(a.1, b.1), mix(a.2, b.2))
    }
}
