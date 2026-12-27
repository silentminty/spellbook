import CoreGraphics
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
    private(set) var places: [Asset] = [] {
        didSet { placeIDs = Set(places.map(\.id)) }
    }
    private(set) var placeIDs: Set<String> = []
    private(set) var today: Asset?
    /// Nil until it is known, so Home can keep what it computed itself meanwhile.
    private(set) var spellAvailability: SpellAvailability?
    var isAvailable: Bool { !places.isEmpty }
    /// The places by visit, newest first.
    private(set) var visits: [WideWorldVisit] = []
    /// The states of towns, and what Apple Maps says where there is no town (by `WideWorldName.cell`).
    private var states: PlaceStates.Table = [:]
    private var landmarks: [String: WideWorldName.Landmark]

    private let defaults: UserDefaults
    private let key: String
    /// The current wall-clock time (see `LocalClock`).
    private let now: () -> Date
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var saved: Saved
    @ObservationIgnored private var camera: CameraPhotoStore?
    @ObservationIgnored private var cameraIDs: Set<String>?
    @ObservationIgnored private var cameraFailed = false
    /// The camera list is loaded only for the tile on Home or an open page.
    @ObservationIgnored private var isOnHome = false
    @ObservationIgnored private var openPages = 0
    @ObservationIgnored private var candidates: [Asset] = []
    /// 2:1 pictures without a 360° mark, and what their pixels said so far. Kept, so each is looked at once.
    @ObservationIgnored private var unmarked: [Asset] = []
    @ObservationIgnored private var verdicts: [String: Bool]
    @ObservationIgnored private var thumbnail: ((String) async -> CGImage?)?
    @ObservationIgnored private var lookTask: Task<Void, Never>?
    @ObservationIgnored private var placeStates: PlaceStates?
    @ObservationIgnored private var landmark: ((GeoPoint) async throws -> WideWorldName.Landmark)?
    @ObservationIgnored private var nameTask: Task<Void, Never>?
    @ObservationIgnored private var removed: Set<String> = []
    /// Whether the last library was complete; nil before the first one.
    @ObservationIgnored private var isComplete: Bool?
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var cameraTask: Task<Void, Never>?
    @ObservationIgnored private var midnight: Task<Void, Never>?

    init(
        server: URL, defaults: UserDefaults = .standard, seed: UInt64 = UInt64.random(in: .min ... .max),
        now: @escaping () -> Date = {
            let date = Date()
            return LocalClock.local(
                fromUTC: date, offsetHours: Double(TimeZone.current.secondsFromGMT(for: date)) / 3600)
        }
    ) {
        self.defaults = defaults
        self.now = now
        rng = SeededGenerator(seed: seed)
        key = "spells.wideWorld.\(server.absoluteString)"
        saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        verdicts = defaults.dictionary(forKey: key + ".whole") as? [String: Bool] ?? [:]
        landmarks =
            defaults.data(forKey: key + ".landmarks")
            .flatMap { try? JSONDecoder().decode([String: WideWorldName.Landmark].self, from: $0) } ?? [:]
        midnight = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in }) {
                self?.refresh()
            }
        }
    }

    /// The camera list belongs to one account, so a new one starts over with it.
    /// `thumbnail` loads a small picture, for telling whether an unmarked one is a 360° photo.
    /// `states` and `landmark` say more about where photos were taken.
    func configure(
        camera: CameraPhotoStore, thumbnail: ((String) async -> CGImage?)? = nil, states: PlaceStates? = nil,
        landmark: ((GeoPoint) async throws -> WideWorldName.Landmark)? = nil
    ) {
        // It may still be reading the previous account's list.
        libraryTask?.cancel()
        cameraTask?.cancel()
        cameraTask = nil
        cameraIDs = nil
        cameraFailed = false
        lookTask?.cancel()
        lookTask = nil
        self.camera = camera
        self.thumbnail = thumbnail
        nameTask?.cancel()
        nameTask = nil
        placeStates = states
        self.landmark = landmark
    }

    // MARK: Who needs it

    /// Whether the person has the spell on Home.
    func setOnHome(_ onHome: Bool) {
        guard isOnHome != onHome else { return }
        isOnHome = onHome
        if onHome {
            startCameraList()
        } else if openPages == 0 {
            cameraTask?.cancel()
            cameraTask = nil
        }
    }

    /// Runs while one of the spell's pages is open: the camera list is loaded for it, on any connection.
    func pageIsOpen() async {
        openPages += 1
        defer { openPages -= 1 }
        startCameraList()
        await camera?.pageIsOpen()
    }

    /// Without a library yet, `updateLibrary` starts it.
    private func startCameraList() {
        guard isComplete != nil, cameraTask == nil, loadCameraList() != nil else { return }
        apply()
    }

    // MARK: Names

    /// What this photo's place is called; nil without a location.
    func name(for asset: Asset) -> WideWorldName? {
        WideWorldName(
            asset, state: TripCity(asset).flatMap { states[$0] },
            landmark: Self.lookupCell(asset).flatMap { landmarks[$0.cell] })
    }

    /// Where to ask about a photo that has a location but no town.
    private static func lookupCell(_ asset: Asset) -> (cell: String, point: GeoPoint)? {
        guard asset.city?.isEmpty != false, let point = Spells.geoPoint(asset) else { return nil }
        return (WideWorldName.cell(point), point)
    }

    /// Finds the states and landmarks that are still missing, one place after another. Each is asked for once.
    private func findNames() {
        guard nameTask == nil, !places.isEmpty else { return }
        var samples: [TripCity: String] = [:]
        for asset in places {
            if let city = TripCity(asset), WideWorldName.namesStates(city.country), states[city] == nil {
                samples[city] = asset.id
            }
        }
        var waiting: [String: GeoPoint] = [:]
        for asset in places {
            if let (cell, point) = Self.lookupCell(asset), landmarks[cell] == nil {
                waiting[cell] = waiting[cell] ?? point
            }
        }
        guard !samples.isEmpty && placeStates != nil || !waiting.isEmpty && landmark != nil else { return }
        nameTask = Task { [weak self, placeStates, landmark] in
            if let placeStates, !samples.isEmpty {
                let found = await placeStates.resolve(samples)
                guard !Task.isCancelled else { return }
                if !found.isEmpty { self?.states.merge(found) { $1 } }
            }
            // Apple Maps allows about 50 a minute; what is left waits for the next launch.
            for (cell, point) in waiting.prefix(40) {
                guard let landmark, let found = try? await landmark(point), !Task.isCancelled, let self else { break }
                self.landmarks[cell] = found
                if let data = try? JSONEncoder().encode(self.landmarks) {
                    self.defaults.set(data, forKey: self.key + ".landmarks")
                }
            }
            // `nameTask` stays, so that a failure isn't repeated until the next launch or library change.
        }
    }

    /// Sorts the library off the main thread, then loads the camera list if a wide photo needs it and the spell is
    /// on Home or open.
    /// The returned task ends when both are done.
    @discardableResult
    func updateLibrary(
        _ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:],
        complete: Bool
    ) -> Task<Void, Never> {
        libraryTask?.cancel()
        let task = Task { [weak self, camera] in
            let (candidates, unmarked) = await Self.sort(assets, removed: removed, favorites: favorites)
            let cached = await camera?.cachedIDs()
            guard !Task.isCancelled, let self else { return }
            self.candidates = candidates
            self.unmarked = unmarked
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
    ) async -> (candidates: [Asset], unmarked: [Asset]) {
        (
            WideWorldRules.candidates(in: assets, removed: removed, favorites: favorites),
            WideWorldRules.unmarked(in: assets, removed: removed, favorites: favorites)
        )
    }

    /// One load at a time; a library change while it runs doesn't restart it.
    private func loadCameraList() -> Task<Void, Never>? {
        if let cameraTask { return cameraTask }
        guard let camera, needsCameraList, isOnHome || openPages > 0 else { return nil }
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

    private var needsCameraList: Bool { !unmarked.isEmpty || WideWorldRules.needsCameraList(candidates) }

    /// Looks at the 2:1 pictures taken with a camera, one after another. What it finds joins without counting as
    /// new: these photos were in the library all along.
    private func lookAtUnmarked() {
        guard lookTask == nil, let thumbnail, let cameraIDs else { return }
        let waiting = unmarked.map(\.id).filter { verdicts[$0] == nil && cameraIDs.contains($0) }.prefix(300)
        guard !waiting.isEmpty else { return }
        lookTask = Task { [weak self] in
            for id in waiting {
                guard let image = await thumbnail(id) else { continue }
                let wraps = await Self.wraps(image)
                guard !Task.isCancelled, let self else { return }
                self.verdicts[id] = wraps
                if wraps {
                    self.saved.known?.insert(id)
                    self.save()
                    self.apply()
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.defaults.set(self.verdicts, forKey: self.key + ".whole")
            // `lookTask` stays, so that pictures that couldn't be loaded wait for the next launch.
        }
    }

    @concurrent nonisolated private static func wraps(_ image: CGImage) async -> Bool {
        let width = 128, height = 64
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn && WideWorldRules.wraps(rgba: pixels, width: width, height: height)
    }

    /// Looks at the day again, for midnight.
    func refresh() {
        guard isComplete != nil else { return }
        apply()
    }

    /// The tile goes on with the photo the page was left on, for the rest of the day.
    func keepOnTile(_ id: String) {
        guard let place = places.first(where: { $0.id == id }), saved.pick?.id != id else { return }
        saved.known?.insert(id)
        saved.pick = .init(day: LocalClock.dayKey(now()), id: id)
        saved.shown = ByHeart.recording(id, in: saved.shown)
        save()
        today = place
    }

    /// The page showed this photo, so it isn't new anymore.
    func markOpened(_ id: String) {
        guard saved.known?.contains(id) == false else { return }
        saved.known?.insert(id)
        save()
        refresh()
    }

    private func apply() {
        let whole = unmarked.filter { verdicts[$0.id] == true }
        var found = WideWorldRules.places(candidates, cameraIDs: cameraIDs)
        if !whole.isEmpty { found = (found + whole).sorted(by: ByHeart.newestFirst) }
        lookAtUnmarked()
        if places != found {
            places = found
            visits = WideWorldVisit.visits(in: found)
            // New photos may be from new places.
            nameTask?.cancel()
            nameTask = nil
        }
        findNames()

        let needsList = needsCameraList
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
        let place = WideWorldRules.place(
            in: found, known: saved.known, shown: saved.shown, pick: saved.pick,
            day: day, canDraw: canDraw, using: &rng)
        if today != place { today = place }
        if canDraw, let place, saved.pick != .init(day: day, id: place.id) {
            saved.pick = .init(day: day, id: place.id)
            saved.shown = ByHeart.recording(place.id, in: saved.shown)
            changed = true
        }
        if changed { save() }

        let availability: SpellAvailability? =
            !found.isEmpty
            ? .available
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
        lookTask?.cancel()
        nameTask?.cancel()
        midnight?.cancel()
    }
}
