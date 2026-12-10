import Foundation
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

/// Memory (≈300 MB) + disk (≈2 GB, LRU) image cache keyed by asset id + size,
/// with in-flight de-duplication, cancellation when nobody is waiting, and
/// off-main decoding via `byPreparingForDisplay`.
actor ImagePipeline {
    nonisolated let memory = MemoryImageCache(megabytes: 300)
    private let client: ImmichClient
    private let limiter = AsyncLimiter(6)
    private let diskDir: URL
    private var inflight: [String: (task: Task<UIImage, Error>, waiters: Int)] = [:]
    private static let diskLimit: Int64 = 2 * 1024 * 1024 * 1024

    init(client: ImmichClient) {
        self.client = client
        let host = client.server.absoluteString
        let digest = SHA256.hash(data: Data(host.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskDir = base.appending(path: "images/\(digest)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    nonisolated static func key(_ id: String, _ size: ImageSize) -> String { "\(id)|\(size.rawValue)" }
    nonisolated static func personKey(_ id: String) -> String { "person|\(id)" }

    nonisolated func cached(_ id: String, _ size: ImageSize) -> UIImage? { memory.get(Self.key(id, size)) }
    nonisolated func cachedPerson(_ id: String) -> UIImage? { memory.get(Self.personKey(id)) }

    /// Best already-cached image for an asset, largest first.
    nonisolated func bestCached(_ id: String) -> UIImage? {
        cached(id, .fullsize) ?? cached(id, .preview) ?? cached(id, .thumbnail)
    }

    func image(_ id: String, _ size: ImageSize) async throws -> UIImage {
        let path = client.thumbnailPath(id)
        return try await load(key: Self.key(id, size), path: path, query: [URLQueryItem(name: "size", value: size.rawValue)])
    }

    func personThumbnail(_ id: String) async throws -> UIImage {
        try await load(key: Self.personKey(id), path: "/people/\(id)/thumbnail", query: [])
    }

    /// Fire-and-forget warmup (grid ±2 screens, viewer neighbours).
    nonisolated func prefetch(_ ids: [String], _ size: ImageSize) {
        for id in ids where cached(id, size) == nil {
            Task(priority: .utility) { _ = try? await self.image(id, size) }
        }
    }

    private func load(key: String, path: String, query: [URLQueryItem]) async throws -> UIImage {
        if let hit = memory.get(key) { return hit }
        if var entry = inflight[key] {
            entry.waiters += 1
            inflight[key] = entry
            return try await wait(key: key, task: entry.task)
        }
        let file = diskDir.appending(path: Self.fileName(key))
        let client = self.client
        let limiter = self.limiter
        let memory = self.memory
        let task = Task<UIImage, Error>.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: file), let img = await Self.decode(data) {
                memory.set(key, img)
                Self.touch(file)
                return img
            }
            try await limiter.acquire()
            let data: Data
            do {
                data = try await client.data(path, query: query)
                await limiter.release()
            } catch {
                await limiter.release()
                throw error
            }
            try Task.checkCancellation()
            guard let img = await Self.decode(data) else { throw ImmichError.decoding("image") }
            memory.set(key, img)
            try? data.write(to: file, options: .atomic)
            return img
        }
        inflight[key] = (task, 1)
        return try await wait(key: key, task: task)
    }

    private func wait(key: String, task: Task<UIImage, Error>) async throws -> UIImage {
        defer { leave(key) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            Task { await self.cancelIfUnwatched(key) }
        }
    }

    private func leave(_ key: String) {
        guard var e = inflight[key] else { return }
        e.waiters -= 1
        if e.waiters <= 0 { inflight[key] = nil } else { inflight[key] = e }
    }

    private func cancelIfUnwatched(_ key: String) {
        guard let e = inflight[key], e.waiters <= 1 else { return }
        e.task.cancel()
    }

    @concurrent private static func decode(_ data: Data) async -> UIImage? {
        guard let img = UIImage(data: data) else { return nil }
        return await img.byPreparingForDisplay() ?? img
    }

    nonisolated private static func fileName(_ key: String) -> String {
        key.replacingOccurrences(of: "|", with: "_") + ".img"
    }

    nonisolated private static func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    /// Trims the disk cache to ~2 GB, oldest-used first.
    func trimDisk() {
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
