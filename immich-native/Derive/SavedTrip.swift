import Foundation

nonisolated struct SavedTrip: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var startDay: Int
    var endDay: Int
    var includesUnplaced = true
    var includesPlane = true
    var addedAssetIDs: Set<String> = []

    var start: Date { LocalClock.dateFromDayKey(startDay) }
    var end: Date { LocalClock.dateFromDayKey(endDay) }
    var days: Int { LocalClock.daysBetween(start, end) + 1 }
    var label: String { LocalClock.tripLabel(start: start, end: end, days: days) }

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
        guard hasValidDates else {
            throw DecodingError.dataCorruptedError(forKey: .startDay, in: values, debugDescription: "Invalid trip dates")
        }
    }
}
