import Foundation

/// The little story each spell carries in the Book and Reading layouts: where it sits in the
/// book, a one-line blurb, two ink colors and an emblem. Pure data; no UI.
nonisolated enum SpellLore {
    private static let words = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh",
        "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth",
    ]

    /// "The first spell" for position 0, "The thirteenth spell" for position 12.
    /// Positions past the last word read "Spell 14" and so on.
    static func ordinal(_ index: Int) -> String {
        words.indices.contains(index) ? "The \(words[index]) spell" : "Spell \(index + 1)"
    }

    /// One sentence about what the spell does.
    static func blurb(_ id: SpellID) -> String {
        switch id {
        case .yearsAgoToday: "Photos from this day in earlier years."
        case .colorOfYear: "Your year, month by month, as a palette."
        case .livePortraits: "Your Live Photos on a wall. The one in front of you wakes."
        case .peopleOverTime: "The people you named, as the years pass."
        case .lastTrip: "Your most recent journey, traced on a map."
        case .spin: "A random day from your library."
        case .play: "Tune through the years and hear the sounds your library kept."
        case .silver: "The photos you gave a heart, one at a time."
        case .passport: "Everywhere you've taken photos, on one earth."
        case .impossibleDay: "One day that could never happen, made from your photos."
        case .wideWorld: "The wide world, as your photos saw it."
        case .goldenHour: "Photos from the glow before sunset."
        case .whereItBegan: "The oldest photo in your library."
        }
    }

    /// Two colors as 0xRRGGBB: the darker one first (tab and card top), the lighter one second.
    static func inks(_ id: SpellID) -> (UInt32, UInt32) {
        switch id {
        case .yearsAgoToday: (0x6B3F4F, 0xC46A4F)
        case .silver: (0x59616B, 0xD8DDE2)
        case .passport: (0xA83A4A, 0xFF8A8A)
        case .goldenHour: (0xA8466A, 0xFF9A5A)
        case .peopleOverTime: (0x283C52, 0x5A7D99)
        case .livePortraits: (0x7A5520, 0xF3D48A)
        case .colorOfYear: (0x3F2F6B, 0xB48AE0)
        case .lastTrip: (0x1F4A52, 0x5CC0B0)
        case .spin: (0x6B2F3A, 0xF08A6A)
        case .play: (0x2B3F6B, 0x7FA6F0)
        case .impossibleDay: (0x3A2A5C, 0x8F7AE6)
        case .wideWorld: (0x1F5A4A, 0x7AD6A0)
        case .whereItBegan: (0x5C4A2A, 0xE0C080)
        }
    }

    /// An SF Symbol name for the spell's emblem.
    static func emblem(_ id: SpellID) -> String {
        switch id {
        case .yearsAgoToday: "clock.arrow.circlepath"
        case .colorOfYear: "paintpalette.fill"
        case .livePortraits: "livephoto"
        case .peopleOverTime: "person.2.fill"
        case .lastTrip: "map.fill"
        case .spin: "dice.fill"
        case .play: "dot.radiowaves.left.and.right"
        case .silver: "heart.fill"
        case .passport: "globe.americas.fill"
        case .impossibleDay: "sparkles"
        case .wideWorld: "globe.europe.africa.fill"
        case .goldenHour: "sun.horizon.fill"
        case .whereItBegan: "flag.fill"
        }
    }
}
