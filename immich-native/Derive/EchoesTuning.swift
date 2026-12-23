import Foundation

nonisolated enum EchoesTuning {
    static let minimumSounds = 10
    static let yearWidth = 92.0
    static let stationSpacing = 0.3
    static let maximumTickRate = Duration.milliseconds(55)
    static let hissVolume: Float = 0.15

    struct Station: Equatable, Identifiable, Sendable {
        let clip: EchoesRules.Clip
        let position: Double

        var id: String { clip.id }
    }

    struct Dial: Equatable, Sendable {
        let stations: [Station]

        init(clips: [EchoesRules.Clip], day: Date, keeping id: String? = nil) {
            let byYear = Dictionary(grouping: EchoesTuning.playable(clips)) { $0.recording.year }
            let days = LocalClock.daysBetween(Date(timeIntervalSinceReferenceDate: 0), day)
            let chosen = byYear.values.flatMap { clips -> [EchoesRules.Clip] in
                let ranked = clips.sorted {
                    $0.moment.score == $1.moment.score ? EchoesTuning.chronological($0, $1) : $0.moment.score > $1.moment.score
                }
                guard ranked.count > 3 else { return ranked }
                // Keep the two strongest in each year and rotate the third through the remaining sounds.
                let count = ranked.count - 2
                let index = ((days % count) + count) % count
                let strongest = Array(ranked.prefix(2))
                let rotating = ranked[index + 2]
                let kept = ranked.dropFirst(2).first { $0.id == id }
                return strongest + [kept ?? rotating]
            }.sorted(by: EchoesTuning.chronological)
            let positions = EchoesTuning.separate(chosen.map { EchoesTuning.position(of: $0.recording.localDate) })
            stations = zip(chosen, positions).map { Station(clip: $0, position: $1) }
        }

        func nearest(to position: Double) -> Int? {
            guard !stations.isEmpty else { return nil }
            let right = stations.partitioningIndex { $0.position >= position }
            if right == 0 { return 0 }
            if right == stations.count { return right - 1 }
            return position - stations[right - 1].position <= stations[right].position - position ? right - 1 : right
        }

        func next(from index: Int, direction: Int = 1) -> Int? {
            guard stations.indices.contains(index) else { return nil }
            return (index + (direction < 0 ? -1 : 1) + stations.count) % stations.count
        }

        func clamp(_ position: Double) -> Double {
            guard let first = stations.first, let last = stations.last else { return position }
            return min(last.position, max(first.position, position))
        }

        func strength(at position: Double, for index: Int) -> Double {
            let delta = position - stations[index].position
            let neighbor = index + (delta < 0 ? -1 : 1)
            let gap = stations.indices.contains(neighbor) ? abs(stations[neighbor].position - stations[index].position) : .infinity
            return EchoesTuning.strength(distance: abs(delta), neighborGap: gap)
        }
    }

    struct TileSelection {
        private(set) var id: String?
        private(set) var openingPending = true

        init(id: String?) { self.id = id }

        func station(in dial: Dial) -> Station? {
            dial.stations.first { $0.id == id } ?? dial.stations.last
        }

        mutating func tune(in dial: Dial) -> (from: Station, to: Station)? {
            guard openingPending, let from = station(in: dial),
                  let index = dial.stations.firstIndex(of: from), let next = dial.next(from: index),
                  next != index else { return nil }
            let to = dial.stations[next]
            remember(to.id)
            return (from, to)
        }

        mutating func remember(_ id: String) {
            self.id = id
            openingPending = false
        }

        mutating func reopen() { openingPending = true }
    }

    static func playable(_ clips: [EchoesRules.Clip], removed: Set<String> = []) -> [EchoesRules.Clip] {
        clips.filter { !$0.isBad && !$0.isVoice && !removed.contains($0.recording.assetID) && !removed.contains($0.id) }
    }

    private static func chronological(_ left: EchoesRules.Clip, _ right: EchoesRules.Clip) -> Bool {
        let a = left.recording.localDate, b = right.recording.localDate
        return a == b ? left.id < right.id : a < b
    }

    static func position(of date: Date) -> Double {
        let year = LocalClock.year(date)
        let start = LocalClock.startOfYear(date)
        let next = LocalClock.date(year: year + 1)
        return Double(year) + date.timeIntervalSince(start) / next.timeIntervalSince(start)
    }

    /// Move crowded groups together, distributing their displacement in both directions.
    static func separate(_ positions: [Double]) -> [Double] {
        var groups: [(sum: Double, count: Int)] = []
        for (index, position) in positions.enumerated() {
            groups.append((position - Double(index) * stationSpacing, 1))
            while groups.count > 1 {
                let last = groups.count - 1
                guard groups[last - 1].sum / Double(groups[last - 1].count) > groups[last].sum / Double(groups[last].count)
                else { break }
                let trailing = groups.removeLast()
                groups[last - 1].sum += trailing.sum
                groups[last - 1].count += trailing.count
            }
        }
        var spaced: [Double] = []
        for group in groups {
            let mean = group.sum / Double(group.count)
            for _ in 0..<group.count { spaced.append(mean + Double(spaced.count) * stationSpacing) }
        }
        return spaced
    }

    static func strength(distance: Double, neighborGap: Double = .infinity) -> Double {
        let center = 0.03
        // Leave the flat center intact and end the fade at the midpoint when another station is close.
        let fade = min(0.36, max(0.001, neighborGap / 2 - center))
        let q = min(1, max(0, 1 - (distance - center) / fade))
        return q * q * (3 - 2 * q)
    }

    static func settle(from position: Double, predictedExtra: Double, on dial: Dial) -> Int? {
        let carry = min(0.85, max(-0.85, predictedExtra * 0.4))
        return dial.nearest(to: dial.clamp(position + carry))
    }

    static func runSeconds(distance: Double) -> Double {
        min(1.7, 0.85 + 0.11 * abs(distance))
    }

    static func eased(_ fraction: Double) -> Double {
        let t = min(1, max(0, fraction))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func repeats(duration: Double) -> Int { duration < 4 ? 2 : 1 }

    static func shouldTick(from old: Double, to new: Double, elapsed: Duration) -> Bool {
        floor(old) != floor(new) && elapsed >= maximumTickRate
    }
}

private extension Array {
    nonisolated func partitioningIndex(where predicate: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if predicate(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
