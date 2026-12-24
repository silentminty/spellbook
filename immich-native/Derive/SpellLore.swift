import Foundation

/// Each spell's emblem, shown on its tile, its back button and its page. Pure data; no UI.
nonisolated enum SpellLore {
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
        case .impossibleDay: "sun.horizon.fill"
        case .wideWorld: "globe.europe.africa.fill"
        case .goldenHour: "sun.horizon.fill"
        case .whereItBegan: "flag.fill"
        }
    }
}
