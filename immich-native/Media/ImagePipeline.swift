import Foundation
import ImageIO
import UIKit
import CryptoKit

nonisolated enum ImageSize: String, Sendable, Codable {
    case thumbnail, preview, fullsize
}

/// Thread-safe memory cache (NSCache is internally synchronized).
nonisolated final class MemoryImageCache: @unchecked Sendable {
    private let cache = NSCache<NSString, UIImage>()
    init(megabytes: Int) { cache.totalCostLimit = megabytes * 1024 * 1024 }
    func get(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func set(_ key: String, _ image: UIImage) {
        let px = image.size.width * image.scale * image.size.height * image.scale
        cache.setObject(image, forKey: key as NSString, cost: Int(px * 4))
    }
    func removeAll() { cache.removeAllObjects() }
}

/// Bounded concurrency (at most N in-flight image requests).
actor AsyncLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [(id: UUID, cont: CheckedContinuation<Void, Error>)] = []

    init(_ limit: Int) { self.limit = limit }

    func acquire() async throws {
        if running < limit { running += 1; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                waiters.append((id, c))
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        if let i = waiters.firstIndex(where: { $0.id == id }) {
            waiters.remove(at: i).cont.resume(throwing: CancellationError())
        }
    }

    func release() {
        if !waiters.isEmpty {
            // LIFO: the most recently requested (most likely on screen) goes first.
            waiters.removeLast().cont.resume()
        } else {
            running = max(0, running - 1)
        }
    }
}

/// Warms one replaceable window of thumbnails. Setting a new window cancels requests for
/// images that left it and starts at most `maxActive` downloads at a time, nearest first,
/// so a fast scroll never piles up work for rows it has already passed.
actor ThumbnailPrefetcher {
    private let maxActive = 3
    private var queue: [String] = []
    private var wanted: Set<String> = []
    private var active: [String: (generation: Int, task: Task<Void, Never>)] = [:]
    private var generation = 0

    func setWindow(_ ids: [String], size: ImageSize, maxPixel: Int?, pipeline: ImagePipeline) {
        wanted = Set(ids)
        queue = ids
        for (id, entry) in active where !wanted.contains(id) {
            entry.task.cancel()
            active[id] = nil
        }
        pump(size, maxPixel, pipeline)
    }

    private func pump(_ size: ImageSize, _ maxPixel: Int?, _ pipeline: ImagePipeline) {
        while active.count < maxActive, !queue.isEmpty {
            let id = queue.removeFirst()
            guard active[id] == nil, pipeline.cached(id, size, maxPixel: maxPixel) == nil else { continue }
            generation += 1
            let g = generation
            let task = Task(priority: .utility) {
                _ = try? await pipeline.image(id, size, maxPixel: maxPixel)
                await self.finished(id, generation: g, size, maxPixel, pipeline)
            }
            active[id] = (g, task)
        }
    }

    private func finished(
        _ id: String, generation g: Int, _ size: ImageSize, _ maxPixel: Int?, _ pipeline: ImagePipeline
    ) {
        if active[id]?.generation == g { active[id] = nil }
        pump(size, maxPixel, pipeline)
    }
}

/// Memory (≈300 MB) + disk (≈2 GB, LRU) image cache keyed by asset id + size,
/// with in-flight de-duplication, cancellation when nobody is waiting, and
/// off-main decoding via `byPreparingForDisplay`.
actor ImagePipeline {
    /// Downloads the bytes at an API path; the app uses `ImmichClient.data`, tests pass a stub.
    typealias Fetch = @Sendable (_ path: String, _ query: [URLQueryItem]) async throws -> Data

    nonisolated let memory = MemoryImageCache(megabytes: 300)
    private let fetch: Fetch
    private let thumbnailPath: @Sendable (String) -> String
    private let limiter = AsyncLimiter(6)
    private let prefetcher = ThumbnailPrefetcher()
    private let diskDir: URL
    /// One shared download per key. `id` tells a replacement apart from the entry it replaced;
    /// `abandoned` counts waiters whose own task was cancelled (they stay in `waiters` until the load ends).
    private struct Inflight {
        let id = UUID()
        let task: Task<UIImage, Error>
        var waiters = 1
        var abandoned = 0
    }
    private var inflight: [String: Inflight] = [:]
    private static let diskLimit: Int64 = 2 * 1024 * 1024 * 1024

    init(client: ImmichClient) {
        let host = client.server.absoluteString
        let digest = SHA256.hash(data: Data(host.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        self.init(
            cacheName: digest, thumbnailPath: { client.thumbnailPath($0) },
            fetch: { path, query in try await client.data(path, query: query) })
    }

    /// `cacheName` picks the disk cache folder (one per server).
    init(cacheName: String, thumbnailPath: @escaping @Sendable (String) -> String, fetch: @escaping Fetch) {
        self.fetch = fetch
        self.thumbnailPath = thumbnailPath
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskDir = base.appending(path: "images/\(cacheName)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    nonisolated static func key(_ id: String, _ size: ImageSize, maxPixel: Int? = nil) -> String {
        maxPixel.map { "\(id)|\(size.rawValue)|\($0)" } ?? "\(id)|\(size.rawValue)"
    }
    nonisolated static func personKey(_ id: String) -> String { "person|\(id)" }

    nonisolated func cached(_ id: String, _ size: ImageSize, maxPixel: Int? = nil) -> UIImage? {
        memory.get(Self.key(id, size, maxPixel: maxPixel))
    }
    nonisolated func cachedPerson(_ id: String) -> UIImage? { memory.get(Self.personKey(id)) }

    /// Best already-cached image for an asset, largest first.
    nonisolated func bestCached(_ id: String) -> UIImage? {
        cached(id, .fullsize) ?? cached(id, .preview) ?? cached(id, .thumbnail)
    }

    /// `maxPixel` decodes a smaller copy (longest side in pixels) from the same downloaded file: the
    /// Years grid shows ~80 px tiles, and decoding 250 px thumbnails for them wastes time and cache.
    func image(_ id: String, _ size: ImageSize, maxPixel: Int? = nil) async throws -> UIImage {
        if let phoneID = Asset.phoneIdentifier(in: id) {
            // Apple Photos keeps its own files, so these are only kept in memory.
            let key = Self.key(id, size, maxPixel: maxPixel)
            if let hit = memory.get(key) { return hit }
            let image = try await PhoneMedia.image(phoneID, size, maxPixel: maxPixel)
            memory.set(key, image)
            return image
        }
        let path = thumbnailPath(id)
        return try await load(
            key: Self.key(id, size, maxPixel: maxPixel), fileKey: Self.key(id, size), maxPixel: maxPixel,
            path: path, query: [URLQueryItem(name: "size", value: size.rawValue)])
    }

    func personThumbnail(_ id: String) async throws -> UIImage {
        try await load(
            key: Self.personKey(id), fileKey: Self.personKey(id), maxPixel: nil, path: "/people/\(id)/thumbnail",
            query: [])
    }

    /// Fire-and-forget warmup (grid ±2 screens, viewer neighbors).
    nonisolated func prefetch(_ ids: [String], _ size: ImageSize) {
        for id in ids where cached(id, size) == nil {
            Task(priority: .utility) { _ = try? await self.image(id, size) }
        }
    }

    /// Replaces the thumbnail prefetch window (the grid's rows near the viewport, nearest first).
    nonisolated func setThumbnailWindow(_ ids: [String], maxPixel: Int? = nil) {
        Task(priority: .utility) {
            await prefetcher.setWindow(ids, size: .thumbnail, maxPixel: maxPixel, pipeline: self)
        }
    }

    private func load(key: String, fileKey: String, maxPixel: Int?, path: String, query: [URLQueryItem]) async throws
        -> UIImage
    {
        if let hit = memory.get(key) { return hit }
        // A cancelled load may still be winding down; joining it would hand back its CancellationError.
        if var entry = inflight[key], !entry.task.isCancelled {
            entry.waiters += 1
            inflight[key] = entry
            return try await wait(key: key, entry: entry.id, task: entry.task)
        }
        let file = diskDir.appending(path: Self.fileName(fileKey))
        let fetch = self.fetch
        let limiter = self.limiter
        let memory = self.memory
        let task = Task<UIImage, Error>.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: file), let img = await Self.decode(data, maxPixel: maxPixel) {
                memory.set(key, img)
                Self.touch(file)
                return img
            }
            try await limiter.acquire()
            let data: Data
            do {
                data = try await fetch(path, query)
                await limiter.release()
            } catch {
                await limiter.release()
                throw error
            }
            try Task.checkCancellation()
            guard let img = await Self.decode(data, maxPixel: maxPixel) else { throw ImmichError.decoding("image") }
            memory.set(key, img)
            try? data.write(to: file, options: .atomic)
            return img
        }
        let entry = Inflight(task: task)
        inflight[key] = entry
        return try await wait(key: key, entry: entry.id, task: task)
    }

    private func wait(key: String, entry: UUID, task: Task<UIImage, Error>) async throws -> UIImage {
        defer { leave(key, entry) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            Task { await self.abandon(key, entry) }
        }
    }

    private func leave(_ key: String, _ entry: UUID) {
        guard var e = inflight[key], e.id == entry else { return }
        e.waiters -= 1
        if e.waiters <= 0 { inflight[key] = nil } else { inflight[key] = e }
    }

    /// Cancels the download once every waiter has gone.
    private func abandon(_ key: String, _ entry: UUID) {
        guard var e = inflight[key], e.id == entry else { return }
        e.abandoned += 1
        inflight[key] = e
        if e.abandoned >= e.waiters { e.task.cancel() }
    }

    @concurrent private static func decode(_ data: Data, maxPixel: Int?) async -> UIImage? {
        if let maxPixel {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
            else { return nil }
            return UIImage(cgImage: cg)
        }
        guard let img = UIImage(data: data) else { return nil }
        return await img.byPreparingForDisplay() ?? img
    }

    nonisolated private static func fileName(_ key: String) -> String {
        key.replacingOccurrences(of: "|", with: "_") + ".img"
    }

    nonisolated private static func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    /// Trims the disk cache to ~2 GB, oldest-used first. Outside the actor, so images don't wait for it.
    @concurrent nonisolated func trimDisk() async {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileAllocatedSizeKey]
        guard let files = try? fm.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: keys) else { return }
        var entries: [(URL, Date, Int64)] = files.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.contentModificationDate ?? .distantPast, Int64(v.fileAllocatedSize ?? 0))
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.2 }
        guard total > Self.diskLimit else { return }
        entries.sort { $0.1 < $1.1 }
        for e in entries where total > Self.diskLimit * 9 / 10 {
            try? fm.removeItem(at: e.0)
            total -= e.2
        }
    }

    func clearAll() {
        memory.removeAll()
        try? FileManager.default.removeItem(at: diskDir)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }
}
