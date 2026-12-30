import Foundation
import Observation
import UIKit

/// The By heart spell's shared state for one signed-in server: the favorite on show, the next one with its photo
/// already loaded, and the way forward and back. The page and the Home tile read the same store.
@Observable @MainActor final class ByHeartStore {
    nonisolated struct Landing: Sendable {
        let photo: Asset
        /// A preview when available, otherwise a thumbnail; nil until one arrives (the thumbhash stands in).
        let image: UIImage?
    }

    /// The favorite on show. Nil before the first arrival, and after the one on show lost its heart or was
    /// removed: the page or tile then calls `arrive()` for the next one.
    private(set) var current: Landing?
    /// The favorite that arrives next. Its photo loads while the current one is on screen; until then the image is
    /// nil or a cached thumbnail. Nil only when there is no favorite besides the current one.
    private(set) var next: Landing?
    /// How many favorites the library has; 0 until the library is first sorted.
    private(set) var count = 0
    /// Bumped each time the library is sorted, so views can refresh what they derive from `favorites`.
    private(set) var revision = 0

    /// The arrival the Home tile still owes since the app was opened.
    enum TileOpening {
        /// The app was launched: the tile brings its first favorite, with no old photo to fade from.
        case firstFavorite
        /// The app came back from the background: the tile brings a new favorite.
        case newFavorite
    }
    var tileOpening: TileOpening? = .firstFavorite

    /// Nil until the library has been sorted once, so Home can keep what it computed itself meanwhile.
    var spellAvailability: SpellAvailability? { hasLibrary ? ByHeart.availability(count: count) : nil }
    var isAvailable: Bool { library.isAvailable }
    /// Every favorite, newest first.
    var favorites: [Asset] { library.favorites }
    var canGoBack: Bool { trail?.canGoBack ?? false }

    private let pipeline: ImagePipeline
    private let defaults: UserDefaults
    private let historyKey: String
    @ObservationIgnored private var rng: SeededGenerator
    /// Ids from the one shown longest ago to the latest. Saved on the device, per server; never synced.
    @ObservationIgnored private var history: [String]
    private(set) var library = ByHeart.Library(assets: [])
    private var hasLibrary = false
    /// The favorites shown since the page opened; nil while the page is closed.
    @ObservationIgnored private var trail: ByHeart.Trail?
    /// The wall around each favorite that is on show, next, or on the trail, by the large favorite's id.
    @ObservationIgnored private var walls: [String: ByHeart.Wall] = [:]
    @ObservationIgnored private var lastWallID = 0
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var imageTask: Task<Void, Never>?

    init(
        server: URL, pipeline: ImagePipeline, defaults: UserDefaults = .standard,
        seed: UInt64 = UInt64.random(in: .min ... .max)
    ) {
        self.pipeline = pipeline
        self.defaults = defaults
        rng = SeededGenerator(seed: seed)
        historyKey = "spells.byHeart.shown.\(server.absoluteString)"
        history = defaults.array(forKey: historyKey) as? [String] ?? []
    }

    /// Sorts the library off the main thread, once per change.
    @discardableResult
    func updateLibrary(_ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) -> Task<
        Void, Never
    > {
        libraryTask?.cancel()
        let task = Task { [weak self] in
            let library = await Self.sort(assets, removed: removed, favorites: favorites)
            guard !Task.isCancelled, let self else { return }
            self.libraryTask = nil
            self.apply(library)
        }
        libraryTask = task
        return task
    }

    @concurrent nonisolated private static func sort(
        _ assets: [Asset], removed: Set<String>, favorites: [String: Bool]
    ) async -> ByHeart.Library {
        ByHeart.Library(assets: assets, removed: removed, favorites: favorites)
    }

    private func apply(_ library: ByHeart.Library) {
        self.library = library
        hasLibrary = true
        count = library.count
        revision &+= 1
        let kept = ByHeart.forgetting(history, keeping: library)
        if kept != history {
            history = kept
            defaults.set(history, forKey: historyKey)
        }
        trail?.forget(keeping: library)
        refreshWalls()
        if let current {
            if let photo = library.asset(current.photo.id) {
                self.current = Landing(photo: photo, image: current.image)
            } else {
                self.current = nil
                imageTask?.cancel()
            }
        }
        prepareNext()
    }

    // MARK: Arriving

    /// Brings the next favorite and counts it as shown. The photo is there already when the next one was prepared in
    /// time; otherwise a cached picture stands in and the photo loads on. Nil when there is no favorite to bring.
    /// `expecting` is a favorite the page already slid in (from `peekForward()`): it is the one that arrives, even when
    /// the next one was picked again since, as long as it is still a favorite.
    @discardableResult
    func arrive(expecting id: String? = nil) -> Landing? {
        var target = next
        if let id, id != next?.photo.id, id != current?.photo.id, let photo = library.asset(id) {
            target = Landing(photo: photo, image: cachedImage(id))
        }
        guard let target else { return nil }
        let landing = Landing(photo: target.photo, image: target.image ?? cachedImage(target.photo.id))
        show(landing, isNew: true)
        return landing
    }

    /// Brings this favorite out of turn, and counts it as shown. Nil when it isn't a favorite.
    @discardableResult
    func arrive(at id: String) -> Landing? {
        guard let photo = library.asset(id) else { return nil }
        let image = current?.photo.id == id ? current?.image : nil
        let landing = Landing(photo: photo, image: image ?? cachedImage(id))
        show(landing, isNew: true)
        return landing
    }

    /// Opens the page's trail on the favorite on show.
    func beginTrail() { trail = ByHeart.Trail(startingAt: current?.photo.id) }
    func endTrail() {
        trail = nil
        let kept = Set([current?.photo.id, next?.photo.id].compactMap(\.self))
        walls = walls.filter { kept.contains($0.key) }
    }

    // MARK: The wall

    /// The small favorites around this one. A wall is drawn once and then stays, so going back finds it as it was.
    func wall(around id: String) -> ByHeart.Wall {
        // Read first, so a view that shows a wall follows the library.
        let library = library
        if let wall = walls[id] { return wall }
        lastWallID += 1
        let before = current.flatMap { walls[$0.photo.id]?.others.map(\.id) } ?? []
        let excluded = Set([id, current?.photo.id, next?.photo.id].compactMap(\.self))
        var others = ByHeart.others(
            in: library, count: ByHeartWall.mostOthers, excluding: excluded, avoiding: Set(before), using: &rng)
        if others.count < ByHeartWall.mostOthers, excluded.count > 1 {
            // Few favorites: the one on show and the next one hang here too.
            others += ByHeart.others(
                in: library, count: ByHeartWall.mostOthers - others.count,
                excluding: Set(others.map(\.id) + [id]), using: &rng)
        }
        let wall = ByHeart.Wall(id: lastWallID, others: others)
        walls[id] = wall
        return wall
    }

    /// A small favorite trades places with the large one, on the same wall. It counts as shown.
    @discardableResult
    func enlarge(_ id: String) -> Landing? {
        guard let old = current?.photo, old.id != id, let photo = library.asset(id) else { return nil }
        var wall = wall(around: old.id)
        guard let place = wall.others.firstIndex(where: { $0.id == id }) else { return nil }
        wall.others[place] = old
        walls[old.id] = nil
        walls[id] = wall
        trail?.replaceCurrent(with: id)
        let landing = Landing(photo: photo, image: cachedImage(id))
        show(landing, isNew: true)
        return landing
    }

    /// Favorites that are gone leave their walls, and others take their places.
    private func refreshWalls() {
        for (id, wall) in walls {
            guard library.contains(id) else {
                walls[id] = nil
                continue
            }
            var others = wall.others.map { library.asset($0.id) }
            let missing = others.count { $0 == nil }
            let room = max(0, ByHeartWall.mostOthers - others.count)
            let present = Set(others.compactMap { $0?.id } + [id])
            var fresh = ByHeart.others(in: library, count: missing + room, excluding: present, using: &rng)[...]
            for index in others.indices where others[index] == nil { others[index] = fresh.popFirst() }
            walls[id]?.others = others.compactMap(\.self) + fresh
        }
    }

    /// What a swipe to the left would bring, without bringing it: along the trail when there is a favorite ahead on
    /// it, otherwise the next one.
    func peekForward() -> Landing? {
        if let id = trail?.peekForward, let photo = library.asset(id) {
            return Landing(photo: photo, image: cachedImage(id))
        }
        return next
    }

    /// What a swipe to the right would bring, without bringing it: the favorite shown before.
    func peekBack() -> Landing? {
        guard let id = trail?.peekBack, let photo = library.asset(id) else { return nil }
        return Landing(photo: photo, image: cachedImage(id))
    }

    /// The page's swipe to the left: back along favorites it has already shown, then a new one. `expecting` is the
    /// favorite `peekForward()` gave, so the one that slid in is the one that becomes current.
    @discardableResult
    func goForward(expecting id: String? = nil) -> Landing? {
        if trail?.canGoForward == true, let id = trail?.forward(), let photo = library.asset(id) {
            let landing = Landing(photo: photo, image: cachedImage(id))
            show(landing, isNew: false)
            return landing
        }
        return arrive(expecting: id)
    }

    /// The page's swipe to the right: the favorite shown before. Going back doesn't change what was shown when.
    @discardableResult
    func goBack() -> Landing? {
        guard let id = trail?.back(), let photo = library.asset(id) else { return nil }
        let landing = Landing(photo: photo, image: cachedImage(id))
        show(landing, isNew: false)
        return landing
    }

    private func show(_ landing: Landing, isNew: Bool) {
        imageTask?.cancel()
        current = landing
        if isNew {
            history = ByHeart.recording(landing.photo.id, in: history)
            defaults.set(history, forKey: historyKey)
            trail?.arrive(landing.photo.id)
        }
        let id = landing.photo.id
        if landing.image == nil || !hasLargeImage(id) { loadImage(for: landing) }
        prepareNext()
    }

    private func cachedImage(_ id: String) -> UIImage? { pipeline.bestCached(id) }

    /// Picks the favorite that arrives next, at once, and loads its photo. A favorite already waiting keeps its place
    /// (and its photo) while it is still a favorite that was never shown.
    private func prepareNext() {
        preparation?.cancel()
        let waiting = next
        let photo: Asset?
        if let waiting, waiting.photo.id != current?.photo.id, !history.contains(waiting.photo.id),
            let kept = library.asset(waiting.photo.id)
        {
            photo = kept
        } else {
            photo = ByHeart.next(in: library, shown: history, excluding: current?.photo.id, using: &rng)
        }
        guard let photo else {
            next = nil
            return
        }
        let id = photo.id
        next = Landing(photo: photo, image: (waiting?.photo.id == id ? waiting?.image : nil) ?? cachedImage(id))
        guard !hasLargeImage(id) else { return }
        preparation = Task(priority: .utility) { [weak self, pipeline] in
            let image = await Self.load(id, pipeline: pipeline)
            guard !Task.isCancelled, let self, let next = self.next, next.photo.id == id, let image else { return }
            self.next = Landing(photo: next.photo, image: image)
        }
    }

    private func hasLargeImage(_ id: String) -> Bool {
        pipeline.cached(id, .preview) != nil || pipeline.cached(id, .fullsize) != nil
    }

    @concurrent nonisolated private static func load(_ id: String, pipeline: ImagePipeline) async -> UIImage? {
        if let preview = try? await pipeline.image(id, .preview) { return preview }
        if Task.isCancelled { return nil }
        return try? await pipeline.image(id, .thumbnail)
    }

    private func loadImage(for landing: Landing) {
        let id = landing.photo.id
        imageTask = Task(priority: .userInitiated) { [weak self, pipeline] in
            let image = await Self.load(id, pipeline: pipeline)
            guard !Task.isCancelled, let self, let current = self.current, current.photo.id == id, let image else {
                return
            }
            self.current = Landing(photo: current.photo, image: image)
        }
    }

    func stop() {
        libraryTask?.cancel()
        preparation?.cancel()
        imageTask?.cancel()
    }
}
