import Foundation
import Observation

/// The Wide world spell's shared state for one signed-in server: the places and today's one. The page and the
/// Home tile read the same store. What was shown and what is known are kept on the device, per server.
@Observable @MainActor final class WideWorldStore {
    private struct Saved: Codable {
        /// The collection as last known: what the first complete look found, plus every photo opened since.
        var known: Set<String>?
        /// Ids of the days' places, from the longest ago to the latest.
        var shown: [String] = []
        var pick: WideWorldRules.Pick?
    }

    /// Every panorama and 360° photo that counts, newest first.
    private(set) var places: [Asset] = []
    private(set) var today: Asset?
    /// Nil until it is known, so Home can keep what it computed itself meanwhile.
    private(set) var spellAvailability: SpellAvailability?
    var isAvailable: Bool { !places.isEmpty }

    private let defaults: UserDefaults
    private let key: String
    /// The current wall-clock time (see `LocalClock`).
    private let now: () -> Date
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var saved: Saved
    @ObservationIgnored private var camera: CameraPhotoStore?
    @ObservationIgnored private var cameraIDs: Set<String>?
    @ObservationIgnored private var cameraFailed = false
    @ObservationIgnored private var candidates: [Asset] = []
    @ObservationIgnored private var removed: Set<String> = []
    /// Whether the last library was complete; nil before the first one.
    @ObservationIgnored private var isComplete: Bool?
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var cameraTask: Task<Void, Never>?
    @ObservationIgnored private var midnight: Task<Void, Never>?

    init(server: URL, defaults: UserDefaults = .standard, seed: UInt64 = UInt64.random(in: .min ... .max),
         now: @escaping () -> Date = {
             let date = Date()
             return LocalClock.local(fromUTC: date, offsetHours: Double(TimeZone.current.secondsFromGMT(for: date)) / 3600)
         }) {
        self.defaults = defaults
        self.now = now
        rng = SeededGenerator(seed: seed)
        key = "spells.wideWorld.\(server.absoluteString)"
        saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        midnight = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in }) {
                self?.refresh()
            }
        }
    }

    /// The camera list belongs to one account, so a new one starts over with it.
    func configure(camera: CameraPhotoStore) {
        // It may still be reading the previous account's list.
        libraryTask?.cancel()
        cameraTask?.cancel()
        cameraTask = nil
        cameraIDs = nil
        cameraFailed = false
        self.camera = camera
    }

    /// Sorts the library off the main thread, then loads the camera list if a wide photo needs it.
    /// The returned task ends when both are done.
    @discardableResult
    func updateLibrary(_ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:],
                       complete: Bool) -> Task<Void, Never> {
        libraryTask?.cancel()
        let task = Task { [weak self, camera] in
            let candidates = await Self.sort(assets, removed: removed, favorites: favorites)
            let cached = await camera?.cachedIDs()
            guard !Task.isCancelled, let self else { return }
            self.candidates = candidates
            self.removed = removed
            self.isComplete = complete
            if let cached { self.cameraIDs = cached }
            let loading = self.loadCameraList()
            self.apply()
            await loading?.value
        }
        libraryTask = task
        return task
    }

    @concurrent nonisolated private static func sort(
        _ assets: [Asset], removed: Set<String>, favorites: [String: Bool]
    ) async -> [Asset] {
        WideWorldRules.candidates(in: assets, removed: removed, favorites: favorites)
    }

    /// One load at a time; a library change while it runs doesn't restart it.
    private func loadCameraList() -> Task<Void, Never>? {
        if let cameraTask { return cameraTask }
        guard let camera, WideWorldRules.needsCameraList(candidates) else { return nil }
        let task = Task { [weak self] in
            let ids = try? await camera.load()
            guard !Task.isCancelled, let self else { return }
            self.cameraTask = nil
            // A failed load keeps what there was.
            if let ids { self.cameraIDs = ids }
            self.cameraFailed = ids == nil
            self.apply()
        }
        cameraTask = task
        return task
    }

    /// Looks at the day again, for midnight.
    func refresh() {
        guard isComplete != nil else { return }
        apply()
    }

    /// The page showed this photo, so it isn't new anymore.
    func markOpened(_ id: String) {
        guard saved.known?.contains(id) == false else { return }
        saved.known?.insert(id)
        save()
        refresh()
    }

    private func apply() {
        let found = WideWorldRules.places(candidates, cameraIDs: cameraIDs)
        if places != found { places = found }

        let needsList = WideWorldRules.needsCameraList(candidates)
        // The whole collection: every photo, and the camera list where it matters, not about to change.
        let isWhole = isComplete == true && (!needsList || (cameraIDs != nil && cameraTask == nil))
        // A day is drawn once the list is there, or isn't coming.
        let isSettled = isComplete == true && (!needsList || cameraIDs != nil || cameraFailed)
        var changed = false
        if isWhole, saved.known == nil {
            saved.known = Set(found.map(\.id))
            changed = true
        }

        let day = LocalClock.dayKey(now())
        // A pick that was deleted here is replaced even while the library reloads.
        let canDraw = isSettled || saved.pick.map { removed.contains($0.id) } == true
        let place = WideWorldRules.place(in: found, known: saved.known, shown: saved.shown, pick: saved.pick,
                                         day: day, canDraw: canDraw, using: &rng)
        if today != place { today = place }
        if canDraw, let place, saved.pick != .init(day: day, id: place.id) {
            saved.pick = .init(day: day, id: place.id)
            saved.shown = ByHeart.recording(place.id, in: saved.shown)
            changed = true
        }
        if changed { save() }

        let availability: SpellAvailability? = !found.isEmpty ? .available
            : isWhole || isSettled ? WideWorldRules.unavailable : nil
        if spellAvailability != availability { spellAvailability = availability }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: key)
    }

    func stop() {
        libraryTask?.cancel()
        cameraTask?.cancel()
        cameraTask = nil
        midnight?.cancel()
    }
}
