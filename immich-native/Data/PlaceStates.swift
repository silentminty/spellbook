import Foundation

nonisolated struct TripCity: Hashable, Codable, Sendable {
    let city: String
    let country: String

    init?(_ asset: Asset) {
        guard let city = asset.city, !city.isEmpty else { return nil }
        self.city = city
        country = asset.country ?? ""
    }
}

actor PlaceStates {
    typealias Table = [TripCity: String]
    private let stateForAsset: @Sendable (String) async throws -> String?
    private let file: URL
    private var states: Table
    private var pending: Task<Void, Never>?

    init(client: ImmichClient, file: URL = URL.applicationSupportDirectory.appending(path: "TripPlaces/states.json")) {
        self.init(file: file) { id in try await client.asset(id).exifInfo?.state }
    }

    init(file: URL, stateForAsset: @escaping @Sendable (String) async throws -> String?) {
        self.stateForAsset = stateForAsset
        self.file = file
        states = (try? JSONDecoder().decode(Table.self, from: Data(contentsOf: file))) ?? [:]
    }

    var knownStates: Table { states.filter { !$0.value.isEmpty } }

    /// Callers supply one representative asset ID for each city currently in view.
    func resolve(_ samples: [TripCity: String]) async -> Table {
        let previous = pending
        let task = Task {
            await previous?.value
            await load(samples)
        }
        pending = task
        await task.value
        return states.filter { samples[$0.key] != nil && !$0.value.isEmpty }
    }

    private func load(_ samples: [TripCity: String]) async {
        var missing = samples.filter { states[$0.key] == nil }.makeIterator()
        let originalCount = states.count
        await withTaskGroup(of: (TripCity, String?).self) { group in
            func enqueue() {
                guard let (city, id) = missing.next() else { return }
                group.addTask { [stateForAsset] in (city, try? (await stateForAsset(id) ?? "")) }
            }
            for _ in 0..<4 { enqueue() }
            while let (city, state) = await group.next() {
                // An empty name means the city has no state. A failed request is nil and is tried again.
                if let state { states[city] = state }
                enqueue()
            }
        }
        if states.count != originalCount {
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(states).write(to: file, options: .atomic)
        }
    }
}
