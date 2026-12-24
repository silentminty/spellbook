import Foundation

nonisolated enum CameraPhotos {
    /// WhatsApp's own file names ("IMG-20240101-WA0001.jpg", "WhatsApp Image 2024-01-01 at …").
    static func isWhatsAppName(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("whatsapp")
            || name.range(of: #"^(IMG|VID)-\d{8}-WA\d+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// The shared, device-only list of timeline photos that retained camera details.
/// A refresh replaces the old snapshot only after all three searches finish.
actor CameraPhotoStore {
    typealias Search = @Sendable (MetadataSearchBody) async throws -> SearchAssetsPageDTO

    private struct Snapshot: Codable {
        var ids: Set<String>
        let full: Date
        let updated: Date
    }

    private let file: URL
    private let search: Search
    private let rest: Duration
    private var snapshot: Snapshot?
    private var flight: Task<Snapshot, Error>?
    private var waiters: Set<UUID> = []

    init(file: URL, rest: Duration = .milliseconds(400), search: @escaping Search) {
        self.file = file
        self.rest = rest
        self.search = search
    }

    /// Only a complete timeline can prove that a photo has left the library.
    func cachedIDs(library: Set<String>? = nil) -> Set<String>? {
        if snapshot == nil, let data = try? Data(contentsOf: file) {
            snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        }
        if let library, var saved = snapshot, !saved.ids.isSubset(of: library) {
            saved.ids.formIntersection(library)
            save(saved)
        }
        return snapshot?.ids
    }

    func isFresh(at now: Date) -> Bool {
        guard let snapshot else { return false }
        return now.timeIntervalSince(snapshot.updated) < 86_400
    }

    func load(now: Date = Date()) async throws -> Set<String> {
        try Task.checkCancellation()
        _ = cachedIDs()
        if let snapshot, isFresh(at: now) { return snapshot.ids }
        let token = UUID()
        waiters.insert(token)
        let shared: Task<Snapshot, Error>
        if let flight {
            shared = flight
        } else {
            let previous = snapshot
            shared = Task { [search, rest] in
                defer { flight = nil }
                let next = try await Self.fetch(previous: previous, now: now, rest: rest, search: search)
                try Task.checkCancellation()
                save(next)
                return next
            }
            flight = shared
        }
        defer { waiters.remove(token) }
        return try await withTaskCancellationHandler {
            let result = try await shared.value
            try Task.checkCancellation()
            return result.ids
        } onCancel: {
            Task { await self.cancel(token) }
        }
    }

    private func cancel(_ token: UUID) {
        guard waiters.remove(token) != nil, waiters.isEmpty else { return }
        flight?.cancel()
    }

    func stop() { flight?.cancel() }

    private func save(_ next: Snapshot) {
        snapshot = next
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
        } catch {
            // The in-memory snapshot still prevents another scan this session.
        }
    }

    private static func fetch(previous: Snapshot?, now: Date, rest: Duration, search: Search) async throws -> Snapshot {
        let base = previous.flatMap { now.timeIntervalSince($0.full) >= 30 * 86_400 ? nil : $0 }
        var ids = base?.ids ?? []
        var filter = SearchFilterDTO()
        filter.type = .init(eq: "IMAGE")
        filter.make = .init()
        filter.visibility = .init(in: ["timeline"])
        // EXIF can arrive after the upload. Repeat the last two days, including the filename exclusions.
        if let base { filter.createdAt = .init(gte: base.updated.addingTimeInterval(-2 * 86_400)) }
        var first = true
        for pattern: String? in [nil, "whatsapp", "-WA"] {
            filter.originalFileName = pattern.map { .init(like: $0) }
            var cursor: String?
            var visited: Set<String> = []
            repeat {
                if !first { try await Task.sleep(for: rest) }
                first = false
                try Task.checkCancellation()
                let page = try await search(.init(filter: filter, size: 1000, cursor: cursor,
                                                  orderBy: .init(), withExif: false))
                for item in page.items {
                    if item.type != .image || item.isTrashed || CameraPhotos.isWhatsAppName(item.originalFileName) {
                        ids.remove(item.id)
                    } else if pattern == nil {
                        ids.insert(item.id)
                    }
                }
                if let next = page.nextCursor, !visited.insert(next).inserted { throw CocoaError(.fileReadCorruptFile) }
                cursor = page.nextCursor
            } while cursor != nil
        }
        return Snapshot(ids: ids, full: base?.full ?? now, updated: now)
    }
}
