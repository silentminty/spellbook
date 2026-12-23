import Foundation

nonisolated struct SavedTrip: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var startDay: Int
    var endDay: Int
    var includesUnplaced = true
    var includesPlane = true
    var addedAssetIDs: Set<String> = []
    /// Photos within the dates that don't belong to the trip. They stay in Immich.
    var removedAssetIDs: Set<String> = []

    var start: Date { LocalClock.dateFromDayKey(startDay) }
    var end: Date { LocalClock.dateFromDayKey(endDay) }
    var days: Int { LocalClock.daysBetween(start, end) + 1 }
    var label: String { LocalClock.tripLabel(start: start, end: end, days: days) }

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        (lhs.startDay, lhs.endDay, lhs.id.uuidString) < (rhs.startDay, rhs.endDay, rhs.id.uuidString)
    }

    func touches(year: Int) -> Bool { startDay / 10000 <= year && year <= endDay / 10000 }

    /// Taken within the dates and not taken out by hand.
    func covers(_ asset: Asset) -> Bool {
        (startDay...endDay).contains(LocalClock.dayKey(asset.localDate)) && !removedAssetIDs.contains(asset.id)
    }

    /// Takes a photo out: one added from the days after the trip is just no longer added.
    mutating func leaveOut(_ asset: Asset) {
        let added = addedAssetIDs.remove(asset.id) != nil
        if !added || LocalClock.dayKey(asset.localDate) <= endDay { removedAssetIDs.insert(asset.id) }
    }

    func canSave(today: Date) -> Bool {
        hasValidDates && endDay <= LocalClock.dayKey(today) && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasValidDates: Bool {
        endDay >= startDay && [startDay, endDay].allSatisfy {
            LocalClock.dayKey(LocalClock.dateFromDayKey($0)) == $0
        }
    }
}

extension SavedTrip {
    nonisolated func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(startDay, forKey: .startDay)
        try values.encode(endDay, forKey: .endDay)
        try values.encode(includesUnplaced, forKey: .includesUnplaced)
        try values.encode(includesPlane, forKey: .includesPlane)
        // Sets need a stable order for sync's encoded-byte tie-break.
        try values.encode(addedAssetIDs.sorted(), forKey: .addedAssetIDs)
        try values.encode(removedAssetIDs.sorted(), forKey: .removedAssetIDs)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, startDay, endDay, includesUnplaced, includesPlane, addedAssetIDs, removedAssetIDs
    }

    nonisolated init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // A record without dates cannot identify a trip. Preserve the source file for recovery.
        startDay = try values.decode(Int.self, forKey: .startDay)
        endDay = try values.decodeIfPresent(Int.self, forKey: .endDay) ?? startDay
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "Trip"
        includesUnplaced = try values.decodeIfPresent(Bool.self, forKey: .includesUnplaced) ?? true
        includesPlane = try values.decodeIfPresent(Bool.self, forKey: .includesPlane) ?? true
        addedAssetIDs = try values.decodeIfPresent(Set<String>.self, forKey: .addedAssetIDs) ?? []
        removedAssetIDs = try values.decodeIfPresent(Set<String>.self, forKey: .removedAssetIDs) ?? []
        guard hasValidDates else {
            throw DecodingError.dataCorruptedError(forKey: .startDay, in: values, debugDescription: "Invalid trip dates")
        }
    }
}
