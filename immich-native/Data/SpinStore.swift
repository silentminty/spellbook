import Foundation
import Observation
import UIKit

/// The projector's shared state for one signed-in server.
@Observable @MainActor final class SpinStore {
    typealias Check = @Sendable (UIImage) async throws -> SpinRules.Classification

    nonisolated struct Landing: Sendable {
        let day: SpinRules.Day
        let photo: Asset
        /// A preview when available, otherwise a thumbnail. A timed-out spin can land before either arrives.
        let image: UIImage?
    }

    /// The photo the tile showed last, remembered on the device: a new launch opens on it while the library loads.
    nonisolated struct LastPhoto: Codable, Sendable {
        let id: String
        let dayKey: Int
        let thumbhash: String?
    }

    private(set) var lastPhoto: LastPhoto?
    private(set) var lastImage: UIImage?
    private(set) var current: Landing?
    private(set) var next: Landing?
    var days: [SpinRules.Day] { library.days }
    /// Lets the tile refresh its tray colors when the library changes.
    private(set) var daysRevision = 0

    /// The spin the Home tile still has to play since the app was opened.
    enum TileOpening {
        /// The app was launched: the tile spins onto the first day.
        case firstDay
        /// The app came back from the background: the tile spins onto a new day.
        case newDay
    }
    var tileOpening: TileOpening? = .firstDay
    /// How far the tray stands turned. The tile and the page show the same tray.
    var trayTurn = 0.0

    var isAvailable: Bool { library.isAvailable }

    nonisolated private static let thumbnailPixels = 256
    private let pipeline: ImagePipeline
    private let check: Check
    private let defaults: UserDefaults
    private let historyKey: String
    private let lastPhotoKey: String
    private let now: () -> Date
    private let wait: Duration
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var history: [Int]
    private var library = SpinRules.Library(assets: [])
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var removed: Set<String> = []
    @ObservationIgnored private var pendingDay: SpinRules.Day?
    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var imageTask: Task<Void, Never>?
    @ObservationIgnored private var lastImageTask: Task<Void, Never>?
    @ObservationIgnored private var spinTask: Task<Landing?, Never>?
    @ObservationIgnored private var ready: AsyncStream<Void>.Continuation?

    init(
        server: URL, pipeline: ImagePipeline, defaults: UserDefaults = .standard,
        check: @escaping Check = SpinPhotoClassifier.classify, seed: UInt64 = UInt64.random(in: .min ... .max),
        wait: Duration = .seconds(1),
        now: @escaping () -> Date = {
            let date = Date()
            return LocalClock.local(
                fromUTC: date, offsetHours: Double(TimeZone.current.secondsFromGMT(for: date)) / 3600)
        }
    ) {
        self.pipeline = pipeline
        self.defaults = defaults
        self.check = check
        self.wait = wait
        self.now = now
        rng = SeededGenerator(seed: seed)
        historyKey = "spells.spin.landings.\(server.absoluteString)"
        history = defaults.array(forKey: historyKey) as? [Int] ?? []
        lastPhotoKey = "spells.spin.last.\(server.absoluteString)"
        lastPhoto = defaults.data(forKey: lastPhotoKey).flatMap { try? JSONDecoder().decode(LastPhoto.self, from: $0) }
        if let lastPhoto {
            lastImageTask = Task { [weak self, pipeline] in
                let image = try? await pipeline.image(lastPhoto.id, .preview)
                if !Task.isCancelled, let self, self.lastPhoto != nil { self.lastImage = image }
            }
        }
    }

    @discardableResult
    func updateLibrary(_ assets: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]) -> Task<
        Void, Never
    > {
        self.removed = removed
        if let current, removed.contains(current.photo.id) {
            self.current = nil
            defaults.removeObject(forKey: lastPhotoKey)
            imageTask?.cancel()
        }
        if let lastPhoto, removed.contains(lastPhoto.id) { forgetLastPhoto() }
        preparation?.cancel()
        next = nil
        libraryTask?.cancel()
        let task = Task { [weak self] in
            let library = await Self.group(assets, removed: removed, favorites: favorites)
            guard !Task.isCancelled, let self else { return }
            self.libraryTask = nil
            self.apply(library)
        }
        libraryTask = task
        return task
    }

    @concurrent nonisolated private static func group(
        _ assets: [Asset], removed: Set<String>, favorites: [String: Bool]
    ) async -> SpinRules.Library {
        SpinRules.Library(assets: assets, removed: removed, favorites: favorites)
    }

    private func forgetLastPhoto() {
        lastImageTask?.cancel()
        lastPhoto = nil
        lastImage = nil
    }

    private func apply(_ library: SpinRules.Library) {
        self.library = library
        daysRevision &+= 1
        hasStarted = hasStarted || library.isAvailable
        if let current, let day = library.day(current.day.dayKey),
            let photo = day.assets.first(where: { $0.id == current.photo.id })
        {
            self.current = Landing(day: day, photo: photo, image: current.image)
        } else {
            current = nil
            imageTask?.cancel()
        }
        prepareNext()
    }

    private func prepareNext() {
        preparation?.cancel()
        next = nil
        pendingDay = nil
        guard hasStarted, libraryTask == nil else { return }
        var draws: [SpinRules.Day] = []
        var tried: Set<Int> = []
        let today = now()
        for _ in 0..<SpinRules.dayCheckLimit {
            guard let day = library.pick(today: today, history: history, excluding: tried, using: &rng) else { break }
            draws.append(day)
            tried.insert(day.dayKey)
        }
        pendingDay = draws.first
        guard !draws.isEmpty else {
            ready?.finish()
            return
        }
        preparation = Task(priority: .utility) { [weak self, pipeline, check] in
            let landing = await Self.prepare(draws, pipeline: pipeline, check: check)
            guard !Task.isCancelled, let self, let landing else { return }
            if self.current == nil && self.spinTask == nil {
                // The first displayed day counts as a landing, just like a day reached by spinning.
                self.land(landing)
            } else {
                self.next = landing
                self.ready?.finish()
            }
        }
    }

    @concurrent nonisolated private static func prepare(
        _ draws: [SpinRules.Day], pipeline: ImagePipeline, check: Check
    ) async -> Landing? {
        for (attempt, day) in draws.enumerated() {
            var results: [(asset: Asset, classification: SpinRules.Classification)] = []
            var thumbnails: [UIImage?] = []
            for photo in day.candidates {
                guard !Task.isCancelled else { return nil }
                let thumbnail = try? await pipeline.image(photo.id, .thumbnail, maxPixel: thumbnailPixels)
                let classification: SpinRules.Classification
                if let thumbnail, !Task.isCancelled {
                    classification = (try? await check(thumbnail)) ?? .unknown
                } else {
                    classification = .unknown
                }
                results.append((photo, classification))
                thumbnails.append(thumbnail)
            }
            guard !Task.isCancelled else { return nil }
            let preferred = SpinRules.preferredIndex(in: results)
            guard preferred != nil || attempt == draws.count - 1 else { continue }
            let index = preferred ?? 0
            let photo = day.candidates[index]
            let preview = try? await pipeline.image(photo.id, .preview)
            return Landing(day: day, photo: photo, image: preview ?? thumbnails[index])
        }
        return nil
    }

    /// Concurrent callers share one spin. The deadline does not wait for classification to cancel.
    @discardableResult
    func spin() async -> Landing? {
        if let spinTask { return await spinTask.value }
        let task = Task { [weak self] in await self?.landNext() }
        spinTask = task
        let landing = await task.value
        spinTask = nil
        return landing
    }

    private func landNext() async -> Landing? {
        if next == nil {
            let (stream, signal) = AsyncStream<Void>.makeStream()
            ready = signal
            let deadline = Task {
                try? await Task.sleep(for: wait)
                signal.finish()
            }
            var completion = stream.makeAsyncIterator()
            _ = await completion.next()
            deadline.cancel()
            ready = nil
        }
        guard !Task.isCancelled else { return nil }
        if let next {
            land(next)
            return next
        }
        guard let day = uncheckedDay() else { return nil }
        let photo = day.uncheckedPhoto
        let cached =
            pipeline.bestCached(photo.id) ?? pipeline.cached(photo.id, .thumbnail, maxPixel: Self.thumbnailPixels)
        let landing = Landing(day: day, photo: photo, image: cached)
        land(landing)
        loadImage(for: landing)
        return landing
    }

    private func uncheckedDay() -> SpinRules.Day? {
        if let day = pendingDay?.excluding(removed) { return day }
        // A removal may have emptied the pending day while the replacement index was still building.
        guard let fallback = library.pick(today: now(), history: history, using: &rng) else { return nil }
        return fallback.excluding(removed) ?? library.days.lazy.compactMap { $0.excluding(self.removed) }.first
    }

    private func land(_ landing: Landing) {
        imageTask?.cancel()
        current = landing
        history = SpinRules.recording(landing.day.dayKey, in: history)
        defaults.set(history, forKey: historyKey)
        let last = LastPhoto(
            id: landing.photo.id, dayKey: landing.day.dayKey,
            thumbhash: landing.photo.thumbhash ?? landing.day.thumbhash)
        defaults.set(try? JSONEncoder().encode(last), forKey: lastPhotoKey)
        prepareNext()
    }

    private func loadImage(for landing: Landing) {
        let id = landing.photo.id
        imageTask = Task(priority: .utility) { [weak self, pipeline] in
            let preview = try? await pipeline.image(id, .preview)
            guard !Task.isCancelled else { return }
            let image: UIImage?
            if let preview {
                image = preview
            } else if let cached = landing.image {
                image = cached
            } else {
                image = try? await pipeline.image(id, .thumbnail)
            }
            guard !Task.isCancelled, let self, let current = self.current, current.photo.id == id, let image else {
                return
            }
            self.current = Landing(day: current.day, photo: current.photo, image: image)
        }
    }

    func stop() {
        libraryTask?.cancel()
        preparation?.cancel()
        imageTask?.cancel()
        lastImageTask?.cancel()
        spinTask?.cancel()
        ready?.finish()
    }
}
