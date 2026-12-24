import Foundation
import zlib

nonisolated struct Stamped<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var stamp: Int64
    var value: Value?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stamp, forKey: .stamp)
        try container.encode(value, forKey: .value)
    }

    private enum CodingKeys: String, CodingKey { case stamp, value }
}

nonisolated struct AccountSyncValues: Equatable, Sendable {
    let days: [SavedDay]
    let trips: [SavedTrip]
    let hiddenSuggestions: Set<String>
    let home: GeoPoint?

    init(trips: [SavedTrip] = [], days: [SavedDay] = [], hiddenSuggestions: Set<String> = [], home: GeoPoint? = nil) {
        self.days = days.sorted(by: SavedDay.newestFirst)
        self.trips = trips.sorted(by: SavedTrip.precedes)
        self.hiddenSuggestions = hiddenSuggestions
        self.home = home
    }
}

nonisolated struct SharedSyncValues: Equatable, Sendable {
    var spellOrder: [String]?
    var hiddenSpells: [String]?
    var layout: String?
    /// Where things lie on Home's Table, from the bottom of the stack to the top.
    var tablePlaces: [TableMoves.Move]?
    /// Spell ids to Bento tile size names, only for the sizes the user chose.
    var spellSizes: [String: String]?
    var playNames: [String: String] = [:]
}

nonisolated protocol SyncDocument: Codable, Equatable, Sendable {
    associatedtype Values: Equatable & Sendable
    static var latestVersion: Int { get }
    static var empty: Self { get }
    var version: Int { get }
    var localValues: Values { get }
    var isValid: Bool { get }
    static func collect(_ values: Values, since ledger: Self?, now: Int64, firstPassStamp: Int64) -> Self
    func merged(with other: Self) throws -> Self
}

nonisolated struct AccountDocument: SyncDocument {
    // Version 1 clients skip the whole account once it contains days or their tombstones.
    static let latestVersion = 2
    var version = SyncDocuments.version
    var days: [String: Stamped<SavedDay>] = [:]
    var trips: [String: Stamped<SavedTrip>] = [:]
    var hiddenSuggestions: [String: Stamped<Bool>] = [:]
    var home: Stamped<GeoPoint>?

    static var empty: Self { Self() }

    var localValues: AccountSyncValues {
        AccountSyncValues(trips: trips.values.compactMap(\.value), days: days.values.compactMap(\.value),
                          hiddenSuggestions: Set(hiddenSuggestions.compactMap { $0.value.value == true ? $0.key : nil }),
                          home: home?.value)
    }

    var isValid: Bool {
        days.allSatisfy { key, item in
            guard UUID(uuidString: key)?.uuidString == key else { return false }
            return item.value.map { $0.id.uuidString == key && $0.valid } ?? true
        } && trips.allSatisfy { key, item in
            guard let id = UUID(uuidString: key), id.uuidString == key else { return false }
            return item.value.map { $0.id == id } ?? true
        }
    }

    static func collect(_ values: AccountSyncValues, since ledger: Self?, now: Int64, firstPassStamp: Int64) -> Self {
        let collect = SyncCollection(now: now, firstPassStamp: firstPassStamp, hasLedger: ledger != nil)
        let trips = Dictionary(values.trips.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        var hidden = ledger?.hiddenSuggestions.compactMapValues { $0.value == false ? false : nil } ?? [:]
        for id in values.hiddenSuggestions { hidden[id] = true }
        let current = Dictionary(values.days.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let days = collect.items(current, ledger?.days ?? [:])
        return Self(version: days.isEmpty ? SyncDocuments.version : latestVersion, days: days,
                    trips: collect.items(trips, ledger?.trips ?? [:]),
                    hiddenSuggestions: collect.items(hidden, ledger?.hiddenSuggestions ?? [:]),
                    home: collect.item(values.home, ledger?.home))
    }

    func merged(with other: Self) throws -> Self {
        let days = try SyncDocuments.merge(days, other.days)
        var result = try Self(version: days.isEmpty ? SyncDocuments.version : Self.latestVersion, days: days,
                              trips: SyncDocuments.merge(trips, other.trips),
                              hiddenSuggestions: SyncDocuments.merge(hiddenSuggestions, other.hiddenSuggestions),
                              home: SyncDocuments.winner(home, other.home))
        result.coalesceTrips()
        return result
    }

    private struct TripIdentity: Hashable {
        let startDay: Int
        let endDay: Int
        let name: String

        init(_ trip: SavedTrip) {
            startDay = trip.startDay
            endDay = trip.endDay
            name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }
    }

    private mutating func coalesceTrips() {
        let live = trips.values.compactMap { item in item.value.map { (trip: $0, stamp: item.stamp) } }
        let groups = Dictionary(grouping: live) { TripIdentity($0.trip) }
        for group in groups.values where group.count > 1 {
            let ordered = group.sorted { $0.trip.id.uuidString < $1.trip.id.uuidString }
            var combined = ordered[0].trip
            let stamp = SyncDocuments.nextStamp(after: group.map(\.stamp).max()!)
            for item in ordered.dropFirst() {
                combined.addedAssetIDs.formUnion(item.trip.addedAssetIDs)
                combined.removedAssetIDs.formUnion(item.trip.removedAssetIDs)
                trips[item.trip.id.uuidString] = Stamped(stamp: stamp, value: nil)
            }
            combined.removedAssetIDs.subtract(combined.addedAssetIDs)
            trips[combined.id.uuidString] = Stamped(stamp: stamp, value: combined)
        }
    }
}

nonisolated struct SharedDocument: SyncDocument {
    static let latestVersion = SyncDocuments.version
    var version = SyncDocuments.version
    var spellOrder: Stamped<[String]>?
    var hiddenSpells: Stamped<[String]>?
    var layout: Stamped<String>?
    var tablePlaces: Stamped<[TableMoves.Move]>?
    var spellSizes: Stamped<[String: String]>?
    var playNames: [String: Stamped<String>] = [:]

    static var empty: Self { Self() }
    var isValid: Bool { true }

    var localValues: SharedSyncValues {
        SharedSyncValues(spellOrder: spellOrder?.value, hiddenSpells: hiddenSpells?.value,
                         layout: layout?.value, tablePlaces: tablePlaces?.value, spellSizes: spellSizes?.value,
                         playNames: playNames.compactMapValues(\.value))
    }

    static func collect(_ values: SharedSyncValues, since ledger: Self?, now: Int64, firstPassStamp: Int64) -> Self {
        let collect = SyncCollection(now: now, firstPassStamp: firstPassStamp, hasLedger: ledger != nil)
        return Self(spellOrder: collect.item(values.spellOrder, ledger?.spellOrder),
                    hiddenSpells: collect.item(values.hiddenSpells, ledger?.hiddenSpells),
                    layout: collect.item(values.layout, ledger?.layout),
                    tablePlaces: collect.item(values.tablePlaces, ledger?.tablePlaces),
                    spellSizes: collect.item(values.spellSizes, ledger?.spellSizes),
                    playNames: collect.items(values.playNames, ledger?.playNames ?? [:]))
    }

    func merged(with other: Self) throws -> Self {
        try Self(spellOrder: SyncDocuments.winner(spellOrder, other.spellOrder),
                 hiddenSpells: SyncDocuments.winner(hiddenSpells, other.hiddenSpells),
                 layout: SyncDocuments.winner(layout, other.layout),
                 tablePlaces: SyncDocuments.winner(tablePlaces, other.tablePlaces),
                 spellSizes: SyncDocuments.winner(spellSizes, other.spellSizes),
                 playNames: SyncDocuments.merge(playNames, other.playNames))
    }
}

// A document may leave out any part; only the version is required.
extension AccountDocument {
    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        days = try container.decodeIfPresent([String: Stamped<SavedDay>].self, forKey: .days) ?? [:]
        trips = try container.decodeIfPresent([String: Stamped<SavedTrip>].self, forKey: .trips) ?? [:]
        hiddenSuggestions = try container.decodeIfPresent([String: Stamped<Bool>].self, forKey: .hiddenSuggestions) ?? [:]
        home = try container.decodeIfPresent(Stamped<GeoPoint>.self, forKey: .home)
    }
}

extension SharedDocument {
    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        spellOrder = try container.decodeIfPresent(Stamped<[String]>.self, forKey: .spellOrder)
        hiddenSpells = try container.decodeIfPresent(Stamped<[String]>.self, forKey: .hiddenSpells)
        layout = try container.decodeIfPresent(Stamped<String>.self, forKey: .layout)
        tablePlaces = try container.decodeIfPresent(Stamped<[TableMoves.Move]>.self, forKey: .tablePlaces)
        spellSizes = try container.decodeIfPresent(Stamped<[String: String]>.self, forKey: .spellSizes)
        playNames = try container.decodeIfPresent([String: Stamped<String>].self, forKey: .playNames) ?? [:]
    }
}

private nonisolated struct SyncCollection {
    let now: Int64
    let firstPassStamp: Int64
    let hasLedger: Bool

    func item<Value>(_ current: Value?, _ previous: Stamped<Value>?) -> Stamped<Value>? {
        guard current != previous?.value else { return previous }
        let stamp = if let previous { max(now, SyncDocuments.nextStamp(after: previous.stamp)) }
                    else { hasLedger ? now : firstPassStamp }
        return Stamped(stamp: stamp, value: current)
    }

    func items<Value>(_ current: [String: Value], _ previous: [String: Stamped<Value>]) -> [String: Stamped<Value>] {
        var result = previous
        for (key, old) in previous where current[key] == nil {
            result[key] = item(nil, old)
        }
        for (key, value) in current {
            result[key] = item(value, previous[key])
        }
        return result
    }
}

nonisolated enum SyncDocuments {
    enum ReadError: Error { case damaged, newerVersion, tooLarge }

    static let version = 1
    private static let decodedLimit = 32 * 1024 * 1024

    private struct Version: Decodable { let version: Int }

    static func nextStamp(after stamp: Int64) -> Int64 { stamp == .max ? stamp : stamp + 1 }

    static func winner<Value>(_ lhs: Stamped<Value>?, _ rhs: Stamped<Value>?) throws -> Stamped<Value>? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        return try winner(lhs, rhs)
    }

    static func winner<Value>(_ lhs: Stamped<Value>, _ rhs: Stamped<Value>) throws -> Stamped<Value> {
        guard lhs.stamp == rhs.stamp else { return lhs.stamp > rhs.stamp ? lhs : rhs }
        guard let left = lhs.value else { return rhs }
        guard let right = rhs.value else { return lhs }
        return try json(left).lexicographicallyPrecedes(json(right)) ? rhs : lhs
    }

    static func merge<Value>(_ lhs: [String: Stamped<Value>], _ rhs: [String: Stamped<Value>]) throws -> [String: Stamped<Value>] {
        try lhs.merging(rhs) { try winner($0, $1) }
    }

    static func json<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }

    static func encode<Document: SyncDocument>(_ document: Document) throws -> Data {
        let data = try json(document)
        guard data.count <= decodedLimit else { throw ReadError.tooLarge }
        return try compress(data)
    }

    static func decode<Document: SyncDocument>(_ type: Document.Type, from data: Data) throws -> Document {
        try decodeJSON(type, from: decompress(data))
    }

    static func decodeJSON<Document: SyncDocument>(_ type: Document.Type, from json: Data) throws -> Document {
        let decoder = JSONDecoder()
        let header = try decoder.decode(Version.self, from: json)
        if header.version > Document.latestVersion { throw ReadError.newerVersion }
        guard header.version >= version else { throw ReadError.damaged }
        let document = try decoder.decode(type, from: json)
        guard document.isValid else { throw ReadError.damaged }
        return document
    }

    static func compress(_ json: Data) throws -> Data {
        var size = compressBound(uLong(json.count))
        var output = Data(count: Int(size))
        let status = output.withUnsafeMutableBytes { destination in
            json.withUnsafeBytes { source in
                compress2(destination.bindMemory(to: Bytef.self).baseAddress, &size,
                          source.bindMemory(to: Bytef.self).baseAddress, uLong(json.count), Z_DEFAULT_COMPRESSION)
            }
        }
        guard status == Z_OK else { throw ReadError.damaged }
        output.count = Int(size)
        return output
    }

    private static func decompress(_ data: Data) throws -> Data {
        var capacity = 4_096
        while true {
            var output = Data(count: capacity)
            var size = uLongf(capacity)
            var consumed = uLong(data.count)
            let status = output.withUnsafeMutableBytes { destination in
                data.withUnsafeBytes { source in
                    uncompress2(destination.bindMemory(to: Bytef.self).baseAddress, &size,
                                source.bindMemory(to: Bytef.self).baseAddress, &consumed)
                }
            }
            if status == Z_BUF_ERROR {
                guard capacity < decodedLimit else { throw ReadError.tooLarge }
                capacity *= 2
                continue
            }
            guard status == Z_OK, consumed == data.count else { throw ReadError.damaged }
            output.count = Int(size)
            return output
        }
    }
}
