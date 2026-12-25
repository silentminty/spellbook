import Foundation

nonisolated enum EchoesRules {
    static let roundLimit = 40
    static let laterRoundLimit = 8
    static let soundLimit = 150
    static let maximumVideoDuration = 60_000
    static let confidenceLimit = 0.5
    static let windowDuration = 1.5
    static let windowOverlap = 0.5
    static let clipDuration = 8.0
    static let silenceRMS: Float = 0.002
    static let windLabel = "wind_noise_microphone"

    enum Access: Equatable, Sendable {
        case wifiOnly, cellularAllowed, waitingForWiFi, lowDataMode

        var canDownload: Bool { self == .wifiOnly || self == .cellularAllowed }

        /// Goes by cost, not by interface, so Ethernet and a VPN over Wi-Fi count as Wi-Fi.
        static func resolve(online: Bool, expensive: Bool, constrained: Bool, allowCellular: Bool) -> Self {
            guard online else { return .waitingForWiFi }
            if constrained { return .lowDataMode }
            if allowCellular { return .cellularAllowed }
            return expensive ? .waitingForWiFi : .wifiOnly
        }
    }

    enum Sound: String, CaseIterable, Codable, Sendable {
        case laughter, babyLaughter = "a baby laughing", singing, cheering, children = "children playing"
        case waves, fireworks, music, birdsong, barking, cat = "a cat", fire = "a crackling fire"
        case water = "running water", rain, thunder, crickets, bells = "church bells", train = "a train", voices

        var name: String { rawValue }
    }

    static let labels: [(sound: Sound, weight: Double, identifiers: [String])] = [
        (.laughter, 1.0, ["laughter", "giggling", "belly_laugh", "chuckle_chortle", "snicker"]),
        (.babyLaughter, 1.0, ["baby_laughter"]),
        (.singing, 1.0, ["singing", "choir_singing", "humming", "yodeling"]),
        (.cheering, 0.9, ["cheering", "applause", "clapping"]),
        (.children, 0.9, ["children_shouting"]),
        (.waves, 0.9, ["sea_waves", "ocean"]),
        (.fireworks, 0.9, ["fireworks", "firecracker"]),
        (.music, 0.8, ["music"]),
        (.birdsong, 0.8, ["bird", "bird_vocalization", "bird_chirp_tweet"]),
        (.barking, 0.8, ["dog_bark", "dog_bow_wow", "dog_howl"]),
        (.cat, 0.8, ["cat_meow", "cat_purr"]),
        (.fire, 0.8, ["fire_crackle"]),
        (.water, 0.7, ["waterfall", "stream_burbling", "liquid_splashing"]),
        (.rain, 0.7, ["rain", "raindrop"]),
        (.thunder, 0.7, ["thunder", "thunderstorm"]),
        (.crickets, 0.7, ["cricket_chirp"]),
        (.bells, 0.7, ["church_bell"]),
        (.train, 0.6, ["train", "train_horn", "train_whistle"]),
        (.voices, 0.3, ["speech", "babble", "whispering"]),
    ]

    static let recognizedLabels = Set(labels.flatMap(\.identifiers) + [windLabel])

    struct Recording: Codable, Equatable, Sendable {
        let assetID: String
        let videoID: String
        let localDate: Date
        let thumbhash: String?

        var year: Int { LocalClock.year(localDate) }
        var isLivePhoto: Bool { assetID != videoID }
    }

    struct Clip: Codable, Equatable, Identifiable, Sendable {
        let recording: Recording
        let moment: Moment
        let fileID: UUID
        var isBad = false

        var id: String { recording.videoID }
        var isVoice: Bool { moment.sound == .voices }
    }

    private struct YearQueue {
        var favorites: [Recording] = []
        var videos: [Recording] = []
        var livePhotos: [Recording] = []
        var videosSinceLivePhoto = 0

        mutating func shuffle(using rng: inout some RandomNumberGenerator) {
            favorites.shuffle(using: &rng)
            videos.shuffle(using: &rng)
            livePhotos.shuffle(using: &rng)
        }

        mutating func next() -> Recording? {
            if let favorite = favorites.popLast() { return favorite }
            if (videosSinceLivePhoto == 2 || videos.isEmpty), let photo = livePhotos.popLast() {
                videosSinceLivePhoto = 0
                return photo
            }
            if let video = videos.popLast() {
                videosSinceLivePhoto = min(2, videosSinceLivePhoto + 1)
                return video
            }
            return nil
        }
    }

    static func select(
        from assets: [Asset], removed: Set<String>, favorites: [String: Bool],
        listened: Set<String>, clips: [Clip], limit: Int = roundLimit, using rng: inout some RandomNumberGenerator
    ) -> [Recording] {
        let pairedVideos = Set(assets.lazy.compactMap(\.livePhotoVideoId))
        let excluded = removed.union(assets.lazy.filter(\.isTrashed).map(\.id))
        var seen = listened
        var years: [Int: YearQueue] = [:]
        for asset in assets where !excluded.contains(asset.id) {
            let videoID: String
            if let motion = asset.livePhotoVideoId, asset.isLivePhoto {
                videoID = motion
            } else if asset.isVideo, let duration = asset.durationMs, (1...maximumVideoDuration).contains(duration),
                !pairedVideos.contains(asset.id)
            {
                videoID = asset.id
            } else {
                continue
            }
            guard !excluded.contains(videoID), seen.insert(videoID).inserted else { continue }
            let recording = Recording(
                assetID: asset.id, videoID: videoID, localDate: asset.localDate, thumbhash: asset.thumbhash)
            let year = recording.year
            if favorites[asset.id] ?? asset.isFavorite {
                years[year, default: YearQueue()].favorites.append(recording)
            } else if recording.isLivePhoto {
                years[year, default: YearQueue()].livePhotos.append(recording)
            } else {
                years[year, default: YearQueue()].videos.append(recording)
            }
        }

        let counts = clips.reduce(into: [Int: Int]()) { $0[$1.recording.year, default: 0] += 1 }
        var order = years.keys.sorted {
            let left = counts[$0, default: 0], right = counts[$1, default: 0]
            return left == right ? $0 < $1 : left < right
        }
        for year in order { years[year]?.shuffle(using: &rng) }

        var selected: [Recording] = []
        while !order.isEmpty && selected.count < limit {
            var remainingYears: [Int] = []
            for year in order {
                guard let recording = years[year]?.next() else { continue }
                selected.append(recording)
                remainingYears.append(year)
                if selected.count == limit { return selected }
            }
            order = remainingYears
        }
        return selected
    }

    /// Live Photo motion files may be absent from the timeline even when the parent is present.
    static func unavailable(
        _ recordings: [Recording], in assets: [Asset], removed: Set<String>, complete: Bool
    ) -> Set<String> {
        guard !recordings.isEmpty else { return [] }
        let ids = Set(recordings.flatMap { [$0.assetID, $0.videoID] })
        var present: Set<String> = []
        var trash = removed
        for asset in assets where ids.contains(asset.id) {
            if asset.isTrashed { trash.insert(asset.id) } else { present.insert(asset.id) }
        }
        return Set(
            recordings.lazy.filter {
                trash.contains($0.assetID) || trash.contains($0.videoID) || (complete && !present.contains($0.assetID))
            }.map(\.videoID))
    }

    struct Window: Sendable {
        let start: TimeInterval
        let duration: TimeInterval
        let labels: [String: Double]

        var end: TimeInterval { start + duration }
    }

    struct Moment: Codable, Equatable, Sendable {
        let sound: Sound
        let start: TimeInterval
        let duration: TimeInterval
        let confidence: Double
        let score: Double
    }

    enum Match: Equatable, Sendable {
        case moment(Moment)
        case wind
        case noMatch
    }

    static func match(in windows: [Window]) -> Match {
        let ordered = windows.sorted { $0.start < $1.start }
        var best: Moment?
        let hasWind = ordered.contains { ($0.labels[windLabel] ?? 0) >= confidenceLimit }
        for (sound, weight, identifiers) in labels {
            let scores = ordered.map { window -> Double in
                let confidence = identifiers.compactMap { window.labels[$0] }.max() ?? 0
                guard confidence >= confidenceLimit else { return 0 }
                guard (window.labels[windLabel] ?? 0) < confidence else { return 0 }
                return confidence
            }
            guard let peak = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[peak] > 0 else { continue }
            let moment = run(around: peak, in: ordered, scores: scores, sound: sound, weight: weight)
            if moment.score > (best?.score ?? 0) { best = moment }
        }
        if let best { return .moment(best) }
        return hasWind ? .wind : .noMatch
    }

    private static func run(
        around peak: Int, in windows: [Window], scores: [Double], sound: Sound, weight: Double
    ) -> Moment {
        var first = peak
        while first > 0, scores[first - 1] > 0, windows[first - 1].end >= windows[first].start,
            windows[peak].end - windows[first - 1].start <= clipDuration
        {
            first -= 1
        }
        var last = peak
        while last + 1 < windows.count, scores[last + 1] > 0, windows[last].end >= windows[last + 1].start,
            windows[last + 1].end - windows[peak].start <= clipDuration
        {
            last += 1
        }

        var best = Moment(
            sound: sound, start: windows[peak].start, duration: windows[peak].duration,
            confidence: scores[peak], score: scores[peak] * weight)
        for start in first...peak {
            var sum = scores[start..<peak].reduce(0, +)
            for end in peak...last {
                let duration = windows[end].end - windows[start].start
                if duration > clipDuration { break }
                sum += scores[end]
                let confidence = sum / Double(end - start + 1)
                if duration > best.duration || (duration == best.duration && confidence > best.confidence) {
                    best = Moment(
                        sound: sound, start: windows[start].start, duration: duration,
                        confidence: confidence, score: confidence * weight)
                }
            }
        }
        return best
    }

    enum Retention: Equatable {
        case keep
        case replace(Int)
        case discard
    }

    static func retention(for moment: Moment, in clips: [Clip]) -> Retention {
        guard clips.count >= soundLimit else { return .keep }
        let counts = clips.reduce(into: [Int: Int]()) { $0[$1.recording.year, default: 0] += 1 }
        let largest = counts.values.max()
        let weakest = clips.indices.filter { counts[clips[$0].recording.year] == largest }.min {
            clips[$0].moment.score < clips[$1].moment.score
        }
        guard let weakest, moment.score > clips[weakest].moment.score else { return .discard }
        return .replace(weakest)
    }

    static func summary(of clips: [Clip]) -> String {
        Sound.allCases.compactMap { sound in
            let group = clips.filter { $0.moment.sound == sound }
            guard !group.isEmpty else { return nil }
            return "\(sound.name), \(group.count) found, \(group.filter(\.isBad).count) bad"
        }.joined(separator: "\n")
    }
}
