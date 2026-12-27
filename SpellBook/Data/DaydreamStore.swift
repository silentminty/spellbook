import Foundation
import Observation

/// The page and tile show the same finished day. Only an on-screen caller starts a search or checks thumbnails.
@MainActor @Observable final class DaydreamStore {
    typealias PaperCheck = @Sendable (Asset) async throws -> Bool
    typealias PeopleLoad = @MainActor (String) async throws -> [PersonAsset]

    private struct Saved: Codable {
        var start: Date?
        var ids: [String] = []
        var people: [String] = []
        var only = false
        var recent: [String: Date] = [:]
    }

    private(set) var photos: [Asset] = []
    /// The whole day, also while its photos are still arriving with the library.
    var photoIDs: [String] { saved.ids }
    private(set) var pick = PersonTimeline.Together()
    private(set) var spellAvailability: SpellAvailability?
    private(set) var isMaking = false
    /// The whole library has arrived, so `ensureToday` can make a day.
    private(set) var isReady = false
    private(set) var error: String?
    private let defaults: UserDefaults
    private let check: PaperCheck
    private let loadPeople: PeopleLoad
    private var key: String?
    private var saved = Saved()
    private var camera: CameraPhotoStore?
    @ObservationIgnored private var assets: [Asset] = []
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var making: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(defaults: UserDefaults = .standard, loadPeople: @escaping PeopleLoad, check: @escaping PaperCheck) {
        self.defaults = defaults
        self.loadPeople = loadPeople
        self.check = check
    }

    func configure(account: String, camera: CameraPhotoStore) {
        stop()
        self.camera = camera
        let accountKey = "spells.daydream." + account
        key = accountKey
        saved =
            defaults.data(forKey: accountKey)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        pick = PersonTimeline.Together(ids: saved.people, only: saved.only)
        photos = []
        assets = []
        isReady = false
        spellAvailability = nil
        error = nil
    }

    private func save() {
        guard let key, let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: key)
    }

    func updateLibrary(_ library: [Asset], removed: Set<String>, favorites: [String: Bool], complete: Bool) {
        preparation?.cancel()
        let ids = saved.ids
        preparation = Task { [weak self, camera] in
            let snapshot = await Self.prepare(
                library, removed: removed, favorites: favorites, ids: ids, complete: complete)
            guard !Task.isCancelled, let self else { return }
            self.assets = snapshot.assets
            if self.isReady != complete { self.isReady = complete }
            if self.saved.ids == ids {
                self.photos = snapshot.day
                if (complete && snapshot.day.count != ids.count) || !removed.isDisjoint(with: ids) {
                    self.saved.ids.removeAll { removed.contains($0) || (complete && !snapshot.present.contains($0)) }
                    self.save()
                }
            }
            let cached = await camera?.cachedIDs(library: complete ? snapshot.present : nil)
            let fresh = await camera?.isFresh(at: Date()) == true
            guard !Task.isCancelled else { return }
            if let cached, complete, fresh {
                let possible = await Self.possible(snapshot.assets, cameraIDs: cached)
                guard !Task.isCancelled else { return }
                self.spellAvailability = possible ? .available : DaydreamRules.unavailable
            } else if complete {
                self.spellAvailability = nil
            }
        }
    }

    @concurrent nonisolated private static func prepare(
        _ library: [Asset], removed: Set<String>, favorites: [String: Bool], ids: [String], complete: Bool
    ) async -> (assets: [Asset], day: [Asset], present: Set<String>) {
        var assets: [Asset] = []
        var present: Set<String> = []
        var selected: [String: Asset] = [:]
        let wanted = Set(ids)
        for var asset in library where !removed.contains(asset.id) && asset.isImage && !asset.isTrashed {
            if complete { present.insert(asset.id) }
            if let favorite = favorites[asset.id] { asset.isFavorite = favorite }
            if wanted.contains(asset.id) { selected[asset.id] = asset }
            assets.append(asset)
        }
        return (assets, ids.compactMap { selected[$0] }, present)
    }

    @concurrent nonisolated private static func possible(_ assets: [Asset], cameraIDs: Set<String>) async -> Bool {
        DaydreamRules.Library(assets, cameraIDs: cameraIDs).canMakeDay(minimum: 6)
    }

    func closestIndex(at now: Date) -> Int? { DaydreamRules.closestIndex(in: photos, at: now) }
    func nextChange(after now: Date) -> Date? { DaydreamRules.nextChange(in: photos, after: now) }

    func ensureToday(now: Date = Date()) async {
        await preparation?.value
        while !Task.isCancelled, isReady, saved.start != DaydreamRules.dayStart(now) {
            guard let making, !making.isCancelled else {
                await request(pick, now: now)
                return
            }
            await making.value
            // The tile cancels its draw when the page covers it. The page still needs a day then.
            guard making.isCancelled else { return }
        }
    }

    func makeAnother(now: Date = Date()) async { await request(pick, now: now) }

    /// A failed or too-small pick leaves the displayed day and its people together.
    func select(_ selection: PersonTimeline.Together, now: Date = Date()) async {
        await request(selection, now: now)
    }

    private func request(_ selection: PersonTimeline.Together, now: Date) async {
        let previous = making
        previous?.cancel()
        generation &+= 1
        let ticket = generation
        isMaking = true
        error = nil
        let task = Task {
            await previous?.value
            await preparation?.value
            guard !Task.isCancelled, isReady, let camera else { return }
            do {
                try await make(selection, now: now, camera: camera)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        making = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if ticket == generation {
            isMaking = false
            making = nil
        }
    }

    private func make(_ selection: PersonTimeline.Together, now: Date, camera: CameraPhotoStore) async throws {
        let cameraIDs = try await camera.load(now: now)
        try Task.checkCancellation()
        let entries: [PersonAsset]
        if let anchor = selection.ids.first {
            entries = try await loadPeople(anchor)
        } else {
            entries = []
        }
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
        let history = saved.recent.filter { $0.value > cutoff }
        let result = try await Self.draw(
            assets, cameraIDs: cameraIDs, selection: selection, entries: entries,
            recent: Set(history.keys), check: check)
        try Task.checkCancellation()
        await preparation?.value
        try Task.checkCancellation()
        let current = await Self.resolve(result.day, in: assets)
        try Task.checkCancellation()
        let available = selection.isEmpty ? DaydreamRules.qualifies(current) : result.available
        if isReady { spellAvailability = available ? .available : DaydreamRules.unavailable }
        guard selection.isEmpty ? available : current.count >= 3 else {
            if !selection.isEmpty { error = "These people need at least 3 matching photos." }
            return
        }
        photos = current
        pick = selection
        saved.start = DaydreamRules.dayStart(now)
        saved.ids = current.map(\.id)
        saved.people = selection.ids
        saved.only = selection.only
        saved.recent = history
        for photo in current { saved.recent[photo.id] = now }
        save()
    }

    @concurrent nonisolated private static func draw(
        _ assets: [Asset], cameraIDs: Set<String>, selection: PersonTimeline.Together, entries: [PersonAsset],
        recent: Set<String>, check: @escaping PaperCheck
    ) async throws -> (day: [Asset], available: Bool) {
        let everyone = DaydreamRules.Library(assets, cameraIDs: cameraIDs)
        var library = everyone
        if let anchor = selection.ids.first {
            let ids = try Atlas.matchingIDs(selection, anchoredAt: anchor, entries: entries)
            library = DaydreamRules.Library(assets, cameraIDs: cameraIDs, matching: ids)
        }
        let possible = everyone.canMakeDay(minimum: 6)
        guard selection.isEmpty ? possible : library.canMakeDay(minimum: 3) else { return ([], possible) }
        var rng = SystemRandomNumberGenerator()
        let day = try await library.make(
            minimum: selection.isEmpty ? 6 : 3, recent: recent, using: &rng, isPaper: check)
        return (day, possible)
    }

    @concurrent nonisolated private static func resolve(_ day: [Asset], in assets: [Asset]) async -> [Asset] {
        let ids = Set(day.map(\.id))
        var found: [String: Asset] = [:]
        for asset in assets where ids.contains(asset.id) { found[asset.id] = asset }
        return day.compactMap { found[$0.id] }
    }

    func stop() {
        generation &+= 1
        preparation?.cancel()
        making?.cancel()
        making = nil
        isMaking = false
    }
}
