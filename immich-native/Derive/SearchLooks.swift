import UIKit
import Vision

/// What photos can look like: words for Search's start page, two of them a day.
nonisolated enum SearchLooks {
    /// Each word with Vision's names for it. A search by meaning always finds something, also "dog" in a library
    /// without dogs, so a photo must show one of these. Night has no name that fits.
    static let labels: KeyValuePairs<String, Set<String>> = [
        "beach": ["beach"], "snow": ["snow"], "night": [], "birthday": ["birthday_cake"],
        "flowers": ["flower", "flower_arrangement"], "food": ["food"], "sunset": ["sunset_sunrise"], "dog": ["dog"],
        "cat": ["cat", "adult_cat"], "mountains": ["mountain"], "hiking": ["hiking"], "dancing": ["dancing"],
        "lake": ["lake"], "fireworks": ["fireworks"], "concert": ["concert"],
        "boat": ["boat", "sailboat", "rowboat", "speedboat"], "garden": ["garden"], "forest": ["forest"],
        "waterfall": ["waterfall"], "camping": ["camping", "tent"], "bicycle": ["bicycle"], "swimming": ["swimming"],
        "wedding": ["wedding", "wedding_dress"], "balloons": ["balloon", "balloon_hotair"], "birds": ["bird"],
        "bridge": ["bridge"], "skiing": ["skiing"], "rainbow": ["rainbow"],
    ]

    static let words = labels.map(\.key)

    /// Whether `thumbnail` shows `look`, as far as Vision can tell. Nothing leaves the device.
    @concurrent static func shows(_ look: String, in thumbnail: UIImage) async throws -> Bool {
        guard let names = labels.first(where: { $0.key == look })?.value else { return false }
        guard !names.isEmpty else { return true }
        guard let image = thumbnail.cgImage else { return false }
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).contains {
            names.contains($0.identifier) && $0.hasMinimumRecall(0.01, forPrecision: 0.9)
        }
    }
}

/// A choice that is the same all day and another the next day.
nonisolated enum DailyPick {
    static func rank(_ name: String, day: Int) -> UInt64 {
        // FNV-1a, since Swift's own hashes differ at every launch.
        "\(day) \(name)".utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    static func from(_ names: [String], day: Int) -> String? {
        names.min { (rank($0, day: day), $0) < (rank($1, day: day), $1) }
    }
}
